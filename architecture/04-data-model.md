# 4. Data model

[← Workflows](03-workflows.md) · [Index](README.md) · [Next: Security and privacy →](05-security-and-privacy.md)

## Two separate databases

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

They use different encryption keys. Only the first is included in backups.

## Records database

There are no database-level foreign keys. The links below are kept by the application, using names and ids.

```mermaid
erDiagram
    PEOPLE ||--o{ CASES : "creates (by name)"
    PEOPLE ||--o{ AUDIT : "acts (by name)"
    PEOPLE ||--o{ COHORTS : "saves (by name)"
    CASES ||--o{ AUDIT : "is logged (case_id)"

    CASES {
        text id PK "UUID"
        text mrn "indexed"
        text name
        text surgery_date
        text procedure
        text data "JSON: all field values"
        text unverified "JSON: keys to confirm"
        int completeness "percent"
        text created_at
        text updated_at
        text created_by
        text updated_by
        int deleted "soft delete"
    }
    PEOPLE {
        text id PK
        text name
        text role
        text salt
        text pin_hash
        text created_at
        int removed
    }
    COHORTS {
        text id PK
        text name
        text rules "JSON: filter rules"
        text created_by
        text created_at
    }
    AUDIT {
        int id PK
        text at
        text person
        text action
        text case_id
        text detail
    }
```

One row in `cases` is **one operation**, not one patient. A patient with two operations has two rows with the same MR
number.

## The field registry

The form, import, export, filters and statistics all read one file,
[`fields.json`](../app/assets/fields.json). Adding a field there makes it available across the app.

```json
{
  "k": "sex",
  "label": "Sex",
  "type": "s",
  "opts": ["Male", "Female"]
}
```

| Type | Meaning | Count |
| --- | --- | ---: |
| `s` | Choice from a list | 113 |
| `n` | Number | 68 |
| `t` | Short text | 21 |
| `c` | Calculated by the app | 14 |
| `ta` | Long text | 9 |
| `d` | Date | 6 |
| `l` | List of rows (grafts, INR readings) | 2 |
| | **Total** | **233** |

| Section | Fields | Section | Fields |
| --- | ---: | --- | ---: |
| Patient details | 15 | CPB and myocardial protection | 28 |
| Pre-op risk factors and labs | 39 | Transfusion and bleeding | 7 |
| Coronary anatomy and risk scores | 9 | ICU stay | 8 |
| Echo and valve assessment | 22 | Post-op course and outcome | 34 |
| Operation | 19 | Anticoagulation | 16 |
| CABG details | 12 | Follow-up | 10 |
| Valve procedure | 14 | | |

## The ICU timeline

An ICU stay is stored inside the record under the key `_icu`:

```text
_icu
├── arrival, discharge, weight
├── strengths     Drug concentrations, fixed when the stay is created
├── readings[]    Hourly: heart rate, pressure, oxygen, urine, drugs
├── events[]      Intubated, extubated, blood given, back to theatre
├── labs[]        Blood gases and blood tests
└── fluids[]      Totals for each shift
```

Each row has an `ok` flag. `false` means it was read automatically and still needs checking. From this timeline the app
works out ventilation hours, VIS, kidney injury stage and fluid balance.

## Backup file

```text
┌─────────┬──────────┬───────────┬──────────────────────┬─────────┐
│ "CRBK1" │ salt     │ nonce     │ encrypted data       │ tag     │
│ 5 bytes │ 16 bytes │ 12 bytes  │ gzip-compressed JSON │ 16 bytes│
└─────────┴──────────┴───────────┴──────────────────────┴─────────┘
```

The tag reveals any change or damage to the file. The backup holds all records (including deleted ones), the team, saved
groups and the latest 5,000 audit entries.
