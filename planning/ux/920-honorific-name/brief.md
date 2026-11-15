# Keep the honorific whole on a card

Source: #920 (TECH_DEBT #402). Settled: the owner chose D2 A on 2026-11-13: keep the honorific whole on the name line, and cut only the Latin part. The owner said "please do" for this UX run on 2026-11-14.

## The decision the owner makes

Where does the era note of a name ("(~2010s)") go on a card? A: the card does not show it. B: it moves to the card's caption line, after the rewayah.

Both options keep the honorific "رحمها الله" whole on the name line and cut only the name before it. The name line is the same in A and B. The era note cannot stay on the name line: on a 120 pt card the honorific and the era note together take 98 of the 110 pt line, so the card shows only "…" for the name (measured in Manrope SemiBold 11.66 pt at the Galaxy A10s width).

## Screens

- Listen, the last two rows, "Honored Qariahs" and "Paradise Qariahs": `components/RecitersView.tsx` with `components/browse/BrowseReciterCard.tsx` (120 × 140). This is the decisive screen: every Paradise card has an honorific, and only this card has a caption line.
- Listen, "Continue Listening": `components/cards/RecentReciterCard.tsx` with `components/cards/recentCardStyles.ts` (120 wide). The defect was first seen here. It has no qariah caption line, so A and B look the same here (the extra cell `screen=recent`).
- Other cards that use `getReciterDisplayName` on one line get the same name line: `components/hero/ContinueListeningHero.tsx`, `components/cards/RecitationCard.tsx`, `components/cards/CircularReciterCard.tsx`. The mocks do not draw them.

## Content

- Names with an honorific (catalog `name`, `name_arabic`): "Wadouda AlManialawia رحمها الله (~1920s)" (40 characters, the longest) / "ودودة المنيلاوية رحمها الله (عشرينيات القرن العشرين)"; "Anwar Mansour رحمها الله (~2010s)" / "أنوار منصور رحمها الله (العقد الثاني من القرن الحادي والعشرين)"; "Zahiyya Sharkas رحمها الله (~2010s)" (4 rewayat) / "زاهية شركس رحمها الله (العقد الثاني من القرن الحادي والعشرين)".
- Names with no honorific: "Ruwaida Shabaan Khamis" / "رويدة شعبان خميس"; "Bara'a Mahfouz" / "براءة محفوظ"; "Sondos Abu Jaish" / "سندس أبو جيش"; "Zaynab Talha" / "زينب طلحة"; "Hajjah Maria Ulfah" / "الحاجّة ماريا أولفا"; "Maryam from Elgo Academy" / "مريم من أكاديمية Elgo".
- Surahs (`data/surahData.json`): Yusuf / يوسف, Luqman / لقمان, Al-Fath / الفتح, Ya-Sin / يس.
- Strings that exist: "Continue Listening" / "متابعة الاستماع", "Clear" / "مسح", "Full Quran" / "القرآن كاملًا", "Honored Qariahs" / "قارئات مكرَّمات", "Paradise Qariahs" / "قارئات راحلات رحمهنّ الله", "Hafs" / "حفص", "4 rewayat available" / "٤ روايات متاحة", "START LISTENING", "Browse by", "Qariahs", "Surahs", "Shuffle" and their Arabic lines, the tab labels.
- New strings: none in A. B adds no translated string: the caption joins the rewayah label and the catalog's era note with " · ".

## States

- Default: a name with an honorific, and a name with none.
- Long name: the 40-character "Wadouda AlManialawia رحمها الله (~1920s)" and the 55-character Arabic "ودودة المنيلاوية رحمها الله (عشرينيات القرن العشرين)".
- Empty, error and loading: not changed by this decision; the rows hide while empty.

## Out of scope

- Every part of each screen other than the qariah name line and (in B) the card caption. The rest is the shipped app, drawn as context: the "Browse by" card, the section headers, the "Clear" button, the floating player, the mini player and the tab bar.
- The reciter profile header, the player and the list rows: they have room for the full name.
- The catalog text itself: the honorific and the era note stay as the catalog has them (design rule V7).
