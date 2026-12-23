# CardioReg architecture

This folder explains how CardioReg is designed, how it works, and why it was built this way.
It describes version **2.10.0** of the app and was written from the source code.

[← Back to the project README](../README.md)

## The project in one minute

A cardiac surgeon's records usually live in paper files. That makes them hard to search, easy to lose and
nearly impossible to study. **CardioReg** is a Flutter app for an Android tablet that turns those files into a
structured, encrypted registry. It calculates risk scores, reminds the team about follow-ups and runs the
statistics needed for research, all without a server.

```mermaid
flowchart LR
    A["Paper file<br/>or typing"] --> B["Review<br/>by a person"]
    B --> C[("Encrypted<br/>registry")]
    C --> D["Scores and<br/>data checks"]
    D --> E["Follow-ups"]
    D --> F["Research<br/>statistics"]
    D --> G["PDF, Excel<br/>and CSV"]
```

## Documents

| # | Document | Question it answers |
| --- | --- | --- |
| 0 | [**Step by step**](00-step-by-step.md) | What happens first, second and third, up to the final step? |
| 1 | [System overview](01-system-overview.md) | What are the main parts, and how do they fit together? |
| 2 | [Project structure](02-project-structure.md) | What is in each folder and file? |
| 3 | [Workflows](03-workflows.md) | How does it work, step by step? |
| 4 | [Data model](04-data-model.md) | What is stored, and in what shape? |
| 5 | [Security and privacy](05-security-and-privacy.md) | How is patient data protected? |
| 6 | [Error handling plan](06-error-handling.md) | What can go wrong, and what does the app do? |
| 7 | [Testing and release](07-testing-and-release.md) | How do we know it is correct, and how does it reach the tablet? |
| 8 | [Decisions and roadmap](08-decisions-and-roadmap.md) | Why was it built this way, and what is left? |

This page shows the whole design in one place. Each document above explains its part in full.

> [!TIP]
> **New to the project? Start with [Step by step](00-step-by-step.md).** It follows one value from opening the app, into the
> database, out to the user's backup file and back again, in 16 numbered steps with links to the code.

## On this page

- [Part 1: Architecture](#part-1-architecture)
  - [System context](#system-context)
  - [Layers](#layers)
  - [Project structure](#project-structure)
  - [Capture module](#capture-module)
  - [Data storage](#data-storage)
  - [Security](#security)
- [Part 2: Workflows](#part-2-workflows)
  - [Whole journey](#whole-journey)
  - [Start-up and unlock](#start-up-and-unlock)
  - [Editing and autosave](#editing-and-autosave)
  - [Importing values](#importing-values)
  - [Capturing a paper file](#capturing-a-paper-file)
  - [Backup and restore](#backup-and-restore)
  - [Research](#research)
- [Part 3: Reliability](#part-3-reliability)
  - [Handling errors](#handling-errors)
  - [Testing and release](#testing-and-release)

## Part 1: Architecture

### System context

The app runs entirely on the tablet. Dotted lines happen only when a user chooses them.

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

More detail: [System overview](01-system-overview.md)

### Layers

Each layer has one job, so a formula, a screen or the storage can be changed separately.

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

More detail: [Layer responsibilities](01-system-overview.md#layers)

### Project structure

```text
CardioReg/
├── README.md              Project front page
├── architecture/          This documentation
├── .github/workflows/     Automatic tests, build and release
├── app/                   The Flutter application
│   ├── lib/
│   │   ├── main.dart      Start-up, session, auto-lock, navigation
│   │   ├── fields.dart    Loads the field definitions
│   │   ├── theme.dart     Colours and component styles
│   │   ├── calc/          Medical formulas
│   │   ├── data/          Rules, storage, statistics, files
│   │   ├── screens/       User interface
│   │   ├── widgets/       Shared components
│   │   └── capture/       Patient file module
│   ├── test/              Automated tests
│   ├── assets/            Field definitions and PDF fonts
│   ├── android_overrides/ Android code and settings
│   └── signing/           App signing key
├── archive/supabase/      Earlier cloud design, for reference
└── tools/                 Generators from the earlier design
```

More detail: [Every file explained](02-project-structure.md)

### Capture module

The largest feature. It has its own layers, storage and keys, so a fault in it does not reach patient records.

```mermaid
flowchart TB
    APP["App screens"] --> ENTRY["ui/capture_entry.dart<br/>opens the module"]
    ENTRY --> MOD["capture_module.dart<br/>storage, keys, failure state"]
    ENTRY --> UI["ui/<br/>pages, sections, values"]
    UI --> SES["session/<br/>capture_controller.dart"]
    SES --> SRC["sources/<br/>scanner, camera,<br/>photos, PDF"]
    SES --> PROC["processing/<br/>quality check,<br/>image clean-up"]
    SES --> READ["reading/<br/>queue and results"]
    SES --> STORE["store/<br/>capture.db and vault"]
    READ --> STORE
    READ --> IF{{"SectionReader<br/>interface"}}
    SES --> HAND["handoff.dart"]
    HAND --> REV["App's Import review"]
```

More detail: [Capture module](02-project-structure.md#the-capture-module)

### Data storage

Captured pages and permanent records live in separate encrypted databases. A person stands between them.

```mermaid
flowchart LR
    B[("capture.db and page vault<br/><b>temporary</b><br/><br/>sessions, pages, sections,<br/>settings, encrypted photos")]
    R["Import review<br/>by a person"]
    A[("cardioreg.db<br/><b>permanent</b><br/><br/>cases, people,<br/>cohorts, audit")]
    B -- "values" --> R -- "accepted values" --> A
```

More detail: [Tables and fields](04-data-model.md)

### Security

```mermaid
flowchart TB
    A["Access<br/>6-digit PIN, optional fingerprint,<br/>increasing wait after wrong PINs, auto-lock"]
    A --> B["Permissions<br/>consultant, registrar, data entry"]
    B --> C["Storage<br/>SQLCipher database, AES-256-GCM photos"]
    C --> D["Keys<br/>random, held in Android Keystore storage"]
    D --> E["Leaving the tablet<br/>only when a user chooses it"]
```

More detail: [Security and privacy](05-security-and-privacy.md)

## Part 2: Workflows

### Whole journey

For the same path in numbered steps, see [Step by step](00-step-by-step.md).

```mermaid
flowchart TB
    U["Unlock with PIN<br/>or fingerprint"] --> P["Patient list"]
    P --> N["New patient"]
    P --> O["Open a record"]
    N --> E{"How to fill it?"}
    E -->|Type| REC["Patient record"]
    E -->|Scan or import| RV["Import review"]
    E -->|Add file| CAP["Capture module"]
    CAP -. "needs a reader,<br/>not connected yet" .-> RV
    RV --> REC
    O --> REC
    REC --> SC["Scores and warnings<br/>update live"]
    SC --> SAVE[("Encrypted database")]
    SAVE --> BK["Automatic backup"]
    SAVE --> FU["Follow-ups"]
    SAVE --> EX["Explore, analyse,<br/>export"]
```

More detail: [All nine workflows](03-workflows.md)

### Start-up and unlock

```mermaid
sequenceDiagram
    actor User
    participant Main as main.dart
    participant Store
    participant Keys as Android Keystore storage
    participant Lock as LockScreen
    participant Session

    Main->>Main: Load fields.json
    Main->>Store: open()
    Store->>Keys: Read database key
    alt First run
        Store->>Keys: Create and save a random 256-bit key
    end
    Store->>Store: Open encrypted database
    Main->>Lock: Show lock screen
    User->>Lock: Choose name, enter 6-digit PIN
    Lock->>Store: checkPin()
    alt Correct
        Lock->>Store: Write "unlock" to audit log
        Lock->>Session: unlock(person)
    else Wrong
        Lock-->>User: Tries left, or a waiting time
    end
```

More detail: [Start-up and unlock](03-workflows.md#2-start-up-and-unlock)

### Editing and autosave

```mermaid
sequenceDiagram
    actor User
    participant Record as RecordScreen
    participant Calc as calc and icu
    participant Store
    participant Backup as AutoBackup

    User->>Record: Change a value
    Record->>Record: Keep an undo step (up to 40)
    Record->>Calc: recalc()
    Calc-->>Record: New scores and warnings
    Note over Record: Wait 0.6 s for typing to pause
    Record->>Store: save()
    Store->>Store: Recalculate, encrypt, write
    Store->>Store: Add audit entry
    Store->>Backup: Data changed
    Note over Backup: Wait 20 s, then back up
```

More detail: [Editing and autosave](03-workflows.md#4-editing-and-autosave)

### Importing values

**A machine may suggest a value, but a person decides.** All import routes end at the same review screen.

```mermaid
flowchart TB
    S["Scan a printed form"] --> OCR["Text recognition<br/>on the tablet"]
    OCR --> SP["ScanParser<br/>known labels only"]
    C["Paste or share<br/>an AI reply"] --> IP["ImportParser<br/>JSON to field values"]
    CM["Capture module"] --> H["CaptureHandoff"]
    SP --> R["Import review"]
    IP --> R
    H --> R
    R --> D{"Compared with<br/>the record"}
    D -->|New| N["Added"]
    D -->|Different| X["User picks which to keep"]
    D -->|Same| K["No change"]
    N --> AM["Marked amber:<br/>to be checked"]
    X --> AM
    AM --> CO["User confirms<br/>against the file"]
```

More detail: [Importing values](03-workflows.md#5-importing-values)

### Capturing a paper file

```mermaid
stateDiagram-v2
    [*] --> Added: Scanner, camera, photos or PDF
    Added --> Checked: Encrypted, then quality checked
    Checked --> Waiting: User taps Read
    Waiting --> Reading: ICU pages go first
    Reading --> Read: Values returned
    Reading --> Failed: Offline, busy or not set up
    Failed --> Waiting: Retry
    Read --> Confirmed: Doctor checks the values
    Confirmed --> Handoff: Import review
    Handoff --> [*]: Photos deleted by default
```

> [!IMPORTANT]
> No AI reader is connected yet, so tapping **Read** reports that a reader is not set up. The steps after it are built and
> tested with sample results.

More detail: [Capturing a paper file](03-workflows.md#6-capturing-a-paper-file)

### Backup and restore

```mermaid
flowchart TB
    subgraph backup["Backup"]
        direction LR
        A["Records, team,<br/>groups, audit log"] --> C["Compress"] --> D["Encrypt with the<br/>backup password"]
    end
    subgraph restore["Restore"]
        direction LR
        F["Decrypt<br/>and verify"] --> G["Merge: newer<br/>record wins"] --> H["Records on<br/>this tablet"]
    end
    backup --> E[("One file chosen<br/>by the user")] --> restore
```

More detail: [Backup and restore](03-workflows.md#7-backup-and-restore)

### Research

```mermaid
flowchart LR
    A["All visible<br/>records"] --> B["Filter into<br/>a group"]
    B --> Q["Check quality"]
    B --> T["Analyse"]
    T --> T1["Describe"]
    T --> T2["Compare groups"]
    T --> T3["Outcome rates"]
    T --> T4["Yearly trends"]
    T --> T5["Observed vs<br/>expected deaths"]
    T1 & T2 & T3 & T4 & T5 --> X["Export or copy"]
```

More detail: [Research](03-workflows.md#9-research)

## Part 3: Reliability

### Handling errors

```mermaid
flowchart TB
    E["Something goes wrong"] --> Q{"What kind?"}
    Q -->|"Unusual value"| W["Warn beside the field<br/>and still save it"]
    Q -->|"Unreadable input"| L["Leave it out and<br/>list it for the user"]
    Q -->|"Temporary fault"| R["Keep the data and<br/>offer or schedule a retry"]
    Q -->|"Feature cannot start"| F["Switch off that feature<br/>and offer another way"]
    Q -->|"Database cannot open"| S["Stop and show the error;<br/>records are left unchanged"]
```

More detail: [Error handling plan](06-error-handling.md)

### Testing and release

The suite has 253 tests. They run on every push that changes the app.

```mermaid
flowchart TB
    A["Push to GitHub"] --> B["Create Android project<br/>and apply overrides"]
    B --> C["Analyse"] --> D["Run all tests"] --> E["Build signed APK"]
    E --> F{"Branch?"}
    F -->|main| G["Publish a<br/>GitHub Release"]
    F -->|other| H["Keep the APK<br/>for 7 days"]
    C & D & E -. "failure on main" .-> I["Open an issue<br/>with the log"]
```

More detail: [Testing and release](07-testing-and-release.md)

## Four files that show the design

| File | What it demonstrates |
| --- | --- |
| [`calc/scores.dart`](../app/lib/calc/scores.dart) | Medical formulas as plain functions, with no user interface code |
| [`data/store.dart`](../app/lib/data/store.dart) | One class owns the encrypted database, users and audit log |
| [`capture/capture_module.dart`](../app/lib/capture/capture_module.dart) | A large feature isolated behind a single entry point |
| [`test/stats_reference_test.dart`](../app/test/stats_reference_test.dart) | The app's statistics checked against SciPy |

## Medical terms used here

| Term | Meaning |
| --- | --- |
| MR number | The hospital's medical record number for a patient |
| CABG | Coronary artery bypass grafting (bypass surgery) |
| EuroSCORE II | Predicted risk of dying in hospital after heart surgery, in % |
| SYNTAX score | How complex a patient's coronary artery disease is |
| BMI, BSA | Body mass index and body surface area |
| INR, TTR | A blood-clotting measurement, and the share of time it stayed in the target range |
| VIS | Vasoactive-inotropic score: how much drug support the heart needs |
| AKI, KDIGO | Acute kidney injury, and the standard used to grade it |
| Cohort | A group of patients studied together |
