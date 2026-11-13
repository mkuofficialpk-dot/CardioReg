# CardioReg 2.0

Cardiac surgery research registry for one surgeon and his team.
Android tablet app (Flutter) → Supabase PostgreSQL → Excel live link + Claude agent.

Status: **Phase 1 (database) built and tested. Phase 2 (tablet app) in progress** — GitHub builds the Android app automatically.

## What is in this folder

| Path | What it is |
| --- | --- |
| `supabase/migrations/0001_schema.sql` | 10 tables: patients, operations (200 fields), grafts, INR readings, SYNTAX lesions, follow-ups, surgeons, profiles, scans, audit log |
| `supabase/migrations/0002_logic.sql` | Automatic BMI, BSA, creatinine clearance, EuroSCORE II, SYNTAX, TTR; audit trail; access rules |
| `supabase/migrations/0003_views.sql` | `reporting.case_log`, `reporting.full_dataset` (Excel), `research.dataset` (de-identified, Claude agent) |
| `supabase/migrations/0004_import_v1.sql` | `import_v1()` loads an old CardioReg backup (.json); safe to run twice |
| `supabase/migrations/0005_ops.sql` | `ping()` for keep-alive, `registry_stats()` for the home screen |
| `supabase/setup_readers.sql` | Read-only logins for Excel and the Claude agent (you set the passwords) |
| `.github/workflows/keepalive.yml` | Daily ping so the free project never pauses |
| `.github/workflows/backup.yml` | Weekly encrypted backup → GitHub (90 days) + Google Drive |
| `app/` | Flutter tablet app (sign in, patient list, search, full 225-field form, photo auto-fill) |
| `supabase/functions/read-photos/` | Server function that sends photos to Claude and returns clean values (keeps the API key off the tablet) |
| `.github/workflows/build-app.yml` | Builds the Android app on every change → GitHub Releases |
| `.github/workflows/deploy-functions.yml` | Deploys the photo function and its Claude key to Supabase |
| `.github/workflows/setup-database.yml` | One-click database setup (instead of pasting SQL) |
| `tools/fields.json` | The 225-field list shared by database and app |
| `tools/gen_sql.py` | Regenerates the SQL from `fields.json` (change fields here, never by hand) |
| `tools/test.sql`, `tools/run_tests.sh` | Test suite (needs local PostgreSQL) |

## GitHub secrets (Settings → Secrets and variables → Actions)

| Secret | Where to find it | Used for |
| --- | --- | --- |
| `SUPABASE_URL` | Supabase → Project Settings → API → Project URL | App, keep-alive |
| `SUPABASE_ANON_KEY` | Same page → anon / public key | App, keep-alive |
| `DATABASE_URL` | Supabase → Connect → Session pooler (put your DB password in it) | Database setup, backups |
| `BACKUP_PASSPHRASE` | Make one up; write it on paper | Encrypting backups |
| `SUPABASE_ACCESS_TOKEN` | supabase.com → Account → Access Tokens → Generate | Deploying the photo function |
| `SUPABASE_PROJECT_REF` | The code in your Supabase project URL (`https://<this>.supabase.co`) | Deploying the photo function |
| `ANTHROPIC_API_KEY` | console.anthropic.com → API keys (paid per use) | Photo reading |
| `RCLONE_CONFIG` | Optional, see below | Backups to Google Drive |

## Install the app on the tablet

1. On the tablet, open GitHub (app or browser) → this repository → **Releases** → newest **CardioReg app — build N**.
2. Tap **app-release.apk** → download → open it → allow "install unknown apps" when Android asks → **Install**.
3. Open CardioReg → **Create an account** (the first account becomes the owner) → confirm the email → sign in.
New builds appear automatically in Releases; install the newest one over the old one (data is in the database, nothing is lost).

## One-time setup (about 30 minutes)

1. **Supabase:** sign up at supabase.com → New project "CardioReg" → region nearest Pakistan (Mumbai or Singapore) → save the database password.
2. **Database:** easiest — add the `DATABASE_URL` secret, then GitHub → Actions → **Set up database** → Run workflow. (Or paste each file in `supabase/migrations/` into the Supabase SQL Editor, 0001 to 0005.)
3. **Read-only logins:** open `supabase/setup_readers.sql`, replace both passwords with long random ones, run it.
4. **Owner login:** the doctor signs up first in the app; the first account automatically becomes the owner.
5. **Automation (GitHub):** create a private GitHub repository, upload this folder, then Settings → Secrets → Actions, add:
   - `SUPABASE_URL` and `SUPABASE_ANON_KEY` (Supabase → Project Settings → API)
   - `DATABASE_URL` (Supabase → Connect → Session pooler connection string, with the password)
   - `BACKUP_PASSPHRASE` (long random phrase; write it on paper and keep it safe; without it backups cannot be opened)
   - `RCLONE_CONFIG` (optional, for Google Drive copies: run `rclone config` once on a PC, add a Google Drive remote named `gdrive`, paste the file's contents)
6. **Old data:** in the app, Settings → Import old CardioReg backup (or in SQL: `select public.import_v1('<paste backup json>'::jsonb);`).

## Excel live link (Windows Excel)

Data → Get Data → From Database → From PostgreSQL Database →
server = the pooler host and port from Supabase → database `postgres` → user `excel_reader` + its password →
choose `reporting.case_log` (identifiable) or `research.dataset` (de-identified) → Load.
Then Query Properties → tick *Refresh data when opening the file* and *Refresh every 60 minutes*.

## Restoring a backup

1. Download the `.dump.gpg` file (GitHub → Actions → Weekly backup → artifact, or Google Drive → CardioReg/backups).
2. `gpg -d cardioreg-YYYY-MM-DD.dump.gpg > cardioreg.dump` (enter the passphrase).
3. `pg_restore --no-owner --clean --if-exists -d "<DATABASE_URL>" cardioreg.dump`

Restore into the same Supabase project so logins are kept.

## Free-plan limits (checked November 2026)

- Pauses after 7 days with no activity → handled by `keepalive.yml`.
- No automatic backups → handled by `backup.yml`.
- 500 MB database → about 5–10 KB per patient, photos never stored.
- Upgrade to Pro (about $25/month) when the registry becomes critical: daily backups, no pausing, nothing else changes.

## Tests (all passing)

EuroSCORE II 4.23% / 4.90% / 3.43%, creatinine clearance 36 and 43 mL/min, TTR 55%, SYNTAX 22 (right) and 17 (left dominance) — identical to CardioReg v1; scores update when sex or dominance changes;
v1 import twice with no duplicates; researcher sees 0 identifiable rows; anonymous users refused; encrypted backup restores with all records.

Run locally: start PostgreSQL on socket `/tmp/pgsock` port 5433, then `./tools/run_tests.sh`.
