# Devora feature verification

## Study and social feature batch

- All 121 Flutter tests passed. Android release and Flutter web builds
  succeeded. Final Dart analysis reported informational deprecations.
- Local PostgreSQL checks verified study-material submission and approval,
  friend request acceptance and focus visibility, team invite membership,
  shared checklist completion, and cleanup after leaving a team.
- A mocked Gemini request verified the existing multiple-choice response
  and the new open-ended question-sheet response.
- Live deployment and phone verification of this batch are pending.
  Google OAuth and email confirmation callbacks still need provider
  configuration and an end-to-end test.

## New Supabase project

Project `phwjnusuwrdycxnvmqow` received the base and study-document
migrations and the `quiz` function. After an in-place Android update, a
disposable QA account signed in and Settings reported successful sync.
The phone opened question one of five in each live Gemini mode. Signed-in
API reads for tasks, focus sessions and study documents returned HTTP 200.
The QA account was signed out and removed after testing. The quiz attempts
were opened through the first question.

## Version 1.8.0+11

All 121 Flutter tests and six Android unit tests passed on 16 December 2026. Analysis reported 36
informational Material import deprecations and no errors or warnings.

- Smart revision checks cover calendar rollover, persistence, blank topics and duplicate dates.
- Adaptive planning checks cover opt-in, missed blocks, overlap avoidance, reminder offsets, completed tasks, next-day rollover and tasks too long to fit.
- Weekly report checks cover the seven-day boundary, prior period, task totals and question-weighted topic accuracy.
- The offline bank has 15 questions across three modes. A widget test simulates a missing API key, finishes the Understand set and creates five revision tasks.
- The initial device run hit the missing-secret error described in the historical 1.6 results. Live generation was later verified on the [replacement project](#new-supabase-project). Physical audio, incoming call and overnight checks remain pending.

### Physical phone check

The signed release updated the Android 15 installation in place. Android
reported 1.8.0 build 11 and the installed APK matched the local SHA-256.
Insights showed Weekly performance. Daily planner showed Adaptive planner
and expanding Smart revision exposed Schedule revision. Android reported
an enabled text field. No real tasks were changed. Offline practice opened
question 1 of 5 in Understand, Interview and Placement. The phone returned
to Home without submitting an attempt.

## Version 1.7.0+10

All 115 Flutter tests and six native Android tests passed. Static analysis
reported 36 informational Material import deprecations and no errors or warnings.

The new Flutter tests cover planner ordering, occupied slots, exclusions,
preview and apply on a 320-pixel screen, recurring dates and reminders,
placement validation and persistence, sleep totals and history, and the
Strict Focus consent, selection and timer flow with a simulated Android
channel. Native tests check selected app matching, deadlines, inactive
sessions and call exemptions.

Repeat the native tests with `(cd android && ./gradlew :app:testDebugUnitTest)`.
Run `flutter test` for the local Flutter suite.

### Physical phone check on 16 December 2026

The signed arm64 release installed in place on Android 15. Android reported
version 1.7.0, build 10. The planner opened, showed Apply plan, and switched
to Tomorrow. The Focus screen displayed Strict focus. Sleep history opened
from Insights. The new application form opened and was canceled. The
repeat menu listed daily, weekly and custom intervals. Selecting Daily
displayed the occurrence count. The task draft was discarded.

### Follow-up on the Android 15 phone

- With the owner's Accessibility permission, Strict Focus redirected Calculator
  to Home during a running timer. Calculator opened normally after pause and
  stop. Its original selection and the in-app switch were restored. Automatic
  expiry is covered by a native test, not a full-length phone session.
- An isolated QA build registered three repeating reminders. Completing
  one left two scheduled. The planner skipped an excluded item and placed
  a task after a fixed block. The plan and occurrences survived a process restart.
- The QA placement record retained its stage, date and notes after restart.
  Deletion and restoration passed. These checks used the application state
  layer on the device. Form validation and undo also have widget coverage.
- Locking the screen armed a one-minute QA wake alarm. Briefly waking the
  lock screen preserved the exact deadline. One sleep entry was recorded.
  The separate test alarm added no entry. Both were dismissed. QA reported
  no scheduled wake remaining.
- The installed app showed a sub-minute entry as `0m`. The source now
  displays `<1m` for positive durations under one minute. No full overnight
  entry for December 16 was visible. The short test verifies the recording
  path, but a complete overnight run remains unconfirmed.

## Version 1.6.0+9 · 15 December 2026

### Historical live quiz blocker

**AI quiz generation failed on Android in Understand, Interview and Placement.**
The deployed Supabase `quiz` function returned a missing API key error for
the confirmed test account. Local quiz tests use sample responses. They
verify the quiz UI but do not establish that Gemini is available.

Set `GEMINI_API_KEY` in the Supabase project's Edge Function secrets.
Keep the key out of the Flutter build and source control. Retest each
mode with a signed-in account, submit answers and check the revision list.

### Results

All 105 local tests and both live profile checks passed. Static analysis
reported 31 informational Flutter Material import deprecations and no
warnings or errors. The Android debug APK built successfully with the dev configuration.

| Feature | Passed | Still to verify |
| --- | --- | --- |
| Navigation and themes | Five tabs at 320 × 640, Home greeting, light and dark themes, Settings | Larger system font sizes |
| Tasks and Home | Add, edit, complete, undo deletion, time blocks, conflicts, free slots, score and local storage | Delivery after reboot |
| Focus and Insights | Countdown, pause, resume, stop, session recovery, weekly totals and Insights rendering | Background completion on a phone |
| Goals | Weekly progress, pacing, XP, streak freezes and badge logic | Full badge gallery on device |
| Dev Track | Live GitHub calendar and LeetCode problem counts, fixture-based parsing, cache and refresh tests | Provider availability over time |
| Study | Sheet creation, notes, revision, attendance margins, syllabus, exams and playlist progress | Cross-device changes |
| Quiz | Question parsing, answering, explanations and revision flow with test data | Generation blocked by missing key. Daily quota unverified |
| Screen time | Permission prompt, time windows, totals and distracting app selection with simulated usage | Comparison with a timed usage sample |
| Reminders and wake alarm | Scheduling logic, daily toggle, wake settings and dismissal with test services | Locked-screen ringing, repeats and reboot |
| Accounts and sync | Task and study merge rules, deletion handling and local persistence | Two devices editing concurrently |
| Crash reporting | No live check | Delivery to Sentry with a configured DSN |

## Physical Android 15 device

The installed 1.6.0 app displayed the Today, Yesterday and Last 7 days
screen-time views with Usage Access enabled. The weekly view showed a
daily average. The installed app was signed out.

A separate debug installation (`com.devora.devora.deviceqa`) used the
updated code, real local storage, the development backend configuration
and Android services. The test driver used both UI actions and direct
calls to app services. Sentry was disabled in this installation.

| Device check | Result |
| --- | --- |
| Home, theme and Insights | Home and Insights rendered and the theme switched |
| Task lifecycle | Added, completed, deleted, restored and edited a task. The edit survived relaunch. Next free slot scheduled a task for tomorrow |
| Task notification | Android registered the reminder and posted the notification. Removing a new task canceled its pending alert |
| Focus | Started, paused, resumed and stopped. Pause canceled the alert. A shortened session finished, posted a notification and persisted |
| Dev Track | Fetched both public profiles on the phone and restored GitHub data after restart |
| Weekly goal | Saved a five-hour goal, restored it and edited the target to six hours |
| Study | Created a sheet and checked one of two items, recorded one present and one absent class, and advanced a playlist. All three retained progress after restart |
| Daily reminder | Android registered and canceled the schedule. Delivery at the daily time was not observed |
| Test wake alarm | A shortened probe checked too early. The standard 10-second test reached the native ringing state and dismissal cleared it |
| Account and quiz | A signed-out quiz request displayed the sign-in prompt. Email registration, confirmation and re-login succeeded in the QA build |
| Usage permission | The separate installation displayed the permission prompt without access |

The QA session survived an app update. Supabase returned four task rows,
one focus session and three study documents. After emptying the QA lists
locally, sync restored the edited task, focus history, sheet, attendance
and playlist progress. A temporary task was deleted remotely and stayed
deleted on the next sync. Sign-out succeeded. The QA package was removed.
The separate test account and its sample records remain in Supabase.

No physical test covered overnight sleep detection, locked-screen repeat,
reboot, actual sound volume, or delivery to Sentry. iOS and web were not tested.

## Call and unlock timing

Run the four native timing tests from the repository root.

```bash
(cd android && ./gradlew :app:testDebugUnitTest --tests com.devora.devora.WakeResetPolicyTest)
```

All four passed using simulated elapsed time, lock states and call states.
They cover notification wakes, repeated short unlocks, a call just before
the five-minute threshold, proximity screen changes and relocking.

For a live check, note the scheduled time in the sleep notification. Receive
a call, talk for more than five minutes, hang up and lock the phone. Check
that the deadline is unchanged. Then keep the phone unlocked outside a call
for five minutes and check that the next lock during the night window
establishes a new deadline. A real incoming call remains unverified.

## Built-in alarm sound check

The signed Android release contains all three WAV files, verified byte for
byte. An isolated build on the same phone played Pulse, Sunrise and Bells
at 25%, then scheduled Sunrise at 30%. Android recorded four MediaPlayer
starts using the alarm stream. The ten-second alarm entered the ringing
state and released the player on dismissal. The device's broken system
ringtone was left unchanged. Acoustic loudness was not measured. Widget tests cover stopping the preview automatically,
stopping manually, changing volume, saving, canceling and loading old settings.

## Regression tests

Three cases in `test/state_test.dart` failed before the fixes.

- Pausing just after the deadline now records one session at its scheduled end.
- Pausing while notification permission is pending keeps the focus alert canceled.
- Deleting a task while permission is pending keeps its reminder canceled.

## Repeat the checks

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter test tool/live_profiles_test.dart
flutter build apk --debug --dart-define-from-file=env/dev.json
```

The live test uses public profiles and needs internet access. It runs
separately so an external outage cannot fail the offline suite.

## Additional Android checks

Use a test account and a build configured with `env/dev.json`.

1. Sign in on two devices. Create and edit a task and sheet offline, reconnect,
   then verify edits, deletions and a completed focus session on both devices.
2. After configuring the secret, generate a quiz in each mode. Verify explanations, offline revision and
   the quota response in a test environment with a low daily limit.
3. Test notification permission denial and approval. Schedule a reminder,
   background a focus session and check that each alert arrives only once.
4. Set a short wake test, lock the phone, wait for a repeat and dismiss it.
   Check the daily reminder again after reboot.
5. Grant Usage Access, use an app for a measured interval, then compare the
   reported time and distracting-app total. Revoke access and check the prompt.

See the [roadmap](ROADMAP.md) for current implementation and deployment status.
