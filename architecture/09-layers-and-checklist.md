# 9. Layers, rules and the move checklist

[← Decisions and roadmap](08-decisions-and-roadmap.md) · [Index](README.md)

CardioReg follows **Clean Architecture** layers with **MVVM** for the screens, is **offline-first** (the encrypted
database on the device is the only source of truth) and is organised **by feature**. The move is made screen by
screen; this page says what the rules are, how far it is, and what every screen must still do afterwards.

## The layers

```mermaid
flowchart LR
    V["<b>View</b><br/>features/…_screen.dart<br/>screens/"] --> VM["<b>View model</b><br/>features/…_model.dart"]
    VM --> R{{"<b>Domain</b><br/>domain/<br/>terms, rules,<br/>repository interfaces"}}
    D["<b>Data</b><br/>data/local_repositories.dart<br/>data/store.dart"] -->|implements| R
    A["<b>app/</b><br/>start-up, session,<br/>puts the parts together"] --> V
    A --> D
```

| Folder | Holds | May use |
| --- | --- | --- |
| `domain/` | `Person`, `CaseRecord`, follow-up rules, repository interfaces | only itself and `fields.dart` |
| `data/` | The database behind the interfaces, backup, exports, statistics | `domain/`, `calc/` |
| `features/<name>/` | One feature: its view model and its screen | `domain/`, `widgets/`, helpers of `data/` |
| `screens/` | Scan a printed form, and files shared to the app: short steps without a screen of their own look yet | the same |
| `widgets/kit.dart` | The shared look: bars, lists, round buttons, status | `theme.dart` |
| `app/` | Start-up, signed-in person, `AppServices` | everything |

`test/architecture_test.dart` reads the imports and fails when a rule is broken.

## What the repositories guarantee

- A registrar gets only cases they entered, operated or assisted. Data entry can't delete. Only a consultant changes
  the team. This holds even if a screen forgets to check.
- Saving is never refused, so typed values are never lost.
- A record and its line in the audit log are written together, or neither is.
- A person who looks up another surgeon's MR number learns only that it exists.

## Start-up

Only the fields and the records are needed. Backup settings, screenshot protection and the bottom bar are extras: if
one fails, the app still opens (screenshots are then blocked, and the home screen says that backup did not start).
If the records are there but their key is gone from the Android Keystore, no new key is made. The person can try
again, or start again from a backup; the old file is renamed, not deleted, and automatic backup is switched off first
so that an empty app can't overwrite the good backup file.

## What must never change

Database and table names, the secure-storage names (`db_key` and the others), the app ID, the signing key, the backup
format, and the saved role names. Tests hold these: `test/data/store_test.dart` opens a version 1 database and a
backup file made on 24 December 2026.

## Checklist: what every screen does today

A screen is moved only when each line of its row still works. `test/walkthrough_test.dart` walks through all of them
as each role on phone and tablet, and can save every word shown, to compare before and after.

| Screen | Must keep | Moved |
| --- | --- | --- |
| Follow-ups | Overdue, this week, later; soonest first; call button; opens the record at Follow-up; schedule note | ✓ |
| Unlock and first run | PIN per person, last person first, pause after 5 wrong PINs that survives closing, fingerprint, restore on a new device | ✓ |
| Patients | Search by anything, action words, filters, backup reminder, follow-up and check badges, undo after deleting | ✓ |
| New patient | MR number finds old patients, "registered by another surgeon", new operation copies patient details, procedure choice, add pages | ✓ |
| Record | Sections by procedure, autosave, undo (40 steps), confirm one or all, warnings, scores, summary, SYNTAX, ICU, pages, scan, import, delete | ✓ |
| ICU flow sheet | Grid and chart, doses, unchecked rows, unit drug strengths | ✓ |
| Import review | New, different and same values; choice per value; wrong-patient warning; existing, new operation or new patient | ✓ |
| Pages (capture) | Has its own layers already; its look is the model for the others | ✓ |
| AI for reading | Keys, models, tests; consultant only | ✓ |
| Reading pages with an AI | Identity covered on the tablet and seen by the user first; next AI when one is busy; second AI for ICU sheets; every value to check | ✓ |
| Explore | Filters, saved groups, tables, comparisons, outcomes, quality, anonymous question to Claude, PDF and CSV | ✓ |
| Exports | Case log, dataset, columns, ICU; Excel, CSV, PDF; names hidden or shown | ✓ |
| SYNTAX calculator | By lesion, saves into a record | ✓ |
| Settings | Backup, recently deleted, Claude Reader setup, team, security and audit log, ICU drugs, display, help, about | ✓ |
| Case summary | PDF, print, share, names hidden | ✓ |

## Moving a screen

1. Write its rules as a view model (`…_model.dart`, no widgets) with tests that use a pretend repository.
2. Build the view from `widgets/kit.dart`; look at it on a phone, a tablet and with large text.
3. Run the walk-through and compare the words before and after.
4. Tick its row here.
