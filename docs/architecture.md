# Architecture

claude-life-os keeps one person's paperwork, mail, deadlines, contracts and payments in
a single Postgres database, and uses Claude only where a rule cannot do the job.

## The one principle

A month of running the private version produced one lesson: anything that depends on
Claude acting as a scheduler or doing mechanical work is unreliable. Claude's scheduled
tasks skipped six nights in three weeks. A lock around the timer did not prevent two
runs from colliding. Deadlines never closed themselves, because closing them was a step
in a prompt and prompts get skipped.

So the work is split by what it needs:

| Work | Runs on | Why there |
|---|---|---|
| Copy attachments Gmail → Drive, re-copy lost ones | Google Apps Script, time trigger every 15 min | Runs inside Google whether Claude is up or not; moves files natively, so bytes never pass through a model |
| Alert when a Claude job has not run | Apps Script | The thing that failed cannot report its own failure |
| Rewrite the emergency binder | Apps Script daily, text built by `emergency_dossier()` | Must exist on the day Claude is unavailable |
| Close passive deadlines, link bank debits, derive objection deadlines | Supabase `pg_cron`, nightly | Pure SQL, deterministic, same answer every night |
| Classify mail and documents, read dates and amounts, decide what needs action | Claude skills | Judgement: the only part a rule cannot do |
| Answer questions about the index | Claude, `context-lookup` | Read-only, any chat |

**Supabase is the single source of truth.** Todoist, Craft, Google Calendar and the
emergency binder are projections. A task exists first as a row in `deadlines` (or an
`action_needed` email), and only then as a Todoist task whose id is written back. If
Todoist disappeared tomorrow, nothing would be lost; the daily brief would still list
every open obligation.

## Components

```
            Gmail ──────────────┐                        ┌──── Google Drive
              │                 │ attachments (native)   │     originals, Inbox,
              │ read            ▼                        │     emergency binder
              │         ┌────────────────┐   files       │
              │         │  Apps Script   │───────────────┤
              │         │  bridge-3.2    │               │
              │         └──────┬─────────┘               │
              │                │ REST (secret key)       │ read, file, move
              ▼                ▼                         ▼
     ┌────────────────┐  ┌────────────────────────────────────────┐
     │ email-intake   │  │              Supabase (Postgres)        │
     │ drive-file-    │─▶│  documents · emails · deadlines ·       │
     │   intake       │  │  recurring_payments · entities · …      │
     │ life-review    │  │  life_settings · views · pg_cron        │
     │ context-lookup │◀─│                                          │
     └──────┬─────────┘  └────────────────────────────────────────┘
            │ projections (ids written back)
            ▼
     Todoist · Craft · Google Calendar
```

### Apps Script bridge (`apps-script/Code.gs`)

Every 15 minutes, under a script lock:

1. **Queue.** `v_bridge_queue` lists mail that `email-intake` put into an in-scope
   category (`life_settings.bridge_categories`, default: legal, government, bank,
   bills) whose attachments were never copied. Each allowed attachment (PDF, images,
   Word, at most 25 MB) is copied into the Drive inbox and recorded in
   `attachment_staging`.
2. **Heal.** `v_bridge_heal` lists staged files not yet indexed. If the Drive copy is
   gone, it is copied again from Gmail. If Gmail no longer has it either, the row is
   resolved as `drive_file_missing` and reported.
3. **Watchdog.** `v_intake_watchdog` rows that are overdue produce at most one email per
   job per 12 hours.
4. **Emergency binder.** Once a day, `emergency_dossier()` is written into a Google Doc
   in the emergency folder.
5. **Heartbeat.** Every run writes a `bridge_runs` row; the watchdog treats the bridge
   as a job with a one-hour SLA.
6. **Letters and explanations.** Approved letters become PDFs next to their document
   (`letters_to_render`), and letter explanations become editable Google Docs next to
   the letter they explain (`explanations_to_render`); a changed explanation rewrites
   the same Doc.
7. **Filing** (bridge-3.5, schema 0.13.0). `drive_moves_to_run` hands over the moves the
   Drive intake queued with `queue_drive_move()`, each with the allowed source and
   target folders recomputed from `life_settings` and `drive_folder_areas`. The bridge
   checks the file is still in the inbox (or under a scan inbox), the target is allowed,
   and a trash is an empty upload or a sweepable staging copy, then moves or trashes it
   and reports `drive_move_done`, `drive_move_failed` or `drive_move_skipped`. The hosted
   Drive connector cannot move files it did not create
   ([anthropics/claude-ai-mcp#1357](https://github.com/anthropics/claude-ai-mcp/issues/1357)),
   so this is the only path a file leaves the inbox by.

Copying is idempotent on `(gmail_message_id, filename)` and fails closed: if the lookup
of what is already staged errors, nothing is copied. A Drive file is trashed again if
its database row cannot be written, so there is never a Drive copy the index does not
know about.

### Database (`supabase/migrations`)

41 tables, 45 views, about 70 functions, row level security on every table with no
policies.

The core objects:

- `documents` + `document_texts`: every formal paper, its type from the closed
  `document_types` registry, dates, status, full text, and `body_fingerprint` for
  deduplication.
- `emails`: one row per message, one of 10 categories, extracted facts, links to tasks
  and events.
- `deadlines`: every dated obligation, hard or soft, with its own reminder ladder
  (`lead_days`). The daily brief speaks about a deadline only on a rung of its ladder.
- `recurring_payments`: standing obligations with contract end and notice period, so an
  unwanted auto-renewal is visible before it happens (`v_renewal_watch`,
  `v_notice_calendar`).
- `entities` + `entity_aliases`: people, companies, authorities. Strings resolve to one
  entity deterministically.
- `household_members`: whose paperwork it is (the owner, partner, children, parents),
  with the other spellings their papers use. Documents, deadlines, contracts, mail,
  matters and bundles carry a `member_id`, linked by trigger from the stored name;
  deadlines and contracts take their source's member. Only the person changes the
  household, never a night run.
- `matters`, `matter_links`: a thread of real life (a permit, a purchase, a dispute) that
  documents, emails and deadlines attach to.
- `letters`: cancellations and objections. `compose_letter()` fills the region's template
  from the index (holder, recipient and address, contract or file number, exit date, the
  date it must arrive, legal basis) and lists what it does not know; the person approves;
  the bridge renders the PDF into Drive and mails it to its own account; the person
  sends it, and the deadline closes. Nothing in the system sends a letter.
- `letter_explanations`: one per authority or legal letter, in the person's language:
  what it says, what happens if nothing is done, the options with their dates, and a draft
  reply in the letter's language with a translation and its open `[[placeholders]]`.
  `v_letters_to_explain` is the night queue (types in `explain_letter_types`, last 180
  days, text changed), `record_letter_explanation()` the one way to write, and
  `v_letter_explanations` what the brief and questions read.
- Search: `find_documents(terms)` ranks documents, mail and notes against several
  terms at once (synonyms and translations the model supplies, stems for inflected
  languages) and returns quotable snippets with links; `similar_documents(id)` finds
  related papers by shared rare words, issuer, type and person. No embeddings: the only
  model Supabase runs in the project reads English only, and the documents never go to
  an outside service.
- `bundles`, `bundle_requirements`: the papers one event needs, pointing at document
  types rather than files, so a bundle survives a renewal.
- `classification_rules`: deterministic rules applied before any judgement.
- `corrections`: every field a human changed after a skill wrote it (a trigger compares
  `last_intake_at`; skills mark their own non-intake writes with `app.actor = 'skill'`).
- `improvement_proposals`, `skill_revisions`: how the system changes itself, with a
  human deciding anything structural.
- `run_locks`, `backup_snapshots`, `backups`: coordination and recovery.
- `system_tasks`: the brief, review and failure tasks the system opened, with when and why
  it closed them. `v_tasks_to_close` lists every system task whose reason is gone (an
  older brief, a replaced review, a recovered job, a finished deadline, letter or mail);
  the nightly check completes them and calls `mark_task_closed()`.
- `life_settings` + `settings_history`: all configuration, and every change to it. Nothing
  personal is hard-coded anywhere else. See [settings.md](settings.md).

Two views answer "is it working" in one query: `v_system_invariants` (named conditions
that must be zero) and `v_system_health` (the numbers).

### The skill (`skills/life-os/`)

One skill, `life-os`, installed as one zip. Its `SKILL.md` routes each request to one of
six workflows and holds the rules they share; each workflow is a file in `workflows/` that
Claude reads only when it runs that workflow.

| Workflow | When | Writes |
|---|---|---|
| `email-intake` | nightly 01:05 | `emails`, `deadlines`, tasks, calendar events |
| `drive-file-intake` | nightly 02:05 | `documents`, `document_texts`, `deadlines`, tasks, Drive filing |
| `nightly-check` | nightly 03:05 | derived deadlines, the one daily brief |
| `life-review` | monthly | bank imports, contract fixes, one report, one decision task |
| `context-lookup` | on demand, any chat | nothing |
| `setup` | once, then as doctor | the installation itself |

The same folder is linked at `.claude/skills/life-os`, so Claude Code and its cloud
routines load it from a clone of the repository. See [scheduling.md](scheduling.md).

Every writing workflow follows the same shape: load settings, `take_snapshot()`, take a row
in `run_locks`, work from the last run's timestamp (never "yesterday"), apply
`classification_rules` before judgement, log every skip and low-confidence decision,
write a run row whose `errors` is empty only when nothing failed.

### Packs (`packs/`)

Two independent axes. A language pack says how mail looks in a language and how the
system talks back. A region pack says what the paperwork means legally: which letters
start a deadline and how it is counted. The setup workflow copies the chosen packs into
`life_settings`, so the workflows never need the repository at run time. See
`packs/README.md`.

## A letter's path through the system

1. 14:02, an official decision arrives by email with a PDF.
2. 01:05, `email-intake` classifies it `government`, extracts the sender and the
   decision date if the mail states it, marks `action_needed`, creates a task.
3. 01:15, the bridge sees the row in `v_bridge_queue` and copies the PDF into the Drive
   inbox, recording it in `attachment_staging`.
4. 02:05, `drive-file-intake` finds the new file, reads its full text, classifies it
   `official_decision`, sets `issued_on`, links `source_email_id`, and queues it for the
   legal folder; the bridge moves it there by 02:30. A trigger flips `emails.attachments_extracted` and
   `attachment_staging.claimed`.
5. 03:05, `nightly-check` runs `derive_deadlines()` (the database's own `pg_cron` job runs
   it again at 01:15 UTC as a safety net): a hard `legal_response` deadline counted by the region pack's rule (in Germany: one month after the fourth day
   after posting, moved off a weekend), ladder `{30,14,7,3,1}`, `rule_key =
   objection_administrative`.
6. The same `drive-file-intake` run explains the letter (`record_letter_explanation()`):
   what it says, what happens if nothing is done, the options, and that the objection
   letter can be prepared from the template. Within 15 minutes the bridge writes it as a
   Google Doc in the legal folder, next to the PDF.
7. The nightly check builds the daily brief, so the deadline and the explanation are in it
   that morning, and the deadline again on each rung of its ladder. If a scheduled run does not fire for 36 hours, the bridge
   emails the person.

## Known gaps, stated rather than hidden

- Legal rules are data. `derive_deadlines()`, `v_purchase_rights` and `v_tax_items` read
  `life_settings.region_rules` (the region pack) through one interpreter,
  `apply_term_rule()`, which CI checks against the same examples as the Python pack
  tests. Every derived deadline records its `rule_key`, and `rederive_deadlines()`
  recounts open ones when the rules change (see [settings.md](settings.md)). Without a
  region pack, objection deadlines are an early 14-day placeholder and return windows are
  `unknown`. Public holidays are not modelled; weekends are.
- `briefing_text()` builds the brief in English. The skills deliver it unchanged.
- A paper letter enters only as a file: a phone scan or a scanning service's PDF in the
  inbox (or a `scan_inboxes` folder). See [paper-mail.md](paper-mail.md).
- An explanation is written by a model from the letter's text. It quotes dates and
  amounts as printed and says what is certain, but it is not reviewed like the letter
  templates; the Doc says so, and objections are never drafted freehand.
- The Drive inbox can be emptied by hand, which removes files before they are indexed.
  The bridge heals them from Gmail, but a file dropped into the inbox manually has no
  second copy. See `troubleshooting.md`.
