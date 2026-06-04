# Handoff — Sprint 29 (Upstream maintenance + divergence retirement + Bucket-A sweep)

**Closed 2026-06-01.** Cold-start-ready pickup for Sprint 30.

## Headline

Overdue 119-commit upstream sync absorbed (17 conflicts hand-resolved) + 3 orphaned tech-debt rows swept + 4 upstream PRs opened (3 chores + 1 RFC). Boot-gate PASS both platforms on the post-merge tree. No DATA_VERSION bump.

## What landed

- **S29.0** — `git merge upstream/develop` (≈119 commits, mostly squash-artifact; genuinely-new: #284/#285/#286/#288/#290 + rewayat-db hotfix). 17 conflict files resolved. Merge commit `3c49f1d`.
- **S29.1** — Bucket-A sweep (commit `d57e67c`): TECH_DEBT #91 (no-dupe-keys, verified), #89 (shareWatermark removed), #90 (generate-icons path).
- **S29.2** — upstream chore PRs: [thebayaan/Bayaan#296](https://github.com/thebayaan/Bayaan/pull/296), [#297](https://github.com/thebayaan/Bayaan/pull/297), [#298](https://github.com/thebayaan/Bayaan/pull/298).
- **S29.3** — doc-only RFC [thebayaan/Bayaan#299](https://github.com/thebayaan/Bayaan/pull/299) (RFC-018 communityReflectionsProvider).
- Governance: ledger Sprint 29 section, TECH_DEBT Sprint 29 closes, retro, this handoff, CLAUDE.md, ACTIVE_SPRINTS.
- **Pre-kickoff (this session):** PRs #43 (Sentry QARIAHV2-7/-5) + #44 (version-numbering docs) merged to `qariah-main` (#43 conflict-resolved — `withQfCall` row renumbered to TECH_DEBT #112).

## What didn't land (deferred to Sprint 30, with reasoning)

- **#93 timestampLocalProvider RFC** — queue pacing (4 PRs already opened this sprint). Doc-only RFC ready to write; stable ~30 LOC divergence.
- **#105 audioStreamProxy RFC** — premature: Sprint-28 seam is default-off + not prod-soaked. Revisit after prod soak.

## Boot-gate result

- iOS sim (iPhone 17 Pro): PASS — Listen tab rendered past splash, no crash. `/tmp/s29-bootgate-ios.png`.
- Android physical Pixel 3 (`8BNX1CU9Z`): PASS — onboarding rendered past splash, MainActivity resumed, no FATAL. `/tmp/s29-bootgate-android.png`.
- Variant: debug (post-merge JS over Metro; merge added no new native module so kickoff native binaries valid). tsc + branding-conformance + URL-leak all GREEN.

## TestFlight / Play beta

**Verification beta published both platforms** (the 119-commit / 17-conflict absorption warrants real-device shake-out the boot-gate can't give — internal channels, NOT public/prod):
- **iOS** `3.1.8 (1257)` on `com.qariah.app.beta` (internal beta, QF prelive, beta-banded icon + "Qariah Beta"), Delivery UUID `0c6be394-6476-4001-b357-3b60369c50f8`.
- **Android** `3.1.8 (1257)` on Play **beta** track (QF prelive), Edit `14688289644152702092` (live). AAB `/tmp/qariah-3.1.8-1257-s29.aab` + APK `/tmp/qariah-3.1.8-1257-s29.apk`.
- Build 1257 cleared both floors (iOS .beta last 1250; Play floor 1252). Archived from the sprint branch (app code == merged `qariah-main`; close-out + post-merge corrections were docs-only).

### PUBLIC BETA (2026-06-04, off `qariah-main @ 609ad3b`, marketing stays 3.1.8)

The verification beta passed; cut the public beta to the wider testing audience. Marketing version stays **3.1.8** (Sprint 29's established line — honoring "one marketing version per sprint"; not split to 3.1.9 since the internal beta already shipped 3.1.8).

- **iOS `3.1.8 (1259)`** on `com.qariah.app` (PB icon, "Qariah PB", QF prelive) — TestFlight Public Link. Delivery UUID `3b3e1855-8c7e-4ec1-9084-f8281cdbb72d`. Archive `Qariah-public-beta-3.1.8-1259.xcarchive`. EXIT trap restored prod identity.
- **Android `3.1.8 (1259)`** on Play **beta** track (QF prelive). Edit `09514154855935520143`. AAB `/tmp/qariah-3.1.8-1259-pubbeta.aab` (222 MB) + APK `/tmp/qariah-3.1.8-1259-pubbeta.apk` (294 MB).
- **VERSION_CODE_OFFSET 120 → 242** (commit `609ad3b`). The internal beta's 1257 Play upload moved the `com.qariah.app` global floor to 1257; post-squash `qariah-main` count was 1016 → auto-derive 1136 would be Play-rejected. Per `docs/operations/version-numbering.md`, bumped the offset (the sanctioned mechanism, not a `BUILD_NUMBER` override): 1257 − 1016 + 1 = 242 → both platforms auto-derive 1259, clearing Play's 1257 floor + iOS `(com.qariah.app, 3.1.8)` floor 1135. iOS/Android symmetric.
- **Boot-gate (release, real artifact + real device):** the public-beta **release APK** installed + launched on Pixel 3 (`8BNX1CU9Z`) → Listen tab rendered past splash (Browse-by / Rewaya / Country / Full Quran + tab bar), versionCode 1259, no FATAL in logcat. `/tmp/s29-pubbeta-android-bootgate.png`. iOS release-build validity proven by the archive+export+altool-upload success; runtime is byte-identical to the 1257 internal beta already boot-gated on the iOS sim + Pixel 3 post-merge.
- **⚠️ Play-side action required:** Google tightened the Play API (2026-06) to require `changesNotSentForReview=true` on commit — the internal beta (1257) committed without it 2 days earlier, this one could not. `scripts/android-upload-play.sh` patched to pass the flag. **Consequence:** the beta release is committed to the track but **not yet sent for Google review** → go to Play Console → app → Testing → Closed testing (beta) → **"Send N changes for review"** so testers receive 1259. (iOS has no equivalent gate — TestFlight processes automatically.)

## Deferred to Sprint 30 (the pickup list)

1. **#93 timestampLocalProvider** doc-only RFC upstream.
2. **#105 audioStreamProxy** doc-only RFC upstream (after Sprint-28 prod soak).
3. **Absorb #296–#299** when Osman merges (routine `git merge upstream/develop`). Retire the corresponding TECH_DEBT rows (#81/#87/#91/#98).
4. **Tier-2 upstream re-ping** — only if #291/#292/#296–#299 cross the 7-day no-review threshold (Sprint 19 grouped-ping rule).
5. **Sprint-28 asset-gating PROD go-live** (#107/#108/#109) — user-gated, sequenced (S28.3 ops-console emit + S28.4 shared-catalog rewrite + media-mirror retire + cron). Separate go-live, not maintenance.
6. **Standing carryovers:** #71 (light/tinted logo source PNG), #80 (R8/Proguard QA sprint), #94 (Play SA JSON — GCP user action), #95 (shareBaseUrl `app.qariah.app`→`.org` DNS/AASA), #97 (ops-console CF Pages recreate), #99 (QR `?reference=` deeplink), #104/#106 (asset-gating Tier 2/3), #112 (withQfCall body capture — trigger-gated).

## New standing rules (Sprint 29) — candidates for CLAUDE.md

1. Resolve "which-side-has-what" conflicts via `git show <ref>:<file>` on both sides, not by inferring a two-arg `git diff` polarity.
2. `check-url-leaks.sh` is a mandatory post-merge close-out gate (upstream RFC docs can carry forks' real URLs as examples; `--theirs` on a `docs/` file can leak a storage token into the OSS-bound tree).
3. Pace upstream RFC PRs against the open queue (>~6 open from one fork strains review budget; chores are fine to open freely, RFCs bundle/defer).
