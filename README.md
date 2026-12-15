# Devora

Devora is an Android-first student planner with task scheduling, reminders,
focus sessions, insights, weekly goals, GitHub and LeetCode tracking, study
sheets, attendance, playlists, quizzes, screen time and an auto wake alarm.

See [feature verification](TESTING.md) for test results and known gaps.
The [roadmap](ROADMAP.md) tracks implementation and planned work.

## Auto wake timing on Android

With **Wake me after sleep** enabled, the first screen-off during the night
window sets the wake time. A six-hour setting at 11 pm gives a 5 am alarm,
subject to the configured latest wake time. The phone must stay powered on.

Notifications, detected calls and short unlocks preserve that deadline.
Devora resets it after five continuous minutes with the display interactive,
the phone unlocked and Android audio mode normal. A call interrupts this
five-minute interval. After a reset, the next screen-off inside the night
window starts a new sleep period. Outside the window no new alarm is set.

An unlocked display left on can count as use. Detection relies on Android
reporting call audio mode, so some third-party calls may not be detected.
Devora does not read call logs or monitor touches in other apps.

## Wake alarm sound on Android

Open **Settings → Auto wake alarm → Alarm sound**. Choose Pulse, Sunrise
or Bells, set the volume and tap **Preview**. The sample stops after four
seconds or when you tap **Stop preview**. Tap **Save** to use it for the
next alarm. Existing installations start with Pulse at 80%.

Devora bundles all three tones and plays them on Android’s alarm audio
stream. The slider adjusts Devora from 10% to 100% of the phone’s alarm
level. It leaves the system volume unchanged. If a preview is too quiet,
check the phone’s alarm volume and Do Not Disturb settings.

## Setup

```bash
flutter pub get
cp env/example.json env/dev.json   # fill in Supabase URL + publishable key, optional SENTRY_DSN
```

`env/*.json` is gitignored. Without Supabase configuration, local features work offline.
Account sync and quiz generation require the backend. The last device run
found a missing `GEMINI_API_KEY` in the deployed quiz function. See the
[verification report](TESTING.md#live-blocker) for setup and retesting. Dev Track can still
fetch public profiles with an internet connection.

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

Supabase: `profiles`, `tasks`, `focus_sessions`, `user_docs`, all with row-level security
(users see only their own rows; `role = 'admin'` can read all for the admin
panel). Secrets such as the Gemini API key belong in Edge Function secrets,
never in this app.
