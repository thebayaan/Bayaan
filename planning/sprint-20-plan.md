# Sprint 20 — Plan

**Status:** Drafted in parallel with Sprint 19 wrap-up. **Not kicked off yet.** Move into the proper S20 worktree at kickoff via `/qariah-sprint-kickoff`. Suggested branch name: `sprint-20-qariah-ayah-range-and-android-icons`.

**Branch off:** `qariah-main` after S19 wrap fully lands.

## Context — what was in S19 vs what's in S20

Sprint 19's TestFlight beta (`3.1.4 (975)` on `com.qariah.app.beta`, uploaded 2026-05-17) drove **two user-feedback rounds**, both wrapped as part of S19's close:

- **Round 1** — PR [#29](https://github.com/omar-zarka/qariah-v2/pull/29) ("S20 user-feedback round 1"). Five fixes from the 2026-05-17 user-test pass: long-press Edit/Remove Note, Continue-Reading dedup, Notes-collection sheet timing, defer-one-frame on Notes tap, BETA-banded AppIcon + "Qariah Beta" display name. Merged 2026-05-18. The "S20" prefix in the PR title is a misnomer — it's part of the S19 close, not a S20 story.
- **Round 2** — wrapped directly on `qariah-main` during S19 close (per user direction 2026-05-18).

This sprint plan (S20) is everything **after** those two rounds — ayah-range UI, onboarding copy refresh, Android safe-zone fix, upstream maintenance, beta TestFlight cycle. Nothing on this list was visible to the round-1 / round-2 testers; they're net-new for the next beta build.

---

## Goal

Make the v1 ayah-range backfill visible in-app, audit/remediate the 326 pre-existing partial recordings so the new UI tells the truth about every cell, fix the Android launcher-icon + splash-icon edge-clipping (long-standing — durable safe-zone math fix), and ship the onboarding-copy refresh from the 2026-05-18 beta walkthrough. Close with a fresh beta TestFlight on `com.qariah.app.beta`.

## Pre-conditions (verify at proper kickoff)

- [ ] S19 wrap fully landed on `qariah-main`.
- [ ] Round-2 user-feedback queue closed out as part of S19 wrap (per user direction 2026-05-18; not S20).
- [ ] Fresh worktree at `~/claude/qariah-v2-sprint-20` (or similar) — the earlier `-r2` worktree was removed during S19 wrap.

## Stories

### S20.1 — Render `surah_metadata` ayah-range in app UI (TECH_DEBT #69, user-priority)

The schema and data shipped in the S19 off-sprint patch. The app currently ignores `surah_metadata` entirely. This story makes it visible across three surfaces + handles the URL fallback.

| Sub | Acceptance |
|---|---|
| **S20.1a** Reciter profile surah list | Surahs whose `surah_metadata[s].is_full === false` show a badge or `"ayahs N–M"` substring. Absent entry = full (back-compat). Verify against Bouchra Ferhat / Al-Baqarah (single-ayah cell). |
| **S20.1b** Now-playing screen | When active track is partial, ayah range surfaces as subtitle (or similar). Falls back to standard surah title when `surah_metadata` absent. |
| **S20.1c** Audio URL construction | `services/dataService.ts` (or the audio-URL builder it delegates to) fetches `{server}/{surah}-{from}-{to}.mp3` when `surah_metadata[s].is_full === false`. Default path unchanged for full recordings. **Run `upstream-first-refactor-check` first** — partial-recitation support feels like multi-tenant infra Bayaan could absorb. |
| **S20.1d** Audit + remediate 326 pre-existing partials | Extend `scripts/verify-catalog-urls.ts` to also probe the unsuffixed path for each `surah_metadata[s].is_full === false` row. For each: (a) if unsuffixed `{server}/{surah}.mp3` exists and matches the v1 partial bytes → update catalog `surah_metadata[s].range` lookup so the in-app URL builder points at the existing unsuffixed file (cheaper); (b) if the unsuffixed path is missing → re-upload to the new suffixed convention. Decision per-row. Land the catalog rewrite via the Sprint-16 4-key chokepoint + bump `DATA_VERSION` + upload via `scripts/upload-catalog.mjs`. |

**Acceptance for S20.1 as a whole:** in sim, every one of the 326 partial cells either plays correctly OR shows a clear "partial recording" indicator. No "partial label + full audio" or "full label + partial audio" combinations remain.

### S20.2 — Android safe-zone fix + onboarding copy bundle

Two unrelated batches grouped because both are small, locally-scoped Qariah divergences from the same 2026-05-18 TestFlight beta walkthrough.

| Sub | Change | Acceptance |
|---|---|---|
| **S20.2a** Android safe-zone math fix (launcher icon + splash) | **Diagnosis** (verified 2026-05-18): the Android launcher icon and the Android 12+ splash both crop the right side of Qariah's C glyph because the source PNGs put the logo outside the platform safe zones. (a) Adaptive-icon foreground safe zone = 66dp / 108dp = **61%**; current `assets/branding/adaptive-icon.png` recipe puts logo at **70%** (`-resize 720x720` inside `1024x1024`). README text claims 62% but the recipe drifted. (b) Android 12+ `windowSplashScreenAnimatedIcon` viewport = 192dp / 288dp = **66.7%**; current `splash-icon.png` is at 50% (`-resize 600x600` inside `1200x1200`) — within math but visually large + the C's asymmetric opening pushes against the mask. **Fix:** edit recipe in `assets/branding/README.md` to (1) `-resize 560x560` for `adaptive-icon.png` (55%, matches iOS legacy scale — one number for all variants), (2) `-resize 360x360` for `splash-icon.png` + `splash-icon-dark.png` (30%, quiet Bayaan-style splash + safe margin). Add safe-zone math as code comments INSIDE the recipe so a future regen can't re-introduce the drift. Re-run recipe + `npx expo prebuild --platform android --no-install` to regenerate `drawable-*/splashscreen_logo.png` + `mipmap-*/ic_launcher_foreground.webp` at all densities. iOS untouched. | Pixel emulator (round mask) + Samsung-style squircle: full C visible with margin. Cold-boot splash: logo visually quieter than today, no edge clipping. README recipe carries safe-zone math comments. |
| **S20.2b** "A Curated Catalog" card body | Current: `"Launching with four reciters across multiple narrations: Zaynab Talha, Muna Abdifatar, Hajar Boussaq, and Safa Ghoulem. More on the way."` → New: `"Curated with over 60 women reciters across the world and across several narrations. And more on the way."` (Using canonical "women" plural + "narrations" spelling per brand conventions established in the Welcome copy. User typed "woman" + "narations" in the request; flag at kickoff if either intended otherwise.) | New body renders on the onboarding card; reciter-name list gone. |
| **S20.2c** "Follow Along" card body tail | Current ends `"…Available for select reciters at launch, expanding soon."` → New ends `"…Available for Zaynab Talha, expanding soon insha Allah."` Canonical spelling verified `Zaynab Talha` (y, not i) in `assets/data/catalog.json:3566`. | New tail renders; spelling matches catalog. |
| **S20.2d** Welcome screen body | Current: `"The first Qurʾan app celebrating contemporary women reciters — bringing voices long unheard to a global audience."` → New: `"The first Qurʾan app celebrating contemporary and historical women reciters — bringing voices long unheard to a global audience."` | New body renders on the Welcome screen. |

### S20.3 — Upstream maintenance (Tier 2)

Conditional, in order:

- **If [thebayaan/Bayaan#261](https://github.com/thebayaan/Bayaan/pull/261) (RFC-008 doc-PR) has cleared shape review:** ship the RFC-008 code-PR. Sprint 19's `components/hero/ListenTabTopGrid.tsx` is the natural reference implementation.
- **If [thebayaan/Bayaan#262](https://github.com/thebayaan/Bayaan/pull/262) (RFC-009 doc-PR — content-provider seams) has merged:** Qariah-side adoption of the seams.
- **Otherwise:** polite re-ping cadence — if ≥ 7 days since the Sprint-19 grouped comment at [#251](https://github.com/thebayaan/Bayaan/pull/251#issuecomment-4473846638) with no PR movement, post a single follow-up comment. Respect the Sprint-19 standing rule: grouped > fragmented.

### S20.4 — TestFlight beta cycle

After S20.1 + S20.2 land, archive + upload a fresh `com.qariah.app.beta` build via `scripts/ios-archive.sh --beta --upload`. Beta variant scaffolding from PR #29 (BETA-banded AppIcon + "Qariah Beta" display name) should carry through; pre-flight verifies `ios/ExportOptions.beta.plist` exists (per Sprint-19 standing rule #5).

Marketing version: 3.1.4 stays (already shipped 975 to beta); build number derives from `git rev-list --count` at archive time. If count drops below 975 due to rebase ordering, follow the Sprint-14 standing rule and bump marketing 3.1.4 → 3.1.5.

## Out of scope (Bucket C, deferred)

| Row | Reason |
|---|---|
| #53 | QF public OAuth client registration — external coordination with Quran Foundation. |
| #56 | Speculative XF for `addFavoriteRecitersBatch` — wait for Bayaan to signal need. |
| #29 | Play Store keystore handoff — external (v1 dev). |
| #30 | Phone screenshots — pair with the next prod TestFlight cycle, not the beta one. |
| #34 | Apple Connect symbol upload warnings — accepted with rationale. |
| #36 | Mushaf timing coverage for 62/63 reciters — multi-week external. |

## Divergences planned

| Surface | Note |
|---|---|
| `data/reciterData.ts` `SurahMetadata` interface | Already shipped in S19 off-sprint patch; no S20 change. |
| `services/dataService.ts` audio URL builder | Net-new partial-path branch. Run `upstream-first-refactor-check` before treating as Qariah-only. |
| Reciter profile surah-list cell badge / range string | Likely Qariah-only first. Candidate XF-NNN if Bayaan shows interest. |
| Now-playing subtitle override | Same — Qariah-only first, XF candidate if upstream surface allows. |
| Android adaptive-icon + splash safe-zone scaling | Qariah-only (PNG content + recipe). Not an upstream divergence — Bayaan's logo geometry happened to fit the inherited template; Qariah's C didn't. |
| Onboarding copy (S20.2b/c/d) | Qariah-only marketing strings by design. No XF candidate. |

## Boot-gate plan (per hard-rule #5, non-optional)

- `tsc --noEmit` ✅ clean.
- Branding-conformance lint ✅ clean.
- `expo export --platform android` ✅ clean (Sprint-17 JS-bundle proxy).
- **Android emulator full launch is required this sprint** (not just JS-bundle export) — S20.2a touches native assets. Verify full C visible in launcher tile + splash on Pixel emulator. If a Samsung-style squircle emulator is available, verify there too.
- iOS sim Debug past splash ✅ — verify (a) all three onboarding copy edits render; (b) Bouchra Ferhat / Al-Baqarah cell shows the new badge + plays correctly.
- iOS Release archive → TestFlight beta ✅ — uploaded, ASC processes, app pingable as "Qariah Beta" with the BETA-banded icon.

## Open questions to resolve at kickoff

1. Which now-playing component owns the title/subtitle? (Cross-reference with the Sprint-19 ListenTabTopGrid pattern — probably reuses a Bayaan upstream component.)
2. Is the unsuffixed `{server}/{surah}.mp3` path for the 326 pre-existing partials always populated, or are there genuine 404s that need a v1 → R2 backfill? `scripts/verify-catalog-urls.ts` answers this.
3. For S20.2a: any Samsung-style squircle emulator available, or do we boot-gate launcher icon on Pixel circle only? Pixel-circle pass is necessary but not sufficient — the tighter Samsung mask is the historical clipper.

## Related artifacts

- TECH_DEBT row [#69](../TECH_DEBT.md) — full background on the schema, the audit results, and the user-priority signal.
- `planning/handoffs/handoff-sprint-19-offsprint-patch.md` — primary input to S20.1.
- `planning/handoffs/handoff-sprint-19.md` — Sprint 19 main close + Sprint 20 deferred-list.
- `/tmp/sprint-19-backfill/dup-review.csv` + `misses.csv` — 70 dup-cell winners + 89 misses for ops-team triage. Not in S20 scope but worth a glance during 1d audit.
- `assets/branding/README.md` — splash + icon regen recipe. S20.2a edits this file (recipe + safe-zone math comments).
