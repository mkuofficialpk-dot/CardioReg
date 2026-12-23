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

## 2. Start-up and unlock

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

Scores are calculated in dependency order. For example, creatinine clearance comes before EuroSCORE II, which uses it.
ICU results are calculated last, and they never replace a value that someone typed.

### Record status

The status is worked out from the data each time, so it cannot become out of date. The first match wins.

```mermaid
flowchart TB
    A{"Any unconfirmed<br/>values?"} -->|Yes| B["Needs checking"]
    A -->|No| C{"Surgery date<br/>recorded?"}
    C -->|No| D["Draft"]
    C -->|Yes| E{"Follow-up<br/>due?"}
    E -->|Yes| F["Follow-up due"]
    E -->|No| G{"Discharge status<br/>recorded?"}
    G -->|Yes| H["Complete"]
    G -->|No| I["In progress"]
```

## 5. Importing values

All import routes end at the same review screen. This is the most important safety rule in the app: **a machine may
suggest a value, but a person decides.**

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
> **Current status:** adding, checking, cleaning, sorting and storing pages is built. The reading queue and review
> screens are built and tested with sample results. No AI reader is connected yet, so tapping **Read** reports that a
> reader is not set up. See the [roadmap](08-decisions-and-roadmap.md#roadmap).

Unread pages are deleted after 7 days by default (3, 14 or 30 can be chosen), with a reminder the day before.

## 7. Backup and restore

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

A saved group stores its **rules**, not a list of patients, so new patients join automatically. The app picks a suitable
test for each variable:

| Data | Two groups | Three or more groups |
| --- | --- | --- |
| Numbers, 30 or more per group and not skewed | Welch t-test | ANOVA |
| Other numbers | Mann–Whitney | Kruskal–Wallis |
| Categories | Fisher's exact (small 2×2 tables) or chi-square | Chi-square |

It also warns about small groups, and about chance findings when many comparisons are made.
