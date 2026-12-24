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
| `processing/` | quality check, looks, section suggestions, printed-letter count (all on the tablet) | no UI |
| `reading/` | the reading queue and its rules (below) | no UI |
| `session/` | one patient's capture session, shared by the screens | no UI |
| `store/` | repository interface, SQL and memory repositories, page vault, cleanup runner | storage only |
| `capture_module.dart` | entry point, opening, failure handling | yes |
| `ui/kit/` | tokens, theme, shared widgets (design v4, built on the app's colours) | yes |

## Reading
Every page is its own job, saved in `capture_jobs`, in one of two lanes that run side by side.

| Part | Job |
|---|---|
| `route_policy.dart` | printed or handwritten, and which route. Rules in `assets/reader/routes.json`, built-in copy as fallback |
| `read_order.dart` | which waiting page a lane reads next: ICU, handwritten, then doubtful printed pages |
| `read_queue.dart` | runs the lanes, saves progress, handles busy, offline, cancel and restart |
| `page_reader.dart` | the interface an AI provider implements: one page in, one answer out |
| `section_assembler.dart` | puts a section's page answers together |

- A page counts as printed only with enough recognised print; anything unsure counts as handwritten.
- A doubtful answer gets one second try, never more.
- A busy model rests its own lane only. A page already read is never read again, also after a restart or Retry.
- The letter limits were set on one real file with a different text recogniser than the tablet's. Check them on the
  tablet before relying on them.

## Tests
`test/capture/` — run with `flutter test test/capture`.
