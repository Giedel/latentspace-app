# LatentSpace

A local-first personal AI assistant for Android, built with Flutter.

LatentSpace brings notes, planning, personal finance, memory and web research together in one
assistant. The AI model runs on the phone, and personal data stays there.

> **Status: in development, before alpha.** The main areas work, but there is no public
> release. Use it with data you can afford to lose: backup is not available in the app yet.

## What works today

| Area | What you can do |
|---|---|
| **Assistant** | Chat from any main page. It answers questions and works with your notes, planner, finances and memory. You can follow its steps and stop it at any time. |
| **Notes** | Create, edit, search and delete notes in the Library. |
| **Planner** | Manage events, reminders and to-dos in one agenda, with notifications and repeating events. |
| **Finances** | Record income and expenses, set budgets and categories, and see monthly summaries. |
| **Memory** | See, search, edit and delete what the assistant remembers. |
| **Web research** | Ask the assistant to search the web or read a page. |
| **Settings** | Theme, text size, permission questions and task history. |

The assistant works inside LatentSpace without asking. With the default setting, "Ask before
sensitive operations", it asks before going online, changing files or deleting something.
"Auto" does not ask.

### Known limitations

- The assistant is slow by default: a general question took about 68 seconds on a mid-range
  phone. The faster version took about 8, but it is off until it meets its reliability targets.
  See [Try the faster assistant](#try-the-faster-assistant).
- The assistant can misunderstand a request, so check what it changed.
- Some of the assistant's safety checks understand English only.
- Files are limited to a private workspace inside the app.

## What is planned

| Before 1.0 | After 1.0 |
|---|---|
| Faster and more reliable assistant by default | Attachments in chat |
| Backup, export and restore | Voice input, output and commands |
| Trash for deleted items | Search by meaning |
| A decision on encrypting stored data | Optional cloud sync and accounts |
| Alpha and beta testing | Platforms other than Android |

- [Product vision](docs/PRODUCT_VISION.md): the full scope and what 1.0 means.
- [Roadmap](docs/roadmap/PROJECT_MILESTONES.md): milestones and progress.
- [Changelog](CHANGELOG.md): what changed and how it was tested.

## Getting started

You need Flutter 3.50 (Dart 3.14), the Android SDK with Java 17, and an Android device. The
lowest-specification phone used for testing has 8 GB of memory.

```bash
flutter doctor                 # check the setup
flutter pub get                # get dependencies
flutter build apk --debug      # build build/app/outputs/flutter-apk/app-debug.apk
```

On first start, the app downloads the Gemma 4 E2B model (about 2.5 GB), verifies it, and keeps
it in private storage. After that, the assistant works offline.

Builds with the old application ID `com.example.latentspace` are a separate app. Their data is
not carried over.

### Try the faster assistant

```bash
flutter build apk --debug --dart-define=DIRECT_CHAT=true
```

`tool/device_evaluation` measures how reliable and fast it is on a phone, using made-up data.
See its [README](tool/device_evaluation/README.md).

## Development

```bash
flutter analyze
flutter test
dart run build_runner build    # after changing Drift tables or DAOs
```

Tests that already fail on `main` are listed in `.claude/known_test_failures.txt`.

### How it is built

- **Flutter and Riverpod** for the interface and state, with Material 3.
- **Drift on SQLite** for local data.
- **LiteRT-LM** for running the Gemma model on Android.

```text
lib/
├── core/        Domain services, database, AI runtime and agent, notifications
├── features/    Screens: home, planner, library, finances, memory, chat, settings, ...
└── shared/      Widgets and helpers used by several features
android/         Model runtime and model download (Kotlin)
test/            Mirrors lib/
tool/            Device evaluation
docs/            Vision, roadmap and architecture
```

Screens and agent tools call the same domain services, which own the rules and the data. The
app, not the model, decides which tools exist and when to ask for permission.

| Document | Covers |
|---|---|
| [Application architecture](docs/architecture/APPLICATION_ARCHITECTURE.md) | Layers and main components |
| [AI runtime](docs/architecture/AI_RUNTIME_DESIGN.md) | Model, tool calling, limits and installation |
| [Assistant](docs/architecture/C4_UNIFIED_ASSISTANT.md) | Conversations, tasks and permissions |
| [Database](docs/architecture/DATABASE_DESIGN.md) | Tables, migrations and design proposals |
| [Research](docs/architecture/RESEARCH_DESIGN.md) | Safe web access and sources |
| [Foundation](docs/architecture/PHASE_A_FOUNDATION.md) and [files](docs/architecture/PHASE_B_FILESYSTEM_TOOLS.md) | Early design phases still in use |

Some of these also describe proposals. The code decides what is implemented.

### Contributing

[`AGENTS.md`](AGENTS.md) holds the rules for everyone, including tests, pull requests, the
changelog and version numbers.
