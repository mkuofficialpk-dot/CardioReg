# CardioReg

Cardiac surgery registry for one surgeon and his team: patient records, risk scores and research.
Android tablet app (Flutter). **All data stays on the tablet, in an encrypted database.** No internet or paid service needed.

## Install on the tablet

1. On the tablet, open the repository's **Releases** page and download the newest `app-release.apk`.
2. Open it and allow "install unknown apps" when Android asks.
3. Later updates install over the old app and keep all records (every build is signed with the same key).

> If an older test version (before 2.1) is installed, uninstall it once first. It used a different signing key.

## What is built (step 1)

- Encrypted local storage (SQLCipher, AES-256; key in the Android Keystore), soft delete with undo, audit log
- Unlock with a 6-digit PIN per person, auto-lock after 2 minutes, team roles
- Patient list with search and filters; new patient with old-patient (MR number) check and procedure templates
- Full 225-field record in 12 sections, autosave, undo, plausibility warnings, AUTO fields
- Live EuroSCORE II, BMI, BSA, creatinine clearance, TTR; SYNTAX calculator with lesion builder
- Formula tests run on every build (`app/test/calc_test.dart`), checked against the v1 web version

## Coming next

2. Search everything, data explorer, data quality · 3. Import from Claude/ChatGPT, printed-form scan ·
4. Google Drive encrypted backup, Excel exports, case summary, follow-ups · 5. Research dashboard, analyse with Claude

## Folders

| Path | What it is |
| --- | --- |
| `app/` | The Flutter app. `lib/calc/` holds the formulas, `lib/data/` the encrypted store, `lib/screens/` the screens |
| `app/assets/fields.json` | The 225-field list (same as `tools/fields.json`) |
| `app/signing/` | The app's signing key. Keep this repository private |
| `.github/workflows/build-app.yml` | Tests and builds the APK on every change, publishes it under Releases; a failed build opens an issue |
| `archive/supabase/` | The earlier cloud-database design, kept for reference only |
| `tools/` | Field list and generators |
