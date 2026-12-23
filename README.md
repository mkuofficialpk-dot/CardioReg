<p align="center">
  <img src="architecture/assets/banner.svg" alt="CardioReg: cardiac surgery registry for patient records, risk scores and research" width="100%">
</p>

<p align="center">
  <a href="../../actions/workflows/build-app.yml"><img src="../../actions/workflows/build-app.yml/badge.svg" alt="Build status"></a>
  <img src="https://img.shields.io/badge/Flutter-stable-1D4ED8?logo=flutter&logoColor=white" alt="Flutter stable">
  <img src="https://img.shields.io/badge/Platform-Android-16A34A?logo=android&logoColor=white" alt="Platform: Android">
  <img src="https://img.shields.io/badge/Storage-SQLCipher-0F1B2D" alt="Storage: SQLCipher">
</p>

<p align="center">
  <a href="#what-it-does">Features</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#getting-started">Getting started</a> ·
  <a href="architecture/README.md"><b>Full documentation</b></a>
</p>

---

**CardioReg is a Flutter app that turns a cardiac surgeon's paper files into a secure, searchable registry.**
It runs on an Android tablet, works without internet and keeps its records in an encrypted database.

| The problem | What CardioReg does |
| --- | --- |
| Paper files are slow to search and easy to lose | Keeps every operation in one searchable, backed-up record |
| Risk scores are worked out by hand | Calculates them live as values are entered |
| Follow-up visits are missed | Lists who is overdue and who is due this week |
| Research means retyping everything into a spreadsheet | Filters, compares and exports from the same data |
| Patient data is sensitive | Encrypts it and gives each person a PIN and a role |

## What it does

| | Feature | Details |
| :---: | --- | --- |
| 📋 | **Patient records** | 233 fields in 13 sections, with autosave, undo and warnings for unusual values |
| 🫀 | **Risk scores** | EuroSCORE II, SYNTAX, BMI, BSA, creatinine clearance and time in therapeutic range |
| 🏥 | **ICU timeline** | Hourly readings, drug doses, ventilation time, kidney injury stage and fluid balance |
| 📥 | **Import** | On-device scanning of printed forms, or a pasted AI reply; a person confirms every value |
| 📊 | **Research** | Saved patient groups, statistical tests, outcome rates and yearly trends |
| 📤 | **Reports** | Case logs, datasets and patient summaries in Excel, CSV or PDF, with names hidden if needed |
| 📅 | **Follow-ups** | Reviews scheduled from 30 days to 10 years after surgery |
| 🔐 | **Security** | Encrypted storage and backups, PIN or fingerprint, auto-lock and an audit log |

> [!NOTE]
> **In progress:** the capture module can already collect, check, clean and sort photos and PDFs of a patient's file.
> Reading them automatically needs an AI reader, which is not connected yet.

## How it works

```mermaid
flowchart LR
    A["Type, scan<br/>or import"] --> B["Check and<br/>confirm"]
    B --> C["Calculate<br/>scores"]
    C --> D[("Encrypted<br/>database")]
    D --> E["Follow-ups"]
    D --> F["Research"]
    D --> G["Reports"]
    D --> H["Encrypted<br/>backup"]
```

One rule shapes the whole design: **software may suggest a value, but a person decides.** Imported values stay amber until
someone checks them against the file, and anything unclear is reported instead of guessed.

### Step by step

| Step | What happens | Where the data is |
| :---: | --- | --- |
| 1 | The person unlocks the app with a PIN | Encrypted database, inside the tablet |
| 2 | They type values, or import them and review them | Tablet memory |
| 3 | The app calculates the risk scores | Tablet memory |
| 4 | The app saves the record automatically | **Encrypted database** |
| 5 | Screens, research and reports read it back | Screen |
| 6 | The app writes an encrypted copy | **The user's backup file**, such as in Google Drive |
| 7 | A new tablet restores from that file if needed | Encrypted database on the new tablet |

**There is no server.** The database is a file inside the tablet, so the app works without internet.

[**Read all 16 steps in detail**](architecture/00-step-by-step.md), each with a link to the code that does it, or see every
process in [Workflows](architecture/03-workflows.md).

## Architecture

```mermaid
flowchart TB
    UI["Screens and widgets"]
    CAP["Capture module"]
    LOGIC["Medical and research logic<br/>scores, ICU, checks, import, statistics"]
    DATA["Encrypted storage<br/>records, photos, backups"]
    AND["Android<br/>Keystore, scanner, files"]
    UI --> CAP
    UI --> LOGIC
    CAP --> LOGIC
    UI --> DATA
    CAP --> DATA
    DATA --> AND
```

The [architecture folder](architecture/README.md) explains the project in full:

| Document | What it covers |
| --- | --- |
| [**Step by step**](architecture/00-step-by-step.md) | The whole path in 16 numbered steps, with links to the code |
| [1. System overview](architecture/01-system-overview.md) | Goals, layers and technology |
| [2. Project structure](architecture/02-project-structure.md) | Every folder and its purpose |
| [3. Workflows](architecture/03-workflows.md) | How each process works, with diagrams |
| [4. Data model](architecture/04-data-model.md) | Databases, fields and file formats |
| [5. Security and privacy](architecture/05-security-and-privacy.md) | Encryption, roles and known risks |
| [6. Error handling plan](architecture/06-error-handling.md) | What can go wrong and how the app responds |
| [7. Testing and release](architecture/07-testing-and-release.md) | Tests and the build pipeline |
| [8. Decisions and roadmap](architecture/08-decisions-and-roadmap.md) | Trade-offs, limitations and next steps |

## Project structure

```text
CardioReg/
├── app/                  Flutter application
│   ├── lib/
│   │   ├── calc/         Medical formulas
│   │   ├── data/         Storage, rules, import, statistics
│   │   ├── screens/      User interface
│   │   ├── widgets/      Shared components
│   │   └── capture/      Patient file module
│   ├── test/             Automated tests
│   └── assets/           Field definitions and fonts
├── architecture/         Design documentation
├── .github/workflows/    Automatic build and release
├── archive/              Earlier cloud design, for reference
└── tools/                Generators from the earlier design
```

## Getting started

### Install on a tablet

1. On the tablet, open the repository's [**Releases**](../../releases) page and download the newest `app-release.apk`.
2. Open the file, and allow "install unknown apps" when Android asks.
3. Create the first user, then turn on automatic backup in **Settings › Backup & restore**.

Updates install over the old version and keep all records. If a test version older than 2.1 is installed, uninstall it
first, because it used a different signing key. Uninstalling deletes that version's records.

### Run the tests

With [Flutter](https://docs.flutter.dev/get-started/install) (stable) installed:

```bash
cd app
flutter pub get
flutter test
```

The 253 tests include comparisons of the app's statistics with SciPy. Building the APK needs a few Android steps, which
[Testing and release](architecture/07-testing-and-release.md#build-an-apk-locally) explains.

## Good to know

- **Keep this repository private.** It contains the app's signing key in `app/signing/`.
- **Keep the backup password safe.** A backup cannot be opened without it.
- **CardioReg supports clinical judgement and does not replace it.** It is not a certified medical device.
