# Sprint 31 Plan — DevOps: disaster-recovery backup + collaborator onboarding + routine-work automation

**Kickoff:** 2026-06-05 (autonomous `/qariah-sprint-kickoff`, user-redirected from a perf-Phase-2 default to a DevOps thrust)
**Branch:** `sprint-31-qariah-devops` · **Worktree:** `~/claude/qariah-v2-sprint-31` · **Base:** `qariah-main @ a4799a3`

---

## Goal

Make the Qariah setup **fully restorable on a new machine**, **onboardable for a new collaborator in under an hour**, and **automate the routine upstream-sync toil** — plus close the reciter-profile boot-gate gap (#114) and open the deferred `timestampLocalProvider` RFC (#93).

This is a DevOps/operability sprint: most deliverables are tooling, docs, secrets handling, and automation — not app-runtime code. The one app-adjacent change (S31.D) hardens the boot-gate verification path itself.

## Collision detection (Step 0.5 result)

`ACTIVE_SPRINTS.md` showed **zero Active/Closing sprints** at kickoff → **no overlap; branch off `qariah-main`.** No external-state-write contention (this sprint performs **no R2 catalog mutation, no ops-console write, no `DATA_VERSION` bump**). Upstream PR queue: 4 open from this side (#291/#292/#298/#299) — S31.E adds 1 doc-only RFC (within the ~6 pacing cap, S29 rule #3). Confirmed leftover `qariah-v2-sprint-30` worktree removed at kickoff (was Closed/merged drift).

## Confirmed decisions (user, 2026-06-05)

1. **Secrets backup mechanism → Password manager (1Password/Bitwarden).** Encrypted bundle staged by a script; each secret stored as secure-note + attachment in a PM vault. Restore runbook pulls from the vault.
2. **Upstream-sync automation host → Claude scheduled-task** (the `scheduled-tasks` MCP runtime that actually fires — `bi-weekly-self-improvement` ran 2026-06-04). Not a GH Action (org Actions billing has been flaky since Sprint 25).
3. **S31.3 re-added (user, 2026-06-05) as S31.F** — A1/A2 Track-A perf PRs (Skia paragraph dispose + `pageLayoutsCache` LRU cap). Mechanical, high-ROI Mushaf-memory fixes; drain the Track-A queue (#120).
4. **Add-on folded in:** #93 `timestampLocalProvider` doc-only RFC.

---

## Stories

### S31.A — Disaster-recovery backup (TECH_DEBT: new row for the backup tooling)
**Why:** `.env.local` (37 secrets), the Android upload keystore, the iOS Distribution cert/private key, the `.p8`/Play-SA keys, and the `qariah-media-proxy` Worker source all live **only on this Mac** today.

- **S31.A1 — Push `qariah-media-proxy` to GitHub.** Commit the pending `src/index.ts` change; create private repo `omar-zarka/qariah-media-proxy`; push. Closes the only un-backed-up *source* repo (🔴 HIGH).
- **S31.A2 — `scripts/backup-secrets.sh`.** Collects the machine-only secret files into a staging dir for PM upload: `.env.local`, `~/.android/keystores/qariah-upload-key.jks` + `qariah-upload-cert.pem`, `~/.android/play-service-account.json`, `~/.appstoreconnect/private_keys/AuthKey_C8VJLN2BMG.p8`, an exported iOS Distribution **`.p12`** (cert + private key — currently NOT exported anywhere), and the `~/.claude` Qariah memory dir. If `op`/`bw` CLI is present, semi-automate the vault upload; else emit a per-file upload checklist.
- **S31.A3 — `DISASTER_RECOVERY.md` runbook.** "Restore Qariah on a clean Mac in N steps": clone repos, pull secrets from the PM vault to the right paths, import the `.p12` into Keychain, re-register the Play SA, re-auth gh/ssh. Includes an inventory table (asset → source-of-truth → restore step).
- **Acceptance:** media-proxy on GitHub with the latest `src/index.ts`; `backup-secrets.sh` produces a complete staging bundle (verified by a file-presence checklist); `DISASTER_RECOVERY.md` is a step-by-step a non-author could follow; iOS `.p12` exported + its passphrase noted in the vault.

### S31.B — Collaborator onboarding (TECH_DEBT: onboarding gap)
**Why:** `.env.example` is **stale** — documents unused keys (`SUPABASE_*`, `EXPO_PUBLIC_BAYAAN_API_*`, `EXPO_PUBLIC_EAS_PROJECT_ID`, `EXPO_PUBLIC_KILLSWITCH_URL`…) and **omits ~25 build/publish-critical keys actually in use** (`CF_*`, `MONGO_URL`, `BAYAAN_UPLOAD_*`, `APP_STORE_CONNECT_*`, `QF_PROD_*`, `SENTRY_AUTH_TOKEN`, `POSTHOG_PERSONAL_API_TOKEN`, `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`…). A new dev copying it gets a broken build with no map.

- **S31.B1 — Rewrite `.env.example`.** Reconcile against the real `.env.local` key set; group (build-critical / publishing-owner-only / analytics / optional); annotate each with where to obtain it and whether it's a **shared** secret or **per-developer**. Drop the dead Supabase/Bayaan-API/EAS keys.
- **S31.B2 — `ONBOARDING.md`** (or extend `CONTRIBUTING-QARIAH.md`). Clone + `npm install && npm run bootstrap` + the `.env.local` it needs; explicit **shared-vs-owner-only** secret split (a new dev does NOT get the signing keystore or prod QF secret); GitHub repo access (qariah-v2, ops-console, media-proxy); role/permission boundaries; the worktree-per-agent rule.
- **Acceptance:** a teammate can go clone → running dev build using only `ONBOARDING.md` + a curated subset of secrets; `.env.example` matches the real key surface; no owner-only secret is implied to be shareable.

### S31.C — Routine-work automation (TECH_DEBT: replaces the dead `qariah-upstream-sync`)
**Why:** the `.claude/scheduled-tasks/qariah-upstream-sync/SKILL.md` is a declarative doc with **no runtime — it has never fired** (`docs/operations/weekly-upstream-sync-status.md`). The real `scheduled-tasks` runtime only has `bayaan-extraction-poll` (disabled) + `bi-weekly-self-improvement` (active).

- **S31.C1 — Real weekly upstream-sync.** Register a Claude scheduled-task that: `git fetch upstream`; if `upstream/develop` is ahead by genuine content (content spot-check, not the cosmetic ahead-count — S29 rule #4), open a `chore/upstream-sync-{date}` PR; run tsc + lint + branding-conformance; summarize conflicts in the PR body; surface/notify on failure. Then **retire** the dead declarative `SKILL.md` so it stops implying a cron exists.
- **S31.C2 — Audit + close existing automation.** Inventory the 8 GH Actions (`branding-conformance`, `lint`, `test`, `claude-code-review`, `claude`, `eas-update-preview`, `publish-trending` [hourly cron], `promote-beta-to-prod` [2-day cron]); confirm which fire (org Actions billing state), verify/document required secrets, mark any inert ones. Document the result in `docs/operations/automation-inventory.md` so automation status is never ambiguous again.
- **S31.C3 (decision, low-effort) — PR-review/merge policy.** Keep `claude-code-review` on PRs (human-in-loop merge). Decide whether the weekly upstream-sync PR may auto-merge when fully green + zero-conflict, or always awaits a human. Default: human-in-loop (document the rationale).
- **Acceptance:** the upstream-sync task is registered + visible in `list_scheduled_tasks` with a future `nextRunAt`; a manual dry-run produces a correct PR (or a clean "nothing to sync"); dead SKILL.md removed; `automation-inventory.md` covers every workflow + its secret/billing status.

### S31.D — Boot-gate hardening — *(your "31.2", TECH_DEBT #114)*
Add an explicit reciter-profile-render step to the `qariah-boot-gate-verify` Android-release path: open a single-rewayat reciter → assert the surah rows render (not the skeleton). Closes the gap that let the 2026-06-04 whole-catalog single-tab hang ship undetected (iOS structurally can't catch it).
- **Acceptance:** `.claude/skills/qariah-boot-gate-verify` Android-release path includes the reciter-profile assertion; TECH_DEBT #114 → RESOLVED.

### S31.E — `branding.timestampLocalProvider` doc-only upstream RFC *(add-on, TECH_DEBT #93)*
Open the doc-only Bayaan RFC for `branding.timestampLocalProvider?: (rewayatId, surahNumber) => AyahTimestamp[] | null` (the seam that lets forks supply bundled timing data — Qariah's Zaynab Talha `'local'` source). Doc-first per Sprint 15 rule; code-PR follows on Osman's shape feedback. Retires the ~30 LOC hot-file divergence on adoption.
- **Acceptance:** doc-only RFC PR open against `thebayaan/Bayaan`; TECH_DEBT #93 → REPORTED.

### S31.F — Track-A Mushaf-memory perf PRs *(re-added "31.3", TECH_DEBT #120)*
Open the two highest-ROI inherited-verbatim Mushaf-memory fixes as Bayaan goodwill PRs (0 Qariah divergence; benefits all forks; Qariah absorbs on the next `upstream/develop` sync):
- **A1 (F5)** — dispose Skia `SkParagraph`s on memo recompute/unmount in `SkiaLine.tsx`, `QuranView/SkiaVerseText.tsx`, `WBWVerseView.tsx` (the Mushaf reading view pins ~164 MB native heap + churns GC because paragraphs are never freed). Mechanical.
- **A2 (F6)** — LRU-cap `pageLayoutsCache` + clear it in `clearCaches()` in `JustificationService.ts`, `QuranTextService.ts` (unbounded today). Mechanical.
- Each in its own `~/claude/Bayaan-wt-*` worktree (hard-rule #10). Detail + file:line in `planning/perf-audit-2026-06-04.md §4 Track A`.
- **Pacing (S29 rule #3):** open queue 4 → +A1/A2 = 6; +#93 = 7 (just over the ~6 soft cap). A1/A2 are mechanical/fast-draining → open first; gate S31.E (#93) if the queue is heavy at execution time.
- **Acceptance:** A1 + A2 PRs open against `thebayaan/Bayaan`, each `tsc`+lint clean; TECH_DEBT #120 advances (A1/A2 marked REPORTED). No Qariah app-code change this sprint (absorbed later via sync).

---

## Divergences planned (DIVERGENCE_LEDGER)

New "2026-06-05 — Sprint 31 (DevOps)" section. Likely rows: `scripts/backup-secrets.sh`, `DISASTER_RECOVERY.md`, `ONBOARDING.md`, `docs/operations/automation-inventory.md`, the reciter-profile boot-gate step. **None are app-runtime divergences** — they're ops tooling/docs that Bayaan would also benefit from (candidate goodwill PRs where generic). `.env.example` rewrite is Qariah-config, not upstreamable verbatim.

## Upstream PRs planned

- **S31.E** — doc-only RFC `branding.timestampLocalProvider` → `thebayaan/Bayaan` (#93).
- **S31.F** — A1 (Skia paragraph dispose) + A2 (`pageLayoutsCache` LRU cap) → `thebayaan/Bayaan` (#120). Mechanical Mushaf-memory fixes.
- Queue check: 4 open → +A1/A2 = 6, +#93 = 7 (just over the ~6 soft cap, S29 rule #3). Open A1/A2 first; gate #93 if heavy.
- (Possible goodwill: the onboarding/bootstrap doc + the `.env.example` grouping pattern — assess if generic enough.)

## Reserved counters

- **TECH_DEBT:** #114 → RESOLVED (S31.D); #93 → REPORTED (S31.E); #120 → advances (S31.F, A1/A2 REPORTED); next free rows from **#121** for the backup-tooling + onboarding + automation-inventory rows.
- **DIVERGENCE_LEDGER:** new "2026-06-05 — Sprint 31 (DevOps)" section.
- **DATA_VERSION:** no bump (no catalog write).

## Boot-gate verification plan

This sprint is **mostly non-app-runtime** (docs, scripts, secrets ops, scheduled task, RFC). The functional baseline is freshly green — `qariah-main @ a4799a3` shipped public-beta build **1271** today (2026-06-05, ambient-off). Plan:
- **Kickoff baseline:** `tsc --noEmit` once deps finish installing (no app code touched → expected clean).
- **Close (hard-rule #5):** because S31.D *changes the boot-gate skill itself*, run `qariah-boot-gate-verify` (both platforms) at close **including the new reciter-profile assertion** to dogfood the hardened gate. If no app-runtime code changed beyond the skill, this is a verification of the gate + the shipped 1271 baseline — full both-platform launch (iOS sim Listen + Android Pixel 3 release: Listen + Mushaf + reciter profile). No new beta required unless app code changes (DevOps deliverables don't alter the binary).

## External-state-write claims

**None.** No R2 catalog mutation, no ops-console write, no `DATA_VERSION` bump, no TestFlight/Play upload planned (no binary change). New external state created: a private GitHub repo (`omar-zarka/qariah-media-proxy`), a registered Claude scheduled-task, and secrets uploaded to the user's PM vault (user-performed). Hard-rule #14 pre-flight: trivially clear (no contested external surface).
