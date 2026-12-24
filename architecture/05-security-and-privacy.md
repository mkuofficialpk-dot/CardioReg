# 5. Security and privacy

[← Data model](04-data-model.md) · [Index](README.md) · [Next: Error handling plan →](06-error-handling.md)

## Layers of protection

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

## What is encrypted

| Data | Protection | Key |
| --- | --- | --- |
| Patient records | SQLCipher (AES-256) | Random, in secure storage |
| Captured pages database | SQLCipher (AES-256) | A second random key |
| Captured photos | AES-256-GCM, one file each | A third random key |
| Backup file | AES-256-GCM | From the backup password: PBKDF2, 120,000 rounds |
| PINs | Salted hash, 20,000 rounds of SHA-256 | Never stored as text |

## Roles

| Action | Consultant | Registrar | Data entry |
| --- | :---: | :---: | :---: |
| See records | All | Own cases | All |
| Add and edit visible records | ✓ | ✓ | ✓ |
| Delete records | ✓ | ✓ | – |
| Manage the team | ✓ | – | – |
| Change the screenshot setting | ✓ | – | – |
| Turn off automatic backup | ✓ | – | – |

"Own cases" are those the registrar entered, operated on or assisted with.

## Wrong PINs

The first four wrong PINs show how many tries are left. From the fifth, the wait starts at 30 seconds and doubles each
time, up to one hour. The count is saved, so restarting the app does not reset it.

## What can leave the tablet

CardioReg's own code makes no network requests. Data leaves only through these user actions:

| Action | What leaves | Protection |
| --- | --- | --- |
| Backup to Google Drive | The whole registry | Encrypted before it is written |
| Export or share | Excel, CSV or PDF | **Not encrypted**; names can be hidden |
| Ask Claude about a group | Copied table and question | Names, MR numbers, phones and guardians removed |
| Read a handwritten file with an AI service | Photos the user sends themselves | **Outside CardioReg's control** |

> [!WARNING]
> Removing names is not the same as full anonymisation. Exports can still contain dates, ages, cities and free text.
> Follow the hospital's rules before sharing them, or before sending patient photos to an outside service.

## Audit log

The log records unlocks, wrong-PIN pauses, new records, edited field names, imports, exports, deletions, restores, backup
changes, team changes and data prepared for Claude. Copying an analysis table to the clipboard is not logged.

## Remaining risks

| Risk | Current position |
| --- | --- |
| Screenshots are allowed by default | Chosen for the testing period; switch off before real use |
| The signing key is in the repository | The repository must stay private |
| A lost backup password cannot be recovered | By design; keep it somewhere safe |
| Roles are applied by the screens, not the database | Acceptable for one trusted team; listed in the roadmap |

CardioReg has not had an independent security audit.
