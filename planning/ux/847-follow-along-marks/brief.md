# Show which recitations have follow-along

Source: #847 (owner decision 2026-11-10, "UX mock required: yes"; the plan: the "Follow-along publishing plan", app issue 3). Settled: show users which recitations have follow-along; turn on the Listen "Follow Along" row through the branding seam when enough coverage exists; mark each surah with follow-along in a qariah's surah list from `has_timestamps` + `timestamps_surah_list`; a surah with no timings shows no mark. The issue has no comments.

## The decision the owner makes

How does the app show follow-along: the mark on a surah row, and what the Listen row lists?

- **A — Icon mark.** The small follow-along badge (an 18 pt circle with the icon, no label) after the surah name. The Listen row is the upstream "Follow Along" row of qariah cards.
- **B — Labelled chip.** The "Follow Along" badge with its label, on the chip line beside "Makkah" / "Madinah". The Listen row is the upstream row of qariah cards.
- **C — Labelled chip and a recitations row.** The chip of B. The Listen row lists recitations (a surah by a qariah, the card of "Newly Added Recitations"); a tap plays it.

Each option differs from its neighbour in one named thing: A→B changes the mark (icon to labelled chip); B→C changes what the Listen row lists (qariahs to recitations).

The same in all three: the row title "Follow Along" (`home:followAlong`); the row sits after "Continue Listening" in `homeRowConfig`; the seam turns it on in the first build after operations publishes follow-along for 3 or more qariahs, and the row hides while it is empty.

## Screens

- Reciter profile, the surah list: `components/reciter-profile/ReciterProfile.tsx`, `components/reciter-profile/components/SurahList/index.tsx`, `components/SurahItem.tsx` (the mark). Decisive screen of A and B.
- Listen tab, the "Follow Along" row: `components/RecitersView.tsx` (the `follow-along` row, about lines 869-879), `config/branding.js` (`homeRowConfig`); for C also `components/listen/NewlyAddedRecitationsRow.tsx` and `components/cards/RecitationCard.tsx`. Decisive screen of C.
- The badge: `components/badges/FollowAlongBadge.tsx` (no change).

## Content

- Profile: Wardatun Nisa' Hasan (وردة النساء حسن), Hafs · Murattal, 15 surahs. Her 8 full surahs (1, 36, 70, 78, 80, 81, 82, 83) can get follow-along; her 7 range files (3, 4, 17, 18, 30, 31, 50) cannot yet: the range files are a later step (owner, 2026-11-11), and her range files do not fit the catalog ranges. The visible window: 31 Luqman (لقمان, ayahs 20–26, no mark), 36 Ya-Sin (يس, mark), 50 Qaf (ق, ayahs 30–40, no mark), 70 Al-Ma'arij (المعارج, mark), 78 An-Naba (النبإ, mark), 80 'Abasa (عبس, mark). Surah names, meanings and verse counts from `data/surahData.json`.
- Listen, A and B: qariah cards Wardatun Nisa' Hasan, Anwar Mansour رحمها الله (~2010s) (أنوار منصور رحمها الله (العقد الثاني من القرن الحادي والعشرين), the long name), Zaynab Talha (زينب طلحة), Hajjah Maria Ulfah (الحاجّة ماريا أولفا), Muna Abdifatar Abdifarah (منى عبدي فاتار عبدي فرح).
- Listen, C: recitation cards Ya-Sin · Wardatun Nisa' Hasan, Qaf (ق) · Anwar Mansour رحمها الله (~2010s), Al-Mulk (الملك) · Zaynab Talha, Ar-Rahman (الرحمن) · Hajjah Maria Ulfah, Al-Kahf (الكهف) · A'tii Qah Suhaimi (عتيقة سهيمي): full surahs whose recordings are in the operations review queue. Which ones publish first is not known; the mock shows an example.
- Around the row, as the A10s shows it today: "Continue Listening" (Anwar Mansour, Qaf, 4m; Wardatun Nisa' Hasan, Ya-Sin, 19m; Zaynab Talha, Al-Mulk, 2m) and "Newly Added Recitations" (Al-Baqarah · Sabaha Salik, ayahs 1–141; Al-Baqarah · Samia Mubarak, ayahs 1–59; Al-Ahqaf · Muna Abdifatar Abdifarah). The mini player: Qaf · Anwar Mansour رحمها الله (~2010s).
- Photos: cropped from the Galaxy A10s (3.2.5, build 4508, 2026-11-11) and the store screenshots.
- Existing strings: "Follow Along" / "المتابعة مع التلاوة" (`collection:followAlongBadge`, `home:followAlong`), "Continue Listening", "Newly Added Recitations", "Browse by Rewaya", the sort labels, the Juz labels, `qariah:ayahRange`, `home:surahItem.verses_*`.
- New strings: none.

## States

- Default: a list with marked and unmarked surahs (A, B: five profile cells; C: one profile cell).
- Long name: Anwar Mansour رحمها الله (~2010s) (33 characters; Arabic 62) on a Follow Along card and in the mini player of every cell: the longest name that can have follow-along at launch. The two 40-character names (Wadouda AlManialawia, Wadouda Badr) have one range file each, so they cannot be on the row yet. Wardatun Nisa' Hasan (20) and Muna Abdifatar Abdifarah (24) truncate on the cards.
- Empty: the row is hidden while no qariah or recitation has follow-along; a qariah with no follow-along shows no mark on any row (no cell: nothing to draw).
- Full coverage: Zaynab Talha has follow-along on all 114 surahs, so every row of her list has the mark (a note, no cell).
- The RTL cell shows the decisive screen in Arabic: the profile for A and B, the Listen tab for C.

## Out of scope

The player's follow-along view, the timing review in the operations console, a filter "only surahs with follow-along" on the profile, range files with follow-along, the notification of new follow-along (a separate issue), the iPad layouts.
