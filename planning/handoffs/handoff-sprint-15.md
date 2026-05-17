# Sprint 15 — Handoff

**Closed:** 2026-05-15
**Sprint goal:** Upstream RFCs + fork-hygiene + reciter-profile polish (post-Sprint-14 strategic divergence review)
**Branch:** `sprint-15-qariah-rfcs-and-polish` — 7 commits, awaiting PR to `qariah-main`
**Worktree:** `~/claude/qariah-v2-sprint-15` (retain until PR lands)

---

## What shipped (7 stories)

| Story | Headline |
|---|---|
| S15.1 | XF-NNN RFC #54 — `branding.homeRowConfig`. Upstream PR [thebayaan/Bayaan#260](https://github.com/thebayaan/Bayaan/pull/260) OPEN; Qariah-side adoption committed. Retires the ~620-line `RecitersView.tsx` divergence. |
| S15.2 | XF-NNN RFC-008 doc-PR — `branding.listenTabTopComponent`. Upstream doc-only PR [thebayaan/Bayaan#261](https://github.com/thebayaan/Bayaan/pull/261) OPEN; code-PR pre-staged for once maintainer approves shape. |
| S15.3 | Quarterly divergence audit (first formal one). 7 findings, 5 ledger updates. Macro signal: 132 ahead / 0 behind upstream. Audit doc: `planning/divergence-audit-sprint-15.md`. |
| S15.4 | D2 Cloudflare Worker plan formally retired. Evidence: 5 sprints of zero sync-complaints. Decision record: `planning/d2-worker-retirement-decision.md` with "When to re-propose" gate. |
| S15.5 | Reciter-profile polish bundle (TECH_DEBT #38 + #57 + #63). Bio + country + translation chips on `ReciterHeader`. Translations row destination wired (`/reciter/browse?translation=<id>`). `qariahTranslationsRow` flipped on. |
| S15.6 | TECH_DEBT #61 closed. **Severity escalation discovered:** the 4 Sprint-14-round-3 translation reciters' Wasabi audio was 403'd (broken since Sprint 14 round 3 shipped). 211/212 surahs now serve from R2 at `new.qariah-storage.xyz/reciters/{slug}/{narration}/{NNN}.mp3`. Catalog uploaded; `DATA_VERSION` bumped 6→7. |
| S15.7 | Android boot-gate verified on `qariah_pixel_7` emulator. App launched past splash, all S15 features rendering (homeRowConfig-driven rows, bio chips on reciter profile, country/rewaya/honored rows). Screenshot evidence at `/tmp/qariah-s15-boot3.png`. **First clean Android boot-gate since Sprint 11.** |

---

## What's now open upstream

5 Qariah-authored PRs awaiting Osman review:

| PR # | Title | Sprint | Status |
|---|---|---|---|
| [#245](https://github.com/thebayaan/Bayaan/pull/245) | chore: standardize on tsx for TypeScript script execution | S8 | OPEN |
| [#251](https://github.com/thebayaan/Bayaan/pull/251) | chore: add verify-version-sync.js pre-archive guard (with --fix flag) | S8 | OPEN |
| [#255](https://github.com/thebayaan/Bayaan/pull/255) | feat(analytics): include reciter_name on playback events | S10 | OPEN |
| [#260](https://github.com/thebayaan/Bayaan/pull/260) | feat: branding.homeRowConfig — multi-tenant Listen-tab row order | **S15** | OPEN |
| [#261](https://github.com/thebayaan/Bayaan/pull/261) | docs: RFC-008 — listen-tab top-region component slot (doc-only) | **S15** | OPEN |

**Recommend Osman ping on Sprint 16 kickoff** — single grouped comment touching all 5.

---

## Sprint 16 starting position

**Ready-to-PR branch:** `sprint-15-qariah-rfcs-and-polish` (7 commits, all clean tsc + lint + branding-conformance). Needs:
1. PR opened against `qariah-main`.
2. Optional code-review sub-agent pass before merge.
3. Squash-merge (auto-merge OK; per Sprint 14 round-3 lesson, verify no in-flight late commits).

**Worktree:** keep `~/claude/qariah-v2-sprint-15` until the PR merges. After merge, clean up:
```bash
cd ~/claude/qariah-v2
git worktree remove ../qariah-v2-sprint-15
git branch -D sprint-15-qariah-rfcs-and-polish  # if local
```

**Sprint 16 candidate scope:**
- 🟡 Clean up the 10 dead `qariah*Row` flags (one-sprint observation window per fork-discipline rule #2). Pure Qariah change, ~30 min.
- 🟡 Pin Osman on the 5 open upstream PRs (single grouped comment).
- 🟡 RFC-008 code-PR — fire once #261 maintainer approves shape.
- 🟢 TECH_DEBT #64 — Elizaveta surah 114 ffmpeg transcode (~½ hr).
- 🟢 TECH_DEBT #60 — proper SVG country silhouettes (~1-2 hr, visual polish; user asked for "silhouette" in Sprint 14 round 2, accepted monogram as interim).
- 🟢 TECH_DEBT #53 — coordinate with QF for public OAuth client. **Before-public-launch blocker;** user tracking separately.
- 🟢 New TestFlight + sideload-APK refresh with the Sprint 15 changes if user wants user-test signal.

---

## Bootstrap for next session

```bash
cd ~/claude/qariah-v2
git fetch upstream && git fetch origin
git log --oneline qariah-main..upstream/develop | head -20  # check for upstream churn

# If Sprint 15 PR is still open:
gh pr list --state open --author '@me' --repo omar-zarka/qariah-v2 | head

# If Sprint 16 work begins:
git worktree add ../qariah-v2-sprint-16 -b sprint-16-... qariah-main
```

Pin attention to:
- `planning/retro-sprint-15.md` — full retro + standing rules added this sprint
- `planning/d2-worker-retirement-decision.md` — read before re-proposing D2
- `planning/divergence-audit-sprint-15.md` — quarterly audit findings

---

## New standing rules (S15)

1. **`git reset --hard` requires `git status` clean first** — discards uncommitted changes silently.
2. **`adb shell input tap` uses actual device coordinates, not displayed-viewer coordinates** — scale-factor adjust from the screencap header.
3. **Catalog `Reciter.rewayat[].server` URLs must point at R2** (`new.qariah-storage.xyz/reciters/...`), never legacy Wasabi. Sprint 14 round 3 missed this; Sprint 15 found audio silently broken.
4. **Unusual structural patterns → doc-only RFC PR first**, code PR follows once maintainer approves shape. Halves review cycle on contentious designs.

---

## Notable PR-cycle observations

- **S15.1 PR #260 followed the "Osman-mergeable" pattern verbatim** — single file, focused, doc + code together, default preserves Bayaan behavior. Strategy from pre-Sprint-15 review: shaped deliberately, not by accident.
- **S15.2 PR #261 deliberately broke from that pattern** — component-as-config is the unusual idiom; doc-only first to de-risk. If Osman rejects the shape, we open a follow-up RFC with the alternative shape (string enum or declarative tile schema) before any code PR.
- **TECH_DEBT #61's escalation was caught by the script's HTTP 403 check.** Lesson: scripts that fetch external URLs should fail loudly, not silently fall through. `migrate-translation-reciters-to-r2.ts` switched to api-v3 source mid-execution after the 403 surface; that pivot took ~10 min and saved Sprint 16 from inheriting a broken-audio bug.

---

## Latest TestFlight: not advanced this sprint

TestFlight 3.1.2 (952) remains the latest published build (Sprint 14). Sprint 15 didn't archive. If the user wants the homeRowConfig refactor + audio R2 mirror + reciter polish in users' hands, archive + upload follows a normal `scripts/ios-archive.sh --upload` cycle.

A **signed release APK** was built this sprint for sideload (user request). Path noted in the close-out summary.

---

## Sprint 15 ↔ retro cross-ref

Full detail in `planning/retro-sprint-15.md`. This handoff is the resumable snapshot; the retro is the durable record.
