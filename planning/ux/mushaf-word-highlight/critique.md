# Critique — Mushaf word highlight

The critic is a fresh subagent that read `docs/design/design-rules.md`, `docs/design/ux-critique-checklist.md`, `brief.md`, the mock files and every PNG. It did not see the discussion or the mock maker's plan. Each finding is in the checklist's form; the mock maker wrote the `fixed:` or `kept:` line under it.

## Round 1 (2026-11-11) — FIX 3

What passed, with the critic's numbers: the Quran text on the word mark is 8.6:1 light and 8.2:1 dark (A), 8.5:1 and 8.2:1 (B); the C underline is `text` at 100 %, about 13:1 on the band. The A word mark stands 1.51:1 (light) and 1.92:1 (dark) against the band; the B mark 1.97:1 and 2.40:1 against the page. H1 passes for all three. R1–R5 pass: the bar row flips, the middle controls keep `forceLTR`, the back arrow points right, Arabic-Indic digits. S4 does not apply (no new name).

The critic did not count, and named as shipped: on Android the bar's Stop and Playback options are 36 pt and Pause 38 pt, the header settings icon 34 pt, with no `hitSlop` (A5); the iPhone cells drew the Android bar icons, not the SF Symbols of `app/mushaf.tsx`.

1. A-light-iphone, A-dark-iphone (and B, C) · T3 · The Share page and Mushaf settings buttons are two 44 pt circles 0 pt apart inside a second tinted capsule; `main.tsx` headerRight puts the two icons 20 pt apart in one capsule · Draw one capsule with the two icons about 21 pt apart and no inner circles.
   - fixed: one capsule, Feather `share` 20 and Ionicons `options-outline` 22, 20 pt apart, each with `hitSlop` 8 as `main.tsx` sets it. The iPhone toolbar now draws the SF Symbols `stop.fill`, `backward.end.fill`, `pause.fill`, `forward.end.fill` and `ellipsis.circle`; Android draws `options-outline` for the settings icon.
2. All 18 cells · V2 · The header title button has the label "Choose surah" (RTL "اختيار السورة"), a string in neither `reader.json` nor `common.json`, while the notes say "new strings: none" · Use `mushaf.searchSurahs`.
   - fixed: "Search surahs" / "البحث في السور" (`reader:mushaf.searchSurahs`), as `main.tsx` labels the title on both platforms.
3. A-light-iphone, A-dark-iphone (and B, C) · A1 · The notes and labels give iOS "Previous ayah", "Pause, Ya-Sin 36:10", "Next ayah", "Playback options"; `app/mushaf.tsx` gives the skip buttons no label, the pause button the title "Ya-Sin 36:10" only, and the options button "Options" · Write the iOS labels as shipped in the notes; name the two unlabelled buttons as an open defect for a TECH_DEBT row.
   - fixed: the iPhone cells label the pause button "Ya-Sin 36:10" and the options button "Options" (`reader:toolbar.options`). The notes list the iOS toolbar as shipped (Stop, no label, "Ya-Sin 36:10", no label, Options) and name the two unlabelled skip buttons as an existing defect, with a proposed TECH_DEBT row to label them "Previous ayah" / "Next ayah" (`reader:playerBar`); the mock carries those two labels.

## Round 2 (2026-11-11) — FIX 4, then fixed or kept

A second fresh critic, after the round-1 fixes. It did not read this file. What passed: C1 inside the marks 8.58:1 light and 8.23:1 dark, on the plain band 12.99:1 and 15.78:1; R1–R5 (the bar row flips, the centre group stays left to right as `forceLTR` ships it, Arabic-Indic digits, IBM Plex Sans Arabic); C2, C4, F1, F2, F4, H2, H4, T4, A2–A4, V1–V3, D2.

1. A, B, C (all 18 cells) · H1 · Each mark was drawn the full height of the 37 pt line slot, with a 0 pt gap between two lit lines; the shipped band is 30 pt with a 7.5 pt gap (`today-zoom-light.png` against `A-zoom-light.png`; `SkiaLine.tsx` clamps each rect to the line's glyph band). "Today's tint" in A and C was 23 % taller than today · Draw the band and every word mark to the glyph band, centred in the slot, and place the C underline relative to that band.
   - fixed: every mark is the glyph band of its line, about 29.5 of the 37.2 pt slot at the A10s, centred, measured on `today-light-a10s.png` (the browser has no SkParagraph rects); two lit lines now keep the gap that the device shows. The marks have no padding, as `getRectsForRange` gives none. The C underline is 2 pt at the bottom edge of the band.
2. A, B, C (every A10s cell) · T1 · In the Android reader Stop and Playback options are 36.5 pt, Pause and the skip chevrons 38.5 pt, Mushaf settings 34.5 pt, with no `hitSlop`; the mock drew them 44 × 44 and the note called them "not part of this change" · Give each a 44 pt hit area in this change (a `hitSlop`), and write it in the note.
   - kept: `qariah-uxd` step 3 ("A mock shows a screen that exists, with the change in it. It does not show a redesign of the rest of the screen"). The mock now draws those controls at their shipped sizes (36, 38, 34 pt), so it no longer claims 44; the notes name the gap under the 44 pt floor (A5) and a proposed TECH_DEBT row (a `hitSlop` with no visible change). `MushafPlayerBar.tsx` and `main.tsx` are upstream files with Qariah edits; the fix is its own change.
3. A, B, C (every iPhone cell) · A1 · In the iOS 26 toolbar the skip buttons have no label, and the pause button's label is the verse text "Ya-Sin 36:10", which does not say "Pause" (A3); the mock gave the skip buttons labels that do not ship · Add the labels in this change: `reader:playerBar.previousAyah`, `nextAyah`, `common:actions.pause` / `play`, with the verse label as the hint.
   - kept: `qariah-uxd` step 3, as 2. The notes name the defect and the proposed TECH_DEBT row with exactly those strings; the word highlight does not touch the toolbar.
4. A, B, C (every A10s cell) · H3 · The header title "Ya-Sin" was 17 px; the code is `moderateScale(16)` SemiBold, 16.2 pt at 360 pt · Set the A10s title to 16 px.
   - fixed: 16 px at the A10s, 17 px at the iPhone (`moderateScale(16)` at 393 pt); the meta line is 12 px Regular and the pill radius 14 with 14 × 6 padding, as `main.tsx` sets them.

## Verdict

Round 1: 3 findings, 3 fixed. Round 2: 4 findings, 2 fixed, 2 kept with the rule named. No third round (the skill forbids one).
