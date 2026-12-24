# 1. System overview

[← Step by step](00-step-by-step.md) · [Index](README.md) · [Next: Project structure →](02-project-structure.md)

## Goals

| Goal | How the design meets it |
| --- | --- |
| Work in a hospital with poor internet | Everything runs on the tablet; there is no server |
| Protect patient data | Encrypted database, PIN per person, encrypted backups |
| Never invent medical data | Unclear values are reported, not guessed, and a person confirms imported values |
| Give numbers a researcher can trust | Formulas are isolated and tested against reference values |
| Be usable during clinical work | Autosave, undo, large controls, tablet and phone layouts |

## System context

Who and what the app talks to. Dotted lines happen only when a user chooses them.

```mermaid
flowchart TB
    U["<b>Step 1: Team enters data</b><br/>consultant, registrar, data entry"]
    subgraph tablet["Android tablet"]
        DB[("<b>Step 3: Save</b><br/>Encrypted<br/>storage")]
        APP["<b>CardioReg</b><br/>Flutter app"]
        ML["<b>Step 2: Scan a form</b><br/>Google ML Kit, on the device"]
    end
    CL["<b>Step 2: Or paste a reply</b><br/>Claude or ChatGPT,<br/>text copied and pasted<br/>by the user"]
    GD["<b>Step 4: Back up</b><br/>Google Drive or<br/>other storage"]
    SH["<b>Step 5: Export</b><br/>Excel, CSV, PDF"]

    U --> APP
    APP <--> DB
    APP <--> ML
    APP <-.-> CL
    APP <-.-> GD
    APP -.-> SH
```

**Sources**

- **[Step 1]** [`record_model.dart` set()](../app/lib/features/record/record_model.dart#L120)
- **[Step 2]** [`scan_parser.dart` parse()](../app/lib/data/scan_parser.dart#L56) · [`import_parser.dart` parse()](../app/lib/data/import_parser.dart#L128)
- **[Step 3]** [`store.dart` save()](../app/lib/data/store.dart#L163) · [`store.dart` cases()](../app/lib/data/store.dart#L137)
- **[Step 4]** [`auto_backup.dart` run()](../app/lib/data/auto_backup.dart#L78) · [`MainActivity.kt` write](../app/android_overrides/MainActivity.kt#L96-L104)
- **[Step 5]** [`exports_model.dart`](../app/lib/features/exports/exports_model.dart)

## Layers

```mermaid
flowchart TB
    UI["<b>Presentation</b><br/>screens/, widgets/, theme.dart"]
    CAP["<b>Feature module</b><br/>capture/"]
    LOGIC["<b>Domain logic</b><br/>calc/, rules in data/, fields.dart"]
    DATA["<b>Persistence</b><br/>store.dart, capture/store/,<br/>backup and export files"]
    AND["<b>Platform</b><br/>MainActivity.kt, Flutter plugins"]

    UI -->|opens| CAP
    UI -->|"<b>Step 1</b><br/>calculate, check"| LOGIC
    UI -->|"<b>Step 2</b><br/>save, load"| DATA
    CAP -->|parse values| LOGIC
    CAP -->|own database| DATA
    DATA -->|"<b>Step 3</b><br/>recalculate on save"| LOGIC
    DATA -->|"<b>Step 4</b><br/>keys and files"| AND
```

The numbers follow one edited value. The capture module is a separate route and is numbered in its own diagram.

**Sources**

- **[Step 1]** [`record_model.dart` set()](../app/lib/features/record/record_model.dart#L120) · [`scores.dart` recalc()](../app/lib/calc/scores.dart#L159-L168)
- **[Step 2]** [`store.dart` save()](../app/lib/data/store.dart#L163) · [`store.dart` cases()](../app/lib/data/store.dart#L137)
- **[Step 3]** [`scores.dart` recalc()](../app/lib/calc/scores.dart#L159-L168)
- **[Step 4]** [`store.dart` open()](../app/lib/data/store.dart#L48) · [`MainActivity.kt` write](../app/android_overrides/MainActivity.kt#L96-L104)

| Layer | Responsibility | Must not do |
| --- | --- | --- |
| Presentation | Show data, collect input, navigate | Contain medical formulas |
| Feature module (`capture/`) | Handle pages of the paper file | Write to patient records directly |
| Domain logic | Calculate, validate, parse, analyse | Depend on widgets |
| Persistence and platform | Encrypt, store, back up, call Android | Decide what a value means |

The layering is a convention, not something the compiler enforces. Known exceptions are listed in
[Decisions and roadmap](08-decisions-and-roadmap.md#known-limitations).

## State management

CardioReg uses Flutter's built-in tools and no state management package:

| State | Held by | Mechanism |
| --- | --- | --- |
| Signed-in person and auto-lock | `Session` in `main.dart` | `ChangeNotifier` |
| The open record, undo and save status | `RecordScreen` | `StatefulWidget` |
| Current research group and filters | `ExploreState` | `ChangeNotifier` |
| Backup status | `AutoBackup` | `ChangeNotifier` |
| Pages of one patient's file | `CaptureController` | `ChangeNotifier` |
| "Something was saved" signal | `Store.revision` | `ValueNotifier` |

## Technology

| Need | Choice |
| --- | --- |
| App framework | Flutter with Material 3, Dart 3.4 or newer |
| Encrypted database | `sqflite_sqlcipher` |
| Key storage | `flutter_secure_storage`, backed by the Android Keystore |
| Backup and photo encryption | `cryptography` (AES-256-GCM, PBKDF2) |
| Scanning and text recognition | Google ML Kit, on the device |
| Fingerprint unlock | `local_auth` |
| Documents | `pdf`, `printing`, `excel` |
| Build and release | GitHub Actions |

The full list with versions is in [`pubspec.yaml`](../app/pubspec.yaml).
