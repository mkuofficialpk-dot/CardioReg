# Page reader

Reads one covered page with one of the user's AIs and gives back values that a doctor still has to check. It joins two
modules that don't know each other: `lib/capture/` (pages) and `lib/ai/` (AIs). It is a Dart version of the pipeline that
was tried out in the cardioreg-reader-lab repository.

| File | Job |
| --- | --- |
| `ai_page_reader.dart` | asks the right model, and the next AI when one is busy, used up or gives a useless answer |
| `reading_rules.dart` | builds the question and the form of the answer, from `assets/reader/` |
| `reply.dart` | finds the JSON in what the AI wrote |
| `page_packager.dart` | turns the answer into CardioReg values, each with its place on the page and any doubt |
| `icu_packager.dart` | the same for ICU flow sheets, with their own checks and the second reading |

## Rules
- It gets a `CoveredPage`, never a photo. Name, MR number, guardian and phone are never asked for, and dropped if an AI
  returns them.
- A check marks a value, it never changes it. Every value goes through the review before it reaches a record.
- An ICU sheet is read again by an AI of another company, numbers only. Same number: green. Different: red, with what
  the second one read. No second AI: everything stays to check, and the section says so.
- At most three models are asked for one page, and each at most twice.
- An AI that is busy or used up is left alone for a while; the queue is told how long.
- No answer, key or patient value is ever logged.

## Changing it
- **The questions:** `assets/reader/prompts/`. **Which fields are asked for on which page:** `assets/reader/reading_rules.json`.
- **Which models read what:** Settings, AI for reading (`lib/ai/catalog/model_choice.dart`).

Tests: `flutter test test/reader`. They use a pretend internet and made-up pages. How well real AIs read real forms can
only be seen on the tablet.
