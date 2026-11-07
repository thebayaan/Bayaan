# Where the "Memorize with me" tag shows

Source: #531 (TestFlight feedback, 2026-10-03; owner decisions 2026-10-25 and 2026-10-27). First run of `qariah-uxd` (2026-11-06), a proof of the skill; the feature is not implemented here.

Settled (from the comments on #531):

- Build "Memorize with me" in Sprint 52 (owner, 2026-10-27).
- The icon is option A, "Recite aloud": a person with two sound waves (owner, 2026-10-27). The repeat-arrows icon looked like Shuffle or Repeat.
- The earlier design page (https://claude.ai/artifact/TF4JEPwBmeU9jTwscMHjUV) is accepted as the direction: a badge beside "Follow Along", a Listen row, a Settings explainer.

Open (the four questions of that page, as the owner's comment lists them): the name, a badge for "Listen with me", both tags on one qariah, two rows or one. This set answers the last two with the mocks; the name and a "Listen with me" badge are notes in each option.

## The decision the owner makes

Where does the tag show, and how many Listen rows does it add?

- **A — Chip in every list, two rows.** A "Memorize with me" chip beside "Follow Along" on every reciter row and card; the Listen tab gets two new rows, "Memorize with me" and "Listen with me".
- **B — Chip in every list, one row.** The same chip; the Listen tab gets one new row, "Memorize with me". "Listen with me" is the default and has no row and no badge.
- **C — Tag on the profile only, one row.** No chip in lists or cards; the tag is a line under the name on the reciter profile, with the "Recite aloud" icon; one Listen row.

Each option differs from its neighbour in one named thing: A→B removes the second row; B→C moves the chip from the lists to the profile.

## Screens

- Listen tab: `components/RecitersView.tsx` (the rows, order from `config/branding.js` `homeRowConfig`); a new row id per option.
- Browse All grid: `components/browse/BrowseReciterCard.tsx` (the card with `showFollowAlong`).
- Reciter row in a list: `components/ReciterItem.tsx`.
- Reciter profile header: `components/reciter-profile/ReciterProfile.tsx`.
- The Settings explainer row and its sheet: out of scope here (the earlier page covers it).

## Content

Example tags (the catalog has no field yet; these are examples for the mocks): Zaynab Talha (زينب طلحة, 114 surahs, Follow Along), Hajjah Maria Ulfah (الحاجّة ماريا أولفا, 114), Wadouda Badr رحمها الله (~1920s) (ودودة بدر رحمها الله (عشرينيات القرن العشرين), 1 surah: the long name, C5) and Assiatou Jallow (آسية جالو, 24) are "Memorize with me". Ramla Hasan (رملة حسن, 85), Somaya Ait Iguize (سمية آيت إكيز, 80), Muna Abdifatar Abdifarah (منى عبدي فاتار عبدي فرح, 63) are "Listen with me".

Rewayah labels as the grid shows them: Hafs, Warsh. Surah names: Al-Kahf (الكهف), Ya-Sin (يس), Al-Baqarah (البقرة).

Existing strings: "Follow Along" (`collection:followAlongBadge`; ar "المتابعة مع التلاوة"), "Browse by" / "START LISTENING" (`qariah:listenTop`), "Continue Listening", "Newly Added Recitations" (`qariah:homeRows`).

New strings (`new string`, each needs an Arabic line from the review pack; the Arabic below is a draft for the mock only):

- "Memorize with me" — "احفظ معي"
- "Listen with me" — "استمع معي"
- a11y: "Memorize with me: a qariah to learn from" — "احفظ معي: قارئة للتعلّم منها"

## States

- Default: the Listen tab with the new row(s) under "Newly Added Recitations" (A, B: five cells; C: one cell); the Browse All grid and the reciter list of a surah with the badges (A, B: one cell each); the profile header (C: five cells).
- Long name: Wadouda Badr رحمها الله (~1920s) in the Listen row, the grid and the reciter list (C5: one line, ellipsis).
- Empty: the "Memorize with me" row never shows empty (it lists tagged qariahs from the catalog); no empty state in the mocks.
- The RTL cell shows the decisive screen in Arabic: the Listen tab for A and B, the profile for C.

## Out of scope

The Settings explainer, the sheet text, the catalog schema, the "Listen with me" badge design (a note only), the icon itself (settled).
