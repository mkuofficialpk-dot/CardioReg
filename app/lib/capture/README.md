# Capture module

Reads a patient's paper file (photos, scans, PDFs) section by section and hands the values to the app's Import
review. Design: "CardioReg capture module design, version 4" (phone) and "version 4, tablet".

## Rules
- Independent: opened lazily on first use, never during app start. If it cannot open, it says so and the rest of
  CardioReg keeps working.
- Own storage: `capture.db` (SQLCipher, own key) and the page vault (AES-256-GCM files, own key). It never touches
  the patient records database. Not part of backups.
- Values reach a record only through the existing Import review, confirmed by the user.
- The rest of the app talks to the module only through `capture_module.dart`.

## Layers (each depends only on the ones above it)
| Folder | What | Flutter? |
|---|---|---|
| `model/` | sections, pages, sessions, settings, quality, page operations, cleanup rules | no |
| `store/` | repository interface, SQL and memory repositories, page vault, cleanup runner | storage only |
| `capture_module.dart` | entry point, opening, failure handling | yes |
| `ui/kit/` | tokens, theme, shared widgets (design v4, built on the app's colours) | yes |

Later phases add `sources/`, `processing/`, `reading/`, `handoff.dart` and `ui/` screens.

## Tests
`test/capture/` — run with `flutter test test/capture`.
