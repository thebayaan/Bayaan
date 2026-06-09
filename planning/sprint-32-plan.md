# Sprint 32 — Settings-page fixes (UX / content polish)

**Kicked off:** 2026-06-07 · **Branch:** `sprint-32-qariah-settings-fixes` · **Worktree:** `.claude/worktrees/strange-jennings-f87983` · **Base:** `qariah-main @ c70f043` (= public beta `3.1.8 (1282)`, already launch-verified both platforms)

## Goal

Fix seven user-reported defects on the Settings surface (dead links, stale/wrong copy, upstream store IDs, missing learn-more link) so the public-beta Settings page reads and behaves like Qariah, not inherited Bayaan.

## Context / collision check (kickoff)

- `ACTIVE_SPRINTS.md`: **zero Active/Closing sprints** → no collision; branched off `qariah-main`.
- Upstream: `qariah-main..upstream/develop` = 129 (cosmetic squash-merge artifact per Sprint 29 rule #4; no genuine unabsorbed work) → no sync owed.
- TECH_DEBT walk: **no clean Bucket-A rows** to fold in. Thematically-adjacent rows are all already-resolved (#89/#90/#91, Sprint 29) or not autonomous-closable: #95 `shareBaseUrl`→qariah.org needs AASA/assetlinks served first; #98 reflections-provider RFC is upstream-pending (#299); #99 QR deeplink + #118 adhkar-audio bundle are upstream/design-gated. Sprint kept tight to the 7 user items.
- Worktree drift noted (non-blocking): un-pruned `qariah-v2-sprint-31` + a few `.claude/worktrees/*` agent trees on disk, none in the manifest.

## Diagnosis summary (what's actually broken)

| # | Item | Root cause (verified) | Fix |
|---|---|---|---|
| 1 | ToS bad link | `branding.termsUrl = qariah.org/terms` is correct, but qariah.org is a single-page app — every path serves the marketing homepage (md5-identical for `/terms`, `/privacy`, `/zzz`). The **Terms page content doesn't exist yet**. User confirmed `/privacy` already renders. | **No app code change.** Deliver a Terms-of-Service document the user publishes at `qariah.org/terms`. |
| 2 | About Qariah copy + features | `about.tsx` carries generic inherited-style copy; Features/Coming-Soon list includes items Qariah doesn't ship. | Rewrite Alhamdulillah / Our Mission / Our Commitment in Qariah's voice; remove "Personalization", "Word-by-Word Follow Along", "Learning Tools". |
| 3 | "Adhkar" in What's New | `data/changelog.json` v3.1.3 entry (the one What's New renders) highlights "Adhkar (Hisnul Muslim)" + lists adhkar in `fullChangelog`. Qariah ships `adhkar:false` — the feature doesn't exist. | Remove the Adhkar highlight + adhkar/dhikr mentions from the 3.1.3 entry. |
| 4 | Help & Support dead link | Handler already targets `mailto:info@qariah.org` BUT gates on `Linking.canOpenURL(mailto)`; when that returns false (no mail handler / scheme not whitelisted) it falls back to `branding.supportUrl` = `qariah.org/support` = the **marketing homepage** → reads as a dead link. `mailto` is not in `LSApplicationQueriesSchemes`. | Open the mailto directly; on failure show an Alert with the address (never the dead marketing URL). Add `mailto` to iOS `LSApplicationQueriesSchemes`. |
| 5 | Feature Requests dead link | Same root cause + fix as #4 (`featureRequest` handler). | Same. |
| 6 | Write a Review → Bayaan stores | `utils/reviewUtils.ts` `APP_STORE_ID='6648769980'` resolves to **"Bayaan" by Osman Saeday (com.bayaan.app)** — pre-fork 2025 commit. Android already uses `branding.bundleId.android` (correct). | Use Qariah's iOS App Store ID **`1594917787`** (verified: "Qariah", com.qariah.app, Maryam Amirebrahimi). Centralize the iOS ID in `branding.js` (`appStoreId`). |
| 7 | Community Reflections pill — no learn-more | `MushafSettingsContent.tsx` toggle has helper text naming QuranReflect but no outbound link. | Add a "Learn more" link under the toggle → `https://quranreflect.com`. |

## Stories + acceptance criteria

- **S32.1 — ToS document.** Draft `planning/legal/terms-of-service.md` (template, clearly flagged "not legal advice — have counsel review") tailored to a free Qur'an-recitation app: acceptance, license to use, content/IP (recitations + QuranReflect/QF third-party content), accounts (QF sign-in), acceptable use, disclaimers, limitation of liability, changes, contact `info@qariah.org`. Verify `branding.termsUrl` already = `qariah.org/terms` (no code change). **Hand the doc to the user to publish.**
- **S32.2 — About copy + features.** `app/(tabs)/(d.settings)/about.tsx`: replace the three section bodies with Qariah-voice copy; delete the "Personalization", "Word-by-Word Follow Along", "Learning Tools" feature entries. AC: screen renders, no orphaned styles, `tsc` clean.
- **S32.3 — What's New de-Adhkar.** `data/changelog.json`: remove the "Adhkar (Hisnul Muslim)" highlight object + adhkar/dhikr references from the v3.1.3 `fullChangelog`. AC: What's New shows no Adhkar; JSON valid; ChangelogContent renders.
- **S32.4 — Help & Support + Feature Requests mailto robustness.** `app/(tabs)/(d.settings)/index.tsx`: replace `canOpenURL ? mailto : supportUrl` with direct `openURL(mailto)` + try/catch → Alert showing `info@qariah.org` on failure (both `support` and `featureRequest` cases). Add `mailto` to iOS `LSApplicationQueriesSchemes` (Info.plist + `app.config` if managed). AC: tapping opens the mail composer addressed to info@qariah.org; never lands on qariah.org homepage.
- **S32.5 — Write a Review → Qariah.** Add `appStoreId: '1594917787'` to `config/branding.{js,d.ts}`; `utils/reviewUtils.ts` reads `branding.appStoreId` instead of the hardcoded Bayaan ID. AC: iOS review link = `apps.apple.com/app/id1594917787?action=write-review`; Android unchanged (`com.qariah.app`).
- **S32.6 — Community Reflections learn-more.** `components/MushafSettingsContent.tsx`: add a tappable "Learn more about QuranReflect" link under the toggle → opens `https://quranreflect.com`. AC: link renders only when the toggle card renders (gated on `branding.communityReflectionsProvider`); opens in browser.

## Divergences planned (cross-ref ledger)

- `branding.appStoreId` (new field) — Qariah store-ID config. **Multi-tenant candidate** (each fork has its own iOS App Store ID); flag as upstream XF RFC follow-up (companion to Bayaan #271 which already lifted `PLAY_STORE_ID`/`RATED_KEY` to `branding.appSlug`). New ledger row.
- About copy / changelog content — Qariah-only content, already-diverged files; no upstream concern.
- mailto-robustness (`index.tsx` handler + `LSApplicationQueriesSchemes`) — generic fix; **goodwill upstream PR candidate** (Bayaan has the same `canOpenURL`-guard-with-URL-fallback pattern).
- Community-reflections learn-more link — Qariah-only (the whole toggle is gated on the nullable provider seam).

## Upstream PRs (candidates, not required this sprint)

- Goodwill: mailto-robustness for Help/Feature-Request rows (Bayaan shares the pattern).
- XF RFC: `branding.appStoreId` (companion to #271).

## Boot-gate verification plan

- `npm install` (worktree had no node_modules) → `tsc --noEmit` clean.
- branding-conformance lint clean (no hardcoded "Bayaan"/"thebayaan.com" outside config; note `reviewUtils.ts` drops a Bayaan store ID — net improvement).
- URL-leak guard clean.
- **Close-out: full `qariah-boot-gate-verify` both platforms** (iOS sim + Android Pixel-3 release per hard-rule #5/#15) — Settings is touched, so install+render verification of the About / Help / Review / Mushaf-settings rows is mandatory before claiming done.

## Reserved counters

- DIVERGENCE_LEDGER: next free row(s) for `branding.appStoreId` + Settings copy/changelog (assign at close).
- TECH_DEBT: next free # for the two upstream-PR candidates above (assign at close).
- No `DATA_VERSION` bump (changelog.json is bundled app content, not the R2 catalog).
