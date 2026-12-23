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
    U["<b>Team</b><br/>consultant, registrar, data entry"]
    subgraph tablet["Android tablet"]
        DB[("Encrypted<br/>storage")]
        APP["<b>CardioReg</b><br/>Flutter app"]
        ML["Google ML Kit<br/>on-device scanning"]
    end
    CL["<b>Claude or ChatGPT</b><br/>text copied and pasted<br/>by the user"]
    GD["<b>Google Drive or other storage</b><br/>encrypted backup"]
    SH["<b>Share sheet or saved file</b><br/>Excel, CSV, PDF"]

    U --> APP
    APP <--> DB
    APP <--> ML
    APP <-.-> CL
    APP <-.-> GD
    APP -.-> SH
```

## Layers

```mermaid
flowchart TB
    UI["<b>Presentation</b><br/>screens/, widgets/, theme.dart"]
    CAP["<b>Feature module</b><br/>capture/"]
    LOGIC["<b>Domain logic</b><br/>calc/, rules in data/, fields.dart"]
    DATA["<b>Persistence</b><br/>store.dart, capture/store/,<br/>backup and export files"]
    AND["<b>Platform</b><br/>MainActivity.kt, Flutter plugins"]

    UI -->|opens| CAP
    UI -->|calculate, check| LOGIC
    UI -->|save, load| DATA
    CAP -->|parse values| LOGIC
    CAP -->|own database| DATA
    DATA -->|recalculate on save| LOGIC
    DATA --> AND
```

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
