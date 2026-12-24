# 2. Project structure

[← System overview](01-system-overview.md) · [Index](README.md) · [Next: Workflows →](03-workflows.md)

## Repository

```text
CardioReg/
├── README.md                    Project front page
├── architecture/                This documentation
├── .github/workflows/
│   └── build-app.yml            Tests, builds and publishes the APK
├── app/                         The Flutter application
│   ├── lib/                     Source code (88 Dart files)
│   ├── test/                    Automated tests
│   ├── assets/
│   │   ├── fields.json          Definition of all 233 registry fields
│   │   └── fonts/               Fonts for PDF reports, and the logo's font
│   ├── android_overrides/       Android code, app icon and splash screen applied at build time
│   ├── branding/                Logo files (SVG)
│   ├── signing/                 App signing key (keep the repository private)
│   └── pubspec.yaml             Version and packages
├── archive/supabase/            Earlier cloud design, kept for reference
└── tools/                       Generators from the earlier design
```

`app/android/` is missing on purpose. The build runs `flutter create` and then applies `android_overrides/`, so the
repository holds only the Android code written for this project.

## Application code

```text
app/lib/
├── main.dart                    The app and its navigation shell
├── fields.dart                  Loads fields.json; decides which sections apply
├── theme.dart                   Colours and component styles
│
├── app/                         START-UP, SESSION AND AUTO-LOCK, SERVICES FOR THE SCREENS
├── domain/                      TERMS, RULES AND REPOSITORY INTERFACES
├── features/                    SCREENS IN THE NEW STRUCTURE, one folder each (see page 9)
│
├── calc/                        MEDICAL FORMULAS
│   ├── scores.dart              EuroSCORE II, BMI, BSA, creatinine clearance, TTR
│   └── syntax.dart              SYNTAX score by lesion
│
├── data/                        RULES, STORAGE AND FILES
│   ├── store.dart               Encrypted database, people, PINs, audit log
│   ├── local_repositories.dart  The only way screens reach the database; checks roles
│   ├── prefs.dart               Small settings in the Android Keystore
│   ├── icu.dart                 ICU timeline: drug doses, VIS, ventilation, kidney injury
│   ├── checks.dart              Warnings for unusual or missing values
│   ├── import_parser.dart       Turns an AI reply into clean values
│   ├── scan_parser.dart         Finds values in text from printed forms
│   ├── filters.dart             Rules for research groups
│   ├── analysis.dart            Tables, comparisons, outcomes, trends
│   ├── stats.dart               Statistical tests
│   ├── reports.dart             Case log, dataset, follow-up schedule
│   ├── export_files.dart        Writes Excel, CSV and PDF
│   ├── share_files.dart         Hands a file to Android: share or save
│   ├── icu_export.dart          ICU research tables
│   ├── backup_codec.dart        Encrypted backup file format
│   ├── auto_backup.dart         Automatic backup to one file
│   ├── biometric.dart           Fingerprint or face unlock
│   └── secure_window.dart       Screenshot protection
│
├── features/                    MOVED SCREENS, each with its view model
│   ├── unlock/                  First set-up, person and PIN, fingerprint, the pause
│   ├── patients/                The first tab: list, search with actions, filters
│   ├── record/                  One operation: sections, autosave, undo, confirm, scores
│   ├── icu/                     ICU flow sheet: hours, chart, events, labs, fluids
│   ├── case_summary/            PDF for one patient
│   ├── explore/                 Filters, saved groups, analysis, data quality
│   ├── followups/               Who needs a review
│   ├── exports/                 Files for logbooks and research
│   ├── backup/                  Backup and restore
│   ├── settings/                Team, security, display, help, audit log
│   ├── new_patient/             MR number check, procedure, how to fill the record
│   ├── syntax/                  SYNTAX score by lesion
│   └── import_review/           Last check of values from a file
│
├── screens/                     USER INTERFACE, not moved yet
│   ├── scan.dart                Printed-form scanning
│   └── share_inbox.dart         Text shared from another app
│
├── widgets/                     SHARED COMPONENTS
│   ├── common.dart              Navigation rail, panels, chips, sheets
│   ├── kit.dart                 The shared look of the redesigned screens
│   ├── patient_card.dart        One patient in a list, with the status
│   ├── floating_dock.dart       Phone navigation bar
│   ├── launch.dart              Opening animation
│   ├── logo.dart                The CardioReg logo
│   └── logo_word.dart           The name as shapes (generated)
│
└── capture/                     PATIENT FILE MODULE (below)
```

## The capture module

This is the largest feature: it takes photos, scans and PDFs of a paper file and sorts them into sections. It has its
own layers, storage and keys, so a fault in it does not reach patient records.

```mermaid
flowchart TB
    APP["App screens"] --> ENTRY["<b>Step 1</b><br/>ui/capture_entry.dart<br/>opens the module"]
    ENTRY --> MOD["<b>Step 2</b><br/>capture_module.dart<br/>storage, keys, failure state"]
    ENTRY --> UI["<b>Step 3</b><br/>ui/<br/>pages, sections, values"]
    UI --> SES["<b>Step 4</b><br/>session/<br/>capture_controller.dart"]
    SES --> SRC["<b>Step 5</b><br/>sources/<br/>scanner, camera,<br/>photos, PDF"]
    SES --> PROC["<b>Step 7</b><br/>processing/<br/>quality check,<br/>image clean-up"]
    SES --> READ["<b>Step 8</b><br/>reading/<br/>queue and results"]
    SES --> STORE["<b>Step 6</b><br/>store/<br/>capture.db and vault"]
    READ --> STORE
    READ --> IF{{"<b>Step 9</b><br/>SectionReader<br/>interface"}}
    SES --> HAND["<b>Step 10</b><br/>handoff.dart"]
    HAND --> REV["<b>Step 11</b><br/>App's Import review"]
```

**Sources**

- **[Step 1]** [`capture_entry.dart` open()](../app/lib/capture/ui/capture_entry.dart#L15-L16)
- **[Step 2]** [`capture_module.dart` open()](../app/lib/capture/capture_module.dart#L71)
- **[Step 3]** [`ui` folder](../app/lib/capture/ui)
- **[Steps 4 and 5]** [`capture_controller.dart` addPages()](../app/lib/capture/session/capture_controller.dart#L129-L164)
- **[Step 6]** [`page_vault.dart` put()](../app/lib/capture/store/page_vault.dart#L45)
- **[Step 7]** [`capture_controller.dart` _work()](../app/lib/capture/session/capture_controller.dart#L232-L269)
- **[Step 8]** [`capture_controller.dart` read()](../app/lib/capture/session/capture_controller.dart#L494-L500) · [`read_queue.dart` _pump()](../app/lib/capture/reading/read_queue.dart#L94)
- **[Step 9 (no AI reader connected yet)]** [`section_reader.dart`](../app/lib/capture/reading/section_reader.dart)
- **[Step 10]** [`capture_controller.dart` handoff()](../app/lib/capture/session/capture_controller.dart#L617)
- **[Step 11]** [`import_model.dart` apply()](../app/lib/features/import_review/import_model.dart#L161)

| Folder | Role |
| --- | --- |
| `model/` | Immutable data types and rules: pages, sections, quality, clean-up |
| `sources/` | Bring pages in and delete temporary copies |
| `processing/` | Measure sharpness, light and glare; straighten and clean images |
| `reading/` | Background queue, results, and the interface an AI reader must implement |
| `session/` | State for one patient's file |
| `store/` | Encrypted database, encrypted photos, clean-up runner |
| `ui/` | Screens and widgets |

## Where to make a change

| To do this | Start here |
| --- | --- |
| Add or rename a registry field | `assets/fields.json` |
| Change a formula | `calc/`, then its test in `test/calc_test.dart` |
| Adjust a warning range | `valueRanges` in `data/checks.dart` |
| Add a statistical test | `data/stats.dart`, then `data/analysis.dart` |
| Connect an AI reader | Implement `SectionReader` in `capture/reading/` |
| Change the database schema | `Store.upgrade()`: raise `schemaVersion`, add a step, and test it on an older file |
| Build or move a screen | [Layers, rules and the move checklist](09-layers-and-checklist.md) |
