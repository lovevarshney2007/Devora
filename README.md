# Devora

Android-first productivity app for students: tasks with reminders, a focus
timer, insights, and (coming) LeetCode/GitHub tracking, goals, sheets, AI quizzes.
See [ROADMAP.md](ROADMAP.md).

## Setup

```bash
flutter pub get
cp env/example.json env/dev.json   # fill in Supabase URL + publishable key, optional SENTRY_DSN
```

`env/*.json` is gitignored. Builds without an env file run fully offline
(no account/sync).

## Run / build

```bash
flutter run --dart-define-from-file=env/dev.json
flutter build apk --release --dart-define-from-file=env/prod.json
flutter test
```

## Release signing

`android/key.properties` (gitignored) points at the upload keystore:

```properties
storePassword=...
keyPassword=...
keyAlias=upload
storeFile=/absolute/path/to/devora-upload.jks
```

Without it, release builds are debug-signed (fine locally, never for the Play
Store). **Back up the keystore and passwords** — losing them means you can't
publish updates to the same Play Store listing.

## Backend

Supabase: `profiles`, `tasks`, `focus_sessions`, all with row-level security
(users see only their own rows; `role = 'admin'` can read all for the admin
panel). Secrets such as the Gemini API key belong in Edge Function secrets,
never in this app.
