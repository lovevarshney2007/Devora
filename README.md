# Devora

Devora is an Android-first student planner with task scheduling, reminders,
focus sessions, insights, weekly goals, GitHub and LeetCode tracking, study
sheets, attendance, playlists, quizzes, screen time and an auto wake alarm.

See [feature verification](TESTING.md) for test results and known gaps.
The [roadmap](ROADMAP.md) tracks implementation and planned work.

## New in 1.8

- **Smart revision** opens in Daily planner or from a finished quiz. Schedule a topic once to create five ordinary tasks due after 1, 3, 7, 15 and 30 calendar days. Matching titles on the same date are skipped. Add times or reminders by editing individual tasks.
- **Adaptive planner** is off by default. Enabling it immediately moves unfinished blocks whose end time has passed. It checks again on app launch and resume. The search covers today and the next six days from 06:00 to 23:00, independently of manual preview hours. It keeps durations, avoids open blocks and leaves tasks in place if nothing fits. Reminders shift with their blocks, falling back to the new start if the reminder time has passed.
- **Weekly performance** in Insights compares focus minutes and completed tasks over the last seven calendar days with the previous seven. Accuracy and the lowest-scoring topic use the last seven days of available quiz results from the last 30 attempts. Each question carries equal weight.
- **Offline practice** in AI quiz offers five fixed questions per mode. Choose Understand for data structures, Interview for databases or Placement for aptitude. The topic box and question count only affect live AI generation.

## New in 1.7

| Feature | Where to find it | How it works |
| --- | --- | --- |
| Daily planner | Home → Tools or the calendar button in Tasks | Choose today or tomorrow, available hours and a 15–60 minute block length. Preview the oldest due tasks first, followed by undated tasks. Uncheck items to skip them. Apply moves each included task to the selected day and time. Existing timed blocks and reminder times stay fixed. |
| Recurring tasks | New task → Repeat | Create 2–30 occurrences, daily, weekly or every 2–30 days. Each occurrence has its own completion status and reminder. All are created immediately and sync as ordinary tasks. Editing or deleting one changes only that occurrence. |
| Strict focus | Focus → Strict focus | Android returns you to the home screen when a selected distracting app opens during a running timer. See setup below. |
| Sleep analytics | Home → Tools or the moon button in Insights | See the last seven days, average per logged day and bedtime and wake history. The last 90 sessions are stored locally. |
| Placements | Home → Tools → Placements | Track companies, roles, online assessments, interviews, offers, decisions, notes and next dates. Filter by stage and tap a card to edit. Records stay on this device. |

### Strict focus on Android

Enable the switch and review the disclosure. Use **Choose distracting apps**
to review the list shared with Screen time. Then open **Accessibility settings**
and enable **Devora Strict Focus**. Blocking is off by default. Pausing,
stopping or finishing the timer releases the apps. Android must keep the
accessibility service connected. This is a voluntary focus aid.

Devora uses app window change events and the Android Home action. It does
not request access to screen contents. The app list stays on the phone.
The service excludes the home screen, Devora, Settings and the default
dialer, and skips redirects during detected calls.

### Sleep estimates

Auto wake records an estimate from the first qualifying screen-off to the
first real alarm or the beginning of sustained unlocked use. The chart
groups sessions by their end date. Calls and idle time can count toward
sleep. Test alarms do not create entries. Tracking starts after the update.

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
Account sync and quiz generation use Supabase. The current Devora project
is `phwjnusuwrdycxnvmqow`. Email sign-in, sync and all three live quiz modes
were verified on Android with that project. [Device results](TESTING.md#new-supabase-project)
Dev Track can still fetch public profiles with an internet connection.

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

The Supabase migrations establish tasks, focus sessions, study documents,
quiz usage, study materials, friends and teams. Row-level security and
authenticated RPCs enforce access. Store `GEMINI_API_KEY` in Edge Function
Secrets.

The replacement project has the base and study-document migrations applied.
The AKTU materials, Friends and Study Teams migrations and the question-sheet
function update are pending deployment. Target the intended project explicitly.

```bash
supabase db push --remote=phwjnusuwrdycxnvmqow
supabase functions deploy quiz --remote=phwjnusuwrdycxnvmqow --use-api
```

### Optional sign-in providers

Allow `com.devora.devora://auth/callback` in Supabase Authentication → URL
Configuration. To open the native app from sign-up email links, set
`EMAIL_AUTH_DEEP_LINK` to `true` in the build environment. Rebuild after changing
the setting.

For Google sign-in, create a Google OAuth web client with the Supabase callback
listed in the Google provider settings as an authorized redirect URI. Enter
that client's ID and secret in Supabase Authentication → Providers → Google.
Set `GOOGLE_SIGN_IN` to `true` in the app build environment. For a web build, set
the Supabase Site URL to the deployed app URL. Keep the Google client secret in
the Supabase Dashboard. [Supabase Google setup](https://supabase.com/docs/guides/auth/social-login/auth-google)

### Study materials and teams

The AKTU tab in Study accepts HTTPS links to material users have permission to
share. A signed-in reviewer with `app_metadata.role = admin` can approve or
reject links under Settings → Review study materials or the web `/admin` route.
Only approved links are visible to everyone. Set the admin role from a trusted
Supabase admin context.

Under Home → Friends, choose a username to send or accept friend requests.
Accepted friends can view each other's focus totals for the last seven days.
Open Study teams from the Friends toolbar to create or join a team by invite
code. Team members can check off items on shared copies of study sheets and view
member focus totals for the current UTC week.

The AI quiz screen can also generate open-ended question sheets with expandable
sample answers. Apply the new Supabase migrations before releasing the app and
redeploy the `quiz` Edge Function to enable question sheets.
