# Qariah v2 — Session Handoff

**For the next Claude Code session, started fresh from `~/claude/qariah-v2`.**

This file is the stable pointer + cold-start bootstrap. Per-sprint handoff bodies live in `planning/handoffs/handoff-sprint-{N}.md` (Sprint 6 introduced this rotation — see TECH_DEBT.md row #23).

---

## Latest handoff

**Sprint 38 close (2026-06-29):** [`planning/handoffs/handoff-sprint-38.md`](./planning/handoffs/handoff-sprint-38.md) — **Launch-readiness reliability** (autonomous via `qariah-sprint-run`). **The headline is what was NOT built:** S38.3 (media3/Glide OOM #183) and S38.5 (native-SIGABRT #189) DROPPED after `classifyAppLineage()` in `scripts/play-vitals-triage.mjs` confirmed `libflutter.so` / `ryanheise` frames → **v1 Flutter** (vc1255), not v2 RN — and v2 is beta-only so the WHOLE Play crash backlog is v1; TECH_DEBT #149 re-dispositioned. Shipped: **S38.1** Settings `BottomSheetModal` freeze fix — gated BOTH the Backdrop AND the elevated Body on logical `isVisible` in `components/BottomSheetModal.tsx` (the Redmi work gated the `PlayerSheet.tsx` Backdrop+Body `c70efb62`; this shared wrapper was a separate ungated instance — the whole-branch `/code-review` caught the first commit gating only the backdrop, Body guard added `d27e589a`); **S38.2** `deferNonCriticalBootServices` (default on) — defers `Uploads Service` + `Verse Annotations` from the boot batch to lazy self-init (mirrors S35.1); **S38.6** diagnostics doze-drop — `if (e.blockedMs > 30_000) return` in `services/diagnostics/diagnostics.ts` (JS ANR listener, NOT the Kotlin module); **S38.7** triage-bot frame-lineage classifier (`play-vitals-triage.mjs`); **S38.8** 32-issue backlog triage (72→~40 open). **S38.4:** #234 FIXED (translation/transliteration toggles now discoverable in page-view Mushaf settings); #200/#119 NOT_A_BUG. **Tier-2 RELEASE Android boot-gate PASS (Pixel 3 / 8BNX1CU9Z, build 1518)** incl. #114 + the S38.1/S38.2/S38.4a device steps; **internal beta `3.1.8 (1519)` iOS + `1518` Android Play internal.** PR pending. **Owner-owed:** merge PR → `qariah-main`; Play "Send for review" (vc1518); **promote a v2 build → prod** (the durable fix for the v1 crash rate + "won't open" reviews — latest 1518/1519 clears TECH_DEBT #155 iOS sign-in + #160 Sentry resolve); R8 own-sprint (#80); flip `Qariah/mobile-app` PUBLIC (#161).

**OSS public mirror published (2026-06-28, non-sprint):** The public AGPL source mirror `Qariah/mobile-app` was PUBLISHED for the first time (PRIVATE repo, populated + verified, all leak gates green) via `scripts/publish-to-public.sh`, and the Sprint-37 **reviewer build is RETIRED** — `REVIEWERS.md` + `scripts/publish-reviewer-build.sh` removed from `qariah-main` (PRs [#238](https://github.com/omar-zarka/qariah-v2/pull/238) / [#239](https://github.com/omar-zarka/qariah-v2/pull/239)). **This supersedes Sprint 37's "invite reviewers to `Qariah/mobile-app-review`" owner-owed** — one public mirror now serves both the AGPL obligation and code review. Qariah-branded `README` + `SECURITY` ship via `scripts/oss-docs/` (publish-time overlay); `CONTRIBUTING`/`CoC`/`GOVERNANCE` dropped (folded into the README). **No app-runtime code → no boot-gate / beta owed.** **Owner-owed (TECH_DEBT #161):** (1) flip `Qariah/mobile-app` **PUBLIC** = the actual AGPL discharge (private until then); (2) delete `Qariah/mobile-app-review` (`gh` lacks `delete_repo` — UI or `gh auth refresh -h github.com -s delete_repo`). **Standing rule:** a private repo never discharges AGPL; only the public placeholder-catalog mirror does.

**Sprint 37 close (2026-06-27):** [`planning/handoffs/handoff-sprint-37.md`](./planning/handoffs/handoff-sprint-37.md) — **pre-public-launch DevOps / E2E-workflow / QA / cleanup** (autonomous via `qariah-sprint-run`). Four of the five ops loops asked about already existed → verify+harden; real new work was the **local daily issue-fix loop** + the **real-catalog OSS reviewer build**. **No app-runtime code → no app binary → no device boot-gate / beta owed.** PR [#236](https://github.com/omar-zarka/qariah-v2/pull/236) OPEN. **S37.1** fixed the failing weekly upstream-sync (clean-path `gh pr create` → `github.rest.pulls.create`). **S37.2** daily-feedback cadence → once-daily. **S37.3** NEW `qariah-triage-loop` skill + daily `qariah-daily-triage-fix-loop` task (draft-PR-only, never merges, skips offline). **S37.4** pruned 2 worktrees + 13 branches, committed 3 stray docs, #122 RESOLVED. **S37.5** NEW `publish-reviewer-build.sh` + `REVIEWERS.md` (private QF-buildable mirror, real bundled catalog, usable anonymously; `--dry-run` validated). **Close-out follow-ons DONE (owner-greenlit 2026-06-27):** PR #236 **MERGED** (`6cc7c838`); **reviewer build PUBLISHED** → private `Qariah/mobile-app-review@main` (4 gates green, real catalog, tags v3.1.1–v3.1.8 — owner just invites reviewers); **upstream 2026-06-27 sync ABSORBED** into `qariah-main` (`46ddb231`, zero net content, `..upstream/develop` 129→0, **#229 CLOSED**). **Owner-owed remaining:** invite reviewers to `Qariah/mobile-app-review` · `UPSTREAM_SYNC_PAT` (#121 — fine-grained PAT, Contents+Pull-requests RW, repo secret) · **launch blockers #155 + #160** (both cleared by promoting 1361 to prod). **Owner decided 2026-06-27:** KEEP the `qariah-daily-triage-fix-loop` task (enabled, daily 1:05 PM PT; skill now on `qariah-main` → guard satisfied → runs for real).

**Sprint 36 close (2026-06-18):** [`planning/handoffs/handoff-sprint-36.md`](./planning/handoffs/handoff-sprint-36.md) — **Upstream Bayaan PR review-drain + approved-RFC code** (autonomous via `qariah-sprint-run`, triggered by Osman's 2026-06-18 review sweep of all 9 open Qariah-authored Bayaan PRs). **Upstream DONE:** all 9 PRs got fix-commits + point-by-point replies (#291/#292/#298/#299/#300/#301/#302/#303/#304), the 3 approved RFC docs were tightened, and **2 new RFC code PRs opened** — [#305](https://github.com/thebayaan/Bayaan/pull/305) (RFC-019 `timestampLocalProvider`) + [#306](https://github.com/thebayaan/Bayaan/pull/306) (RFC-018 community-reflections render-slot), both no-op-when-unset seams; upstream queue 9 → 11. **Qariah:** PR [#210](https://github.com/omar-zarka/qariah-v2/pull/210) back-ports the two findings real in Qariah's shipped app — Q1 analytics-opt-out privacy fix (mirrors #304: hydration race + ungated `identifyUser`) + Q2 Sentry `as`→type-guard (mirrors #303, code-quality). `tsc` · `jest 143/143` · branding · URL-leak · `/code-review` all green. **⚠️ Boot-gate + internal beta OWNER-DEFERRED** — no Android `adb`/emulator in the autonomous session (hard-rule #5). **Owner:** run `qariah-boot-gate-verify` (release, both) on the Pixel 3 → publish internal beta from `sprint-36-qariah-upstream-pr-drain` → merge #210 (TECH_DEBT #156); absorb RFC-018/019 when Osman merges them (#157).

**Sprint 35 close (2026-06-15):** [`planning/handoffs/handoff-sprint-35.md`](./planning/handoffs/handoff-sprint-35.md) — Reliability + activation. 5 expert-review follow-ons as **separate, owner-merge-gated PRs** ([#191](https://github.com/omar-zarka/qariah-v2/pull/191) S35.1 lazy-open off-Listen DBs / [#192](https://github.com/omar-zarka/qariah-v2/pull/192) S35.2 media3-OOM probe / [#198](https://github.com/omar-zarka/qariah-v2/pull/198) S35.3 onboarding funnel+nudge / [#194](https://github.com/omar-zarka/qariah-v2/pull/194) S35.4 first-ayah=data-correct / [#193](https://github.com/omar-zarka/qariah-v2/pull/193) S35.5 MMKV App-Group guard). **S35.1 done+device-verified** (`lazyOpenFeatureDbs`, splash Δ≈230 ms floor, Tafseer/QUL render lazily on first access — **closes #144**). **S35.2** = a 4-way-gated **report-only memory-pressure field probe** (`modules/qariah-memory`); both detectors device-proven (QARIAHV2-17 trim + QARIAHV2-18 poll/art-effective); the **fix is field-data-blocked (#149)** — key insight: bitmaps register against ART's ceiling in **graphics**, not dalvik, so the poller uses `(dalvik+graphics)/ceiling`. **S35.4** = NOT a bug (data verified correct; build-992-stale). Combined on `sprint-35-integration` for the boot-gate (**both platforms PASS, RELEASE**) + **internal beta `3.1.8 (1344)`** (iOS UUID in handoff). **No prod promote, no public beta** ("soak in public later", owner-gated + 1318 #36). **Next:** #149 OOM fix (wider probe rollout → capped Glide/LoadControl); #150 validate nudge+funnel; #148 absorb PR #190; owner merges chosen PRs + promotes 1307/1309→prod.

**Sprint 34 close (2026-06-12):** [`planning/handoffs/handoff-sprint-34.md`](./planning/handoffs/handoff-sprint-34.md) — old-device & Android-version **compatibility (data-first)** + upstream absorption. A fleet/field investigation ([`planning/v1-v2-fleet-compatibility-analysis-2026-06-12.md`](./planning/v1-v2-fleet-compatibility-analysis-2026-06-12.md)) run *before* building killed two planned levers: **low-RAM mode deferred** (no ≤2 GB cohort), **defer-DB-imports cold-start lever killed** (no-op on the slow-booting update cohort) → replaced by **S34.1's report-only per-service init-timing probe** (`slow_init_service` Sentry tag). Backward-compat = non-issue (nobody below Android 10; minSdk 24 not lowerable on Expo 55). **S34.0** absorbed `upstream/develop` (net-new = rewayat-db hotfix #295). **S34.3** 16 KB readiness **PASS** (32/32 libs) — ruled OUT as a #140 cause. **S34.4** durable APK archive (#141 RESOLVED). **S34.6** #140 does NOT repro on the A35-now-One-UI-7 → S-class-specific → owner-owed Samsung RTL. **No publish — S34 rides the 1301→prod promote** (owner: merge now). **Next:** #144 the *measured* cold-start lever (lazy-open off-path DBs, gated on the probe's field data); promote 1301→prod once the soak holds.

**Sprint 33 close (2026-06-11):** [`planning/handoffs/handoff-sprint-33.md`](./planning/handoffs/handoff-sprint-33.md) — Stability landing + **background-audio kill fix (device-verified on A35)** + RFC responses + triage. PR [#155](https://github.com/omar-zarka/qariah-v2/pull/155) → `qariah-main` `aec8b02`. Landed: 5 stability PRs (#102/#103/#106/#107/#136) + **baseline public beta `3.1.8 (1300)`**; S33.2 OEM background-audio kill → one-time battery-unrestrict prompt (anchored to the reliably-caught process-death `playback-killed` signal) + `playback-stopped-in-background` telemetry; Osman RFC reviews #291/#299/#302 + #292; #138 closed; #143/#125/#150–#154 `monitoring`; #149 closed-as-artifact; #120 deferred. **Comparison public beta `3.1.8 (1301)`** shipped both platforms (iOS UUID `fd763897-13e7-4dd5-8c8c-840b39b02a00`) to **soak vs the 1300 baseline** — promote 1301 → prod if the fix holds. Owner owed: soak verdict, #149 dashboard metric fix, #119/#123 visual pass. **Same-day post-close follow-on (2026-06-11):** see the handoff's "Post-close follow-on" section + [`planning/retro-post-sprint33-followon-2026-06-11.md`](./planning/retro-post-sprint33-followon-2026-06-11.md) — PR #156 bounded battery re-prompt + Settings row merged (`c5ddce2`), Play crash-rate rise attributed to **v1 vc35** (halted prod re-serves v1 → promote-1301 is the fix; `scripts/play-vitals.mjs` NEW), tester freeze no-repro on 1250/1303 (diagnostic-build run on his A55 is the gating action), boot-hang cluster = One UI 7 / Android 15–16 (Samsung RTL plan), TECH_DEBT #139–#143.

**Sprint 32 close (2026-06-07):** [`planning/handoffs/handoff-sprint-32.md`](./planning/handoffs/handoff-sprint-32.md) — Settings-page fixes (7 user-reported: About copy + feature trim, de-Adhkar What's New, mailto-robustness for Help/Feature-Request, Write-a-Review → Qariah App Store id `1594917787`, QuranReflect learn-more link, ToS doc) + privacy hardening (analytics opt-out toggle **upstreamed → Bayaan [#304](https://github.com/thebayaan/Bayaan/pull/304)** CI-green; removed unused mic/`RECORD_AUDIO`/photo perms; fixed stale in-build `NSPrivacyPolicyURL` qariah.app→qariah.org; accurate ToS + Privacy docs incl. publish-ready `privacy-policy-PUBLISH.md`). **Release boot-gate PASS (Android device-verified on Pixel 3, incl. #114 reciter-profile + new Privacy toggle + new About copy); BETA published both platforms `3.1.8 (1292)`** (iOS TestFlight UUID `04d9e16d-2859-4563-89fd-27176981689c`; Android Play beta Edit `04596761556303799447`). PR [#64](https://github.com/omar-zarka/qariah-v2/pull/64) open (prod merge deferred). Owner actions owed: publish privacy page + verify store-console privacy URLs (TECH_DEBT #136); Play "Send for review" may be needed.

**Sprint 31 close (2026-06-06):** [`planning/handoffs/handoff-sprint-31.md`](./planning/handoffs/handoff-sprint-31.md) — DevOps: disaster-recovery backup (`backup-secrets.sh` + `DISASTER_RECOVERY.md` + media-proxy → private GitHub), collaborator onboarding (`.env.example` reframe + `ONBOARDING.md` shared-vs-owner-only split), routine-work automation (weekly upstream-sync **GitHub Action** replacing the dead declarative cron + `automation-inventory.md`), boot-gate reciter-profile step (#114), and 3 upstream Bayaan PRs — A1/A2 Mushaf-memory perf (device-tested, [#300](https://github.com/thebayaan/Bayaan/pull/300)/[#301](https://github.com/thebayaan/Bayaan/pull/301)) + RFC-019 `timestampLocalProvider` doc-only ([#302](https://github.com/thebayaan/Bayaan/pull/302)). **No app-runtime code changed → no publish.** **Next app-perf lever (deferred from this sprint's original scope) = defer the DB-import services (~3s cold-start).**

**Sprint 30 close (2026-06-04):** [`planning/handoffs/handoff-sprint-30.md`](./planning/handoffs/handoff-sprint-30.md) — Performance: cold-start (B1/B7 defer Mushaf preload — measured ~0.6s, flag-guarded), first-launch (B2 bundle-first catalog), re-renders (B3 store selectors), binary size (B4 ABI trim → 221.7 MB) + Osman's #292 download-guard review addressed both sides. F3 (54 MB audio → upstream A8) + B5 (splash #111) deferred. **Next cold-start lever = defer the DB-import services.**

**Hotfix 2026-06-04:** [`planning/handoffs/handoff-hotfix-2026-06-04-reciter-profile.md`](./planning/handoffs/handoff-hotfix-2026-06-04-reciter-profile.md) — Android reciter-profile single-tab skeleton hang (whole-catalog bug from Sprint 24's dropped `useEffect`, S24-rule-#4 recurrence). Fixed (PR #48, `cae7bb0`), public beta `3.1.8 (1261)` both platforms. New TECH_DEBT #114 (Android boot-gate must open a reciter profile) + #115.

Previous handoffs (per-sprint archive):
- [Sprint 29 close (2026-06-01)](./planning/handoffs/handoff-sprint-29.md) — Upstream maintenance: absorbed the overdue ≈119-commit sync + Bucket-A sweep (#89/#90/#91) + 4 upstream PRs (#296–#299).
- [Sprint 28 close (2026-05-31)](./planning/handoffs/handoff-sprint-28.md) — Asset access gating Tier 1 (media-proxy Worker + `branding.audioStreamProxy` seam, default-off).
- [Sprint 27 close (2026-05-29)](./planning/handoffs/handoff-sprint-27.md)
- [Sprint 26 close (2026-05-24)](./planning/handoffs/handoff-sprint-26.md)
- [Sprint 25 close (2026-05-24)](./planning/handoffs/handoff-sprint-25.md)
- [Sprint 24 close (2026-05-24)](./planning/handoffs/handoff-sprint-24.md)
- [Sprint 23 close (2026-05-22)](./planning/handoffs/handoff-sprint-23.md)
- [Sprint 22 close (2026-05-22)](./planning/handoffs/handoff-sprint-22.md)
- [Sprint 21 close (2026-05-19)](./planning/handoffs/handoff-sprint-21.md)
- [Sprint 20 close (2026-05-18)](./planning/handoffs/handoff-sprint-20.md)
- [Sprint 19 close (2026-05-17)](./planning/handoffs/handoff-sprint-19.md) — plus off-sprint patch 2026-05-18 [`handoff-sprint-19-offsprint-patch.md`](./planning/handoffs/handoff-sprint-19-offsprint-patch.md)
- [Sprint 18 close (2026-05-17)](./planning/handoffs/handoff-sprint-18.md)
- [Sprint 17 close (2026-05-17)](./planning/handoffs/handoff-sprint-17.md) — autonomous close 2026-05-16 + foreground user-test pass 2026-05-17
- [Sprint 16 close (2026-05-15)](./planning/handoffs/handoff-sprint-16.md) — plus the off-sprint Sprint-17 pickup brief at [`planning/handoffs/sprint-17-pickup.md`](./planning/handoffs/sprint-17-pickup.md)
- [Sprint 15 close (2026-05-15)](./planning/handoffs/handoff-sprint-15.md)
- [Sprint 14 close (2026-05-15)](./planning/handoffs/handoff-sprint-14.md)
- [Sprint 13 close (2026-05-14)](./planning/handoffs/handoff-sprint-13.md)
- [Sprint 12 close (2026-05-13)](./planning/handoffs/handoff-sprint-12.md)
- [Sprint 11 close (2026-05-13)](./planning/handoffs/handoff-sprint-11.md)
- [Sprint 10 close (2026-05-10)](./planning/handoffs/handoff-sprint-10.md)
- [Sprint 9 close (2026-05-09)](./planning/handoffs/handoff-sprint-9.md)
- [Sprint 8 close (2026-05-07)](./planning/handoffs/handoff-sprint-8.md)
- [Sprint 7 close (2026-05-07)](./planning/handoffs/handoff-sprint-7.md)
- [Sprint 6 close (2026-05-06)](./planning/handoffs/handoff-sprint-6.md)
- [Sprint 5 close (2026-05-06)](./planning/handoffs/handoff-sprint-5.md)

---

## Cold-start bootstrap

```bash
# 1. Sync the parent checkout
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# 2. Clean up the previous sprint's worktree (if it merged)
PREV=N            # set to the previous sprint number
git worktree remove ../qariah-v2-sprint-$PREV 2>/dev/null || true
git branch -d sprint-$PREV-qariah-{descriptor} 2>/dev/null || true

# 3. Create a fresh worktree for the new sprint
NEXT=$((PREV+1))
git worktree add ../qariah-v2-sprint-$NEXT -b sprint-$NEXT-qariah-{descriptor} qariah-main

# 4. Cold-start dependencies
cd ../qariah-v2-sprint-$NEXT
cp ~/claude/qariah-v2/.env.local . 2>/dev/null || echo "Manual: write .env.local with CF_*, QF_*, etc."
npm install
# (postinstall auto-writes android/local.properties — Sprint 4 carry-over)
# (iOS pod install runs automatically on first `npm run ios` — ~5 min cold)
```

Then prompt the agent (verbatim):

> Read `CLAUDE.md`, then `HANDOFF.md`, then the latest `planning/handoffs/handoff-sprint-N.md` linked above, then the latest `planning/retro-sprint-N.md`.
>
> Run the `qariah-sprint-kickoff` skill once you and the user have agreed on Sprint N+1 scope.
