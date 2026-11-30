-- Feature checks for schema 0.6.x and later: each new database behaviour, exercised end to end on
-- throwaway rows. Runs in one transaction that is rolled back, so it is safe on a live
-- installation as well as in CI:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f tests/sql/feature_checks.sql
--
-- A failed check raises an exception naming it; a clean run ends with the notice
-- "feature checks: all passed".

begin;

do $checks$
declare
  n bigint; s text; s2 text; doc uuid; perm uuid; dl uuid; rp uuid; ok boolean; j jsonb; mem uuid; mem2 uuid; m uuid;
  tag text := 'fc-' || substr(md5(random()::text), 1, 8);   -- unique names for this run
begin
  perform set_config('app.actor', 'test', true);

  -- 1. registry -----------------------------------------------------------------------------
  select count(*) into n from document_types where key = 'utility_contract' and notice_period_expected;
  if n <> 1 then raise exception 'utility_contract must expect a notice period'; end if;
  select count(*) into n from document_types
  where key in ('utility_notice','authority_letter','insurance_correspondence') and not notice_period_expected;
  if n <> 3 then raise exception 'new document types missing'; end if;

  -- 2. write-backs: append mode and jsonb values ------------------------------------------
  insert into deadlines (title, deadline_type, due_on, status, notes)
  values (tag || ' deadline', 'other', current_date + 30, 'open', 'first line') returning id into dl;
  insert into skill_writebacks (target_table, target_id, column_name, value, mode)
  values ('deadlines', dl, 'notes', to_jsonb('second line'::text), 'append');
  select notes into s from deadlines where id = dl;
  if s <> E'first line\nsecond line' then raise exception 'append write-back gave %', s; end if;

  insert into improvement_proposals (title, problem, proposed_change, autonomy)
  values (tag, 'p', 'c', 'ask') returning id into rp;
  insert into skill_writebacks (target_table, target_id, column_name, value)
  values ('improvement_proposals', rp, 'evidence', '{"probe": [1, 2, 3]}'::jsonb);
  select evidence into j from improvement_proposals where id = rp;
  if j <> '{"probe": [1, 2, 3]}'::jsonb then raise exception 'jsonb write-back gave %', j; end if;

  -- 3. stated dates are never recounted -----------------------------------------------------
  insert into documents (drive_file_id, name, drive_url, document_type_key, subject_person, issued_on, expiry_date, status)
  values (tag || '-permit', tag || ' permit', 'https://example.invalid/p', 'residence_permit_temporary',
          tag || ' Person', current_date - 800, current_date - 10, 'expired')
  returning id into doc;
  insert into deadlines (title, deadline_type, due_on, status, source_kind, source_id, rule_key, date_basis)
  values (tag || ' stated', 'document_expiry', current_date + 100, 'open', 'document', doc,
          'residence_permit_apply_by', 'stated') returning id into dl;
  select action into s from rederive_deadlines(false) where deadline_id = dl;
  if s <> 'stated_kept' then raise exception 'a stated deadline was not kept: %', s; end if;
  update deadlines set status = 'cancelled' where id = dl;

  -- 4. expired without successor, and the successor that closes it --------------------------
  select count(*) into n from v_expired_without_successor where id = doc;
  if n <> 1 then raise exception 'an expired permit without successor is not listed'; end if;
  insert into documents (drive_file_id, name, drive_url, document_type_key, subject_person, expiry_date, status)
  values (tag || '-perm', tag || ' settlement permit', 'https://example.invalid/q', 'residence_permit_permanent',
          tag || ' person', current_date + 3650, 'current')
  returning id into perm;
  select count(*) into n from v_expired_without_successor where id = doc;
  if n <> 0 then raise exception 'a permanent permit did not count as successor of a temporary one'; end if;

  -- 5. auto-renewing payments nobody watches -----------------------------------------------
  insert into recurring_payments (name, category, amount, period, auto_renews, status)
  values (tag || ' gym', 'subscription', 30, 'monthly', true, 'active') returning id into rp;
  select count(*) into n from v_auto_renew_unwatched where id = rp;
  if n <> 1 then raise exception 'v_auto_renew_unwatched misses an auto-renewal with no exit'; end if;
  update recurring_payments set notice_period_months = 1 where id = rp;
  select count(*) into n from v_auto_renew_unwatched where id = rp;
  if n <> 0 then raise exception 'a rolling contract with a known notice period is still listed'; end if;

  -- 6. contract arithmetic ------------------------------------------------------------------
  if contract_cancel_by(date '2026-01-31', 12, 1) <> date '2026-12-30' then
    raise exception 'contract_cancel_by month-end case gave %', contract_cancel_by(date '2026-01-31', 12, 1);
  end if;

  -- 7. masked addresses ---------------------------------------------------------------------
  if not ('lieferstelle: must*****llee 12' ~ address_pattern_regex('musterallee')) then
    raise exception 'masked address not matched';
  end if;
  if 'mustervertrag im abrechnungszeitraum' ~ address_pattern_regex('musterallee') then
    raise exception 'address pattern matches an unrelated word';
  end if;

  -- 8. purchase rights from the delivery mail --------------------------------------------
  insert into emails (gmail_message_id, category, vendor, item, amount, currency, received_at, subject)
  values (tag || '-order', 'purchases', tag || ' Shop', 'Lamp', 120, 'EUR', now() - interval '6 days', 'Order');
  insert into emails (gmail_message_id, category, vendor, received_at, event_date, subject)
  values (tag || '-delivered', 'orders_delivery', tag || ' Shop', now() - interval '2 days', current_date - 3, 'Delivered');
  select start_basis into s from v_purchase_rights where vendor = tag || ' Shop';
  if s is distinct from 'delivery_mail' then raise exception 'withdrawal period not counted from delivery: %', s; end if;

  -- 9. Drive resolvability and the binder ---------------------------------------------------
  update documents set drive_file_id = tag || '-perm-file' where id = perm;
  j := mark_drive_check(array[tag || '-perm-file'], array[tag || '-perm-file']);
  if (j->>'missing')::int <> 1 then raise exception 'mark_drive_check: %', j; end if;
  select count(*) into n from corrections where row_id = perm and field in ('drive_checked_at','drive_missing_since');
  if n > 0 then raise exception 'a Drive check was logged as a correction'; end if;
  s := emergency_dossier();
  if position(dossier_label('file_missing') in s) = 0 then raise exception 'binder does not mark a missing file'; end if;
  j := mark_drive_check(array[tag || '-perm-file'], array[]::text[]);
  select count(*) into n from documents where id = perm and drive_missing_since is null and drive_checked_at is not null;
  if n <> 1 then raise exception 'a resolvable file was not cleared'; end if;

  insert into documents (drive_file_id, name, drive_url, document_type_key, expiry_date, status)
  values (tag || '-pass', tag || ' passport', 'https://example.invalid/r', 'passport', current_date + 999, 'current');
  insert into matters (name, kind, status, next_action, next_action_on)
  values (tag || ' matter', 'other', 'active', 'call', current_date - 10);
  s := emergency_dossier();
  if position(dossier_label('subject_unknown') || ': ' in s) = 0 then raise exception 'binder prints "?" for an unknown person'; end if;
  if position(dossier_label('overdue_since') in s) = 0 then raise exception 'binder does not mark an overdue matter'; end if;

  -- 10. nothing needs removing: cleared staging rows leave the sweep, old chunks are ignored --
  insert into attachment_staging (gmail_message_id, filename, drive_file_id, drive_url, saved_at, resolution, drive_trashed_at)
  values (tag || '-m1', 'a.pdf', tag || '-s1', 'https://example.invalid/s1', now() - interval '40 days', 'out_of_scope', now()),
         (tag || '-m2', 'b.pdf', tag || '-s2', 'https://example.invalid/s2', now() - interval '40 days', 'out_of_scope', null);
  select count(*) into n from v_sweepable_staging where gmail_message_id = tag || '-m1';
  if n <> 0 then raise exception 'a staging row marked as cleared is still offered for sweeping'; end if;
  select count(*) into n from v_sweepable_staging where gmail_message_id = tag || '-m2';
  if n <> 1 then raise exception 'an uncleared staging row is not offered for sweeping'; end if;

  -- an earlier upload left three chunks; the new one has two: chunk 3 must not count
  insert into text_ingest_chunks (document_id, seq, chunk, expected_md5)
  values (doc, 1, 'old1', md5('old1')), (doc, 2, 'old2', md5('old2')), (doc, 3, 'old3', md5('old3'));
  insert into text_ingest_chunks (document_id, seq, chunk, expected_md5)
  values (doc, 1, 'new1', md5('new1')), (doc, 2, 'new2', md5('new2'))
  on conflict (document_id, seq) do update set chunk = excluded.chunk, expected_md5 = excluded.expected_md5;
  perform ingest_assemble(doc, 'local_text', 1, 2, md5('new1new2'));
  select count(*) into n from document_texts where document_id = doc and body = 'new1new2';
  if n <> 1 then raise exception 'ingest_assemble did not ignore a leftover chunk'; end if;

  -- 11. snapshots include settings; drift view answers; health stays within bounds ---------
  perform take_snapshot('feature checks');
  select row_counts, payload ? 'life_settings' into j, ok from backup_snapshots order by taken_at desc limit 1;
  if not (j ? 'life_settings') or not ok then raise exception 'snapshots do not cover life_settings'; end if;
  select count(*) into n from v_schedule_drift;
  if n <> 3 then raise exception 'v_schedule_drift should have 3 jobs, has %', n; end if;
  select count(*) into n from v_system_health where coalesce(text_coverage_pct, 0) > 100;
  if n > 0 then raise exception 'text coverage above 100%%'; end if;

  -- 12. household members (schema 0.8.0) -------------------------------------------------
  if to_regclass('public.household_members') is not null then
    insert into household_members (name, relation, birth_date, aliases)
    values (tag || ' Max', 'child', current_date - 3300, array[tag || ' Maximilian Beispiel'])
    returning id into mem;
    insert into household_members (name, relation) values (tag || ' Anna', 'partner') returning id into mem2;

    -- a name written as an alias, in another case and with spaces, resolves and keeps its spelling
    insert into documents (drive_file_id, name, drive_url, document_type_key, subject_person, expiry_date, status)
    values (tag || '-kidpass', tag || ' kid passport', 'https://example.invalid/k', 'passport',
            ' ' || upper(tag) || ' MAXIMILIAN BEISPIEL ', current_date + 20, 'current')
    returning id into doc;
    select member_id, subject_person into m, s from documents where id = doc;
    if m is distinct from mem then raise exception 'an alias did not resolve to its member'; end if;
    if s <> ' ' || upper(tag) || ' MAXIMILIAN BEISPIEL ' then raise exception 'resolving rewrote the stored name: %', s; end if;

    -- a deadline from that document inherits the member and gets the name; the brief says whose
    insert into deadlines (title, deadline_type, due_on, status, source_kind, source_id)
    values (tag || ' passport renewal', 'document_expiry', current_date + 14, 'open', 'document', doc)
    returning id into dl;
    select member_id, subject_person into m, s from deadlines where id = dl;
    if m is distinct from mem or s is distinct from tag || ' Max' then
      raise exception 'a deadline did not inherit its document''s member: % %', m, s;
    end if;
    if position('(' || tag || ' Max)' in briefing_text()) = 0 then raise exception 'the brief does not say whose deadline it is'; end if;

    -- a contract inherits from its document; the overview adds it up
    insert into recurring_payments (name, category, amount, period, auto_renews, status, document_id, notice_period_months)
    values (tag || ' kid insurance', 'insurance', 12, 'monthly', true, 'active', doc, 1) returning id into rp;
    select count(*) into n from recurring_payments where id = rp and member_id = mem;
    if n <> 1 then raise exception 'a payment did not inherit its document''s member'; end if;
    select count(*) into n from v_household_overview
    where id = mem and identity_documents = 1 and next_identity_expiry = current_date + 20
      and open_deadlines = 1 and next_due_on = current_date + 14 and monthly_costs = 12 and age = 9;
    if n <> 1 then raise exception 'v_household_overview is wrong for the child'; end if;

    -- an explicit member wins and the name follows it; a joint name resolves to nobody
    update documents set member_id = mem2 where id = doc;
    select subject_person into s from documents where id = doc;
    if s <> tag || ' Anna' then raise exception 'the name did not follow an explicit member: %', s; end if;
    update documents set subject_person = tag || ' Max, ' || tag || ' Anna' where id = doc;
    select count(*) into n from documents where id = doc and member_id is null;
    if n <> 1 then raise exception 'a joint name was guessed onto one member'; end if;
    update documents set subject_person = tag || ' Max' where id = doc;

    -- a name shared by two members is never guessed
    update household_members set aliases = array[tag || ' Beispiel'] where id = mem2;
    update household_members set aliases = aliases || (tag || ' Beispiel') where id = mem;
    if household_member_for(tag || ' Beispiel') is not null then raise exception 'an ambiguous alias was resolved'; end if;

    -- a name nobody owns is listed, and links once it becomes an alias
    insert into documents (drive_file_id, name, drive_url, document_type_key, subject_person, status)
    values (tag || '-cert', tag || ' certificate', 'https://example.invalid/c', 'civil_status_certificate',
            tag || ' Sophie', 'current') returning id into perm;
    insert into deadlines (title, deadline_type, due_on, status, source_kind, source_id)
    values (tag || ' certificate copy', 'other', current_date + 40, 'open', 'document', perm);
    select count(*) into n from v_unassigned_people where person = tag || ' Sophie' and documents = 1;
    if n <> 1 then raise exception 'an unknown name is not listed in v_unassigned_people'; end if;
    update household_members set aliases = aliases || (tag || ' Sophie') where id = mem;
    select count(*) into n from v_unassigned_people where person = tag || ' Sophie';
    if n <> 0 then raise exception 'a name that now matches a member is still reported as unassigned'; end if;
    select count(*) into n from link_household_members(false) where row_id = perm or label = tag || ' certificate copy';
    if n <> 2 then raise exception 'link dry run lists % rows, expected the document and its deadline', n; end if;
    select count(*) into n from documents where id = perm and member_id is null;
    if n <> 1 then raise exception 'the link dry run changed a row'; end if;
    perform link_household_members(true);
    select count(*) into n from deadlines where source_id = perm and member_id = mem;
    if n <> 1 then raise exception 'link_household_members did not link the deadline of a linked document'; end if;
    select count(*) into n from v_unassigned_people where person = tag || ' Sophie';
    if n <> 0 then raise exception 'a linked name is still unassigned'; end if;

    -- the same member holds the successor, whatever the spelling
    insert into documents (drive_file_id, name, drive_url, document_type_key, subject_person, expiry_date, status)
    values (tag || '-oldpass', tag || ' old passport', 'https://example.invalid/o', 'passport',
            tag || ' Maximilian Beispiel', current_date - 5, 'expired') returning id into perm;
    select count(*) into n from v_expired_without_successor where id = perm;
    if n <> 0 then raise exception 'a successor under another spelling of the same member was not seen'; end if;

    -- the owner's own items carry no name; the binder lists the household
    select id into m from household_members where relation = 'self';
    if m is null then
      insert into household_members (name, relation) values (tag || ' Owner', 'self') returning id into m;
    end if;
    if household_person_label(m, 'anyone') is not null then raise exception 'the owner is named in their own brief'; end if;
    s := emergency_dossier();
    if position('## ' || dossier_label('household') in s) = 0
       or position(tag || ' Max (' || dossier_label('rel_child') || '), ' || dossier_label('born') in s) = 0 then
      raise exception 'the binder does not list the household';
    end if;

    perform take_snapshot('feature checks household');
    select payload ? 'household_members' into ok from backup_snapshots order by taken_at desc limit 1;
    if not ok then raise exception 'snapshots do not cover household_members'; end if;
  end if;

  -- 13. search by meaning, in any language (schema 0.10.0) ---------------------------------
  if to_regprocedure('public.find_documents(text[],integer)') is not null then
    -- invented words, so a live installation's own documents cannot interfere
    insert into documents (drive_file_id, name, drive_url, document_type_key, issuer, status, last_intake_at)
    values (tag || '-lease', 'Mietvertrag Quokkastraße', 'https://example.invalid/l1', 'rental_contract', tag || ' Hausverwaltung', 'current', clock_timestamp())
    returning id into doc;
    insert into document_texts (document_id, body, extraction_status)
    values (doc, 'Die Quokkahaltung in der Wohnung ist nur mit schriftlicher Zustimmung des Vermieters gestattet. '
              || 'Die Kündigungsfrist für den Mieter beträgt drei Monate. Nebenkostenvorauszahlung Quokkastraße.', 'done');
    insert into documents (drive_file_id, name, drive_url, document_type_key, issuer, status, last_intake_at)
    values (tag || '-lease2', 'Nachtrag Mietvertrag', 'https://example.invalid/l2', 'rental_contract', tag || ' Hausverwaltung', 'current', clock_timestamp())
    returning id into perm;
    insert into document_texts (document_id, body, extraction_status)
    values (perm, 'Nachtrag zur Nebenkostenvorauszahlung für die Wohnung Quokkastraße. Quokkahaltung bleibt zustimmungspflichtig.', 'done');
    insert into documents (drive_file_id, name, drive_url, document_type_key, status, last_intake_at)
    values (tag || '-ua', 'Договір оренди', 'https://example.invalid/u1', 'rental_contract', 'current', clock_timestamp())
    returning id into dl;
    insert into document_texts (document_id, body, extraction_status)
    values (dl, 'Умови договору оренди квоккаквартири: орендар сплачує щомісяця.', 'done');

    -- another language and a synonym find what the words of the question would miss
    select matched_terms::text into s from find_documents(array['pets allowed', 'Quokkahaltung', 'домашні квокки'], 10) f
    where f.id = doc;
    if s is distinct from '{Quokkahaltung}' then raise exception 'find_documents: matched terms %', s; end if;
    select count(*) into n from find_documents(array['Quokkahaltung'], 10) f
    where f.id = doc and f.snippet like '%<b>Quokkahaltung</b>%' and f.url = 'https://example.invalid/l1';
    if n <> 1 then raise exception 'find_documents gives no quotable snippet with the link'; end if;
    -- a word finds its longer forms, a starred stem its inflections
    select count(*) into n from find_documents(array['Kündigung Quokkastraße'], 10) where id = doc;
    if n <> 1 then raise exception 'a word does not find its compound (Kündigung -> Kündigungsfrist)'; end if;
    select count(*) into n from find_documents(array['квоккаквартир*'], 10) where id = dl;
    if n <> 1 then raise exception 'a starred stem does not find its inflected form'; end if;
    -- more terms matched ranks higher
    select id into m from find_documents(array['Quokkahaltung', 'Kündigungsfrist', 'Nebenkostenvorauszahlung'], 10)
    where id in (doc, perm) order by score desc limit 1;
    if m is distinct from doc then raise exception 'the document matching more terms does not rank first'; end if;
    select count(*) into n from find_documents(array['', '*', '?'], 10);
    if n <> 0 then raise exception 'empty terms return rows'; end if;

    -- documents like this one: the addendum from the same landlord, not the unrelated one
    select id, reasons::text into m, s from similar_documents(doc, 20) order by score desc limit 1;
    if m is distinct from perm then raise exception 'similar_documents: % ranked first', m; end if;
    if s not like '%same issuer%' or s not like '%shared terms%' then raise exception 'similar_documents reasons: %', s; end if;
    select count(*) into n from similar_documents(doc, 50) where id = doc;
    if n <> 0 then raise exception 'a document is listed as similar to itself'; end if;
  end if;

  -- 14. the system closes the tasks it opened (schema 0.11.0) ------------------------------
  if to_regclass('public.v_tasks_to_close') is not null then
    insert into system_tasks (kind, ref, todoist_task_id, title, created_at) values
      ('brief', (current_date - 1)::text, tag || '-brief-old', 'Daily brief old', now() - interval '1 day'),
      ('brief', current_date::text, tag || '-brief-today', 'Daily brief today', now()),
      ('review', '2026-08', tag || '-review-old', 'Review 2026-08', now() - interval '40 days'),
      ('review', '2026-09', tag || '-review-new', 'Review 2026-09', now() - interval '10 days'),
      ('failure', 'email-intake', tag || '-fail-mail', 'email-intake failed', now() - interval '2 hours'),
      ('failure', 'some-other-job', tag || '-fail-other', 'other failed', now() - interval '2 hours');
    select string_agg(todoist_task_id, ',' order by todoist_task_id) into s
    from v_tasks_to_close where todoist_task_id like tag || '-%';
    if s is distinct from tag || '-brief-old,' || tag || '-review-old' then
      raise exception 'v_tasks_to_close before the job recovered: %', s;
    end if;
    -- a failing run keeps the failure task open, a clean one closes it
    insert into email_processing_runs (run_at, errors) values (now() - interval '1 hour', '[{"stage":"x","error":"y"}]');
    select count(*) into n from v_tasks_to_close where todoist_task_id = tag || '-fail-mail';
    if n <> 0 then raise exception 'a failure task closes although the job failed again'; end if;
    insert into email_processing_runs (run_at, errors) values (now(), '[]');
    select count(*) into n from v_tasks_to_close where todoist_task_id = tag || '-fail-mail';
    if n <> 1 then raise exception 'a failure task stays open after a clean run'; end if;
    select count(*) into n from v_tasks_to_close where todoist_task_id = tag || '-fail-other';
    if n <> 0 then raise exception 'a failure of an unknown job is closed on a guess'; end if;

    -- tasks of rows: a done deadline and a decided proposal close, an open or pending one does not
    insert into deadlines (title, deadline_type, due_on, status, todoist_task_id)
    values (tag || ' done', 'other', current_date + 401, 'done', tag || '-dl-done'),
           (tag || ' open', 'other', current_date + 402, 'open', tag || '-dl-open'),
           (tag || ' claimed', 'other', current_date + 403, 'done', 'pending:' || tag);
    insert into improvement_proposals (title, problem, proposed_change, autonomy, status, todoist_task_id, decided_at)
    values (tag || ' proposal', 'p', 'c', 'ask', 'applied', tag || '-prop', now());
    select string_agg(source || ':' || todoist_task_id, ',' order by todoist_task_id) into s
    from v_tasks_to_close where todoist_task_id like tag || '-%' or todoist_task_id = 'pending:' || tag;
    if s not like '%deadline:' || tag || '-dl-done%' or s not like '%proposal:' || tag || '-prop%'
       or s like '%dl-open%' or s like '%pending:%' then
      raise exception 'v_tasks_to_close for rows: %', s;
    end if;

    -- recording the close takes the task off the list, wherever it is referenced
    if mark_task_closed(tag || '-dl-done', 'test') <> 1 then raise exception 'mark_task_closed did not mark the deadline'; end if;
    if mark_task_closed(tag || '-brief-old', 'test') <> 1 then raise exception 'mark_task_closed did not mark the brief'; end if;
    if mark_task_closed(tag || '-brief-old', 'again') <> 0 then raise exception 'mark_task_closed is not idempotent'; end if;
    if mark_task_closed('pending:' || tag, 'test') <> 0 then raise exception 'mark_task_closed touched a claimed row'; end if;
    select count(*) into n from v_tasks_to_close where todoist_task_id in (tag || '-dl-done', tag || '-brief-old');
    if n <> 0 then raise exception 'closed tasks are still listed'; end if;
    select close_reason into s from system_tasks where todoist_task_id = tag || '-brief-old';
    if s is distinct from 'test' then raise exception 'the first close reason was overwritten: %', s; end if;
  end if;

  -- 15. the letter explainer (schema 0.12.0) -----------------------------------------------
  if to_regclass('public.letter_explanations') is not null then
    insert into documents (drive_file_id, name, drive_url, document_type_key, issuer, issued_on, status,
                           drive_parent_id, body_fingerprint)
    values (tag || '-anh', tag || ' Anhoerung.pdf', 'https://example.invalid/anh', 'authority_letter', 'LEA Berlin',
            current_date - 3, 'current', tag || '-folder', 'fp1')
    returning id into doc;
    insert into document_texts (document_id, body, extraction_status) values (doc, 'Anhörung vor Erlass', 'done');
    -- an old letter, an invoice and a letter without text are not explained by the night run
    insert into documents (drive_file_id, name, drive_url, document_type_key, issued_on, status) values
      (tag || '-old', tag || ' old letter', 'https://example.invalid/o', 'authority_letter', current_date - 400, 'current'),
      (tag || '-inv', tag || ' invoice', 'https://example.invalid/i', 'vendor_invoice', current_date - 2, 'current'),
      (tag || '-notext', tag || ' no text', 'https://example.invalid/n', 'official_decision', current_date - 2, 'current');
    insert into document_texts (document_id, body, extraction_status)
    select id, 'text', 'done' from documents where drive_file_id in (tag || '-old', tag || '-inv');
    select string_agg(name, ',' order by name) into s from v_letters_to_explain where name like tag || '%';
    if s is distinct from tag || ' Anhoerung.pdf' then raise exception 'v_letters_to_explain lists %', s; end if;

    -- the function refuses what the Doc could not be built from
    begin
      perform record_letter_explanation(doc, '{"locale":"uk","summary":"s","if_ignored":"x"}');
      raise exception 'an explanation without meaning was accepted';
    exception when raise_exception then
      if sqlerrm not like '%meaning is required%' then raise; end if;
    end;
    begin
      perform record_letter_explanation(doc, '{"locale":"uk","summary":"s","meaning":"m","if_ignored":"x","send_to":"a@b.c"}');
      raise exception 'an unknown field was accepted';
    exception when raise_exception then
      if sqlerrm not like '%unknown field send_to%' then raise; end if;
    end;
    begin
      perform record_letter_explanation(doc, '{"locale":"uk","summary":"s","meaning":"m","if_ignored":"x","options":[{"how":"h"}]}');
      raise exception 'an option without title was accepted';
    exception when raise_exception then
      if sqlerrm not like '%needs a title%' then raise; end if;
    end;
    begin
      perform record_letter_explanation(doc, '{"locale":"uk","summary":"s","meaning":"m","if_ignored":"x","reply_kind":"reply"}');
      raise exception 'a reply without a draft was accepted';
    exception when check_violation then null;
    end;

    perform record_letter_explanation(doc, jsonb_build_object(
      'locale', 'uk', 'letter_locale', 'de', 'summary', 'The office wants to hear you before it decides.',
      'meaning', E'They plan to refuse the extension.\n# not a heading\n- not a bullet',
      'if_ignored', 'They decide without your side.', 'act_by', (current_date + 14)::text,
      'options', jsonb_build_array(
        jsonb_build_object('title', 'Reply in writing', 'how', 'send the draft', 'until', (current_date + 14)::text),
        jsonb_build_object('title', 'Ask for more time')),
      'reply_kind', 'reply', 'draft_reply', E'Sehr geehrte Damen und Herren,\n[[reason]]',
      'draft_translation', 'Dear Sir or Madam', 'draft_missing', jsonb_build_array('reason')));
    select count(*) into n from v_letters_to_explain where document_id = doc;
    if n <> 0 then raise exception 'an explained letter is still waiting'; end if;
    select e.text into s from explanations_to_render(20) e where e.file_name = 'Explained: ' || tag || ' Anhoerung';
    if s is null then raise exception 'the explanation is not queued for the bridge, or its file name is wrong'; end if;
    if s not like '# Explained: %' or s not like '%## What this letter says%' or s not like '%## Draft reply%'
       or s not like '%Fill in before sending: reason%' or s not like '%https://example.invalid/anh%'
       or s not like '%- Reply in writing: send the draft (until %' or s not like '%- Ask for more time%' then
      raise exception 'explanation text: %', s;
    end if;
    if s like E'%\n# not a heading%' or s like E'%\n- not a bullet%' then
      raise exception 'text from the letter became a heading or bullet: %', s;
    end if;
    select e.folder_id into s from explanations_to_render(20) e where e.file_name = 'Explained: ' || tag || ' Anhoerung';
    if s is distinct from tag || '-folder' then raise exception 'the Doc goes into %, not the letter''s folder', s; end if;

    select id into m from letter_explanations where document_id = doc;
    perform explanation_rendered(m, tag || '-doc', 'https://example.invalid/doc');
    select count(*) into n from explanations_to_render(20) e where e.id = m;
    if n <> 0 then raise exception 'a rendered explanation is queued again'; end if;
    select url into s from v_letter_explanations where id = m and has_doc;
    if s is distinct from 'https://example.invalid/doc' then raise exception 'v_letter_explanations url %', s; end if;

    -- the letter is read again with a different text: listed again, rewritten into the same Doc
    update documents set body_fingerprint = 'fp2' where id = doc;
    select count(*) into n from v_letters_to_explain where document_id = doc and text_changed;
    if n <> 1 then raise exception 'a letter whose text changed is not listed again'; end if;
    perform record_letter_explanation(doc, '{"locale":"uk","summary":"s2","meaning":"m","if_ignored":"x","reply_kind":"objection"}');
    select e.doc_id, e.text into s, s2 from explanations_to_render(20) e where e.id = m;
    if s is distinct from tag || '-doc' then raise exception 'a changed explanation does not reuse its Doc: %', s; end if;
    if s2 not like '%write the objection%' then raise exception 'an objection does not point at the letters workflow'; end if;

    -- three failed renders take it off the bridge's queue
    perform explanation_render_failed(m, 'e1');
    perform explanation_render_failed(m, 'e2');
    perform explanation_render_failed(m, 'e3');
    select count(*) into n from explanations_to_render(20) e where e.id = m;
    if n <> 0 then raise exception 'an explanation that failed three times is still queued'; end if;

    -- a duplicate is explained through its canonical row
    update documents set duplicate_of = doc where drive_file_id = tag || '-notext' returning id into perm;
    begin
      perform record_letter_explanation(perm, '{"locale":"uk","summary":"s","meaning":"m","if_ignored":"x"}');
      raise exception 'a duplicate was explained';
    exception when raise_exception then
      if sqlerrm not like '%is a duplicate of%' then raise; end if;
    end;

    -- the setting decides which types are explained
    update life_settings set value = '["official_decision"]' where key = 'explain_letter_types';
    update documents set body_fingerprint = 'fp3' where id = doc;
    select count(*) into n from v_letters_to_explain where document_id = doc;
    if n <> 0 then raise exception 'explain_letter_types is ignored'; end if;
  end if;

  -- 16. inbox filing through the bridge (schema 0.13.0) ------------------------------------
  if to_regclass('public.drive_moves') is not null then
    update life_settings set value = jsonb_build_object('inbox', tag || '-inbox', 'catch_all', tag || '-catch',
      'archive', tag || '-arch', 'emergency', null, 'backups', null, 'scan_inboxes', jsonb_build_array(tag || '-scan'))
    where key = 'drive_folders';
    insert into drive_folder_areas (drive_folder_id, folder_path, area_name, para_category)
    values (tag || '-area', 'Life OS/' || tag, tag || ' Area', 'area');
    insert into documents (drive_file_id, name, drive_url, status, drive_parent_id, last_intake_at)
    values (tag || '-in1', tag || ' inbox doc', 'https://example.invalid/in1', 'current', tag || '-inbox', clock_timestamp())
    returning id into doc;

    -- an indexed inbox document with no open move is unfiled; queuing it files it
    select count(*) into n from v_inbox_unfiled where id = doc;
    if n <> 1 then raise exception 'v_inbox_unfiled misses an indexed inbox document'; end if;
    m := queue_drive_move(tag || '-in1', 'move', tag || '-area', 'filed', 'fc');
    if m is null then raise exception 'queue_drive_move returned no id'; end if;
    if queue_drive_move(tag || '-in1', 'move', tag || '-area', 'filed', 'fc') is distinct from m then
      raise exception 'a second request for the same file opened a second row';
    end if;
    select count(*) into n from v_inbox_unfiled where id = doc;
    if n <> 0 then raise exception 'a queued document is still listed as unfiled'; end if;
    select count(*) into n from drive_moves_to_run(25) r
    where r.id = m and r.from_folder_id = tag || '-inbox' and r.max_depth = 0
      and r.allowed_from @> array[tag || '-inbox', tag || '-scan']
      and r.allowed_targets @> array[tag || '-area', tag || '-catch', tag || '-arch'];
    if n <> 1 then raise exception 'drive_moves_to_run does not hand the bridge the row with its allow-lists'; end if;
    -- a new target replaces the target of a queued row, still one row
    if queue_drive_move(tag || '-in1', 'move', tag || '-catch', 'filed', 'fc') is distinct from m then
      raise exception 're-targeting a queued move opened a second row';
    end if;
    select target_folder_id into s from drive_moves where id = m;
    if s is distinct from tag || '-catch' then raise exception 'a queued move kept its old target: %', s; end if;

    -- refused: a target outside the areas, a document outside the inbox, trash of an index row
    begin
      perform queue_drive_move(tag || '-in1', 'move', tag || '-elsewhere', 'filed', 'fc');
      raise exception 'a move to an unknown folder was accepted';
    exception when raise_exception then
      if sqlerrm not like '%not an area folder%' then raise; end if;
    end;
    insert into documents (drive_file_id, name, drive_url, status, drive_parent_id, last_intake_at)
    values (tag || '-filed', tag || ' filed doc', 'https://example.invalid/f', 'current', tag || '-area', clock_timestamp())
    returning id into perm;
    begin
      perform queue_drive_move(tag || '-filed', 'move', tag || '-catch', 'filed', 'fc');
      raise exception 'a document outside the inbox was queued';
    exception when raise_exception then
      if sqlerrm not like '%not in the inbox%' then raise; end if;
    end;
    begin
      perform queue_drive_move(tag || '-in1', 'trash', null, 'zero_byte', 'fc');
      raise exception 'an indexed document was queued for trash';
    exception when raise_exception then
      if sqlerrm not like '%never trash an indexed document%' then raise; end if;
    end;
    insert into documents (drive_file_id, name, drive_url, status, drive_parent_id, duplicate_of, last_intake_at)
    values (tag || '-dup', tag || ' dup', 'https://example.invalid/d', 'to_archive', tag || '-inbox', doc, clock_timestamp());
    begin
      perform queue_drive_move(tag || '-dup', 'trash', null, 'zero_byte', 'fc');
      raise exception 'a duplicate was queued for trash';
    exception when raise_exception then
      if sqlerrm not like '%never trash an indexed document%' then raise; end if;
    end;
    -- a duplicate goes to the archive folder, not to an area
    begin
      perform queue_drive_move(tag || '-dup', 'move', tag || '-area', 'duplicate', 'fc');
      raise exception 'a duplicate was filed into an area';
    exception when raise_exception then
      if sqlerrm not like '%duplicate goes to%' then raise; end if;
    end;
    perform queue_drive_move(tag || '-dup', 'move', tag || '-arch', 'duplicate', 'fc');

    -- an empty failed upload nobody indexed may be trashed; a staged attachment may not
    m := queue_drive_move(tag || '-empty', 'trash', null, 'zero_byte', 'fc');
    select count(*) into n from drive_moves where id = m and from_folder_id = tag || '-inbox' and document_id is null;
    if n <> 1 then raise exception 'a zero-byte trash was not queued from the inbox'; end if;
    insert into attachment_staging (gmail_message_id, filename, drive_file_id, drive_url, saved_at)
    values (tag || '-m3', 'c.pdf', tag || '-staged', 'https://example.invalid/s3', now());
    begin
      perform queue_drive_move(tag || '-staged', 'trash', null, 'zero_byte', 'fc');
      raise exception 'zero-byte trash accepted for a file the bridge re-copies';
    exception when raise_exception then
      if sqlerrm not like '%staged attachment%' then raise; end if;
    end;

    -- a scan in a dated subfolder is moved from its scan inbox, which the bridge walks up to
    insert into documents (drive_file_id, name, drive_url, status, drive_parent_id, last_intake_at)
    values (tag || '-scan1', tag || ' scan', 'https://example.invalid/sc', 'current', tag || '-scan-2026-11', clock_timestamp());
    begin
      perform queue_drive_move(tag || '-scan1', 'move', tag || '-area', 'filed', 'fc');
      raise exception 'a document in an unknown folder was queued without its scan inbox';
    exception when raise_exception then
      if sqlerrm not like '%not in the inbox%' then raise; end if;
    end;
    m := queue_drive_move(tag || '-scan1', 'move', tag || '-area', 'filed', 'fc', tag || '-scan');
    select count(*) into n from drive_moves where id = m and from_folder_id = tag || '-scan';
    if n <> 1 then raise exception 'a scan-inbox document was not queued from its scan inbox'; end if;
    -- only a scan inbox may be walked up to; the inbox itself never
    select count(*) into n from drive_moves_to_run(25) r where r.id = m and r.max_depth = 4;
    if n <> 1 then raise exception 'the bridge may not walk up to a scan inbox'; end if;
    begin
      perform queue_drive_move(tag || '-filed', 'move', tag || '-catch', 'filed', 'fc', tag || '-inbox');
      raise exception 'the inbox was accepted as an ancestor of a filed document';
    exception when raise_exception then
      if sqlerrm not like '%not in the inbox%' then raise; end if;
    end;

    -- done: the index learns the new folder, as the bridge, not as a human correction
    select id into m from drive_moves where drive_file_id = tag || '-in1' and status = 'queued';
    begin
      perform drive_move_done(m, tag || '-elsewhere');
      raise exception 'drive_move_done accepted a parent other than the target';
    exception when raise_exception then
      if sqlerrm not like '%is not the queued target%' then raise; end if;
    end;
    if drive_move_done(m, tag || '-catch') is distinct from m then raise exception 'drive_move_done returned no id'; end if;
    select drive_parent_id into s from documents where id = doc;
    if s is distinct from tag || '-catch' then raise exception 'drive_move_done did not record the new folder: %', s; end if;
    select count(*) into n from corrections where row_id = doc;
    if n > 0 then raise exception 'a bridge move was logged as a correction'; end if;
    select count(*) into n from v_drive_moves_open where id = m and status = 'done';
    if n <> 1 then raise exception 'a done move awaiting confirmation is not open'; end if;
    if drive_move_verified(m) is distinct from m then raise exception 'drive_move_verified returned no id'; end if;
    select count(*) into n from v_drive_moves_open where id = m;
    if n <> 0 then raise exception 'a verified move is still open'; end if;

    -- three failures: off the bridge's list, onto the stuck list
    select id into m from drive_moves where drive_file_id = tag || '-dup';
    perform drive_move_failed(m, 'e1');
    select count(*) into n from drive_moves_to_run(25) where id = m;
    if n <> 1 then raise exception 'a move that failed once is not retried'; end if;
    perform drive_move_failed(m, 'e2');
    perform drive_move_failed(m, repeat('x', 900));
    select count(*) into n from drive_moves_to_run(25) where id = m;
    if n <> 0 then raise exception 'a move that failed three times is still handed to the bridge'; end if;
    select count(*) into n from v_drive_moves_stuck where id = m;
    if n <> 1 then raise exception 'a move that failed three times is not stuck'; end if;
    select length(last_error) into n from drive_moves where id = m;
    if n > 500 then raise exception 'last_error is not truncated'; end if;
    -- a failed row is still the file's one open request and keeps its target
    if queue_drive_move(tag || '-dup', 'move', tag || '-arch', 'duplicate', 'fc') is distinct from m then
      raise exception 'a failed move was duplicated by a new request';
    end if;

    -- skipped: the person moved it by hand; the file is open again for a new request
    select id into m from drive_moves where drive_file_id = tag || '-scan1';
    if drive_move_skipped(m, 'not in inbox any more') is distinct from m then raise exception 'drive_move_skipped returned no id'; end if;
    select count(*) into n from drive_moves where id = m and status = 'skipped' and last_error = 'not in inbox any more';
    if n <> 1 then raise exception 'a skip did not record its reason'; end if;

    -- the weekly sweep: done marks the staging row, which leaves the sweep
    insert into attachment_staging (gmail_message_id, filename, drive_file_id, drive_url, saved_at, resolution)
    values (tag || '-m4', 'd.pdf', tag || '-sweep', 'https://example.invalid/s4', now() - interval '40 days', 'out_of_scope');
    begin
      perform queue_drive_move(tag || '-staged', 'trash', null, 'staging_sweep', 'fc');
      raise exception 'staging_sweep accepted for a live staging copy';
    exception when raise_exception then
      if sqlerrm not like '%not sweepable%' then raise; end if;
    end;
    m := queue_drive_move(tag || '-sweep', 'trash', null, 'staging_sweep', 'fc');
    perform drive_move_done(m, null);
    select count(*) into n from v_sweepable_staging where drive_file_id = tag || '-sweep';
    if n <> 0 then raise exception 'a swept staging copy is still offered for sweeping'; end if;

    -- a letter's explanation and its letters go where the letter is going, not into the inbox
    insert into documents (drive_file_id, name, drive_url, document_type_key, issued_on, status, drive_parent_id,
                           body_fingerprint, last_intake_at)
    values (tag || '-auth', tag || ' Bescheid.pdf', 'https://example.invalid/auth', 'authority_letter', current_date - 1,
            'current', tag || '-inbox', 'fpa', clock_timestamp())
    returning id into doc;
    perform queue_drive_move(tag || '-auth', 'move', tag || '-area', 'filed', 'fc');
    perform record_letter_explanation(doc, '{"locale":"en","summary":"s","meaning":"m","if_ignored":"x"}');
    select e.folder_id into s from explanations_to_render(20) e join letter_explanations x on x.id = e.id
    where x.document_id = doc;
    if s is distinct from tag || '-area' then raise exception 'an explanation is written into % while its letter is queued for the area', s; end if;
    insert into letters (kind, status, document_id, fields, header, subject, body, send_by, file_name, target_folder_id)
    values ('cancellation', 'approved', doc, '{}', 'h', tag || ' letter', 'b', current_date + 10, tag || ' letter', tag || '-inbox');
    select r.folder_id into s from letters_to_render(20) r where r.subject = tag || ' letter';
    if s is distinct from tag || '-area' then raise exception 'a letter PDF is rendered into % while its document is queued for the area', s; end if;

    -- the person moved a queued file by hand: the bridge reports where it is, and the loop ends
    select id into m from drive_moves where drive_file_id = tag || '-auth' and status = 'queued';
    perform drive_move_skipped(m, 'not in inbox any more (moved by hand?)', tag || '-by-hand');
    select drive_parent_id into s from documents where id = doc;
    if s is distinct from tag || '-by-hand' then raise exception 'a skip did not record where the person put the file: %', s; end if;
    select count(*) into n from corrections where row_id = doc;
    if n > 0 then raise exception 'a bridge skip was logged as a correction'; end if;
    select count(*) into n from v_inbox_unfiled where id = doc;
    if n <> 0 then raise exception 'a file the person filed by hand is still unfiled'; end if;
    select count(*) into n from v_drive_moves_open where id = m and status = 'skipped';
    if n <> 1 then raise exception 'a recent skip is not shown to the intake'; end if;

    -- a request that failed three times towards a folder that is gone can be pointed elsewhere
    insert into documents (drive_file_id, name, drive_url, status, drive_parent_id, last_intake_at)
    values (tag || '-gone', tag || ' gone target', 'https://example.invalid/g', 'current', tag || '-inbox', clock_timestamp());
    insert into drive_folder_areas (drive_folder_id, folder_path, area_name, para_category)
    values (tag || '-old-area', 'Life OS/' || tag || ' old', tag || ' Old', 'area');
    m := queue_drive_move(tag || '-gone', 'move', tag || '-old-area', 'filed', 'fc');
    perform drive_move_failed(m, 'e1'); perform drive_move_failed(m, 'e2'); perform drive_move_failed(m, 'e3');
    update drive_folder_areas set drive_folder_id = tag || '-renamed-area' where drive_folder_id = tag || '-old-area';
    if queue_drive_move(tag || '-gone', 'move', tag || '-area', 'filed', 'fc') is distinct from m then
      raise exception 'retargeting a stuck move opened a second row';
    end if;
    select count(*) into n from drive_moves where id = m and status = 'queued' and attempts = 0 and target_folder_id = tag || '-area';
    if n <> 1 then raise exception 'a stuck move towards a folder that is gone was not retargeted'; end if;
    -- and one the person no longer wants can be cancelled
    if drive_move_cancel(m, 'person keeps it in the inbox') is distinct from m then raise exception 'drive_move_cancel returned no id'; end if;
    select count(*) into n from drive_moves_to_run(25) where id = m;
    if n <> 0 then raise exception 'a cancelled move is still handed to the bridge'; end if;

    -- generated files are never trashed as empty uploads
    update letter_explanations set drive_doc_id = tag || '-expl-doc' where document_id = doc;
    begin
      perform queue_drive_move(tag || '-expl-doc', 'trash', null, 'zero_byte', 'fc');
      raise exception 'zero-byte trash accepted for an explanation Doc';
    exception when raise_exception then
      if sqlerrm not like '%generated by the system%' then raise; end if;
    end;
  end if;

  raise notice 'feature checks: all passed';
end
$checks$;

rollback;
