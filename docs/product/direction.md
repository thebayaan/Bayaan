# Qariah v2 — product direction

**Status: signed off on 2026-11-14.** The owner delegated the review to an
agent ("approve them for me", 2026-11-14, PR #758). One page. The Scoper
(`.claude/skills/qariah-scoper/SKILL.md`) reads this file each Monday before it
writes a feature brief. A brief that does not serve a goal below, or that
touches a non-goal, is not written.

**How to read it.** Each sentence is a recorded decision or a measured fact,
with its source in brackets. A new inference ends with **(proposed)**. The
owner accepts it by a pull request that removes the mark, or deletes the line.
Until then, a "(proposed)" line is a question, not a rule.

## Who the users are

- Muslim women, families and learners who listen to the Quran in women's
  voices [`planning/app-store-listing.md` lines 33 and 64].
- The 1,573 users of Qariah v1 (Flutter). 1,566 of them signed in with Quran
  Foundation (QF) accounts; v2 restores their favorites on sign-in
  [`planning/retro-sprint-11.md` line 7; `planning/sprint-11-concierge-list.md` line 9].
- Size today: about 7,900 monthly active installs, 3,100 weekly and 800 daily;
  iOS 53 %, Android 47 % of the 30-day actives [Daily card, issue #510,
  2026-11-13]. iPad is 7.1 % of iOS installs [2026-10-26,
  `planning/handoffs/handoff-sprint-51.md`].
- About 13 % of the Android users that Sentry tags have less than 3 GiB of
  RAM. Lite mode turns on for them, and for a phone with no 64-bit ABI
  [`planning/lite-mode-design.md` § 10].
- Three groups by what they do: listeners (recitations, about 84,000 a month),
  readers (Mushaf pages, about 76,000 a month) [Daily card 2026-11-13] and
  memorizers (the "Memorize with me" request, #531, which the owner approved
  on 2026-10-27).

## What Qariah is for

- "The first dedicated Qur'an audio app curated entirely from women reciters"
  [`planning/app-store-listing.md` line 40]; "a female-reciter audio-listening
  app" [`planning/adr-qariah-0003-user-state-backend.md` line 34].
- A polished React Native app, forked from Bayaan, that surfaces a curated
  catalog of women reciters [`planning/adr-qariah-0001-fork-and-rebrand.md`
  line 8]: 68 reciters and 1,599 surah recordings in the bundled catalog
  [`assets/data/catalog.json`, 2026-10-20].
- Qariah inherits Bayaan's full feature surface (the Mushaf, the player,
  search, settings) and changes it only at the seams below
  [`planning/adr-qariah-0001-fork-and-rebrand.md` line 12; hard rules 1 and 2].
  It competes on the catalog and on the listening experience, not on features
  that Bayaan already has.

## Goals for the next quarter (November 2026 to January 2027)

1. **Release:** production every week from `qariah-main`, with two owner
   replies (a public beta, a production release) and nothing else
   [owner, 2026-11-01; `docs/operations/feedback-graph.md` § Target 2026-11-01].
2. **Freezes:** Google's 28-day ANR score under 0.47 % on Android
   [`docs/operations/brief-focus.json`, owner 2026-10-19]. On 2026-11-13 the
   Daily card shows Google's 7-day score at 1.47 % (data to 2026-11-11).
3. **Memorize with me:** ship the "Memorize with me" chip (icon A, "Recite
   aloud") beside "Follow Along" and one Listen row [#531: owner 2026-10-27,
   icon A; owner 2026-11-06, option B, `planning/ux/531-memorize-with-me/`].
   The app part is issue #903 (scoped for the auto-sprint); it shows nothing
   until a reciter has the tag. The tags in the live catalog are an owner
   sprint. No Settings explainer row for now [owner, 2026-11-13, D5 B on #531].
4. **iPad:** the owner chose upstream's iPad layout (Sprint 52 GATE 1, path A,
   2026-11-07). It shipped in PR #800 [TECH_DEBT #385, resolved Sprint 52].
   Finish its two leftovers, TECH_DEBT #403 and #404 [owner decisions
   2026-11-13].
5. **Listening:** meaningful listens a week grow by about 10 %, from 17,400
   (Daily card 2026-11-13, "Heard properly") to 19,000 by the end of January,
   measured in the signals snapshot (`sections.use`, `meaningful_listen`).
6. **Arabic:** the English text that remains in Arabic mode is gone: the
   widgets and the widget language (TECH_DEBT #305, #368) and the tafsir range
   line (#409).
7. **Follow-along:** publish only the timing files that pass review, and let
   the app show and refresh them [owner, 2026-11-10, the Follow-along
   publishing plan; issues #845, #846, #847].
8. **Notifications:** Phase 1 (local notifications) shipped in Sprint 48
   [`planning/retro-sprint-48.md`]. Phase 2 (server push) starts only if
   Phase 1 moves retention
   [`planning/listen-tab-notifications-proposal-2026-10-18.md` lines 67–68].

## Non-goals

- No backend of our own [`planning/qariah-v2-backend-plan.md` line 5: "No
  backend. Or close to it"]. The D2 sync Worker is retired
  [`planning/d2-worker-retirement-decision.md` line 10]. The one planned
  exception is the QF sync: Bayaan's sync engine with a Qariah-run BFF (a
  Cloudflare Worker), after upstream merges `feature/qf-integration` into
  `develop` [TECH_DEBT #245, owner 2026-10-12].
- No multi-account per device [`planning/sprint-11-plan.md` line 490].
- No daily-ayah notification for now [owner, 2026-10-18,
  `planning/listen-tab-notifications-proposal-2026-10-18.md` § Owner decisions].
- "Follow my recitation" (upstream's `feat/recitation-follow-along`) stays on
  a beta-only branch that never merges; `qariah-main` carries no microphone
  permission [owner, Sprint 49 GATE 1, 2026-10-21;
  `planning/handoffs/handoff-sprint-49.md`].
- Store replies stay with the owner; no automatic post [owner, 2026-11-04].
- No geography on the signals page until the privacy policy covers location
  and IP [`planning/signals-plan.md` D6].
- No feature that Bayaan ships and Qariah hides behind a flag
  (`config/featureFlags.ts`) gets rebuilt in a different form in Qariah. It
  comes back by its flag [hard rules 1 and 2].

## The seams

Qariah changes Bayaan only at five seams [`CLAUDE.md` § What this repo is;
`planning/adr-qariah-0001-fork-and-rebrand.md` § Decision]:

| Seam | Where | What it holds |
|---|---|---|
| Branding | `config/branding.js` + `.d.ts` | the name, links, icons, colors, store ids |
| Feature flags | `config/featureFlags.ts` | hides upstream features Qariah does not ship; never a deletion |
| Catalog | `assets/data/catalog.json`, R2 `catalog-v1.json`, `CatalogProvider` | the women-reciter catalog, schema-aligned with Bayaan |
| Auth | `services/auth/` | QF OAuth (PKCE); Bayaan's `develop` has none |
| User-state sync | `services/userState/` | user data on the device; with QF sign-in, the notes, the reflections and the favourite reciters sync with the QF user-data API. Bayaan's sync engine replaces most of it later [TECH_DEBT #245] |

A feature that needs a change outside these seams is a divergence, recorded in
`DIVERGENCE_LEDGER.md` in the same pull request [hard rule 3].

## The upstream-first rule

Every feature brief answers one question first: can this be a multi-tenant
config or a seam in Bayaan? [hard rule 1; `upstream-first-refactor-check`]

- **Yes:** an RFC to `thebayaan/Bayaan` (`qariah-rfc-author`). The code lands
  upstream; Qariah absorbs it at the next sync. The brief says which RFC.
- **No:** the Qariah seam that holds it, and why it cannot be shared. The
  brief names the seam and the ledger row.
- Upstream posts stay under about six open pull requests [S29 rule; owner,
  2026-11-04; the Upstream Steward refuses a new post over 6 open]. A brief
  that needs an RFC waits when the queue is full.
- Feature flags, not deletions [hard rule 2]. A new feature ships behind a
  flag with a holdout, so the Scoper can read its metric.

## Record

| Date | Change |
|---|---|
| 2026-11-05 | First draft, from the ADRs, the rebuild plan, the retros of Sprints 45 to 51, `TECH_DEBT.md`, the signals plan and the Daily card. Not signed off. |
| 2026-11-14 | Signed off by the owner's delegate (PR #758). The "(proposed)" marks are removed. Corrected: the numbers (the Daily card of 2026-11-13; the weekly counts of 2026-11-04 were low, because the free PostHog event quota ran out on 2026-10-28 and events were lost: `docs/operations/feedback-graph.md` § Anomaly detection, TECH_DEBT #391), the catalog size, goal 3 (option B, issue #903; Sprint 52 was the iPad sprint), goal 4 (decided and shipped), goal 5 (the baseline), goal 6 (#325 resolved, #409 added), the Follow-my-recitation line, the backend non-goal (the QF BFF of TECH_DEBT #245), the sync seam (the notes, reflections and favourites sync with QF). Added: goal 7 (Follow-along, owner 2026-11-10). Deleted: "no new reciter-side tooling" (the Follow-along publishing plan adds review tooling for the ops team). |
