# Qariah v2 — product direction

**Status: DRAFT for the owner's sign-off (2026-11-05).** One page. The Scoper
(`.claude/skills/qariah-scoper/SKILL.md`) reads this file each Monday before it
writes a feature brief. A brief that does not serve a goal below, or that
touches a non-goal, is not written.

**How to read it.** Each sentence is either a recorded decision, with its
source in brackets, or an inference. An inference ends with **(proposed)**. The
owner signs off by a pull request that removes the "(proposed)" marks that he
accepts, and deletes the lines that he does not accept. Until then, a
"(proposed)" line is a question, not a rule.

## Who the users are

- Muslim women, families and learners who listen to the Quran in women's
  voices [`planning/app-store-listing.md` lines 33 and 64].
- The 1,573 users of Qariah v1 (Flutter). 1,566 of them signed in with Quran
  Foundation (QF) accounts; v2 restores their favorites on sign-in
  [`planning/retro-sprint-11.md` line 7; `planning/sprint-11-concierge-list.md` line 9].
- Size today: about 7,900 monthly active installs, 1,800 weekly and 750 daily;
  iOS 54 %, Android 46 % of the 30-day actives [Daily card, issue #510, 2026-11-04].
  iPad is 7.1 % of iOS installs [`planning/handoffs/handoff-sprint-51.md`].
- About 13 % of Android users have a phone with less than 3 GiB of RAM or no
  64-bit ABI; Lite mode serves them [`planning/lite-mode-design.md` § 10].
- Three groups by what they do: listeners (recitations, 85,000 a month),
  readers (Mushaf pages, 71,000 a month) and memorizers (the "Memorize with
  me" request, #531) **(proposed)**.

## What Qariah is for

- "The first dedicated Qur'an audio app curated entirely from women reciters"
  [`planning/app-store-listing.md` line 40]; "a female-reciter audio-listening
  app" [`planning/adr-qariah-0003-user-state-backend.md` line 34].
- A polished React Native app, forked from Bayaan, that surfaces a curated
  catalog of women reciters [`planning/adr-qariah-0001-fork-and-rebrand.md`
  line 8]: about 67 reciters, more than 1,300 surah recordings [Sprint 14;
  `planning/app-store-listing.md` line 102].
- Qariah inherits Bayaan's Mushaf, player, search and settings as they are,
  and competes on the catalog and on the listening experience, not on
  features that Bayaan already has **(proposed)**.

## Goals for the next quarter (November 2026 to January 2027)

1. **Release:** production every week from `qariah-main`, with two owner
   replies (a public beta, a production release) and nothing else
   [owner, 2026-11-01; `docs/operations/feedback-graph.md` § Target 2026-11-01].
2. **Freezes:** Google's 28-day ANR score under 0.47 % on Android
   [`docs/operations/brief-focus.json`, owner 2026-10-19]. Today it is 1.74 %
   [Daily card 2026-11-04].
3. **Memorize with me:** ship the reciter tag and the two Listen rows of #531
   [owner, 2026-10-27: "build it in Sprint 52", icon A "Recite aloud"]. The
   four open questions of the mocks are decided at its scope gate.
4. **iPad:** decide between the wider column and an iPad design from the iPad
   numbers [owner, 2026-10-26, `planning/handoffs/handoff-sprint-51.md` #385].
5. **Listening:** meaningful listens a week grow from 8,200 (2026-11-04) to
   9,000 by the end of January, measured in the signals snapshot
   (`sections.use`, `meaningful_listen`) **(proposed)**.
6. **Arabic:** the English text that remains in Arabic mode (widgets, the
   changelog, the widget language; TECH_DEBT #305, #325, #368) is gone
   **(proposed)**.
7. **Notifications:** Phase 2 (server push) starts only if Phase 1 moves
   retention [`planning/listen-tab-notifications-proposal-2026-10-18.md` lines 67–68].

## Non-goals

- No backend of our own [`planning/qariah-v2-backend-plan.md` line 5: "No
  backend. Or close to it"]. The D2 sync Worker is retired
  [`planning/d2-worker-retirement-decision.md` line 10].
- No multi-account per device [`planning/sprint-11-plan.md` line 490].
- No daily-ayah notification for now [owner, 2026-10-18].
- "Follow my recitation" stays a beta-only branch until upstream merges it;
  `qariah-main` carries no microphone permission [owner, Sprint 49 GATE 1].
- Store replies stay with the owner; no automatic post [owner, 2026-11-04].
- No geography on the signals page until the privacy policy covers location
  and IP [`planning/signals-plan.md` D6].
- No feature that Bayaan ships and Qariah hides behind a flag gets rebuilt in
  a different form in Qariah **(proposed)**.
- No new reciter-side tooling (the ops console is enough for the catalog at
  this size) **(proposed)**.

## The seams

Qariah changes Bayaan only at five seams [`CLAUDE.md` § What this repo is;
`planning/adr-qariah-0001-fork-and-rebrand.md` § Decision]:

| Seam | Where | What it holds |
|---|---|---|
| Branding | `config/branding.js` + `.d.ts` | the name, links, icons, colors, store ids |
| Feature flags | `config/featureFlags.ts` | hides upstream features Qariah does not ship; never a deletion |
| Catalog | `assets/data/catalog.json`, R2 `catalog-v1.json`, `CatalogProvider` | the women-reciter catalog, schema-aligned with Bayaan |
| Auth | `services/auth/` | QF OAuth (PKCE); Bayaan has none |
| User-state sync | `services/userState/` | v2.0 stores user data locally; the QF sync is deferred [ADR-0003] |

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
  2026-11-04]. A brief that needs an RFC waits when the queue is full.
- Feature flags, not deletions [hard rule 2]. A new feature ships behind a
  flag with a holdout, so the Scoper can read its metric.

## Record

| Date | Change |
|---|---|
| 2026-11-05 | First draft, from the ADRs, the rebuild plan, the retros of Sprints 45 to 51, `TECH_DEBT.md`, the signals plan and the Daily card. Not signed off. |
