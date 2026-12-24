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
    A["<b>Step 1</b><br/>Paper file<br/>or typing"] --> B["<b>Step 2</b><br/>Review<br/>by a person"]
    B --> C[("<b>Step 3</b><br/>Encrypted<br/>registry")]
    C --> D["<b>Step 4</b><br/>Scores and<br/>data checks"]
    D --> E["<b>Step 5</b><br/>Follow-ups"]
    D --> F["<b>Step 5</b><br/>Research<br/>statistics"]
    D --> G["<b>Step 5</b><br/>PDF, Excel<br/>and CSV"]
```

**Sources**

- **[Step 1]** [`record_model.dart` set()](../app/lib/features/record/record_model.dart#L120) · [`import_parser.dart` parse()](../app/lib/data/import_parser.dart#L128)
- **[Step 2]** [`import_model.dart` _compare()](../app/lib/features/import_review/import_model.dart#L116) · [`import_model.dart` apply()](../app/lib/features/import_review/import_model.dart#L161)
- **[Step 3]** [`store.dart` save()](../app/lib/data/store.dart#L163)
- **[Step 4]** [`scores.dart` recalc()](../app/lib/calc/scores.dart#L159-L168)
- **[Step 5]** [`follow_up.dart` nextFollowup()](../app/lib/domain/follow_up.dart#L13) · [`analysis.dart`](../app/lib/data/analysis.dart) · [`exports_model.dart`](../app/lib/features/exports/exports_model.dart)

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
| 9 | [Layers, rules and the move checklist](09-layers-and-checklist.md) | Which part may use which, and what must every screen keep doing? |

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

More detail: [Capture module](02-project-structure.md#the-capture-module)

### Data storage

Captured pages and permanent records live in separate encrypted databases. A person stands between them.

```mermaid
flowchart LR
    B[("<b>Step 1</b><br/>capture.db and page vault<br/><b>temporary</b><br/><br/>sessions, pages, sections,<br/>settings, encrypted photos")]
    R["<b>Step 2</b><br/>Import review<br/>by a person"]
    A[("<b>Step 3</b><br/>cardioreg.db<br/><b>permanent</b><br/><br/>cases, people,<br/>cohorts, audit")]
    B -- "values" --> R -- "accepted values" --> A
```

**Sources**

- **[Step 1]** [`capture_controller.dart` addPages()](../app/lib/capture/session/capture_controller.dart#L129-L164) · [`page_vault.dart` put()](../app/lib/capture/store/page_vault.dart#L45)
- **[Step 2]** [`import_model.dart` _compare()](../app/lib/features/import_review/import_model.dart#L116)
- **[Step 3]** [`import_model.dart` apply()](../app/lib/features/import_review/import_model.dart#L161) · [`store.dart` save()](../app/lib/data/store.dart#L163)

More detail: [Tables and fields](04-data-model.md)

### Security

```mermaid
flowchart TB
    A["<b>Layer 1</b><br/>Access<br/>6-digit PIN, optional fingerprint,<br/>increasing wait after wrong PINs, auto-lock"]
    A --> B["<b>Layer 2</b><br/>Permissions<br/>consultant, registrar, data entry"]
    B --> C["<b>Layer 3</b><br/>Storage<br/>SQLCipher database, AES-256-GCM photos"]
    C --> D["<b>Layer 4</b><br/>Keys<br/>random, held in Android Keystore storage"]
    D --> E["<b>Layer 5</b><br/>Leaving the tablet<br/>only when a user chooses it"]
```

**Sources**

- **[Layer 1]** [`store.dart` checkPin()](../app/lib/data/store.dart#L256) · [`unlock_model.dart` _open()](../app/lib/features/unlock/unlock_model.dart)
- **[Layer 2]** [`person.dart` canSee()](../app/lib/domain/person.dart#L11)
- **[Layer 3]** [`store.dart` open()](../app/lib/data/store.dart#L48) · [`page_vault.dart` put()](../app/lib/capture/store/page_vault.dart#L45)
- **[Layer 4]** [`store.dart` open()](../app/lib/data/store.dart#L48)
- **[Layer 5]** [`auto_backup.dart` run()](../app/lib/data/auto_backup.dart#L78) · [`exports_model.dart`](../app/lib/features/exports/exports_model.dart)

More detail: [Security and privacy](05-security-and-privacy.md)

## Part 2: Workflows

### Whole journey

For the same path in numbered steps, see [Step by step](00-step-by-step.md).

```mermaid
flowchart TB
    U["<b>Step 1</b><br/>Unlock with PIN<br/>or fingerprint"] --> P["<b>Step 2</b><br/>Patient list"]
    P --> N["<b>Step 3</b><br/>New patient"]
    P --> O["<b>Step 3</b><br/>Open a record"]
    N --> E{"<b>Step 4</b><br/>How to fill it?"}
    E -->|Type| REC["<b>Step 6</b><br/>Patient record"]
    E -->|Scan or import| RV["<b>Step 5</b><br/>Import review"]
    E -->|Add file| CAP["<b>Step 5</b><br/>Capture module"]
    CAP -. "needs a reader,<br/>not connected yet" .-> RV
    RV --> REC
    O --> REC
    REC --> SC["<b>Step 7</b><br/>Scores and warnings<br/>update live"]
    SC --> SAVE[("<b>Step 8</b><br/>Encrypted database")]
    SAVE --> BK["<b>Step 9</b><br/>Automatic backup"]
    SAVE --> FU["<b>Step 9</b><br/>Follow-ups"]
    SAVE --> EX["<b>Step 9</b><br/>Explore, analyse,<br/>export"]
```

Boxes with the same number are alternatives, or happen side by side.

**Sources**

- **[Step 1]** [`store.dart` checkPin()](../app/lib/data/store.dart#L256) · [`unlock_model.dart` _open()](../app/lib/features/unlock/unlock_model.dart)
- **[Step 2]** [`store.dart` cases()](../app/lib/data/store.dart#L137)
- **[Step 3]** [`store.dart` create()](../app/lib/data/store.dart#L156)
- **[Steps 4 and 5]** [`record_model.dart` set()](../app/lib/features/record/record_model.dart#L120) · [`import_parser.dart` parse()](../app/lib/data/import_parser.dart#L128) · [`import_model.dart` _compare()](../app/lib/features/import_review/import_model.dart#L116)
- **[Step 6]** [`import_model.dart` apply()](../app/lib/features/import_review/import_model.dart#L161)
- **[Step 7]** [`scores.dart` recalc()](../app/lib/calc/scores.dart#L159-L168)
- **[Step 8]** [`store.dart` save()](../app/lib/data/store.dart#L163)
- **[Step 9]** [`auto_backup.dart` run()](../app/lib/data/auto_backup.dart#L78) · [`follow_up.dart` nextFollowup()](../app/lib/domain/follow_up.dart#L13) · [`exports_model.dart`](../app/lib/features/exports/exports_model.dart)

More detail: [All nine workflows](03-workflows.md)

### Start-up and unlock

```mermaid
sequenceDiagram
    autonumber
    actor User
    participant Main as main.dart
    participant Store
    participant Keys as Android Keystore storage
    participant Lock as UnlockScreen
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

**Sources**

- **[Steps 1, 2 and 6]** [`main.dart` main()](../app/lib/main.dart#L21)
- **[Steps 3 to 5]** [`store.dart` open()](../app/lib/data/store.dart#L48)
- **[Steps 7 and 8]** [`store.dart` checkPin()](../app/lib/data/store.dart#L256)
- **[Steps 9 and 10]** [`unlock_model.dart` _open()](../app/lib/features/unlock/unlock_model.dart)
- **[Step 11]** [`unlock_model.dart` wrong PIN](../app/lib/features/unlock/unlock_model.dart)

More detail: [Start-up and unlock](03-workflows.md#2-start-up-and-unlock)

### Editing and autosave

```mermaid
sequenceDiagram
    autonumber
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

**Sources**

- **[Steps 1 to 3]** [`record_model.dart` set()](../app/lib/features/record/record_model.dart#L120)
- **[Step 4]** [`scores.dart` recalc()](../app/lib/calc/scores.dart#L159-L168)
- **[Step 5]** [`record_model.dart` _save()](../app/lib/features/record/record_model.dart#L188)
- **[Step 6]** [`store.dart` save()](../app/lib/data/store.dart#L163)
- **[Step 7]** [`store.dart` log()](../app/lib/data/store.dart#L322)
- **[Step 8]** [`auto_backup.dart` markDirty()](../app/lib/data/auto_backup.dart#L41)

More detail: [Editing and autosave](03-workflows.md#4-editing-and-autosave)

### Importing values

**A machine may suggest a value, but a person decides.** All import routes end at the same review screen.

```mermaid
flowchart TB
    S["<b>Step 1</b><br/>Scan a printed form"] --> OCR["<b>Step 2</b><br/>Text recognition<br/>on the tablet"]
    OCR --> SP["<b>Step 3</b><br/>ScanParser<br/>known labels only"]
    C["<b>Step 1</b><br/>Paste or share<br/>an AI reply"] --> IP["<b>Step 3</b><br/>ImportParser<br/>JSON to field values"]
    CM["<b>Step 1</b><br/>Capture module"] --> H["<b>Step 3</b><br/>CaptureHandoff"]
    SP --> R["<b>Step 4</b><br/>Import review"]
    IP --> R
    H --> R
    R --> D{"<b>Step 5</b><br/>Compared with<br/>the record"}
    D -->|New| N["<b>Step 6</b><br/>Added"]
    D -->|Different| X["<b>Step 6</b><br/>User picks which to keep"]
    D -->|Same| K["<b>Step 6</b><br/>No change"]
    N --> AM["<b>Step 7</b><br/>Marked amber:<br/>to be checked"]
    X --> AM
    AM --> CO["<b>Step 8</b><br/>User confirms<br/>against the file"]
```

Boxes with the same number are alternatives, or happen side by side. A pasted reply is already text, so it skips step 2.

**Sources**

- **[Steps 1 and 2]** [`scan.dart`](../app/lib/screens/scan.dart)
- **[Step 3]** [`scan_parser.dart` parse()](../app/lib/data/scan_parser.dart#L56) · [`import_parser.dart` parse()](../app/lib/data/import_parser.dart#L128) · [`capture_controller.dart` handoff()](../app/lib/capture/session/capture_controller.dart#L617)
- **[Steps 4 and 5]** [`import_model.dart` _compare()](../app/lib/features/import_review/import_model.dart#L116)
- **[Steps 6 and 7]** [`import_model.dart` apply()](../app/lib/features/import_review/import_model.dart#L161)
- **[Step 8]** [`record_model.dart` confirm()](../app/lib/features/record/record_model.dart#L141)

More detail: [Importing values](03-workflows.md#5-importing-values)

### Capturing a paper file

```mermaid
stateDiagram-v2
    [*] --> Added: Step 1 - Scanner, camera, photos or PDF
    Added --> Checked: Step 2 - Encrypted, then quality checked
    Checked --> Waiting: Step 3 - User taps Read
    Waiting --> Reading: Step 4 - ICU pages go first
    Reading --> Read: Step 5 - Values returned
    Reading --> Failed: Step 5 - Offline, busy or not set up
    Failed --> Waiting: Retry
    Read --> Confirmed: Step 6 - Doctor checks the values
    Confirmed --> Handoff: Step 7 - Import review
    Handoff --> [*]: Step 8 - Photos deleted by default
```

Step 5 has two possible results: the values are returned, or the read fails and can be retried.

**Sources**

- **[Step 1]** [`capture_controller.dart` addPages()](../app/lib/capture/session/capture_controller.dart#L129-L164)
- **[Step 2]** [`page_vault.dart` put()](../app/lib/capture/store/page_vault.dart#L45) · [`capture_controller.dart` _work()](../app/lib/capture/session/capture_controller.dart#L232-L269)
- **[Step 3]** [`capture_controller.dart` read()](../app/lib/capture/session/capture_controller.dart#L494-L500)
- **[Step 4]** [`read_queue.dart` _pump()](../app/lib/capture/reading/read_queue.dart#L94)
- **[Step 5]** [`read_queue.dart` _readOne()](../app/lib/capture/reading/read_queue.dart#L112)
- **[Step 6]** [`capture_controller.dart` confirm()](../app/lib/capture/session/capture_controller.dart#L604)
- **[Step 7]** [`capture_controller.dart` handoff()](../app/lib/capture/session/capture_controller.dart#L617)
- **[Step 8]** [`capture_controller.dart` finishAfterReview()](../app/lib/capture/session/capture_controller.dart#L681)

> [!IMPORTANT]
> No AI reader is connected yet, so tapping **Read** reports that a reader is not set up. The steps after it are built and
> tested with sample results.

More detail: [Capturing a paper file](03-workflows.md#6-capturing-a-paper-file)

### Backup and restore

```mermaid
flowchart TB
    subgraph backup["Backup"]
        direction LR
        A["<b>Step 1</b><br/>Records, team,<br/>groups, audit log"] --> C["<b>Step 2</b><br/>Compress"] --> D["<b>Step 3</b><br/>Encrypt with the<br/>backup password"]
    end
    subgraph restore["Restore"]
        direction LR
        F["<b>Step 5</b><br/>Decrypt<br/>and verify"] --> G["<b>Step 6</b><br/>Merge: newer<br/>record wins"] --> H["<b>Step 7</b><br/>Records on<br/>this tablet"]
    end
    backup --> E[("<b>Step 4</b><br/>One file chosen<br/>by the user")] --> restore
```

**Sources**

- **[Step 1]** [`store.dart` snapshot()](../app/lib/data/store.dart#L271)
- **[Step 2]** [`backup_codec.dart` compression](../app/lib/data/backup_codec.dart#L37)
- **[Step 3]** [`backup_codec.dart` encode()](../app/lib/data/backup_codec.dart#L34-L39)
- **[Step 4]** [`auto_backup.dart` run()](../app/lib/data/auto_backup.dart#L78) · [`MainActivity.kt` write](../app/android_overrides/MainActivity.kt#L96-L104)
- **[Step 5]** [`backup_model.dart` bringBack()](../app/lib/features/backup/backup_model.dart) · [`backup_codec.dart` decode()](../app/lib/data/backup_codec.dart#L42-L58)
- **[Steps 6 and 7]** [`store.dart` merge()](../app/lib/data/store.dart#L283)

More detail: [Backup and restore](03-workflows.md#7-backup-and-restore)

### Research

```mermaid
flowchart LR
    A["<b>Step 1</b><br/>All visible<br/>records"] --> B["<b>Step 2</b><br/>Filter into<br/>a group"]
    B --> Q["<b>Step 3</b><br/>Check quality"]
    B --> T["<b>Step 3</b><br/>Analyse"]
    T --> T1["<b>Step 4</b><br/>Describe"]
    T --> T2["<b>Step 4</b><br/>Compare groups"]
    T --> T3["<b>Step 4</b><br/>Outcome rates"]
    T --> T4["<b>Step 4</b><br/>Yearly trends"]
    T --> T5["<b>Step 4</b><br/>Observed vs<br/>expected deaths"]
    T1 & T2 & T3 & T4 & T5 --> X["<b>Step 5</b><br/>Export or copy"]
```

Boxes with the same number are alternatives, or happen side by side.

**Sources**

- **[Step 1]** [`store.dart` cases()](../app/lib/data/store.dart#L137)
- **[Step 2]** [`filters.dart`](../app/lib/data/filters.dart)
- **[Step 3]** [`quality_view.dart`](../app/lib/features/explore/quality_view.dart) · [`analysis.dart`](../app/lib/data/analysis.dart)
- **[Step 4]** [`analysis.dart`](../app/lib/data/analysis.dart) · [`stats.dart`](../app/lib/data/stats.dart)
- **[Step 5]** [`exports_model.dart`](../app/lib/features/exports/exports_model.dart) · [`explore_model.dart`](../app/lib/features/explore/explore_model.dart)

More detail: [Research](03-workflows.md#9-research)

## Part 3: Reliability

### Handling errors

```mermaid
flowchart TB
    E["<b>Step 1</b><br/>Something goes wrong"] --> Q{"<b>Step 2</b><br/>What kind?"}
    Q -->|"Unusual value"| W["<b>Step 3</b><br/>Warn beside the field<br/>and still save it"]
    Q -->|"Unreadable input"| L["<b>Step 3</b><br/>Leave it out and<br/>list it for the user"]
    Q -->|"Temporary fault"| R["<b>Step 3</b><br/>Keep the data and<br/>offer or schedule a retry"]
    Q -->|"Feature cannot start"| F["<b>Step 3</b><br/>Switch off that feature<br/>and offer another way"]
    Q -->|"Database cannot open"| S["<b>Step 3</b><br/>Stop and show the error;<br/>records are left unchanged"]
```

Only one of the step 3 boxes happens, depending on the kind of error.

**Sources**

- **[Step 3, unusual value]** [`checks.dart`](../app/lib/data/checks.dart)
- **[Step 3, unreadable input]** [`import_parser.dart` parse()](../app/lib/data/import_parser.dart#L128)
- **[Step 3, temporary fault]** [`record_model.dart` _save()](../app/lib/features/record/record_model.dart#L188) · [`auto_backup.dart` run()](../app/lib/data/auto_backup.dart#L78)
- **[Step 3, feature cannot start]** [`capture_module.dart` open()](../app/lib/capture/capture_module.dart#L71)
- **[Step 3, database cannot open]** [`main.dart` main()](../app/lib/main.dart#L21)

More detail: [Error handling plan](06-error-handling.md)

### Testing and release

The suite has 253 tests. They run on every push that changes the app.

```mermaid
flowchart TB
    A["<b>Step 1</b><br/>Push to GitHub"] --> B["<b>Step 2</b><br/>Create Android project<br/>and apply overrides"]
    B --> C["<b>Step 3</b><br/>Analyse"] --> D["<b>Step 4</b><br/>Run all tests"] --> E["<b>Step 5</b><br/>Build signed APK"]
    E --> F{"<b>Step 6</b><br/>Branch?"}
    F -->|main| G["<b>Step 7</b><br/>Publish a<br/>GitHub Release"]
    F -->|other| H["<b>Step 7</b><br/>Keep the APK<br/>for 7 days"]
    C & D & E -. "failure on main" .-> I["Open an issue<br/>with the log"]
```

**Sources**

- **[Steps 1 to 7]** [`build-app.yml`](../.github/workflows/build-app.yml)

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
