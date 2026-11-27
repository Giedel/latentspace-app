# LatentSpace

On-device AI Agent Platform built with Flutter.

## Overview

LatentSpace is an on-device AI Agent application designed to provide privacy-first, local intelligence workflows with clean, modular architecture.

## Tech Stack & Environment

- **Framework:** Flutter 3.50.0 (Channel stable)
- **Language:** Dart 3.14.0
- **Primary Target:** Android (API 36 / Android SDK 36.0.0, Java 17)
- **State Management:** Riverpod (`flutter_riverpod` ^3.5.0)
- **UI System:** Material 3 (`material_ui` ^1.1.0)

## Dependencies

- `flutter_riverpod`: ^3.5.0 (State management and dependency injection)
- `material_ui`: ^1.1.0 (Material Design UI components)
- `flutter_lints`: ^6.0.0 (Recommended static analysis rules)

## Project Structure

```text
latentspace/
├── lib/
│   ├── main.dart                          # App bootstrap & ProviderScope initialization
│   ├── app.dart                           # MaterialApp configuration & theme setup
│   │
│   ├── core/
│   │   ├── constants/
│   │   │   └── app_constants.dart         # Core application constants
│   │   └── theme/
│   │       └── app_theme.dart             # Material 3 light & dark theme definitions
│   │
│   └── features/
│       └── home/
│           └── pages/
│               └── home_page.dart         # Initial landing screen displaying LatentSpace
│
├── test/
│   └── widget_test.dart                   # Smoke & widget tests for app initialization
├── android/                               # Native Android configuration
├── pubspec.yaml                           # Dependency and metadata declaration
├── analysis_options.yaml                  # Linter and analyzer configuration
└── README.md
```

## Running the Application

### Prerequisites

Ensure Flutter and Android SDK environment variables are loaded:

```bash
flutter doctor
```

### Getting Dependencies

```bash
flutter pub get
```

### Running Static Analysis

```bash
flutter analyze
```

### Running Unit & Widget Tests

```bash
flutter test
```

### Building for Android

To build the debug APK:

```bash
flutter build apk --debug
```

The compiled APK will be located at:
`build/app/outputs/flutter-apk/app-debug.apk`

## Semantic Versioning

LatentSpace follows **Semantic Versioning** (`MAJOR.MINOR.PATCH`):

- **Major release:** Increment `MAJOR` by 1 and reset `MINOR` and `PATCH` to `0` (e.g., `1.0.0` → `2.0.0`).
- **New feature release:** Increment `MINOR` by 1 and reset `PATCH` to `0` (e.g., `1.0.0` → `1.1.0`).
- **Bug-fix release:** Increment `PATCH` by 1 (e.g., `1.0.0` → `1.0.1`).

Versioning guidelines:
- Keep the app version in `pubspec.yaml` consistent with the release version and preserve build-number management (`+N`).
- Do not increment the release version for every commit; documentation-only changes, internal refactoring, and routine maintenance do not require a version bump.
- Use Git tags for actual releases in `vMAJOR.MINOR.PATCH` format (e.g., `v1.0.0`) only when the corresponding version is ready for release.

## Git Workflow

1. Make changes.
2. Run `flutter analyze`.
3. Run `flutter test`.
4. Review the changes (`git status` / `git diff`).
5. Commit with a clear message using standard prefixes:
   - `feat:` New feature
   - `fix:` Bug fix
   - `docs:` Documentation changes
   - `refactor:` Internal code restructuring
   - `test:` Test changes
   - `chore:` Maintenance and project setup
6. Push to GitHub (`git push`).
