# Installing the Apps Script bridge

[Українською](apps-script.uk.md)

The bridge is one file, [`apps-script/Code.gs`](../apps-script/Code.gs), that runs inside
your own Google account every 15 minutes, whether Claude is running or not. It:

1. copies attachments of important mail (bills, contracts, letters from authorities)
   from Gmail into your Drive inbox folder,
2. copies them again if they vanish from Drive before they are indexed,
3. emails you if one of the Claude jobs has not run for too long,
4. rewrites the "Emergency binder" Google Doc once a day,
5. delivers the daily brief, the monthly review and failure notices to your own inbox
   (the Claude jobs write them to the database; they never send mail themselves),
6. turns a cancellation or objection letter you approved in Claude into a PDF, saves it
   next to the contract or decision in Drive, and mails it to you with the PDF attached.
   You send it; the bridge never sends a letter anywhere else.
7. writes the explanation of each letter from an authority into a Google Doc next to the
   letter,
8. files your inbox (bridge-3.5): it moves each file the Drive intake indexed out of the
   inbox into the folder the intake chose, and trashes empty failed uploads. Since
   November 2026 Claude's Drive connector may not move a file it did not create
   ([anthropics/claude-ai-mcp#1357](https://github.com/anthropics/claude-ai-mcp/issues/1357)),
   so this part runs here, as you.

### Filing: what the bridge may and may not do

The Drive intake decides where each file goes and writes one request per file to the
database (`drive_moves`); the database refuses any request outside your own folders. Every
15 minutes the bridge takes up to 25 of them and checks each again before it acts:

- the file must still be in the inbox (or, for a scan inbox such as Dropscan's, up to four
  folders below it). A file you moved by hand is left where it is and reported as skipped;
- a move goes only to one of your mapped area folders, the catch-all, or the optional
  archive folder (`drive_folders.archive`), as the database lists them at that moment;
- a trash is only ever an empty file (0 bytes, older than a day, never indexed) or an
  old copy the attachment sweep offers. An indexed document, a duplicate included, is
  never trashed;
- a request that fails three times stops and shows up in the doctor and the daily brief.

It has no filing rules of its own: there is nothing to configure here.

You do not edit the code. Everything it needs to know (which folder, which time zone,
which kinds of mail) it reads from your database. The only two things you give it are
the database address and its key.

The `life-os` skill ("set up life os") walks you through this in chat and checks the result. This page
is the same procedure, for reference. It takes about five minutes.

## Before you start

- Finish the setup steps before this one: the database and the Drive folders must exist,
  because `install` checks both.
- Be signed in to Google with the same account whose Gmail and Drive the system uses.
  If you have several Google accounts, open script.google.com in a window where only that
  one is signed in, or check the avatar in the top right corner.

## 1. Create the project and paste the code

1. Open **https://script.google.com** and click **New project** (top left).
2. Click **Untitled project** at the top and rename it to `Life OS bridge`.
3. In the editor you see a file `Code.gs` with a few lines (`function myFunction() {…}`).
   Select all of it (Ctrl+A, or Cmd+A on a Mac) and delete it.
4. Paste the whole content of `apps-script/Code.gs`. The setup skill shows it to you in
   one block with a copy button; on GitHub, open the file and use **Copy raw file**.
5. Click the **Save** icon (the floppy disk) or press Ctrl+S / Cmd+S.

Then the permissions file, which limits what the script may do:

6. Click the gear icon **Project Settings** and tick **Show "appsscript.json" manifest
   file in editor**.
7. Back in the editor, click `appsscript.json` in the file list, select all, and paste the
   content of `apps-script/appsscript.json`. Save.

Without it Google grants the script full access to your mail. With it the script can
only read Gmail, and can only connect to Supabase.

## 2. Add the two script properties

1. In the left sidebar click the gear icon **Project Settings**.
2. Scroll down to **Script Properties** and click **Add script property**.
3. First property:
   - Property: `SUPABASE_URL`
   - Value: your project URL, for example `https://abcdefghijklmnop.supabase.co`
     (the setup skill tells you the exact value).
4. Click **Add script property** again. Second property:
   - Property: `SUPABASE_SECRET_KEY`
   - Value: the secret key. To get it: open **supabase.com** → your project →
     **Project Settings** → **API Keys** → section **Secret keys** → **Create new secret
     key**, name it `apps-script`, then click the copy icon next to it. It starts with
     `sb_secret_`.
5. Click **Save script properties**.

Two rules about the key:

- Paste it only here. Never into a chat, an email or the code. Script Properties are not
  visible to people you share the project with; the code is.
- Use the **secret** key (`sb_secret_…`), not the publishable one (`sb_publishable_…`).
  The script refuses to run with the publishable key and says so.

## 3. Run `install` and grant the permissions

1. Click the `< >` icon **Editor** in the left sidebar to go back to the code.
2. In the toolbar above the code there is a dropdown with function names. Choose
   **install**.
3. Click **Run**.
4. A window **Authorization required** appears. Click **Review permissions**.
5. Choose your Google account.
6. Google now shows **Google hasn't verified this app**. This is expected: the app is
   your own script, it was never submitted to Google for review, and nobody else runs
   it. Click **Advanced** (small link at the bottom left), then
   **Go to Life OS bridge (unsafe)**.
7. The next screen lists what the script wants to do. If it shows checkboxes, click
   **Select all**. If you leave any box unticked, the script stops later with a missing
   permission error. Then click **Allow** (or **Continue**).
8. The editor runs `install`. At the bottom, the **Execution log** opens and ends with
   `Installed. The bridge now runs every 15 minutes.`

Go back to Claude and say "done". The setup skill checks that the first run reached the
database.

### What the permissions are for

| Google asks to | Because the script |
|---|---|
| View your email messages and settings | reads the attachments of mail the intake marked as important. Read-only: the script cannot change, send or delete mail through Gmail |
| See, edit, create and delete all of your Google Drive files | creates the attachment copies in your inbox folder, checks they still exist, and files indexed documents out of the inbox (`moveTo`, `setTrashed` for empty uploads) |
| See, edit, create and delete all your Google Docs documents | writes the Emergency binder document |
| Send email as you | sends you, and only you, the alerts, the brief and the review (`MailApp`, always to your own address) |
| See your primary Google Account email address | finds that address, so mail goes nowhere else |
| Connect to an external service | talks to your Supabase database, and only to `*.supabase.co` (`urlFetchWhitelist`) |
| Allow this application to run when you are not present | runs every 15 minutes on a timer |

The code is one file you can read end to end. Nothing is sent anywhere except your own
Supabase project.

## 4. Check it runs

- Left sidebar → **Triggers** (the alarm clock icon): one trigger, function `run`,
  time-based, every 15 minutes.
- Left sidebar → **Executions**: a new `run` every 15 minutes, status **Completed**.
- In chat: "life os doctor". The bridge row should be ok.

## Updating the code later

When a new version of `Code.gs` is released: open the project, replace the whole content
of `Code.gs` with the new one, do the same for `appsscript.json` (steps 6 and 7 above),
save, and run `install` once more. Coming from bridge-3.4, paste `Code.gs` and nothing
else: bridge-3.5 files the inbox with the Drive permission it already has, and needs
database schema 0.13.0 (until then it skips the step quietly). Coming from bridge-3.2 or
3.3, only `Code.gs` changes
(bridge-3.3 renders letters and bridge-3.4 writes letter explanations, both with the
permissions it already has). Coming from
bridge-3.1, Google asks for permissions again: the new list is shorter. Script properties and
permissions stay. If the new version needs a new permission, Google asks again as in
step 3.

## Common errors

| Execution log says | Fix |
|---|---|
| `Script Property SUPABASE_URL is missing` | step 2; names are case-sensitive |
| `That is the publishable key` | use the `sb_secret_…` key |
| `-> 401` | the key was deleted or belongs to another project: create a new secret key |
| `life_settings.drive_folders.inbox is empty` | the Drive folders step of setup did not finish; run setup again |
| `No item with the given ID could be found` | the script runs under another Google account than the folders, or the inbox folder was deleted |
| `You do not have permission to call …` / `Required permissions: …` | a box was unticked in step 3.7: run `install` again and tick **Select all** |
| `Gmail read check failed` | this account needs the full Gmail scope to read attachments: in `appsscript.json` replace `https://www.googleapis.com/auth/gmail.readonly` with `https://mail.google.com/`, save, run `install` |
| `move …: target … is not an allowed folder` | the folder the intake chose is no longer one of your mapped folders (renamed or deleted, or its `drive_folder_areas` row is gone): map it again in setup's reconfigure; the next Drive intake queues the file to its folder again, which takes over the stuck request |
| `move …: not empty (… bytes)` / `younger than 24 hours` | a file queued as an empty upload has content or is new: it is not trashed. Nothing to do; it stops after three tries and the doctor names it |
| `not on the allowlist` / `URL not allowed` | `SUPABASE_URL` is not a `https://<project>.supabase.co` address; a custom domain needs its own `https://<domain>/rest/v1/` line in `urlFetchWhitelist` |

More in [troubleshooting.md](troubleshooting.md).

## Stopping it

Choose the function **uninstall** in the dropdown and click **Run**. It removes the
15-minute trigger. Nothing in Gmail, Drive or the database is deleted. To remove the
access entirely: myaccount.google.com → **Security** → **Your connections to third-party
apps & services** → **Life OS bridge** → **Delete all connections**.
