# 8. Decisions and roadmap

[← Testing and release](07-testing-and-release.md) · [Index](README.md)

## Key decisions

### Store data on the tablet, not in the cloud

An earlier design used a cloud database (kept in [`archive/supabase/`](../archive/supabase)). The current app is local.

- **Gained:** works offline, has no running costs, and keeps patient data under the team's control.
- **Given up:** two tablets cannot share records live. Backups are the only way to move data.

### Store field values as JSON

Each record keeps its 233 possible values in one JSON column instead of 233 database columns.

- **Gained:** a field can be added without changing the database.
- **Given up:** the database cannot filter on those values, so the app loads records and filters in memory. This suits
  one surgical team; a much larger registry would need another approach.

### Let one file define every field

`fields.json` drives the form, import, export, filters and analysis.

- **Gained:** these parts cannot disagree about what a field is.
- **Given up:** a mistake in that file affects everything.

### Require a person to confirm imported values

Every imported value is marked amber until someone confirms it.

- **Gained:** a reading error cannot enter the registry unnoticed.
- **Given up:** import takes longer than a fully automatic process.

### Isolate the capture module

It has its own database, keys and entry point, and hands values over only through the Import review.

- **Gained:** a fault in it does not affect patient records, and it can be tested alone.
- **Given up:** more files, and a little repeated code.

### Write the statistics in Dart

- **Gained:** analysis works offline and beside the data.
- **Given up:** the methods had to be written and proven, which is why the SciPy tests exist.

### Use Flutter's built-in state management

- **Gained:** fewer dependencies and less to learn.
- **Given up:** some screens hold a lot of logic. `explore.dart`, `icu_panel.dart` and `record.dart` each exceed
  1,000 lines.

## Known limitations

| Area | Limitation |
| --- | --- |
| Capture | No AI reader is connected, so captured pages are not read automatically |
| Permissions | Applied by the screens; `Store` does not enforce them |
| Layering | `calc/scores.dart` and `data/icu.dart` import each other |
| Layering | `capture/ui/icu_values_screen.dart` uses the app's `icu_panel.dart` directly |
| Medical use | Not certified as a medical device; results support a clinician and do not replace one |
| Old tools | `tools/` still points to the previous Supabase folders and lists 225 fields, not 233 |

## Progress

```mermaid
timeline
    title Development so far
    13 Nov 2026 : Cloud design (version 2.0)
    14 Nov 2026 : Local encrypted app : Backup and restore : Import and scanning : Exports and follow-ups : Explore and statistics : ICU timeline
    17 Dec 2026 : Capture module : Storage, image checks, reading queue
    18 Dec 2026 : Tablet layout for capture : Phone navigation bar
```

## Roadmap

These are proposals, in suggested order.

| Step | Work | Result |
| --- | --- | --- |
| 1 | Connect an AI reader through `SectionReader`, covering identity details before pages are sent | Captured pages can be read |
| 2 | Block screenshots by default and move the signing key out of the repository | Ready for real patient data |
| 3 | Move the other screens to view models, one by one ([checklist](09-layers-and-checklist.md)) | Easier to maintain and test |
| 4 | Split the largest screens into smaller widgets | Easier to maintain and test |
| 5 | Add tests on a real or emulated tablet | Covers the database, camera and backup |
