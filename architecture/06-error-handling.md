# 6. Error handling plan

[← Security and privacy](05-security-and-privacy.md) · [Index](README.md) · [Next: Testing and release →](07-testing-and-release.md)

## Principles

1. **Protect the record first.** A failure must not damage saved data.
2. **Never guess.** An unclear value is left out and reported.
3. **Say what happened and what to do.** Messages use plain words.
4. **Contain the failure.** A broken feature must not stop the rest of the app.
5. **Make actions reversible.** Offer undo, soft delete and restore.

## How an error is handled

```mermaid
flowchart TB
    E["Something goes wrong"] --> Q{"What kind?"}
    Q -->|"Unusual value"| W["Warn beside the field<br/>and still save it"]
    Q -->|"Unreadable input"| L["Leave it out and<br/>list it for the user"]
    Q -->|"Temporary fault"| R["Keep the data and<br/>offer or schedule a retry"]
    Q -->|"Feature cannot start"| F["Switch off that feature<br/>and offer another way"]
    Q -->|"Database cannot open"| S["Stop and show the error;<br/>records are left unchanged"]
```

## Error catalogue

### Start-up and saving

| What goes wrong | What the app does | Code |
| --- | --- | --- |
| Database or key cannot be opened | Shows an error page with details for the developer | `main.dart` |
| A save fails | Shows "Not saved — tap to retry"; edits stay on screen | `record.dart` |
| User leaves before autosave runs | Saves as the screen closes | `record.dart` |
| A value is changed by mistake | Undo, up to 40 steps | `record.dart` |
| A record is deleted by mistake | Undo, or restore from Recently deleted | `store.dart` |

### Data entry

| What goes wrong | What the app does | Code |
| --- | --- | --- |
| Value outside the usual range | "Unusual value — please check"; saving is not blocked | `checks.dart` |
| Text in a number field | "Not a number" | `checks.dart` |
| Impossible dates, such as discharge before surgery | Explains the conflict | `checks.dart` |
| Inputs for a score are missing | Shows no score instead of a wrong one | `scores.dart` |

Values are not blocked because unusual results do happen in very ill patients.

### Import and scanning

| What goes wrong | What the app does | Code |
| --- | --- | --- |
| Reply has no data or is cut short | Explains how to copy it again | `import_parser.dart` |
| Unknown field or answer not allowed | Leaves it out and lists it | `import_parser.dart` |
| MR number belongs to a different patient | Asks the user to confirm first | `import.dart` |
| Google's scanner is not ready | Offers the camera or gallery | `scan.dart` |
| Scan finds very few values | Suggests the route for handwritten files | `import.dart` |

### Capture module

| What goes wrong | What the app does | Code |
| --- | --- | --- |
| Module cannot open | Says so; the rest of the app keeps working | `capture_module.dart` |
| Photo is blurry, dark or has glare | Warns and suggests a retake; the user decides | `quality.dart` |
| One page cannot be checked | Marks it "Not checked"; other pages continue | `capture_controller.dart` |
| No internet while reading | Waits and retries every 30 seconds | `read_queue.dart` |
| App closes while reading | Continues when the module next opens | `read_queue.dart` |
| App stops while saving a photo | Temporary file and rename prevent half-written photos | `page_vault.dart` |

The internet case applies once an AI reader is connected.

### Backup

| What goes wrong | What the app does | Code |
| --- | --- | --- |
| Backup location stops working | Shows an error and asks for the location again | `auto_backup.dart` |
| Backup is interrupted | Changes stay marked as not backed up, so it runs again | `auto_backup.dart` |
| Wrong password or damaged file | Refuses the file; nothing is changed | `backup_codec.dart` |
| Restore fails part-way | The transaction is cancelled | `store.dart` |

### Build

| What goes wrong | What the pipeline does | Code |
| --- | --- | --- |
| A test or build fails | No APK is published; on `main`, an issue is opened with the log | `build-app.yml` |

## Planned improvements

| Priority | Improvement | Reason |
| --- | --- | --- |
| High | Handle a failed save as the record screen closes | The user has already left, so a failure is not shown |
| High | Test database upgrades on real older files | Upgrades are the riskiest moment for stored data |
| Medium | Keep a local error log without patient data | Faults currently depend on the user copying a message |
| Medium | Schedule regular test restores | A backup is proven only when it has been restored |
| Low | Check `fields.json` against a schema during the build | A mistake there would affect every screen |
