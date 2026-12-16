# Devora Roadmap

Goal: one Android app that tracks a student's whole journey — study, coding,
focus, academics, placement prep — alone and with friends/teams, and keeps
them motivated with targets, streaks and reviews.

Target platform: **Android first** (tested on moto g34 5G, Android 15).
Production-ready means: signed release builds, crash reporting, CI, privacy
policy, and no secrets inside the app.

## Version 1.8

Smart revision, adaptive planning, a weekly performance comparison and three offline quiz sets are implemented. Live AI quizzes were verified on the replacement Supabase project. See [setup and limits](README.md#new-in-18).

## Implementation status

See [feature verification](TESTING.md) for the latest checks. Counts and
device test notes below describe the original milestones.

| Done | What |
|---|---|
| ✅ | Tasks (add, due dates, filters, swipe-delete + undo), focus timer, home score, insights, light/dark theme, local persistence, 25 tests |
| ✅ | Bottom navigation shell, Android + iOS + web platform folders |
| ✅ | Phase 1 (part 1): Supabase project + schema with RLS, email sign-in, two-way sync of tasks & focus sessions, task reminders, daily study alarm, kill-proof focus timer with "done" notification, release signing, env config, Settings screen |
| ✅ | Time planning (v1.2.0): start time + duration per task, "Next free slot", overlap warnings, reminder at start / 10 min before / custom, tap a task to edit, Home "Today's plan" with Now/Next card, tasks sorted in plan order (Supabase: `start_at`, `duration_minutes`) |
| ✅ | App icon (adaptive + monochrome + notification icon), GitHub Actions CI (analyze, test, release APK build), 46 tests |
| ✅ | Phase 2 (part 1, v1.3.0): Dev Track with live GitHub contributions + LeetCode solved/difficulty/calendar (public data, no tokens, fetched on device, cached offline), streaks, heatmaps, weekly combined chart |
| ✅ | Sentry crash reporting (v1.3.1, DSN from env, no PII)
| 🧪 | Auto wake alarm (v1.4.0): screen-off inside a night window counts as sleep; rings after the chosen sleep length (capped at a latest wake time), repeats every N min until "I'm awake" in the app; native foreground service + alarm-clock alarms — device test pending |
| ✅ | Phase 3 (v1.5.0): weekly goals (focus, tasks, LeetCode solved, GitHub contributions) with progress rings and on/behind pace, XP & levels, activity streak, last-week review; cards on Home and Dev Track — device test pending |
| ✅ | Phase 4 (v1.5.0, local): Study hub — sheets (paste a list; done / revise / notes), subjects (attendance with "can miss N / attend N", syllabus checklist, exam countdown), YouTube playlist progress (manual ticks) — device test pending |
| ✅ | Phase 5 (v1.5.0): AI quiz — Supabase Edge Function `quiz` calls Gemini (key only in function secrets, per-user daily limit), 3 modes, explanations, wrong answers → offline revise list — the replacement project stores `GEMINI_API_KEY` in Edge Function Secrets, all three modes verified on Android |
| ✅ | Phase 7 (v1.5.0, part): Screen time — per-app foreground time via UsageStatsManager (Usage access), today / yesterday / 7-day average, distracting apps (editable) — device test pending at that milestone |
| ⏳ | Phase 1 (rest): enable and verify Google sign-in, drift database (deferred until data volume needs queries — see below) |
| ✅ | v1.6.0: streak freezes (1 per 7 active days, max 2) and 11 badges (3); Study hub sync to Supabase `user_docs`, last-write-wins with tombstones (4); AI quiz model → `gemini-3.5-flash-lite` (2.5-flash closed to new keys) — device test pending |
| ✅ | v1.7.0 adds daily planning, finite recurring task series, optional Android Strict Focus, on-device sleep estimates and a placement tracker. See [setup and limits](README.md#new-in-17). |
| 🧪 | Implemented and tested locally: AKTU links and admin review, friend requests and focus comparison, study teams and shared checklists, AI question sheets, Google OAuth and email confirmation callbacks. Backend deployment and device verification are pending for this batch. |
| ⏳ | Pending: direct PDF uploads, friends’ streak and sheet-progress comparisons, FCM, the broader admin panel, and Strict Focus Play distribution review. |

See [the replacement backend test](TESTING.md#new-supabase-project) and [the feature batch checks](TESTING.md#study-and-social-feature-batch).

## Phases

### Phase 1 — Foundation (do first)
- Local database: **drift** (SQLite) replacing shared_preferences — deferred:
  current data (tasks, sessions) is small and fully synced to Supabase; move
  to drift when Phase 2 brings thousands of rows (contributions, submissions,
  timeline) that need indexed queries
- Backend: **Supabase** (auth, Postgres with row-level security, realtime, storage, edge functions)
- Login (Google / email)
- Local notifications: task reminders, daily study alarm, streak-at-risk alert
  (`flutter_local_notifications`; Android 12+ exact alarms need permission)
- Focus timer that survives the app being killed (wall-clock end time +
  scheduled "session done" notification, Android foreground service)
- Environment config: `--dart-define-from-file=env/dev.json` / `env/prod.json`
  (real files gitignored, `env/example.json` committed)
- Release signing (keystore kept outside git), Sentry/Crashlytics, GitHub Actions CI

### Phase 2 — Integrations
- **GitHub**: official GraphQL API (contribution calendar, commits, PRs) → real Dev Track
- **LeetCode**: unofficial public GraphQL (`leetcode.com/graphql`) fetched by a
  server function daily — may break if LeetCode changes it
- Unified daily timeline + date-wise heatmaps

### Phase 3 — Goals & motivation
- Goals ("300 LeetCode by March", "4h focus/day") split into daily targets
- Behind/ahead warnings, auto-suggested next target after achieving one
- Streaks (with freeze), XP & levels, badges, Sunday weekly review

### Phase 4 — Study content
- **Sheets**: DSA/custom sheets with done / revise / notes per item, % complete
- **Academics**: subjects, syllabus checklist, exam countdown, attendance, assignments
- **YouTube playlists**: YouTube Data API v3 gives videos + durations. The API
  can't read watch history, so progress = manual tick or in-app player tracking
- **AKTU notes & study material**: upload PDFs to Supabase Storage, organised by
  branch → semester → subject. Only upload material you have the right to share
  (own notes, or with permission/licence); link out to other sites instead of
  re-hosting their files.

### Phase 5 — AI study assistant
- Enter a topic → AI generates a **quiz** (MCQ with explanations) or a
  **question sheet** (concept → interview → placement level)
- Modes: understand the topic / interview prep / placement (aptitude, DSA, CS core)
- Wrong answers feed back into a "revise" list and the topic's progress
- Runs through a Supabase Edge Function that calls the Gemini API — the API key
  never ships in the app; per-user daily limits to control cost
- Cache generated sets so popular topics are reused

### Phase 6 — Social
- Friends (add by username), compare streaks / focus / sheet %
- Teams & study groups: shared sheets, who-completed-what, team leaderboard,
  weekly team target, push notifications (FCM)

### Phase 7 — Device tracking (Android only)
- Per-app screen time via `UsageStatsManager` (user grants Usage Access)
- Productive vs distracting time, focus-mode app blocking (Play policy review)
- iOS cannot read raw screen time — iOS gets manual/in-app tracking only

### Phase 8 — Admin panel
- Web dashboard (Flutter web or Next.js) on the same Supabase backend
- Manage users, uploaded notes/material (approve/reject), sheets, quiz content,
  reports; admin role enforced by Supabase row-level security, not by the UI

## Decisions
1. Backend: **Supabase** — project `devora` (ref `phwjnusuwrdycxnvmqow`, eu-west-1, free plan)
2. Admin panel: **Flutter web**
3. AI: **Google Gemini API** (free tier), called only from a Supabase Edge Function; key stored as a function secret
4. Study material: link to and credit source sites; only host files whose licence or owner allows redistribution

## Still open
1. Final Android applicationId (currently `com.devora.devora` — cannot change after Play Store release)
2. Enable and verify the implemented email confirmation deep link and Google provider in the deployed Supabase project
