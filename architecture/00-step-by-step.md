# Step by step: from opening the app to the backup file

[Index](README.md) · [Next: System overview →](01-system-overview.md)

This page follows the data through CardioReg in order, from step 1 to step 16. Each step ends with a **source**: a link to
the exact lines of code that do the work, so every statement here can be checked.

## The short version

1. A person **unlocks** the app and **enters** values.
2. The app **calculates** the scores and **saves** everything in an encrypted database inside the tablet.
3. The screens **read** the records back from that database.
4. The app **copies** the database into one encrypted **backup file** in a place the user chose.
5. If the tablet is lost, a new tablet **restores** the records from that file.

## Is there a server?

**No. CardioReg has no server, neither online nor local.** Many apps keep their data on another computer and ask for it
over a network. CardioReg does not need one, because the database is a file inside the tablet and the app opens it directly.

| In an app with a server | In CardioReg |
| --- | --- |
| Data is stored on another computer | Data is stored in `cardioreg.db`, inside the tablet |
| The app sends requests over a network | The app calls its own `Store` class |
| No connection can mean no data | It works with no internet |
| The server keeps the backups | The user's own backup file keeps the copy |

If the user chooses Google Drive for the backup file, the Google Drive app uploads it. CardioReg only writes the file.

## The whole path

The numbers match the steps below.

```mermaid
flowchart TB
    subgraph A["A. Open"]
        direction LR
        S1["<b>Step 1</b><br/>App starts"] --> S2["<b>Step 2</b><br/>Database opens"] --> S3["<b>Step 3</b><br/>PIN is checked"]
    end
    subgraph B["B. Enter"]
        direction LR
        S4["<b>Step 4</b><br/>Find or create<br/>the patient"] --> S5["<b>Step 5</b><br/>Values come in"] --> S6["<b>Step 6</b><br/>A person<br/>reviews imports"]
    end
    subgraph C["C. Save"]
        direction LR
        S7["<b>Step 7</b><br/>Scores are<br/>calculated"] --> S8["<b>Step 8</b><br/>Autosave starts"] --> S9[("<b>Step 9</b><br/>Record is written<br/>to the database")] --> S10["<b>Step 10</b><br/>Change is logged"]
    end
    subgraph D["D. Use"]
        S11["<b>Step 11</b><br/>Screens read the records back"]
    end
    subgraph E["E. Back up"]
        direction LR
        S12["<b>Step 12</b><br/>Wait 20 s"] --> S13["<b>Step 13</b><br/>Copy, compress<br/>and encrypt"] --> S14[("<b>Step 14</b><br/>Write the<br/>backup file")]
    end
    subgraph F["F. Restore"]
        direction LR
        S15["<b>Step 15</b><br/>Open the<br/>backup file"] --> S16["<b>Step 16</b><br/>Merge into<br/>the database"]
    end
    A --> B --> C
    C --> D
    C --> E --> F
```

The steps use one example: **a creatinine result of 1.4 mg/dL** for a made-up patient with MR number `TEST-001`.

## A. Open the app

### Step 1. The app starts

| Who | Data moves |
| --- | --- |
| App | `fields.json` → memory |

The app loads the definitions of all 233 fields, opens the database, prepares automatic backup and applies the screenshot
setting. If any of this fails, it shows an error page and does not open the records.

**Source [1]:** [`main.dart` main()](../app/lib/main.dart#L21)

### Step 2. The encrypted database opens

| Who | Data moves |
| --- | --- |
| App and Android | Key in secure storage → database |

The database file is unreadable without its key. On the very first start, the app creates a random 256-bit key and puts it
in storage protected by the Android Keystore. On later starts, it reads the same key and opens `cardioreg.db`.

**Source [2]:** [`store.dart` open()](../app/lib/data/store.dart#L48)

### Step 3. The person unlocks the app

| Who | Data moves |
| --- | --- |
| User | PIN → compared with the saved hash |

The user chooses their name and enters a 6-digit PIN. The app never stores the PIN itself. It scrambles what was typed and
compares the result with the scrambled version in the database. If they match, the unlock is written to the audit log and
the patient list opens. A fingerprint can be used instead.

**Source [3]:** [`unlock_model.dart` PIN entry](../app/lib/features/unlock/unlock_model.dart) · [`store.dart` checkPin()](../app/lib/data/store.dart#L256) · [`unlock_model.dart` unlock and log](../app/lib/features/unlock/unlock_model.dart)

## B. Enter the data

### Step 4. The patient is found or created

| Who | Data moves |
| --- | --- |
| User | MR number → database search |

The user types `TEST-001`. The app searches for it first, so the same patient is not entered twice by accident. If it is
new, the app creates a record with its own unique ID.

**Source [4]:** [`store.dart` byMrn()](../app/lib/data/store.dart#L148) · [`store.dart` create()](../app/lib/data/store.dart#L156)

### Step 5. Values come in

| Who | Data moves |
| --- | --- |
| User | Form, scan or AI reply → memory |

There are two ways in:

- **Typing:** the user enters `1.4` in the creatinine box. Go to step 7.
- **Importing:** the user scans a printed form or pastes an AI reply. A parser turns the text into values. Go to step 6.

At this point the value is only in memory. It is not saved yet.

**Source [5]:** [`record_model.dart` set()](../app/lib/features/record/record_model.dart#L120) · [`import_parser.dart` parse()](../app/lib/data/import_parser.dart#L128) · [`scan_parser.dart` parse()](../app/lib/data/scan_parser.dart#L56)

### Step 6. A person reviews imported values

| Who | Data moves |
| --- | --- |
| User | Imported values → record, marked "to check" |

The review screen compares each imported value with the record. New values are added. Where the two differ, the user picks
which one to keep. Values that nobody has confirmed yet are marked amber, and stay amber until someone checks them against
the paper file.

**Source [6]:** [`import_model.dart` apply()](../app/lib/features/import_review/import_model.dart#L161)

## C. Save to the database

### Step 7. Scores are calculated

| Who | Data moves |
| --- | --- |
| App | Values in memory → scores in memory |

Creatinine changes the kidney result (creatinine clearance), and that changes the EuroSCORE II risk. The app therefore
calculates them in that order. If a needed value is missing, the score is removed instead of guessed.

**Source [7]:** [`scores.dart` recalc()](../app/lib/calc/scores.dart#L159-L168)

### Step 8. Autosave starts

| Who | Data moves |
| --- | --- |
| App | No movement yet |

The app waits until typing has paused for 0.6 seconds, then saves. There is no Save button. If saving fails, the screen
shows "Not saved — tap to retry" and the values stay on screen.

Imported values skip this wait: they are saved as soon as the user accepts them in step 6.

**Source [8]:** [`record_model.dart` _save()](../app/lib/features/record/record_model.dart#L188)

### Step 9. The record is written to the database

| Who | Data moves |
| --- | --- |
| App | **Memory → database** |

This is where the data moves into permanent storage. The scores are calculated once more, then the whole record is written
as one row in the `cases` table. SQLCipher encrypts it on its way to the file.

**Source [9]:** [`store.dart` save()](../app/lib/data/store.dart#L163)

### Step 10. The change is logged

| Who | Data moves |
| --- | --- |
| App | Who, when and which field → audit log |

The app adds a line to the `audit` table: this person edited `creatinine` on this record at this time. It stores the field's
name, not its value. An import is logged as one line with the number of values added. The app then announces that data has changed, which starts step 12.

**Source [10]:** [`store.dart` edit entry](../app/lib/data/store.dart) · [`store.dart` log()](../app/lib/data/store.dart#L322)

## D. Use the data

### Step 11. Screens read the records back

| Who | Data moves |
| --- | --- |
| App | **Database → screen** |

The patient list, follow-ups, research and exports all read from the same database. Each person sees only the records
their role allows. For example, a registrar sees only their own cases.

If the user exports, the app creates an Excel, CSV or PDF file. **Exports are not encrypted**, unlike backups.

**Source [11]:** [`store.dart` cases()](../app/lib/data/store.dart#L137) · [`person.dart` canSee()](../app/lib/domain/person.dart#L11)

## E. Back up to the user's storage

The user sets this up once in **Settings › Backup & restore**: they choose a backup password and a place for the file, such
as Google Drive or the tablet's own storage. After that, steps 12 to 14 run without any action.

### Step 12. The app waits for a quiet moment

| Who | Data moves |
| --- | --- |
| App | No movement yet |

After a change, the app waits 20 seconds. Each new change restarts the wait, so the app does not back up after every
keystroke. It also starts a backup when the user leaves the app.

**Source [12]:** [`auto_backup.dart` markDirty()](../app/lib/data/auto_backup.dart#L41) · [`main.dart` leaving the app](../app/lib/main.dart)

### Step 13. The database is copied and encrypted

| Who | Data moves |
| --- | --- |
| App | **Database → encrypted copy in memory** |

The app reads all records, the team, the saved groups and the latest 5,000 audit entries. It compresses them, then encrypts
them with a key made from the backup password. Without that password, nobody can open the file.

Photos in the capture module are temporary and are not included.

**Source [13]:** [`store.dart` snapshot()](../app/lib/data/store.dart#L271) · [`backup_codec.dart` encode()](../app/lib/data/backup_codec.dart#L34-L39)

### Step 14. The backup file is written

| Who | Data moves |
| --- | --- |
| App and Android | **Encrypted copy → user's storage** |

Android writes the result to the place the user chose and replaces the old content of the same file. If this fails, for
example because the location is no longer available, the app shows the problem and tries again after the next change.

**Source [14]:** [`auto_backup.dart` run()](../app/lib/data/auto_backup.dart#L78) · [`MainActivity.kt` write](../app/android_overrides/MainActivity.kt#L96-L104)

## F. Restore on a new tablet

These steps run only when someone needs them, for example after a tablet is lost or replaced.

### Step 15. The backup file is opened

| Who | Data moves |
| --- | --- |
| User | **User's storage → memory** |

The user picks the file and enters the backup password. A wrong password or a damaged file is refused, and nothing on the
tablet changes. Otherwise the app says how many records it can bring back and asks before continuing.

**Source [15]:** [`backup_model.dart` bringBack()](../app/lib/features/backup/backup_model.dart) · [`backup_codec.dart` decode()](../app/lib/data/backup_codec.dart#L42-L58)

### Step 16. Records are merged into the database

| Who | Data moves |
| --- | --- |
| App | **Memory → database** |

The app compares each record by its ID and adds it if it is missing or if the backup's copy is newer. Nothing on the tablet
is deleted. The records, including the creatinine of 1.4, are now back, and the path continues from step 3.

**Source [16]:** [`store.dart` merge()](../app/lib/data/store.dart#L283)

## Where the data is at each moment

| Steps | Where the creatinine value is | Encrypted? |
| --- | --- | :---: |
| 5 to 8 | In the tablet's memory, on screen | No, it is in use |
| 9 to 10 | In `cardioreg.db`, inside the tablet | Yes |
| 11 | Read from the database onto the screen | No, it is in use |
| 13 to 14 | In the backup file, where the user chose to keep it | Yes |
| 15 to 16 | Read from the backup file, then in the new tablet's database | Yes, once saved |

## What if a step fails?

| Step | What the user sees | Is data lost? |
| --- | --- | --- |
| 2. Open the database | An error page | No, the records are left unchanged |
| 3. Wrong PIN | Tries left, then a waiting time | No |
| 9. Save | "Not saved — tap to retry" | Not while the record stays open |
| 14. Write the backup | A backup error message | No, the records are still in the tablet |
| 15. Wrong password or damaged file | A clear refusal | No, nothing is changed |

The full list is in the [error handling plan](06-error-handling.md).

---

Line numbers match version 2.10.0. [Next: System overview →](01-system-overview.md)
