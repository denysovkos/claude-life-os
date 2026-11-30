-- 0022: inbox filing through the Apps Script bridge.
--
-- Until 22.11.2026 the nightly Drive intake filed every indexed file out of
-- drive_folders.inbox with the Drive connector's update_file. Since about 24.11.2026 the
-- hosted Google Drive connector may no longer move, rename or trash a file it did not
-- create itself (canMoveItemWithinDrive = false, canTrash = false; "The request's OAuth
-- scopes do not allow moving this file"), and reconnecting offers only drive.file and
-- drive.readonly (https://github.com/anthropics/claude-ai-mcp/issues/1357). The inbox
-- fills up and stays full.
--
-- The bridge already runs every 15 minutes as the person, with the full Drive scope, and
-- already works from rows the Claude jobs write (outbox, letters, explanations). Filing
-- becomes one more job of that kind. The night run decides WHERE a file goes; this
-- database checks every request against the person's own settings; the bridge only
-- carries it out, and checks again what it is handed:
--
-- 1. drive_moves: one row per requested Drive action on one file, written only through
--    queue_drive_move(). A file has at most one open (queued or failed) request.
-- 2. queue_drive_move() refuses anything outside the rules: the file must sit in the inbox
--    or a scan inbox (drive_folders.scan_inboxes, given as the root a dated scan subfolder
--    hangs under); a move goes only to a drive_folder_areas folder, catch_all or the
--    optional archive; only an empty failed upload nobody indexed, or a staging copy
--    v_sweepable_staging offers, is ever trashed. An indexed document or a duplicate is
--    never trashed: its drive_file_id must stay resolvable.
-- 3. The bridge's side: drive_moves_to_run() hands it the open rows with the allowed
--    source and target folders recomputed at call time; drive_move_done(),
--    drive_move_failed() and drive_move_skipped() report back. The only folder the bridge
--    ever passes in is checked against the queued target.
-- 4. The skill confirms each move the next night through a connector read
--    (drive_move_verified()). v_drive_moves_open, v_drive_moves_stuck and v_inbox_unfiled
--    are what the intake, the nightly check and the doctor read.
--
-- life_settings.drive_folders may carry an optional "archive" key: the folder duplicates
-- are moved to (catch_all when it is not set). It is the person's setting and is not
-- written here.
--
-- A moved file keeps its id and stays alive, so the bridge's heal step (v_bridge_heal,
-- which keys on the staging row, not on the inbox) never re-copies a staged file because it
-- left the inbox.
--
-- Additive only; this file neither drops an object nor removes a row. Safe to run twice.

-- 1. The queue -----------------------------------------------------------------------------

create table if not exists public.drive_moves (
  id               uuid primary key default gen_random_uuid(),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  drive_file_id    text not null,
  document_id      uuid references public.documents(id),
  action           text not null,
  from_folder_id   text not null,
  target_folder_id text,
  reason           text not null,
  status           text not null default 'queued',
  attempts         integer not null default 0,
  last_error       text,
  done_at          timestamptz,
  verified_at      timestamptz,
  run_ref          text,
  constraint drive_moves_action_check check (action in ('move','trash')),
  constraint drive_moves_reason_check check (reason in ('filed','duplicate','zero_byte','staging_sweep')),
  constraint drive_moves_status_check check (status in ('queued','done','failed','skipped','verified')),
  constraint drive_moves_target_check check ((action = 'move') = (target_folder_id is not null)),
  constraint drive_moves_reason_action_check check (
    (action = 'move' and reason in ('filed','duplicate')) or (action = 'trash' and reason in ('zero_byte','staging_sweep')))
);
create unique index if not exists drive_moves_open_key on public.drive_moves (drive_file_id)
  where status in ('queued','failed');
create index if not exists drive_moves_status_idx on public.drive_moves (status, created_at);
alter table public.drive_moves enable row level security;
-- nobody touches the table directly; everything goes through the functions below
revoke all on public.drive_moves from anon, authenticated, service_role;
comment on table public.drive_moves is 'Drive moves and trashes the Drive intake decided and the Apps Script bridge carries out, one row per request. queued -> done (bridge) -> verified (next intake, through a connector read); failed retries up to three times; skipped means the file was gone or no longer in the inbox. Written only through queue_drive_move().';
comment on column public.drive_moves.from_folder_id is 'The folder the file must be in when the bridge acts: the inbox, or a scan inbox the file sits in or under.';

create or replace trigger drive_moves_set_updated_at before update on public.drive_moves
  for each row execute function public.set_updated_at();

alter table public.bridge_runs add column if not exists moved integer;
alter table public.bridge_runs add column if not exists trashed integer;

-- 2. What is allowed, from the person's settings, at the time of asking ---------------------

create or replace function public.drive_move_allowed_from()
returns text[] language sql stable set search_path to 'public' as $$
  select coalesce(array_agg(f) filter (where nullif(f, '') is not null), '{}')
  from (select setting('drive_folders') ->> 'inbox' as f
        union all
        select jsonb_array_elements_text(case when jsonb_typeof(setting('drive_folders') -> 'scan_inboxes') = 'array'
                                              then setting('drive_folders') -> 'scan_inboxes' else '[]'::jsonb end)) x
$$;

create or replace function public.drive_move_allowed_targets()
returns text[] language sql stable set search_path to 'public' as $$
  select coalesce(array_agg(distinct f) filter (where nullif(f, '') is not null), '{}')
  from (select drive_folder_id as f from drive_folder_areas
        union all select setting('drive_folders') ->> 'catch_all'
        union all select setting('drive_folders') ->> 'archive') x
$$;

-- 3. The skill's side ------------------------------------------------------------------------

create or replace function public.queue_drive_move(p_drive_file_id text, p_action text, p_target_folder_id text,
                                                   p_reason text, p_run_ref text, p_from_folder_id text default null)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
-- Validates one request and opens it, or returns the file's open request. A new target
-- replaces only a queued row's target; a failed row keeps its own until it is resolved.
declare
  d documents;
  inbox text := setting('drive_folders') ->> 'inbox';
  scans text[];
  allowed_from text[] := drive_move_allowed_from();
  v_targets text[] := drive_move_allowed_targets();
  dup_target text := coalesce(nullif(setting('drive_folders') ->> 'archive', ''), setting('drive_folders') ->> 'catch_all');
  v_from text;
  v_id uuid;
begin
  if nullif(btrim(coalesce(p_drive_file_id, '')), '') is null then raise exception 'queue_drive_move: drive_file_id is required'; end if;
  if p_action not in ('move', 'trash') then raise exception 'queue_drive_move: action must be move or trash, not %', p_action; end if;
  if nullif(inbox, '') is null then raise exception 'queue_drive_move: drive_folders.inbox is not set'; end if;
  scans := array(select unnest(allowed_from) except select inbox);
  select * into d from documents where drive_file_id = p_drive_file_id;

  -- where the file must be now
  if d.id is not null then
    if d.drive_parent_id = any (allowed_from) then
      v_from := d.drive_parent_id;
    elsif p_from_folder_id = any (scans) then
      v_from := p_from_folder_id;                  -- a dated subfolder under a scan inbox: the bridge walks up to it
    else
      raise exception 'queue_drive_move: % is not in the inbox or a scan inbox (it is in %)', p_drive_file_id, d.drive_parent_id;
    end if;
  else
    v_from := coalesce(p_from_folder_id, inbox);
    if not v_from = any (allowed_from) then
      raise exception 'queue_drive_move: % is not in the inbox or a scan inbox', v_from;
    end if;
  end if;

  if p_action = 'move' then
    if p_reason = 'filed' then
      if d.id is null then raise exception 'queue_drive_move: reason filed needs an indexed document, % has none', p_drive_file_id; end if;
    elsif p_reason = 'duplicate' then
      if d.id is null or d.duplicate_of is null then raise exception 'queue_drive_move: % is not a duplicate', p_drive_file_id; end if;
      if p_target_folder_id is distinct from dup_target then
        raise exception 'queue_drive_move: a duplicate goes to % (drive_folders.archive, else catch_all), not %', dup_target, p_target_folder_id;
      end if;
    else
      raise exception 'queue_drive_move: a move is filed or duplicate, not %', p_reason;
    end if;
    if p_target_folder_id is null or not p_target_folder_id = any (v_targets) then
      raise exception 'queue_drive_move: % is not an area folder, catch_all or archive', p_target_folder_id;
    end if;
  else
    if d.id is not null then
      raise exception 'queue_drive_move: never trash an indexed document (%); file or archive it instead', p_drive_file_id;
    end if;
    if p_target_folder_id is not null then raise exception 'queue_drive_move: a trash has no target'; end if;
    if p_reason = 'zero_byte' then
      if exists (select 1 from attachment_staging s where s.drive_file_id = p_drive_file_id
                 and not s.claimed and s.resolved_at is null and s.drive_trashed_at is null) then
        raise exception 'queue_drive_move: % is a staged attachment the bridge would copy again; leave it to the staging sweep', p_drive_file_id;
      end if;
      -- a Google Doc reports size 0: an explanation or a letter is never an empty upload
      if exists (select 1 from letter_explanations x where x.drive_doc_id = p_drive_file_id)
         or exists (select 1 from letters l where l.drive_pdf_id = p_drive_file_id) then
        raise exception 'queue_drive_move: % was generated by the system (an explanation or a letter), not an empty upload', p_drive_file_id;
      end if;
    elsif p_reason = 'staging_sweep' then
      if not exists (select 1 from v_sweepable_staging s where s.drive_file_id = p_drive_file_id) then
        raise exception 'queue_drive_move: % is not sweepable (v_sweepable_staging)', p_drive_file_id;
      end if;
    else
      raise exception 'queue_drive_move: a trash is zero_byte or staging_sweep, not %', p_reason;
    end if;
  end if;

  insert into drive_moves as m (drive_file_id, document_id, action, from_folder_id, target_folder_id, reason, run_ref)
  values (p_drive_file_id, d.id, p_action, v_from, p_target_folder_id, p_reason, p_run_ref)
  on conflict (drive_file_id) where status in ('queued', 'failed') do update set
    -- a queued row takes the new target; a failed one only when its own target is no longer
    -- one of the person's folders (renamed or deleted), and then it starts over
    target_folder_id = case when m.action = excluded.action
                              and (m.status = 'queued' or not coalesce(m.target_folder_id = any (v_targets), false))
                            then excluded.target_folder_id else m.target_folder_id end,
    status = case when m.status = 'failed' and m.action = excluded.action
                    and not coalesce(m.target_folder_id = any (v_targets), false)
                  then 'queued' else m.status end,
    attempts = case when m.status = 'failed' and m.action = excluded.action
                      and not coalesce(m.target_folder_id = any (v_targets), false)
                    then 0 else m.attempts end,
    run_ref = excluded.run_ref
  returning m.id into v_id;
  return v_id;
end $function$;

create or replace function public.drive_move_verified(p_id uuid)
returns uuid language sql security definer set search_path to 'public' as $$
  update drive_moves set status = 'verified', verified_at = now()
  where id = p_id and status = 'done'
  returning id
$$;

create or replace function public.drive_move_cancel(p_id uuid, p_why text)
returns uuid language sql security definer set search_path to 'public' as $$
  -- the person decided otherwise (keep it in the inbox, file it by hand): the bridge leaves it
  update drive_moves set status = 'skipped', last_error = left('cancelled: ' || coalesce(p_why, ''), 500)
  where id = p_id and status in ('queued', 'failed')
  returning id
$$;

-- 4. The bridge's side -----------------------------------------------------------------------

create or replace function public.drive_moves_to_run(p_limit integer default 25)
returns table(id uuid, drive_file_id text, action text, reason text, from_folder_id text, target_folder_id text,
              attempts integer, max_depth integer, allowed_from text[], allowed_targets text[])
language sql stable security definer set search_path to 'public' as $$
  -- max_depth: how many folder levels the bridge may walk up from the file to find
  -- from_folder_id. 0 for the inbox (the file must sit directly in it), 4 for a scan inbox
  -- (Dropscan writes into Dropscan/<scanbox>/<date>/).
  select m.id, m.drive_file_id, m.action, m.reason, m.from_folder_id, m.target_folder_id, m.attempts,
         case when m.from_folder_id = setting('drive_folders') ->> 'inbox' then 0 else 4 end,
         drive_move_allowed_from(), drive_move_allowed_targets()
  from drive_moves m
  where m.status = 'queued' or (m.status = 'failed' and m.attempts < 3)
  order by m.created_at
  limit greatest(1, least(coalesce(p_limit, 25), 100))
$$;

create or replace function public.drive_move_done(p_id uuid, p_new_parent text)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare r drive_moves;
begin
  select * into r from drive_moves where id = p_id and status in ('queued', 'failed');
  if r.id is null then raise exception 'drive_move_done: no open move %', p_id; end if;
  if r.action = 'move' and p_new_parent is distinct from r.target_folder_id then
    raise exception 'drive_move_done: % is not the queued target of %', p_new_parent, p_id;
  end if;
  perform set_config('app.actor', 'bridge', true);
  update drive_moves set status = 'done', done_at = now(), last_error = null where id = p_id;
  if r.action = 'move' and r.document_id is not null then
    update documents set drive_parent_id = r.target_folder_id, last_intake_at = clock_timestamp()
    where id = r.document_id;
  elsif r.reason = 'staging_sweep' then
    update attachment_staging set drive_trashed_at = coalesce(drive_trashed_at, now())
    where drive_file_id = r.drive_file_id;
  end if;
  return p_id;
end $function$;

create or replace function public.drive_move_failed(p_id uuid, p_error text)
returns uuid language sql security definer set search_path to 'public' as $$
  update drive_moves set status = 'failed', attempts = attempts + 1, last_error = left(p_error, 500)
  where id = p_id and status in ('queued', 'failed')
  returning id
$$;

create or replace function public.drive_move_skipped(p_id uuid, p_why text, p_parent_id text default null)
returns uuid language plpgsql security definer set search_path to 'public' as $function$
-- p_parent_id: the folder the bridge found the file in, when it was no longer in the inbox
-- (the person filed it by hand). The index then knows where it is, so the intake does not
-- queue it again every night.
declare r drive_moves;
begin
  perform set_config('app.actor', 'bridge', true);
  update drive_moves set status = 'skipped', last_error = left(p_why, 500)
  where id = p_id and status in ('queued', 'failed')
  returning * into r;
  if r.id is null then raise exception 'drive_move_skipped: no open move %', p_id; end if;
  if r.document_id is not null and nullif(p_parent_id, '') is not null
     and not p_parent_id = any (drive_move_allowed_from()) then
    update documents set drive_parent_id = p_parent_id, last_intake_at = clock_timestamp()
    where id = r.document_id;
  end if;
  -- a staging copy that is already gone counts as swept
  if r.reason = 'staging_sweep' and p_why = 'gone' then
    update attachment_staging set drive_trashed_at = coalesce(drive_trashed_at, now())
    where drive_file_id = r.drive_file_id;
  end if;
  return r.id;
end $function$;

revoke execute on function public.drive_move_allowed_from(), public.drive_move_allowed_targets()
  from anon, authenticated, public, service_role;
revoke execute on function public.queue_drive_move(text, text, text, text, text, text), public.drive_move_verified(uuid),
  public.drive_move_cancel(uuid, text)
  from anon, authenticated, public, service_role;
revoke execute on function public.drive_moves_to_run(integer), public.drive_move_done(uuid, text),
  public.drive_move_failed(uuid, text), public.drive_move_skipped(uuid, text, text) from anon, authenticated, public;
grant execute on function public.drive_moves_to_run(integer), public.drive_move_done(uuid, text),
  public.drive_move_failed(uuid, text), public.drive_move_skipped(uuid, text, text) to service_role;

-- 5. What the skill, the nightly check and the doctor read ----------------------------------

create or replace view public.v_drive_moves_open with (security_invoker = on) as
select m.id, m.drive_file_id, m.document_id, d.name, m.action, m.reason, m.status, m.from_folder_id,
       m.target_folder_id, m.attempts, m.last_error, m.created_at, m.done_at,
       round(extract(epoch from now() - m.created_at) / 3600.0, 1) as age_hours
from drive_moves m
left join documents d on d.id = m.document_id
where m.status in ('queued', 'failed') or (m.status = 'done' and m.verified_at is null)
   or (m.status = 'skipped' and m.updated_at > now() - interval '2 days')
order by m.created_at;
comment on view public.v_drive_moves_open is 'Moves the bridge has not carried out yet (queued, failed), moves it reports done that the Drive intake has not confirmed through a connector read yet, and moves it skipped in the last two days (the file was gone, or the person filed it by hand: last_error says which).';
revoke all on public.v_drive_moves_open from anon, authenticated, service_role;

create or replace view public.v_drive_moves_stuck with (security_invoker = on) as
select m.id, m.drive_file_id, m.document_id, d.name, m.action, m.reason, m.status, m.attempts, m.last_error,
       m.created_at, round(extract(epoch from now() - m.created_at) / 3600.0, 1) as age_hours
from drive_moves m
left join documents d on d.id = m.document_id
where (m.status = 'failed' and m.attempts >= 3)
   or (m.status = 'queued' and m.created_at < now() - interval '2 hours')
order by m.created_at;
comment on view public.v_drive_moves_stuck is 'Moves the bridge gave up on (three failures) or never picked up (queued for over two hours, while it runs every 15 minutes: the bridge is older than bridge-3.5 or not running).';
revoke all on public.v_drive_moves_stuck from anon, authenticated, service_role;

create or replace view public.v_inbox_unfiled with (security_invoker = on) as
select d.id, d.drive_file_id, d.name, d.drive_parent_id, d.area_name, d.duplicate_of, d.drive_url, d.added_at
from documents d
where d.drive_parent_id = any (drive_move_allowed_from())
  and d.drive_missing_since is null
  and not exists (select 1 from drive_moves m where m.drive_file_id = d.drive_file_id and m.status in ('queued', 'failed'))
order by d.added_at;
comment on view public.v_inbox_unfiled is 'Indexed documents still directly in the inbox or a scan inbox with no open move. Empty at the end of every Drive intake run. A scan in a dated subfolder of a scan inbox is not seen here (the database does not know Drive''s folder tree).';
revoke all on public.v_inbox_unfiled from anon, authenticated, service_role;

-- 6. Generated files follow their letter, not the inbox ------------------------------------
-- The bridge writes a letter's explanation Doc (0021) and an approved letter's PDF (0018)
-- into the letter's folder. While the letter's own move is still queued, drive_parent_id
-- is the inbox, so both would land there and stay (the intake never files a generated
-- file). They now go to where the letter is going.

create or replace function public.drive_move_destination(p_document_id uuid)
returns text language sql stable set search_path to 'public' as $$
  select m.target_folder_id from drive_moves m
  where m.document_id = p_document_id and m.action = 'move' and m.status in ('queued', 'failed', 'done', 'verified')
  order by m.created_at desc limit 1
$$;
revoke execute on function public.drive_move_destination(uuid) from anon, authenticated, public, service_role;

create or replace function public.explanations_to_render(p_limit integer default 5)
returns table(id uuid, file_name text, folder_id text, doc_id text, text text)
language sql stable security definer set search_path to 'public' as $$
  select e.id, e.file_name,
         coalesce(drive_move_destination(d.id), d.drive_parent_id, setting('drive_folders') ->> 'catch_all'),
         e.drive_doc_id, explanation_text(e.id)
  from letter_explanations e join documents d on d.id = e.document_id
  where e.rendered_at is null and e.render_attempts < 3
  order by e.act_by nulls last, e.updated_at
  limit greatest(1, least(coalesce(p_limit, 5), 20))
$$;

create or replace function public.letters_to_render(p_limit integer default 5)
returns table(id uuid, file_name text, header text, subject text, body text, folder_id text)
language sql stable security definer set search_path to 'public' as $$
  select l.id, l.file_name, l.header, l.subject, l.body,
         coalesce(case when l.document_id is not null then drive_move_destination(l.document_id) end,
                  l.target_folder_id, setting('drive_folders') ->> 'catch_all')
  from letters l
  where l.status = 'approved' and l.drive_pdf_id is null and l.render_attempts < 3
  order by l.send_by nulls last, l.approved_at
  limit greatest(1, least(coalesce(p_limit, 5), 20))
$$;

update public.life_settings set value = '"0.13.0"', updated_at = now()
where key = 'schema_version'
  and value in ('"0.1.0"', '"0.2.0"', '"0.3.0"', '"0.4.0"', '"0.5.0"', '"0.6.0"', '"0.7.0"', '"0.8.0"', '"0.9.0"', '"0.10.0"', '"0.11.0"', '"0.12.0"');

-- Verification:
--   select value from life_settings where key = 'schema_version';                     -- "0.13.0"
--   select drive_move_allowed_from(), drive_move_allowed_targets();                     -- inbox + scan inboxes; areas, catch_all, archive
--   select count(*) from v_inbox_unfiled;                                              -- what the next intake queues
--   select status, count(*) from drive_moves group by status;
--   select * from v_drive_moves_stuck;                                                 -- empty
