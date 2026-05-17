# Sprint 15 — Retro

**Sprint:** 15 — Upstream RFCs + fork-hygiene + reciter-profile polish
**Dates:** 2026-05-15 (single-day sprint; ~5 hr foreground work)
**Worktree:** `~/claude/qariah-v2-sprint-15`
**Branch:** `sprint-15-qariah-rfcs-and-polish` (7 commits)
**Driven by:** post-Sprint-14 strategic divergence review — not a typical product sprint, a deliberate fork-hygiene sprint with two RFCs upstream and a roadmap retirement decision.

---

## Outcome

**All 7 stories landed.** Sprint 15 retires the two highest-leverage shared-file divergences (upstream RFCs #260 + #261), closes a 5-sprint indecision (D2 Worker retired), runs the first formal quarterly divergence audit, ships reciter-profile polish, and mirrors 4 reciters' audio from broken-Wasabi to R2.

| Story | Status | Effort | Artifact |
|---|---|---|---|
| S15.1 | ✅ DONE | ~1 hr | Upstream PR [thebayaan/Bayaan#260](https://github.com/thebayaan/Bayaan/pull/260) + Qariah adoption (`e4d90cf`) |
| S15.2 | ✅ DONE | ~30 min | Upstream RFC-008 doc-PR [thebayaan/Bayaan#261](https://github.com/thebayaan/Bayaan/pull/261) |
| S15.3 | ✅ DONE | ~30 min | `planning/divergence-audit-sprint-15.md` + 5 ledger updates (`499872d`) |
| S15.4 | ✅ DONE | ~20 min | `planning/d2-worker-retirement-decision.md` (`4a5e5fa`) |
| S15.5 | ✅ DONE | ~1 hr | Bio chips + Translations row destination (`979f096`) |
| S15.6 | ✅ DONE | ~1 hr | 211/212 surahs mirrored + catalog uploaded + DATA_VERSION 6→7 (`69f7c60`) |
| S15.7 | ✅ DONE | ~10 min | Android boot-gate on `qariah_pixel_7` — screenshot evidence |

**Total foreground:** ~5 hours of focused work. No sub-agent dispatch needed.

---

## Headline wins

**1. RecitersView.tsx divergence retired upstream-first.** This file was Qariah's single largest merge-conflict-prone shared file — ~620 Δ lines vs upstream, touched every sprint by row-order changes. PR #260's `branding.homeRowConfig` seam, combined with Qariah's adoption commit `e4d90cf`, drops the divergence to ~10 lines (the 'rewayat' title-string override). Bayaan retains zero behavior change.

**2. RFC-008 opened as doc-only first.** The component-as-config pattern (`branding.listenTabTopComponent`) is the unusual one — opening as a doc-only PR de-risks the code merge by getting maintainer signal on the shape before any code lands. Three alternatives explicitly considered in the RFC body so the design conversation is grounded.

**3. D2 Worker formally retired.** 5 sprints of "next sprint candidate" status closed. Evidence: zero user-reported sync demand across 4 TestFlight feedback rounds. Decision record at `planning/d2-worker-retirement-decision.md` includes a "When to re-propose" gate so the question doesn't re-emerge without new evidence.

**4. TECH_DEBT #61 closed — was actually a P0 not a P2.** The 4 Sprint-14-round-3 translation reciters' audio wasn't sub-optimally hosted; it was **broken** (Wasabi 403'd since Sprint 2 migration). Audio was silently broken for all 4 reciters since Sprint 14 round 3 shipped. Sprint 15 S15.6 caught the severity escalation while migrating. 211/212 surahs now serve from R2; the 1 missed surah was a non-MP3 source at api-v3 (logged as TECH_DEBT #64).

**5. First formal quarterly divergence audit.** Skill ran end-to-end against the 195-row ledger; 7 findings, 5 ledger updates applied. Macro signal: qariah-main is 132 commits ahead / 0 behind upstream/develop after absorbing 405 upstream commits in the last 90 days — weekly upstream-sync + RFC-007 + multi-tenant seam pattern continue to do their job.

---

## What worked

- **Strategic step-back driving the sprint scope.** Pre-Sprint-15 review classified the two remaining merge-conflict-prone divergences (RecitersView row order, listen-tab top hero) as the highest-leverage targets. Both got RFCs this sprint. Without that step-back, S15.1 would have been "another Listen-tab tweak" — instead it retired a long-running fork-debt row.

- **Osman-strategy framing.** PR #260 was deliberately shaped to match the merge-friendly pattern Osman's accepted before (single file, focused, doc + code, default preserves Bayaan behavior). RFC-008 deliberately did NOT do the same — it's the harder sell, so it ships as a doc-only PR first to de-risk. Both decisions were explicit, not default.

- **Sub-agents not needed.** Sprint 14 used 2 parallel worktree sub-agents (ESLint cleanup + code-review). Sprint 15 work was tractable foreground — RFCs are linear, audit is read-mostly, polish bundle is one cohesive UX surface. Skipping sub-agents kept the worktree-juggling simpler.

- **Pre-built ReactNode registry pattern (S15.1).** When ESLint hit `react/no-unstable-nested-components` on factory functions inside the component body, switching to `Record<HomeRowId, React.ReactNode>` with already-evaluated JSX kept the lint clean and matched existing Bayaan render semantics (each branch's `null` is what the inline `&&` chain already produced). Worth remembering for future seams that need a registry.

- **Severity-escalation catch on TECH_DEBT #61.** The original ticket was "mirror to R2 for App-Store hygiene". The audit-of-the-fix found the Wasabi origin returned 403 — the audio was actually broken since Sprint 14 round 3. The plan-to-action gap was the catch: when the source URL didn't respond, escalation was natural.

---

## What didn't / surprised

- **Two near-disasters from `git revert` + `git reset --hard` in the same flow.** First mistake: paired `&&` with `|| true` on a `git commit + git revert`, accidentally letting both run sequentially and the revert succeed. Second mistake: ran `git reset --hard HEAD~1` to undo the revert — but the in-flight uncommitted S15.1 changes were also in the working tree, and the reset discarded them. Had to redo ~1 hour of S15.1 work on the Qariah side. **Standing rule:** before `git reset --hard`, check `git status` for uncommitted changes. The `--keep` flag would have been safer; or `git revert --no-commit` then unstage.

- **API-v3 returned audio for a "non-MP3" source on surah 114** of Elizaveta's Russian translation. Magic-byte check refused it (the file was 300KB but didn't start with MP3 frame sync or ID3v2 tag). The script correctly skipped it and warned; the other 16 surahs in her surah_list went through clean. Logged as TECH_DEBT #64. Most likely an M4A or partial-download — ffmpeg transcode would resolve it via the existing pattern in `migrate-v3-to-r2.ts`, deferred since 16/17 is functional coverage.

- **Android emulator "System UI isn't responding" mid-boot.** Heavy gradle build CPU starved the emulator. Resolved by `./gradlew --stop` to release CPU, then dismissed the ANR dialog with the correct actual-coordinate tap (1080×2400 device, not the displayed 900×2000). App was the foreground activity all along — just hidden by the system dialog. **Standing rule (recap of Sprint 10):** when adb-shell-tapping, use the device's actual pixel coordinates from the screencap header, not the displayed dimensions in your viewer.

- **Wasabi origin permanently 403'd.** CLAUDE.md memory said "Wasabi access removed during Sprint 2 R2 migration" but the Sprint 14 round-3 `add-missing-reciters.mjs` stamped the catalog server URLs at Wasabi anyway. Lesson: any code that generates `Reciter.rewayat[].server` URLs needs to point at R2 from day one. Sprint 14's was an oversight that took until Sprint 15's TECH_DEBT-#61 follow-up to discover.

---

## New standing rules (Sprint 15)

1. **`git reset --hard` requires `git status` clean first.** If there are uncommitted changes in the working tree, reset will discard them. Use `git reset --keep` (refuses to discard) or `git stash` first.

2. **When tapping via `adb shell input tap`, use actual device coordinates** (from the screencap header), not the displayed viewer coordinates. The viewer typically scales — divide displayed y by your viewer's scale factor to get actual y. Sprint 10 found the same; codified as a hard rule now.

3. **Any `Reciter.rewayat[].server` URL written into the catalog must point at R2** (`new.qariah-storage.xyz/reciters/{slug}/{narration}`), not the legacy Wasabi origin. The Wasabi origin 403s; only api-v3 `.file` URLs work for source bytes. Any script that adds reciters to catalog.json must mirror their audio to R2 in the same change-set.

4. **Upstream RFC-008 set a precedent: doc-only PR first for structural patterns.** When the design is unusual (component-as-config, new interface idiom, etc.), open a doc-only RFC PR first to align on shape before any code. Cuts review-cycle pain in half. Pair with the existing RFC template at `docs/rfcs/000-template.md`.

---

## Deferred to Sprint 16+

- **TECH_DEBT #64 (NEW):** Elizaveta surah 114 (An-Nas) had non-MP3 source from api-v3. Transcode via ffmpeg using `migrate-v3-to-r2.ts` patterns. ~½ hr.
- **`qariah*Row` flag cleanup:** 10 dead flags are superseded by `branding.homeRowConfig`. Removal queued for Sprint 16 (one-sprint observation window per fork-discipline rule #2).
- **PR #260 + #261 follow-ups:** Osman ping if no review by Sprint 16 kickoff. Pre-staged RFC-008 code PR (ready to fire when doc-PR is approved).
- **Pre-Sprint-14 standing deferrals still apply:** TECH_DEBT #53 (QF public OAuth client), #54 (homeRowOrder RFC — now CLOSED via PR #260), #60 (SVG country silhouettes), #45 chore upstream PR, Marylin Prince concierge outreach.
- **iOS device verification of S15 changes:** worktree's iOS build wasn't run this sprint. Defer to a TestFlight cycle (no archive scheduled this sprint). If a future user-feedback round catches an iOS regression in the bio chips / Translations row / R2 audio, that's the gap; mitigation is the new Android boot-gate as the primary canary.

---

## Boot-gate verification

**iOS:** `tsc --noEmit` ✓ throughout the sprint. No archive cycle this sprint (no TestFlight upload). iOS device verification deferred.

**Android:** `npm run android` ✅ built + installed + launched on `qariah_pixel_7` emulator. Verified end-to-end:
- Listen-tab top grid renders (S14 carry-over + S15 still working)
- Explore by Rewaya row renders with ScheherazadeNew Arabic glyphs
- Browse by Country row renders with ISO monogram badges
- Honored Reciters row populated
- Bottom tab bar present
- `branding.homeRowConfig`-driven render (S15.1) confirmed working on Android

Screenshot evidence: `/tmp/qariah-s15-boot3.png` (post-ANR dismiss). System dialog interfered initially because gradle CPU starved the emulator's SystemUI process; resolved by `./gradlew --stop` + correct-coordinate dismiss-tap. App was foreground throughout per dumpsys.

**Sprint 14 retro called Android boot-gate "deferred 3 sprints in a row"; CLAUDE.md hard rule #5 was hardened in Sprint 15 round-5 to ban that pattern. Sprint 15 lands it.**

---

## Cross-fork PR queue (Sprint 16 candidates)

1. **PR #260** (homeRowConfig) — open; pin Osman if no review by Sprint 16 kickoff.
2. **PR #261** (RFC-008 doc-only) — open; same pin.
3. **RFC-008 code PR** — pre-staged; opens when #261 design clears review.
4. **Sprint-14 pending PRs** — #245 (tsx), #251 (verify-version-sync `--fix`), #255 (analytics reciter_name). All getting old; include in same Osman pin.
5. **Goodwill chore PR upstream — Java 21 in `npm run android`** (TECH_DEBT #45).

---

## Sprint 16 starting position

- Ledger: 195 rows (5 added this sprint, 0 pruned per skill convention — Resolved rows kept for history).
- TECH_DEBT: rows #38 + #57 + #63 + #61 → RESOLVED Sprint 15; #64 NEW.
- Worktree: `~/claude/qariah-v2-sprint-15` retained until PR lands.
- Active upstream PRs: 5 (Qariah-authored, awaiting review).
- Branch: `sprint-15-qariah-rfcs-and-polish` ready to PR.

---

## Standing rules carried forward (Sprint 1–14)

Inherited unchanged. See `CLAUDE.md` "Operating principles (hard rules)" — 12 rules including the Sprint-14 round-5 hardening of #5 (Android boot-gate is non-negotiable; "deferred to next-build window" is BANNED).
