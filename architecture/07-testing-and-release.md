# 7. Testing and release

[← Error handling plan](06-error-handling.md) · [Index](README.md) · [Next: Decisions and roadmap →](08-decisions-and-roadmap.md)

## Test strategy

Most tests target the logic, because a wrong number in a medical app is worse than a misplaced button.

| Area | Test files | What is checked |
| --- | --- | --- |
| Medical formulas | `calc_test.dart` | EuroSCORE II, SYNTAX and others against the earlier web version |
| Statistics | `stats_test.dart`, `stats_reference_test.dart` | p-values and intervals against SciPy |
| ICU | `icu_test.dart` | Doses, VIS, ventilation, kidney injury, merging |
| Import and scan | `import_test.dart`, `scan_test.dart` | Correct reading, and refusal to guess |
| Records | `checks_test.dart`, `reports_test.dart` | Warnings, exports, follow-up dates |
| Backup | `backup_test.dart` | Encrypt and decrypt, wrong password, damaged file |
| Capture module | `capture/` (9 files) | Image checks, vault, queue, clean-up, screens |
| Navigation | `floating_dock_test.dart` | Phone navigation bar |
| Logo | `logo_test.dart` | Spoken name of the mark; the opening animation plays once, or not at all when animations are off |

The suite has **253 tests**. Those in `stats_reference_test.dart` compare the app's results with values produced by
SciPy, a widely used scientific library.

Tests of background work wait until that work is finished, using
[`test/capture/wait.dart`](../app/test/capture/wait.dart). A fixed delay would only guess how fast the computer is.

### Not covered automatically

- The real encrypted database on a device
- The camera, Google's scanner and fingerprint hardware
- Saving to Google Drive
- Most main screens, such as the record form and Explore

These need checking by hand on a tablet before a release.

## Run it yourself

You need [Flutter](https://docs.flutter.dev/get-started/install) (stable channel). From the `app` folder:

```bash
flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
```

To run only one area:

```bash
flutter test test/capture
```

## Build pipeline

Every push that changes `app/` starts the [workflow](../.github/workflows/build-app.yml).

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

Every build uses the same signing key, so a new version installs over the old one and keeps the records.

## Build an APK locally

Installing the APK from **Releases** is easier. To build it yourself, follow the `Build` step in
[`build-app.yml`](../.github/workflows/build-app.yml): it creates the Android project, copies the signing key and
applies `android_overrides/`. Running only `flutter create` gives an app without the Android features.
