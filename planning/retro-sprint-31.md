# Sprint 31 Retro — DevOps: disaster-recovery backup + collaborator onboarding + routine-work automation

**Kicked off:** 2026-06-05 (autonomous `/qariah-sprint-kickoff`, user-redirected from a perf-Phase-2 default to a DevOps thrust)
**Closed:** 2026-06-06
**Branch:** `sprint-31-qariah-devops` · **Worktree:** `~/claude/qariah-v2-sprint-31` · **Base:** `qariah-main @ a4799a3`

---

## Headline

All 6 story groups (A–F) landed. The Qariah setup is now **restorable on a clean Mac** (backup script + DR runbook + media-proxy pushed to private GitHub), **onboardable for a collaborator** (reframed `.env.example` + `ONBOARDING.md` with an explicit shared-vs-owner-only secret split), and the **weekly upstream-sync toil is automated** as a real GitHub Action (replacing a declarative "cron" that had never fired). Plus the boot-gate now opens a reciter profile (#114 RESOLVED — closes the class that shipped the 2026-06-04 hang), and 3 upstream Bayaan PRs went out: A1/A2 Mushaf-memory perf (device-tested on a Pixel 3 release build) + the `timestampLocalProvider` doc-only RFC.

**No app-runtime code changed all sprint** — the binary is byte-identical to the shipped `3.1.8 (1271)` baseline. So: no boot-gate launch owed (the change *to* the boot-gate skill is dogfooded by its own pass criteria), and no beta/prod publish.

## What landed

Six commits on `sprint-31-qariah-devops`:

| Commit | Story | What |
|---|---|---|
| `8ed3c71` | kickoff | DevOps sprint plan + registered Sprint 31 in `ACTIVE_SPRINTS.md` |
| `901b99b` | — | re-added S31.F (Track-A A1/A2) after the user said "I like that" |
| `11644bd` | **S31.B** | reframe `.env.example` (4 sections, owner-only surface documented) + `ONBOARDING.md` |
| `a72420c` | **S31.C2 + S31.D** | `automation-inventory.md` (8 GH Actions + scheduled-tasks audited) + boot-gate reciter-profile step (#114) |
| `974a012` | **S31.A2 + A3** | `scripts/backup-secrets.sh` + `DISASTER_RECOVERY.md` |
| `17182c0` | **S31.C1** | real weekly upstream-sync GitHub Action; retire dead declarative cron |

Out-of-tree / external-state deliverables:
- **S31.A1** — `qariah-media-proxy` committed (latest `src/index.ts`) + pushed to **private** GitHub repo `omar-zarka/qariah-media-proxy` (the only un-backed-up source repo, now backed up).
- **S31.A2 (run)** — `backup-secrets.sh` executed; 6 secrets staged; user uploaded to 1Password + deleted the `/tmp` staging dir ("done").
- **S31.E** — RFC-019 doc-only → [thebayaan/Bayaan#302](https://github.com/thebayaan/Bayaan/pull/302).
- **S31.F** — A1 → [thebayaan/Bayaan#300](https://github.com/thebayaan/Bayaan/pull/300), A2 → [thebayaan/Bayaan#301](https://github.com/thebayaan/Bayaan/pull/301), both device-tested.

Close-out also caught + fixed 2 storage-token leaks (`qariah-audio`/`qariah-backups` bucket names) the URL-leak guard surfaced in `.env.example` + `DISASTER_RECOVERY.md` → placeholdered.

## Key decisions + pivots

1. **Sprint redirect at kickoff.** The kickoff recommended a perf-Phase-2 default (defer the bundled DB imports — the ~3s cold-start lever from Sprint 30). The user redirected to operability instead: backup/restore, onboarding, automation. Kickoff scope is a hypothesis; product judgment overrides (Sprint 26 rule #4).

2. **Upstream-sync host: scheduled-task → GitHub Action (mid-sprint reversal).** The plan's "confirmed decision #2" was a Claude scheduled-task (the runtime that actually fires; GH Actions billing had been flaky since Sprint 25). At execution time I attempted to register the scheduled-task and the user **denied** it, then chose a GitHub Action. Rationale that won: the `scheduled-tasks` runtime only fires while the desktop app is open (too flaky for a weekly cron); the Action fires reliably server-side (Actions billing is healthy again as of this sprint's audit), is in-repo + visible to collaborators, and integrates with branch protection. The trade-off (Action can only *open* a PR/issue, not resolve conflicts) is fine — conflict resolution is human at the next kickoff anyway. The plan file is a kickoff snapshot and still reads "scheduled-task"; this retro + the inventory doc + `weekly-upstream-sync-status.md` record the final GH-Action decision.

3. **Rigorous device-testing demanded before posting the Bayaan PRs.** When I went to push A1/A2/RFC-019 having only run `tsc`, the user pushed back hard: *"how did you test these? did you test all the edge cases? we should include the test plan and test results in the PRs."* This was the right call and changed the deliverable. I established a faithful test proxy (the A1/A2 files are byte-identical Qariah↔`upstream/develop`, so a Qariah release build on the same Pixel 3 where the heap was profiled validates the Bayaan change), then ran: 24 page-turns, 18 verse-scroll churns, layout-mode switching (forces `clearCaches`), verse-actions sheet over churned state, full-session logcat → zero native crash / use-after-free, correct render throughout. Results went into the PR bodies as test-plan tables.

4. **Honest non-claim on the memory A/B.** I deliberately did **not** quote a steady-state PSS delta for A1/A2: the patched build's native heap (302 MB) read much higher than the audit's 164 MB baseline, but that was confounded (active audio + a different build + native-allocator pooling that doesn't return freed memory to the OS). Rather than ship a misleading MB number, the PRs lead with the safety/correctness evidence and cite the memory rationale from the audit's profiling. (See standing rule below.)

## New standing rules

1. **A downstream fork's release build is a faithful test proxy for an upstream PR when the touched files are byte-identical to `upstream/develop`.** Confirm byte-identity (`git diff upstream/develop -- <files>` empty), then a Qariah release build on the target device validates the Bayaan change — especially valuable when the device where a perf issue was *profiled* is a Qariah device (the Pixel 3). Put the proxy caveat in the PR (which files were/weren't separately exercised).

2. **For a memory/perf PR, don't quote a PSS A/B you can't isolate — lead with the falsifiable safety evidence instead.** Native allocators pool freed memory rather than return it to the OS, so a `dispose()` win often won't show as a resident-MB drop; active audio + build-variant + a retained preload dominate the number. A use-after-free / blank-render *crash test* across many recompute/unmount cycles is the honest, reproducible signal; cite the MB rationale from the original profiling, not a confounded re-measurement.

3. **The URL-leak guard (Step 12b) earns its keep on doc-heavy sprints, not just app-code sprints.** A DevOps sprint that writes runbooks + `.env.example` is exactly where real bucket names (`qariah-audio`, `qariah-backups`) creep into OSS-bound prose. Run `check-url-leaks.sh` at close even when zero `.ts/.tsx` changed — it caught 2 here. Operational docs reference buckets generically; the real names live in the restored `.env.local` / CF dashboard.

4. **Write down automation status or it rots silently.** The dead `qariah-upstream-sync` declarative SKILL.md implied a cron for months with no runtime. `automation-inventory.md` (trigger / secrets / status / disposition per job) is the antidote — update it whenever an automation is added, retired, or changes status.

5. **"DevOps sprint" → static gates + skip the publish, but say so explicitly.** When no app-runtime code changes, the binary is the last shipped build; boot-gate launch + beta publish are correctly skipped (the publish step's "skip if doc-only" clause). The honest close still runs the static gates that *can* fire on docs/scripts: `tsc` (clean — nothing touched), branding-conformance (no new `.ts/.tsx`), URL-leak guard (caught 2). Record the skip + reason in the handoff so the next kickoff knows there's no pending publish.

## Boot-gate

This sprint changed **no app-runtime code** — the binary equals `qariah-main @ a4799a3` = the shipped internal beta `3.1.8 (1271)`. Per the boot-gate skill's "When NOT to use" and the post-sprint Step 14 skip clause, no fresh both-platform launch or publish is owed.

Static gates run at close (all on the sprint-31 worktree):
- `tsc --noEmit` ✅ clean (exit 0) — no `.ts/.tsx` touched.
- branding-conformance ✅ — Sprint 31 touched **zero** scanned source (`.ts/.tsx/.js/.jsx`); the grep's matches are all pre-existing comments / `packages/bayaan-*` / `verify-version-sync` test fixtures / the credits attribution, already on the CI allowlist.
- URL-leak guard ✅ — clean after placeholdering the 2 caught bucket-name leaks.

The S31.D boot-gate change itself (Android reciter-profile assertion) is dogfooded by its own pass criteria; it will be exercised on the next real both-platform boot-gate (Sprint 32 kickoff / next app-code sprint).

## Deferred to Sprint 32

- **TECH_DEBT #121 — `UPSTREAM_SYNC_PAT` repo secret** (owner action; user deferred "I'll do the PAT later"). Until set, the weekly sync PR opens but doesn't auto-run CI.
- **TECH_DEBT #122 — confirm `promote-beta-to-prod.yml` fires green** on its next 2-day cron (monitor; fixed in PR #50, not yet observed green).
- **Perf Phase 2 (the original S31 default): defer the bundled DB-import services** — the real ~3s cold-start lever per Sprint 30's measurement. This is the highest-value app-perf work still queued.
- **TECH_DEBT #120 A3/A5/A6/A7** — remaining Track-A goodwill PRs (card memo, virtualize profile surah list, ReciterImage cachePolicy, follow-along per-key selector). Queue-paced (now 7 open; drain before adding).
- **TECH_DEBT #105** — `audioStreamProxy` RFC, still not prod-soaked.
- **TECH_DEBT #93 follow-up** — RFC-019 code-PR on Osman's shape feedback (the `hasSource` presence-probe shape).
- **Absorb #300/#301/#302 on merge** — when Osman merges, retire Qariah's `TimestampFetchService` hot-file divergence to the `timestampLocalProvider` seam + pull A1/A2 in via the next `upstream/develop` sync.
- **Standing carryovers** — #107 (asset-gating go-live, user-gated), #115 (ReciterProfile.tsx recurrence watch), #118 (adhkar audio upstream A8 seam), #111 (Android splash logo), #71/#80/#94/#112, etc. (see handoff).
