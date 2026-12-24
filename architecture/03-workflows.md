# 3. Workflows

[← Project structure](02-project-structure.md) · [Index](README.md) · [Next: Data model →](04-data-model.md)

1. [Whole journey](#1-whole-journey)
2. [Start-up and unlock](#2-start-up-and-unlock)
3. [Adding a patient](#3-adding-a-patient)
4. [Editing and autosave](#4-editing-and-autosave)
5. [Importing values](#5-importing-values)
6. [Capturing a paper file](#6-capturing-a-paper-file)
7. [Backup and restore](#7-backup-and-restore)
8. [Follow-ups](#8-follow-ups)
9. [Research](#9-research)

## 1. Whole journey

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

## 2. Start-up and unlock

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

The session locks after two minutes without a touch, or when the app returns after more than two minutes in the
background.

## 3. Adding a patient

1. The user enters the **MR number**. The app looks for it straight away.
2. If the patient exists, the user opens the record or adds **another operation**, which copies the personal details.
3. If another surgeon registered the number and this user may not see the record, the app says so without showing it.
4. The user picks a **procedure**. Sections that do not apply are hidden, but any data in them is kept.
5. The user types the values, scans a printed form, imports an AI reply or adds the paper file.

## 4. Editing and autosave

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

Scores are calculated in dependency order. For example, creatinine clearance comes before EuroSCORE II, which uses it.
ICU results are calculated last, and they never replace a value that someone typed.

### Record status

The status is worked out from the data each time, so it cannot become out of date. The first match wins.

```mermaid
flowchart TB
    A{"<b>Check 1</b><br/>Any unconfirmed<br/>values?"} -->|Yes| B["Needs checking"]
    A -->|No| C{"<b>Check 2</b><br/>Surgery date<br/>recorded?"}
    C -->|No| D["Draft"]
    C -->|Yes| E{"<b>Check 3</b><br/>Follow-up<br/>due?"}
    E -->|Yes| F["Follow-up due"]
    E -->|No| G{"<b>Check 4</b><br/>Discharge status<br/>recorded?"}
    G -->|Yes| H["Complete"]
    G -->|No| I["In progress"]
```

**Sources**

- **[Checks 1 to 4]** [`case_record.dart` status](../app/lib/domain/case_record.dart#L48)

## 5. Importing values

All import routes end at the same review screen. This is the most important safety rule in the app: **a machine may
suggest a value, but a person decides.**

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

For handwritten files, the user copies prepared instructions from Settings into their own Claude or ChatGPT project,
sends the photos there, and brings the reply back. CardioReg does not send the photos itself.

The parsers accept small differences and stay strict about meaning:

| Input | Result |
| --- | --- |
| `"1.4 mg/dL"` | `1.4` |
| `"≈60"` | Left out and reported |
| `12/11/2026` | 12 November 2026 (day first) |
| `"Mod"` for a choice field | Matched only if exactly one option starts that way |
| Two different values for one label in a scan | Left out and reported |

## 6. Capturing a paper file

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
> **Current status:** adding, checking, cleaning, sorting and storing pages is built. The reading queue and review
> screens are built and tested with sample results. No AI reader is connected yet, so tapping **Read** reports that a
> reader is not set up. See the [roadmap](08-decisions-and-roadmap.md#roadmap).

Unread pages are deleted after 7 days by default (3, 14 or 30 can be chosen), with a reminder the day before.

## 7. Backup and restore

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

- The user picks the location once. The app then overwrites the same file about 20 seconds after changes stop, and
  also when the app goes to the background.
- When an existing file is linked, the app checks it first, so an empty tablet cannot overwrite a good backup.
- A restore adds missing records and updates older ones. It does not delete records from the tablet.

## 8. Follow-ups

For patients discharged alive, reviews fall due at **30 days, 6 months, 1 year, then every year up to 10 years**. A visit
up to 15 days early counts. The schedule stops if a death is recorded. The list is split into overdue, this week and
later, and a patient can be called from it.

## 9. Research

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

A saved group stores its **rules**, not a list of patients, so new patients join automatically. The app picks a suitable
test for each variable:

| Data | Two groups | Three or more groups |
| --- | --- | --- |
| Numbers, 30 or more per group and not skewed | Welch t-test | ANOVA |
| Other numbers | Mann–Whitney | Kruskal–Wallis |
| Categories | Fisher's exact (small 2×2 tables) or chi-square | Chi-square |

It also warns about small groups, and about chance findings when many comparisons are made.
