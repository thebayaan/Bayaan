# Critique: Qariah on iPad (#385)

Checklist: `docs/design/ux-critique-checklist.md`. Set shape: one target design per screen (the owner's decision is the path, not a visual option), five window cells per screen plus RTL, long-name and panel-tab cells. D1, D2 and F3 are out of scope by design.

## Round 1 (fresh critic, 2026-11-07): FIX 28

| # | Finding | Fix |
|---|---|---|
| 1 | set · D1 · 29 of 31 PNGs were page captures, not cells | fixed: the render loop ran in zsh, which does not split `$v`; cells now come from `render-cells.sh` (bash), 35 cells at their window sizes |
| 2 | every l11 · H3 · 5 to 9 text sizes per pane | fixed: UI text is 30 (hero) or 22 (section), 16 (body) and 13 (caption) on each pane; translation text (18) and Quran text follow the reading scale |
| 3 | listen · T1 · sidebar rows 40 pt | fixed: 44 pt rows, 2 pt apart |
| 4 | listen · T1 · "Clear" about 20 pt | fixed: 44 × 44 pt hit area |
| 5 | profile · T1 · sort chips 32 pt | fixed: 36 pt chips, hitSlop 4 to 44 pt (note) |
| 6 | reader, player, settings · T1 · segments 31–32 pt | fixed: 38 pt segments in a 44 pt control |
| 7 | reader, player · T2 · bare ayah ••• | fixed: 44 pt button, label "More options for ayah {key}" |
| 8 | profile · T3 · Share and Search 2 pt apart; heart and grid 4 pt | fixed: 8 pt |
| 9 | player · T3 · pane header buttons 4 pt apart | fixed: the second button is gone (see 14) |
| 10 | settings · C2 · iOS green switches | fixed: the app track colors (text at 65% on, 10% off) |
| 11 | collection · C2 · loved pink #d63c5e, profile #e0245e | fixed: #FF6B6B with a 15% fill (`components/cards/LovedCard.tsx`) |
| 12 | listen-dark · C4 · `--cbg` hard-coded pair | fixed: cards use text at 4%; tiles, menus, segments and the dock use `#ffffff` / `light` #242326 as `ListenTabTopGrid` does |
| 13 | collection-dark · C4 · light pink tile on dark | fixed: #FF6B6B at 15% in both themes |
| 14 | collection-dark, reader-dark · C1 · amber 3.1–3.3:1 | fixed: #e2b35d in dark |
| 15 | player · C3 · two Follow along buttons, no on state | fixed: one button in the tools row, filled when on, `aria-pressed` |
| 16 | listen · S4 · tile caption wraps, tiles misalign | fixed: one line each with an ellipsis, caption "Random recitation", title block 20% of the card |
| 17 | profile, listen · S4 · no long name | fixed: "Anwar Mansour رحمها الله (~2010s)" on a Continue Listening card and as the `profile-l11-long` cell (a "Long name" button in the viewer) |
| 18 | reader · S1 · empty Reflections gives no next step | fixed: the shipped `noReflections` and `reflectionsHint` |
| 19 | reader · V2 · unmarked strings, renamed "Personal Notes" | fixed: Personal Notes, Add Personal Note, Ibn Kathir (Abridged) reused; four new strings named in the note |
| 20 | settings · V1 · descriptions wrap in the 340 pt list | fixed: in the split the list shows titles only (the iPad Settings pattern); descriptions stay below 900 pt |
| 21 | shell cells · F4 · mini player, rail item, dock, reader buttons in the home-indicator area | fixed: 28 pt from the bottom edge |
| 22 | player · F4 · Now Playing column overflows | fixed: artwork `min(column − 64, 420, height − 466)` (354 pt on 11-inch) |
| 23 | profile-half and others · F2 · last row under the dock | fixed: 110 pt bottom inset below 900 pt, 40 pt above |
| 24 | reader, player · F2 · text under the controls | fixed: 96 pt in the reader, 320 pt under the stacked transport card |
| 25 | player-half · F1 · no Loved or tools below 900 pt | fixed: the card holds Loved, •••, the transport and the tools row |
| 26 | every mock · A2 · no `accessible={false}` note | fixed: each screen's note names its containers |
| 27 | collection · A1 · four "More options" labels | fixed: "More options for {surah}" |
| 28 | settings · A1 · unlabeled theme control | fixed: label "Appearance" |

## Round 2 (same critic, 2026-11-07): FIX 7

| # | Finding | Fix |
|---|---|---|
| 1 | settings · A2 · no container note for the switch and segment rows | fixed: the note names them (each switch row is one element with the switch role; the Appearance row is `accessible={false}`) |
| 2 | reader, player, settings dark · C4 · selected segment 1.0:1 against its track | fixed: the selected segment is white at 16% in dark |
| 3 | profile · S4 · 33 characters, not 40; no narrow-column cell | partly fixed: `profile-half-long` added (the name wraps to two lines at 683 pt). kept: the 40-character name ("Wadouda AlManialawia …") has no photo in the store set, and a mock does not put one qariah's photo beside another's name; 33 characters is the longest name with a photo |
| 4 | listen · S4 · the card cuts "Anwar Mansour رحمها الله (~2010s)" inside the honorific | partly fixed: the honorific is isolated (FSI/PDI). kept: C5 (one line with an ellipsis); the shipped phone card cuts this name the same way, so the fix belongs to the card components on both form factors, not to the iPad layout. Follow-up: a TECH_DEBT row at kickoff |
| 5 | profile-half · F1 · "Download all" wraps to a second line | fixed: 152 pt photo and 16 pt button padding below 900 pt; the row fits |
| 6 | settings dark · C4 · switch thumb is the dark ground | fixed: the thumb is #FFFFFF in both themes |
| 7 | settings · V1 · the "Continue listening" description wraps in the detail pane | kept: the 340 pt list is upstream's built split (Bayaan #440); a Qariah width would be a new divergence in an upstream file, and the shipped string wraps on the phone too |

No third round (`qariah-uxd` step 5). Every round-2 finding is fixed or kept with its reason; the fixes were not re-checked by the critic.
