# Retro — Post-Sprint-33 follow-on (2026-06-11, same day as the S33 close)

A same-day work burst after Sprint 33 closed (PR #155 → `aec8b02`, governance `88373a3`).
Five items: one merged code fast-follow, two field-data investigations, one repro campaign,
one upstream-queue decision. Companion docs: `planning/handoffs/handoff-sprint-33.md`
§"Post-close follow-on (2026-06-11)" + `planning/playback-freeze-investigation-2026-06-11.md`.

---

## 1. Battery-prompt v2 fast-follow — MERGED (PR [#156](https://github.com/omar-zarka/qariah-v2/pull/156), squash `c5ddce2`)

**What was done.** The S33.2 battery-unrestrict prompt was strictly one-shot — both buttons
persisted a dismissal forever, stranding any user who dismissed without actually flipping
Battery usage to "Unrestricted". Replaced with a BOUNDED re-prompt:

- `store/backgroundPlaybackStore.ts` moved from `{stopDetected, promptDismissed}` booleans
  to `{lastKillAt, lastPromptAt, promptCount}` timestamps, with a zustand persist
  `version: 1` migrate from the 1301 v0 shape (a dismissed v0 prompt maps to "shown once
  just now" → upgrading users are not immediately re-prompted).
- `hooks/useBackgroundPlaybackPrompt.ts` policy: first kill prompts immediately; afterwards
  only a NEW kill ≥7 days after the last prompt re-prompts; hard cap 3 showings ever,
  recorded at display time (not button press). Recurring kills are the only available
  "still broken" signal — Android exposes no API to read the restriction state.
- New exported `showBackgroundPlaybackGuide()`; `app/(tabs)/(d.settings)/index.tsx` gained
  an Android-only Settings → Audio & Playback → "Background Playback" row opening the same
  guidance — always discoverable, independent of the prompt bounds.
- `markStopDetected()` renamed `recordKill()` at both call sites (`app/_layout.tsx`,
  `services/audio/ExpoAudioProvider.tsx`).

**Verified:** `tsc` + prettier + jest 13 suites / 128 tests. Telemetry unchanged — the
1300-vs-1301 soak comparison is not perturbed. Android release boot-gate: in progress at
close-out, result recorded separately.

**Learned.** A user-facing remediation prompt for an OS setting we can't read must be
bounded by *recurrence of the symptom*, not by a one-shot dismissal — and the permanent
Settings row is the pressure-release valve that lets the prompt stay conservative.

## 2. Play crash-rate attribution — the Android-16 rise is v1, not v2

**What was done.** The owner-worrying "user-perceived crash rate" rise on Android 16 in
Play Console was attributed via the **Play Developer Reporting API** (same service account
as publishing, `~/.android/play-service-account.json`): `crashRateMetricSet:query` split
by `versionCode × apiLevel` over May 15 – Jun 9 shows **every crash row is vc=35** — the
2022 Flutter 3.0.1 v1 app. vc=1251 (the accidental v2 prod publish) never appears. The
rise began ~May 20, a week *before* the 1251 publish (May 29). Android 15 falling while
16 rises = OS-upgrade composition effect; denominators are tiny (70–100 A16 users/day).
Top v1 clusters via `errorIssues:search`: ExoPlayer `shouldContinueLoading` OOM (48
reports / 46 users), `MediaCodec.getBuffer` OOM, `libflutter.so` SIGABRT/SIGSEGV, libc
aborts, ANRs in `FlutterJNI.nativeSurfaceDestroyed` / `com.ryanheise.audioservice`.

**Critical consequence.** Since 1251 was halted (Jun 8), Play production silently serves
the **ancient v1 3.0.1 again to new installs** — the v1 user count is rebounding (300/day
May 25 → 70 Jun 3 → 100 Jun 9). The durable fix for vitals AND the broken acquisition path
(spreadsheet user 10: "no install or beta option") is **promoting the soaked 1301 to
production** after the soak verdict. Whole-app rate ~4% vs Play's 1.1% bad-behavior
threshold = store-ranking penalty risk until then.

**Tool kept:** `scripts/play-vitals.mjs` (cleaned from the three /tmp probes; `rates` +
`issues` subcommands, read-only reporting scope, dependency-free).

**Learned.** The Console chart aggregates ALL versions and hides composition effects;
the Reporting API answers "which version / OS is crashing" in minutes. And a *halted*
Play release is not neutral — it re-serves the previous completed release.

## 3. Tester playback-freeze — investigated discretely; B3 attribution RETRACTED

**What was done.** Full doc: `planning/playback-freeze-investigation-2026-06-11.md`
(commits `ddb61fb` + `151a1c1`). Video forensics on the tester's original reports, then
A/B repro on the A35: **no repro on EITHER his exact pre-B3 vintage (1250, recovered from
a /tmp sideload stash) or current (1303)** — pause ~190ms on both, zero Choreographer
skips.

**What was retracted, and why it matters.** The initial write-up attributed the freeze to
Sprint 30's B3 (playback-tick re-render storm, fixed by store selectors) — a plausible,
satisfying story: both tester videos predate B3. The same-day addendum then ran the actual
pre-B3 build and the story didn't survive contact: 1250 is responsive on healthy
same-OEM-family hardware. The attribution was downgraded to **device/environment-specific
to his A55** in the addendum rather than quietly edited away. **The retraction matters
because probe-then-revise honesty is the whole value of the doc** — a confident
best-fit narrative left standing would have closed the investigation around the wrong
cause and nobody would have chased the tester's device again. (Same family as Sprint 20's
probe-then-revert rule and Sprint 30's "honest device measurement" headline.)

**New fact after the doc:** an owner screenshot shows the tester's A55 (SM-A556E) runs
**One UI 6.1 / Android 14** — the SAME OS family as our A35 (SM-A356U1, One UI 6.1,
Android 14, Apr-2025 kernel vintage). OS mismatch is eliminated; his device
state/environment is the remaining variable. His device has **ZERO Sentry events ever** →
he has never run the 1305 diagnostic APK. **Getting him to run it is the gating action**
— not more code archaeology.

## 4. Boot-hang class (7 of 11 spreadsheet users) — does not repro on owned hardware

**What was done.** The May-15 build (vc952, recovered from the same /tmp stash) was
fresh-installed on the A35: online AND offline cold-start both reach onboarding in ~6s.
The "stuck on logo 10+ minutes" class does not reproduce on Android 14 / One UI 6.1.
All named stuck hardware is **One UI 7 / Android 15–16** (Galaxy S25 Ultra, S23+, A16) —
a fleet we don't own. Sentry field data (14d): `slow-cold-start` QARIAHV2-G = 16 events /
12 users (OnePlus 8 Pro Android 11 still firing on **1301**; Redmi 220733SI Android 12;
plus our own A35 test builds), with breadcrumbs showing init *progressing* —
slow-but-completing, i.e. the **deferred-DB-imports cold-start lever** (Sprint 31
carryover) is the fix for that cohort. `boot-not-completed` QARIAHV2-W = 1 user / 14d.

**Plan:** Samsung Remote Test Lab (free remote real S25-class devices) for an Android
15/16 repro attempt (TECH_DEBT #140); the #102 force-reveal watchdog on 1300/1301
protects affected users meanwhile. The field signal also seeds the **old-device &
Android-version compatibility story** queued as a next-sprint headline (TECH_DEBT #142).

## 5. Upstream PR queue check + bg-audio upstreaming decision

All 4 maintainer-commented Bayaan PRs (#291/#292/#299/#302) have fix commits as branch
HEADs + replies posted (Jun 11); the 5 others (#298/#300/#301/#303/#304) have no
maintainer comments yet. Queue = **9 open** (above the S29-rule-#3 strain threshold).
**Decision recorded:** upstream the bg-audio detection + prompt core to Bayaan as ONE
focused PR only AFTER the 1300-vs-1301 soak verdict and after the queue drains below ~6.
Bayaan has Sentry/MMKV/AnalyticsService; it lacks the playback sentinel; the prompt copy
already reads `branding.appName`, so the lift is mechanical once gated. (Ledger rows
updated accordingly.)

---

## Standing-rule candidates (added to CLAUDE.md as "post-S33 follow-on")

1. **The Play Developer Reporting API (same service account as publishing) answers "which
   app version / OS is crashing" in minutes** (`crashRateMetricSet` + `errorIssues:search`
   with `versionCode`/`apiLevel` dimensions) — use it BEFORE theorizing from the Console
   chart, which aggregates all versions and hides composition effects.
   `scripts/play-vitals.mjs` is the tool.
2. **A halted Play production release silently re-serves the previous completed release**
   (for Qariah: the 2022 v1) to new installs — halting is not neutral; supersede or re-cut
   promptly.
3. **Sideload APKs stashed in `/private/tmp` enabled a same-day pre-B3 A/B repro — but
   /tmp is volatile across reboots.** Archive one release APK per public build durably
   (TECH_DEBT #141).
4. **When a user reports a bug you cannot repro on matched-OS hardware AND their device
   has zero telemetry, the gating action is getting the diagnostic build RUN on their
   device — not more code archaeology.** (Tester SM-A556E: zero Sentry events ever.)

## TECH_DEBT delta

New rows **#139–#143**: #139 tester diagnostic-build run pending (Bucket C, owner-gated);
#140 Samsung One UI 7 / Android 15–16 repro gap → Remote Test Lab (Bucket B); #141 durable
APK archive (Bucket A); #142 old-device & Android-version compatibility story (Bucket B,
**next-sprint headline candidate**); #143 #119/#123 visual pass + spreadsheet player-sheet
items fold-in (Bucket B).

## Publish posture

**No publish — 1300/1301 soak in progress; fast-follow #156 rides the next cut.** The
next release action after the soak verdict is **promote 1301 → production**.
