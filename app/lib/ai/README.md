# AI for reading

Settings › AI for reading: the AIs that may read photographed pages, their keys, and which model reads what.
The page reader (`lib/reader/`) asks through `AiController.askPage`; nothing else sends pages. This module knows nothing
about patients or pages: it gets a picture that is already covered, a question, and the form the answer must have.

| Folder | What it does |
| --- | --- |
| `model/` | an AI (`AiProvider`), one of its models (`AiModel`), an AI the user added (`SavedAi`) |
| `catalog/` | the built-in AIs, the public directory, and the rules for Automatic (`model_choice.dart`) |
| `net/` | the three connection types (OpenAI, Claude, Gemini) and what each error means |
| `store/` | keys in Android's secure storage, everything else in a settings file |
| `ai_tester.dart` | tests a key by reading a made-up report with 12 known values |
| `ai_controller.dart` | what the screens use: test, add, change, remove, refresh |
| `ui/` | the screens; all wording is in `ai_copy.dart` |

## Rules
- A key is only in secure storage. It is sent only to that AI's own https address, and redirects are not followed. It is
  never shown again, logged, or put in an address or an error.
- Nothing about a patient may be sent before name, MR number, phone and CNIC are covered on the device. The capture
  module does this: a `PageRequest` only takes a `CoveredPage`, and only `CoveredPage.make` can make one.
- Automatic picks the strongest model for handwriting and the next one for print. Free models go before paid ones.
- A new model is used by Automatic only after it read at least 10 of the 12 sample values.
- Whether a model is free or reads photos is never guessed. If it isn't known, the list says so.

## Changing it
- **A built-in AI:** add it to `assets/ai/providers.json` and its logo to `assets/ai/logos/`. No code is needed.
- **Free and paid Gemini models:** `free_ids` and `paid_ids` in the same file, from Google's pricing page. Google's own
  model list does not say it.
- **The directory:** download `https://models.dev/api.json` (MIT), then `dart run tool/update_ai_directory.dart api.json`
  makes `assets/ai/directory.json` from it. The app also updates its own copy when it is a week old.
- **See the screens:** `flutter test test/ai/screens_test.dart --dart-define=SHOTS=/some/folder`.

Logos: [lobe-icons](https://github.com/lobehub/lobe-icons) (MIT).
