# Qariah Arabic review pack (owner item O8), 2026-10-18

This folder holds a draft Arabic translation of the Qariah text that upstream Bayaan does not translate.
Claude drafted it. No native speaker reviewed it, and no review is due before a release (owner decision of 2026-11-25, below).

## Owner decision (2026-11-25): release without a native review

The owner wrote: "Lets just release it. we can take feedback from the field." A native-speaker review is no longer a gate for a beta or a production release with the Arabic UI (TECH_DEBT #308, archived).

- Feedback from users replaces the review. Write each correction in `Reviewer: correction` of the source sheet (the row that the pack names). Then run the generators, as the last item of the Sprint 51 section says.
- The columns `Reviewer: approved? (Y/N)` and `Reviewer: correction` stay. A correction from the field goes there.
- On 2026-11-25 an agent drafted the Arabic of the text that had none (TECH_DEBT #427, archived). Owner: "An agent drafts it in the review sheet and ships it (no review)."
  - Rows 374, 624–629 and 631 of `ui-strings.csv` have the Arabic in `Reviewer: correction`. `Suggested Arabic` still holds the English fallback.
  - Section U rows 642 and 643 give the feminine Arabic of the two upstream masculine strings (`content:onboarding.highlighting.description`, `content:onboarding.carplay.description`).
  - Each of these rows has the `Confidence` value `agent-draft 2026-11-25`. Search for that value to find the agent drafts.
- On 2026-11-25 the app files, the bundled catalog and the live R2 catalog matched the sheets (each generator `--check` passed).

## Sprint 51 pack (TECH_DEBT #308, GitHub #535), 2026-10-25

**Give the reviewer `sprint-51-pack.csv` only.** It holds the Arabic that no reviewer saw, and the #535 question. It has 226 rows in five sections:

| Section | What the reviewer does | Rows |
|---|---|---|
| A | Decide one word: the Arabic for "Qariah" / "Qariahs". The English now says "Qariahs" where it said "Reciters" (owner decision on #535). The draft keeps القارئة / القارئات (glossary rows 1–2). | 1 |
| B | Check Samia Mubarak's Arabic name and bio (`reciter-names.csv` row 68, `reciter-bios.csv` row 63). | 2 |
| C | Check the app text added after the reviewed workbook: `ui-strings.csv` rows 300–374 (Sprints 47–51). Row 374 has no Arabic yet: its Arabic cell holds the English, so write the Arabic in `Reviewer: correction`. | 73 |
| D | Check each native string where the generator placed it (String Catalog keys, the home-screen name, the Android widget picker). | 53 |
| E | Look at each key whose English now says "Qariah(s)", and the Arabic the app shows today. Write a word in the last column only when the Arabic must change. | 97 |

- The pack has one more column than the other sheets: `Reviewer: word for "Qariah(s)"`.
- In section E, `Suggested Arabic` is the Arabic that the app shows today, and `Confidence` says where it comes from (`reviewed`, `not reviewed`, `upstream`).
- Two upstream strings in section E still use the masculine words قرّاء and قرّائك, because Qariah has no override for them: `content:onboarding.highlighting.description` (an onboarding page that Qariah shows) and `content:onboarding.carplay.description`. Since 2026-11-25, `ui-strings.csv` rows 642 and 643 override them with the feminine words (TECH_DEBT #427).
- An agent built the pack with a script that copies each cell from the file that the row names. Nobody typed the Arabic.
- After the review, an agent copies each correction into its source sheet (the row names it), then runs the generators (`scripts/i18n-qariah-from-review.mjs` and `--section=U`, `scripts/native-strings-from-review.mjs`, `scripts/catalog-arabic-names.mjs`). For a name or a bio, it also writes the live catalog with `scripts/catalog-r2-mutate.mjs` (hard-rule #14).

## The files

| File | What it holds | Rows |
|---|---|---|
| `arabic-review-2026-10-18.xlsx` | All sheets in one workbook, plus a "Start here" sheet. Use this file. | 570 |
| `ui-strings.csv` | App text. Sections A–P: Qariah text (183 rows). Section U: upstream strings that Qariah needs in the feminine (72 rows). Section Z: Qariah text that equals an upstream key, no review needed (44 rows). | 299 |
| `native-strings.csv` | Home-screen name, iOS Shortcuts text, widget text that Qariah ships | 30 |
| `reciter-names.csv` | The 67 catalog reciters, with a source URL where one exists (Sprint 47 added row 68) | 68 |
| `reciter-bios.csv` | The bio line on each reciter profile (extra: 62 reciters have a bio; Sprint 47 added row 63) | 63 |
| `countries.csv` | The 27 catalog countries | 27 |
| `rewayat.csv` | Qariah's existing Arabic rewayah map (please check) and the rewayah names in the catalog | 36 |
| `glossary.csv` | The terms that every sheet uses, with upstream Bayaan's Arabic beside them | 49 |

Every CSV is UTF-8 with a BOM, so Excel and Google Sheets show the Arabic correctly.
Every sheet has the same columns: `#`, `Section`, `Key / where it appears (file:line)`, `English`, `Suggested Arabic`, `Notes / alternatives`, `Confidence`, `Reviewer: approved? (Y/N)`, `Reviewer: correction`.

## How to review

1. Read the ten decisions below first. Each one changes many rows.
2. Write `Y` or `N` in the yellow column `Reviewer: approved? (Y/N)`.
3. If you write `N`, write your Arabic in `Reviewer: correction`.
4. Keep every placeholder exactly as it is: `{{count}}`, `{{appName}}`, `{{language}}`, `{{list}}`, `{{email}}`, `{n}`, `{surah}`.
5. Check each line of a plural cell. Arabic needs six count forms: zero, one, two, few (3–10), many (11–99), other (100+). Upstream Bayaan gives only "one" and "other".

## Conventions in this draft

- **A reciter is always feminine.** قارئة, قارئات, القارئة الافتراضية, "تتلو". Upstream uses the masculine (قارئ, قرّاء) in 70 strings; section U overrides all of them except two that must stay masculine (the MP3Quran credit and the labels for a user's own uploads).
- **The user is addressed in the generic masculine**, like upstream (اختر، ابدأ، سجّل). Buttons use a neutral verbal noun where that is natural (تسجيل الدخول، استعادة المفضلة).
- **Terms come from upstream's Arabic** (Bayaan #349, commit `6d0e9807`), so Qariah text reads like the rest of the app. See `glossary.csv`.
- **Brand names stay in Latin script**: Quran Foundation, QuranReflect, Bayaan, Elgo. "Qariah" becomes قارئة.
- Quranic text and Arabic surah names are not translated.

## Owner decision (2026-10-18)

The owner accepts this draft **as is** as the Arabic baseline for Pass C, including decision 1 (the app name: "قارئة" alone, "تطبيق قارئة" inside a sentence) and decision 9 ("East Turkistan" = "تركستان الشرقية", option A; a decision request went to the content owner, and any change is picked up in a later sprint). A later native-speaker review can change rows; those changes go into a later sprint. O8 no longer blocks the Pass C beta.

## Rows added after the review (Sprint 47)

Sprint 47 Task 6 added rows 300–304 to `ui-strings.csv` (section P). The workbook does not have them.

- Rows 300–302: the list words (`qariah:list.*`), because Hermes has no `Intl.ListFormat`.
- Row 303: "Get started" for the welcome button. Upstream's key says "Get Started" on upstream's own screens.
- Row 304: the welcome headline with its full stop. The Arabic of rows 303 and 304 copies reviewed text (upstream's "لنبدأ" and row 169).

`scripts/i18n-qariah-from-review.mjs` also writes three parts of `i18n/overrides/ar.json` from rules, not from rows: the two renamed upstream keys of rows 228 and 229 (now `sheets:reciterPicker.*`), the Arabic for the English restorations in `i18n/overrides/en.json`, and decision 1 ("تطبيق" before the app name inside a sentence).

Sprint 47 Task 8 added one reciter, Samia Mubarak (slug `samia-mubarak`). She joined the catalog after the pack was drafted.
The workbook does not have her rows, and the owner's reviewer did not check them.

- `reciter-names.csv` row 68: "سامية مبارك", a standard transliteration of an Arabic name.
- `reciter-bios.csv` row 63: "Hafidha, Ijaza, Quran Teacher". The Arabic joins the Arabic that the other bios give each term. "Hafidha" is another spelling of "Hafitha".

Where the catalog sheets go (Sprint 47 Task 8):

- `scripts/catalog-arabic-names.mjs` writes `name_arabic` (from `reciter-names.csv`) and `bio_ar` (from `reciter-bios.csv`) into a catalog file.
- `scripts/i18n-qariah-from-review.mjs` writes `qariah:countries.*` from `countries.csv`, and `qariah:rewayat.*` from the rows of `rewayat.csv` that upstream's Arabic does not cover.

## Two reciter-profile labels, rows 630–631 (2026-11-12)

`ui-strings.csv` rows 630 and 631 (section P, after row 372) are the screen-reader labels of the two toggles in the sort row of a reciter profile. The UX critique of 2026-11-11 found that they had no label.

- Row 630, "Loved only": the Arabic joins two upstream strings, as row 373 does. Nobody reviewed it.
- Row 631, "Grid view": no upstream or Qariah string has the word "grid", so the Arabic cell holds the English, as row 374 does. On 2026-11-25 an agent wrote the Arabic in `Reviewer: correction` (`agent-draft 2026-11-25`, TECH_DEBT #427).

## The changelog, section Q (2026-11-08)

Owner request (2026-11-08): Settings › What's New shows the changelog in Arabic. `ui-strings.csv` rows 396–623, 632 and 633 (section Q, 230 rows; row 623, added 2026-11-08 with PR #790, sits after row 413; rows 632 and 633, added 2026-11-12 for issue #887, sit after rows 407 and 623) hold every string of `data/changelog.json` that the screen shows: the entry title, each highlight title and text, and each line of New Features, Improvements and Bug Fixes, for all 7 entries (3.2.5 to 1.3). The Technical lines are not on the screen and have no rows.

- An agent drafted the Arabic. Nobody reviewed it: every row says `not reviewed`. The owner or the operations team reviews it.
- The key is `qariah:changelog.<version>.<field>`, for example `qariah:changelog.v3_2_5.fixes.0` (3.2.5, Bug Fixes, line 1). The second line of the key cell names the entry and the line.
- 28 rows copy existing Arabic with the same English: 12 rows copy the 3.2.3 and 3.2.5 update pages (rows 330–332, 375–376 and 392–394), and 16 rows copy upstream's onboarding pages (the 2.0 and 2.1 highlights). The notes name the source. Rows 392–394 are not reviewed either.
- Entries 2.2, 2.1, 2.0 and 1.3 are Bayaan's own releases, from before the Qariah fork. "Bayaan" stays in Latin script. The draft keeps the feminine for a reciter; two rows (2.0) note the masculine as an alternative, because Bayaan's catalog then had mostly men.
- The app shows a row's Arabic only while the row's English is the text of `data/changelog.json`. A changed or a new changelog line shows in English until it has a row, and `i18n/__tests__/qariahChangelog.test.ts` fails until then. A new release entry therefore needs its section Q rows, then `node scripts/i18n-qariah-from-review.mjs`.

## The follow-along notice, rows 624–629 (2026-11-11, #845)

`ui-strings.csv` rows 624–629 (section P, after row 623) hold the text of the new notice "a surah gets follow-along": the switch and its description in Settings › Notifications, the notice title, the text for one surah, the summary for 2 or more surahs (plural), and the Android channel name.

- Each `Suggested Arabic` cell holds the English as a fallback, as row 374 does. The generator does not take an empty cell: a value with a placeholder must keep the placeholder. On 2026-11-25 an agent wrote the Arabic in `Reviewer: correction` (`agent-draft 2026-11-25`, TECH_DEBT #427). The Arabic uses upstream's term for follow along, "المتابعة مع التلاوة" (`common:keyboard.followAlong`).
- Row 628 is plural. Give all six forms (zero to other); the summary shows for 2 or more surahs, so zero and one never show.

## The ten decisions to confirm first

1. **The app name in Arabic.** The draft uses "قارئة" alone in brand places (sidebar, home screen) and "تطبيق قارئة" inside a sentence. Reason: "مرحبًا بك في قارئة" can read as "welcome to a female reciter". Alternative: keep the Latin "Qariah" everywhere, as upstream keeps "Bayaan".
2. **The tagline "Hear the Qurʾan in her voice".** Draft: "القرآن بصوتها" (neutral). Alternatives: "استمع إلى القرآن بصوتها" (masculine "you"), "استمعي إلى القرآن بصوتها" (feminine "you"). The same choice applies to the whole app: confirm the generic masculine "you".
3. **"Paradise Reciters" (religious).** Draft: "قارئات راحلات رحمهنّ الله". A literal "قارئات الجنة" states that named women are in Paradise. Muslim etiquette does not say that about a named person.
4. **"Honored Reciters".** Draft: "قارئات مكرَّمات". The row lists five reciters who are blind or have Down syndrome. Alternative: "قارئات من أصحاب الهمم" (the respectful term, but it names the reason).
5. **"Reflection" (a note that the user publishes to QuranReflect).** Draft: "تدبّر" / "التدبّرات", to match upstream "تدبّرات المجتمع". Alternatives: "خواطر", "تأمّلات".
6. **Translation reciters (religious).** Three catalog "rewayat" are translations. Draft: "ترجمة معاني القرآن بالإنجليزية", because the Quran itself is not translated; only its meanings are. Shorter alternative: "الترجمة الإنجليزية".
7. **The feminine overrides of upstream text (section U, 72 rows).** Approve the approach once, then check the rows quickly. Pass C needs an Arabic override bundle that loads after upstream's resources.
8. **"The original Qariah app" (version 1).** Draft: "تطبيق قارئة السابق" (the previous app). A literal "الأصلي" can suggest that the new app is not genuine.
9. **"East Turkistan" (political).** Draft: "تركستان الشرقية", the usual term in Arabic Muslim media. A neutral alternative is "شينجيانغ (الصين)". This is an owner decision, as it was for the English.
10. **Names of deceased reciters.** Draft: the Arabic name, then "رحمها الله", then the decade in words, for example "منيرة عبده رحمها الله (عشرينيات القرن العشرين)". The short form is "(~1920م)". It is better to move the decade out of the name field.

## Reciter names with low confidence (20 rows)

These names are phonetic guesses or have an unclear origin. Ask the reciter, her academy or her channel when possible.

| # | English | Draft Arabic | Doubt |
|---|---|---|---|
| 2 | Zeina Chewaf | زينة الشواف | Surname form; "Zeina" can be زينب |
| 3 | Assiatou Jallow | آسية جالو | West African name; phonetic |
| 9 | A'tii Qah Suhaimi | عتيقة سهيمي | The English is probably a typo for "A'tiiqah"; surname form |
| 10 | Sa'adah bint Mufadil | سعادة بنت مفضل | "Mufadil" can be مفضّل or مفاضل |
| 14 | Hajar Hniti | هاجر الحنيطي | Surname form unclear |
| 17 | Soumia Almir | سمية المير | "Almir" can be المير or الأمير |
| 22 | Khadija Azdad | خديجة أزداد | Amazigh surname |
| 25 | Somaya Ait Iguize | سمية آيت إكيز | Amazigh surname |
| 27 | Chaymae Belhadri | شيماء بلحضري | Surname form unclear |
| 32 | Chaima Belmerabta | شيماء بلمرابطة | Surname form unclear |
| 34 | Fatima Ezzahrae Zabouga | فاطمة الزهراء زبوقة | "g" can be ق, ك or ڭ |
| 40 | Rogayah Sulang | رقية سولونغ | Probably Rogayah Sulong; the English may be a typo |
| 41 | Rahmas Abdullah | رحمس عبد الله | "Rahmas" has no standard Arabic form |
| 47 | Nor Azrah Ayub | نور عزرة أيوب | Origin of "Azrah" unclear |
| 49 | Sabaha Salik | صباحة سالك | Filipino name; phonetic |
| 54 | Zainab Tanimu Zailani | زينب تانيمو زيلاني | Hausa; alternative زينب تميم الجيلاني |
| 63 | Safa Ghoulem | صفاء غلام | Surname can be غلام, قلام or غولام |
| 64 | Maryam from Elgo Academy | مريم من أكاديمية Elgo | Not a full name |
| 66 | Hayrunnisa Yengilmes | خير النساء ينغيلمس | Uyghur surname; phonetic |
| 67 | Elizaveta Mikhailovna Skulskaia | إليزافيتا ميخائيلوفنا سكولسكايا | Russian; short form إليزافيتا سكولسكايا |

Twelve names have a published Arabic spelling about the same woman (the source URL is in the notes). Thirty-five are standard transliterations of Arabic names.

## Other low-confidence or open rows

- `ui-strings.csv`: "Honored Reciters" and "Paradise Reciters" (decisions 3 and 4).
- `rewayat.csv`: the catalog rewayah "Al-Kisa'i" (Saima Yaqoob) names the imam, not the rawi. It is الدوري عن الكسائي or أبو الحارث عن الكسائي. Check the recording.
- `native-strings.csv`: Android battery text must match the Arabic system labels («استخدام البطارية», «غير مقيَّد»). Check them on an Arabic Android phone.

## Not in this pack

- `data/changelog.json` (What's New) was here until 2026-11-08. It is now section Q of `ui-strings.csv` (below).
- CarPlay and Android Auto text (about 40 strings in `services/car/` and `modules/bayaan-car/`). It is upstream text with no upstream Arabic yet. Ask upstream to localize it, then override the reciter forms.
- `data/reciters-fallback.json`. It holds 224 Bayaan reciters and none of the 67 Qariah reciters. Qariah uses `assets/data/catalog.json` instead.
- Developer-only text: logs, Sentry messages, analytics names, test IDs, and the hidden "synthetic crash" alert.
