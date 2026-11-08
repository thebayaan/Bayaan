# Qariah on iPad: an iPad-native layout

Source: TECH_DEBT #385 and the owner request of 2026-11-07 ("design a UI for the iPad that is iPad native … inventory all the screens"). Settled: #385 option 3 (a full iPad design, mocks first, then a sprint of its own); iPad is 7.1 % of iOS installs, 57 % of iPad use is landscape, the base iPad is 52 % of iPad models (`~/claude/.scratch/ipad-usage/report.md`, 2026-10-26).

## What changed since #385 was written

Upstream Bayaan rebuilt its iPad layout between 2026-10-27 and 2026-10-30 (Bayaan PRs #425–#466 and the menu set of 2026-10-30), with a written standard (`docs/design/ipad-standards.md` on `upstream/develop`): width classes from the window (compact < 600, medium 600–899, expanded 900–1279, large ≥ 1280), a labeled sidebar with Collection sections, grids and shelves from the measured pane, a two-column reciter hero with a surah table, a two-pane full player, menus and centered cards in place of bottom sheets, keyboard shortcuts. `qariah-main` has none of it: it is 382 commits behind `upstream/develop`, and upstream is on Expo SDK 58 (`qariah-main` is on 57). The weekly sync is held on conflicts (#739).

## The decision the owner makes

How the iPad layout reaches Qariah:

- A: absorb upstream (Expo SDK 58 and the iPad stack, "Pass D"), then fit Qariah's own screens to the iPad standard in the same sprint. Recommended.
- B: port only the iPad PRs onto SDK 57 now, and absorb SDK 58 later.
- C: a Qariah-only iPad design on the current base.

The mocks show the end state of A and B (the same screens). C is not mocked: it would duplicate upstream's work in upstream files.

## Screens

Mocked (Qariah content, iPad sizes): Listen (`app/(tabs)/(a.home)/index.tsx`, `components/RecitersView.tsx`, `components/hero/ListenTabTopGrid.tsx`), the qariah profile (`components/reciter-profile/ReciterProfile.tsx`), the verse view with the new side panel (`components/mushaf/main.tsx`, `components/sheets/VerseActionsSheet.tsx`), Collection (`app/(tabs)/(c.collection)/`), Settings (`app/(tabs)/(d.settings)/index.tsx`, `notifications.tsx`), the full player (`components/player/v2/TabletPlayer.tsx`). The full inventory is in `review.html`.

## Content

Qariah names, Arabic names, countries and rewayat from `assets/data/catalog.json`; surah names from `data/surahData.json`; ayah text from `data/quran.json`; translation from `data/SaheehInternational.translation-with-footnote-tags.json`; tafsir from `data/ibn-kathir-tafseer-compact.json`; strings from `i18n/locales/{en,ar}/qariah.json` and `i18n/overrides/`. Photos are crops of the 3.2.2 store screenshots (`assets/screenshots/ipad/en/`). Loved items and the personal note are example data, as the store seed (`.maestro/store-screenshots/seed.yaml`) makes them.

## Sizes

iPad 11-inch landscape 1180 × 820 pt (expanded), 11-inch portrait 820 × 1180 (medium), iPad Pro 13-inch landscape 1376 × 1032 (large), Split View half of a 13-inch 683 × 1032 (medium). Light and dark; Listen also in Arabic (RTL).

## Out of scope

Android tablets get the same layouts through the width classes (upstream covers them); no separate mock. Compact iPad windows (Slide Over, a third of Split View) use the phone layout unchanged.
