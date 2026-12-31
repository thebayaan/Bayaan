// @ai-generated
//! Characters a line font lacks: never drawn as glyph 0, always handed over as fallback glyphs.

use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::path::PathBuf;
use std::sync::Arc;

use bayaan_models::{MushafScript, RewayahId};
use bayaan_mushaf::{
    FontRegistry, MushafFont, MushafFontRole, MushafReader, PageMetrics, ShapedLine, ShapedPage,
    ShapedWordRun, digital_khatt_metrics, shape_page_with_role_and_basmala,
};

const VIEWPORT: (f32, f32) = (390.0, 844.0);
const SMALL_WAW: char = '\u{06E5}';
const QAF_LAM_WAQF: char = '\u{06D7}';

const REWAYAT: [RewayahId; 8] = [
    RewayahId::Hafs,
    RewayahId::Shubah,
    RewayahId::Bazzi,
    RewayahId::Qunbul,
    RewayahId::Warsh,
    RewayahId::Qalun,
    RewayahId::Duri,
    RewayahId::Susi,
];

/// A font size at which every line overflows and is scaled down: all of the text is shaped
/// without the many trial widths of kashida justification, which keeps the scans short.
fn oversized_metrics() -> PageMetrics {
    PageMetrics {
        font_size: 36.0,
        ..PageMetrics::for_viewport(VIEWPORT.0, VIEWPORT.1)
    }
}

struct Assets {
    reader: MushafReader,
    fonts: FontRegistry,
}

fn assets() -> Option<Assets> {
    let dir = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../assets-linked/mushaf");
    if !dir.is_dir() {
        return None;
    }
    let mut fonts = FontRegistry::new();
    fonts.load_from_assets_dir(&dir);
    Some(Assets {
        reader: MushafReader::open_assets_dir(&dir).expect("open mushaf reader"),
        fonts,
    })
}

fn shape(
    reader: &MushafReader,
    fonts: &FontRegistry,
    script: MushafScript,
    rewayah: RewayahId,
    page: u16,
    metrics: &PageMetrics,
) -> ShapedPage {
    let layout = reader
        .load_page(script, rewayah, page)
        .expect("load mushaf page");
    let basmala = reader.rewayah_basmala(rewayah);
    shape_page_with_role_and_basmala(
        &layout,
        fonts,
        MushafFontRole::for_script_and_rewayah(script, rewayah),
        Some(&basmala),
        VIEWPORT.0,
        VIEWPORT.1,
        metrics,
    )
    .expect("shape mushaf page")
}

fn indopak_page(assets: &Assets, fonts: &FontRegistry, page: u16) -> ShapedPage {
    shape(
        &assets.reader,
        fonts,
        MushafScript::IndoPak,
        RewayahId::Hafs,
        page,
        &digital_khatt_metrics(VIEWPORT.0, VIEWPORT.1),
    )
}

/// Asserts that `page` holds no glyph 0 and one fallback glyph per character `font` lacks.
/// Returns those characters.
fn assert_no_missing_glyph(
    page: &ShapedPage,
    font: &MushafFont,
    lacks: &mut HashMap<char, bool>,
    context: &str,
) -> Vec<char> {
    let mut missing = Vec::new();
    for line in &page.lines {
        let at = format!("{context} p.{} l.{}", page.page_number, line.line_number);
        assert!(line.glyphs.iter().all(|g| g.glyph_id != 0), "{at}: glyphs");
        assert!(
            line.words
                .iter()
                .flat_map(|w| &w.glyphs)
                .all(|g| g.glyph_id != 0),
            "{at}: word glyphs"
        );
        assert!(
            line.fallback_glyphs.iter().all(|g| g.glyph_id != 0),
            "{at}: fallback glyphs"
        );
        assert_eq!(
            line.fallback_font_family.is_some(),
            !line.fallback_glyphs.is_empty(),
            "{at}: fallback family"
        );

        let expected: Vec<(u32, char)> = line
            .text
            .chars()
            .enumerate()
            .filter(|&(_, ch)| *lacks.entry(ch).or_insert_with(|| !font.has_glyph(ch)))
            .map(|(idx, ch)| (idx as u32, ch))
            .collect();
        let mut clusters: Vec<u32> = line.fallback_glyphs.iter().map(|g| g.cluster).collect();
        clusters.sort_unstable();
        assert_eq!(
            clusters,
            expected.iter().map(|&(idx, _)| idx).collect::<Vec<_>>(),
            "{at}: one fallback glyph per missing character in '{}'",
            line.text
        );
        missing.extend(expected.into_iter().map(|(_, ch)| ch));
    }
    missing
}

#[test]
fn indopak_never_draws_glyph_zero_on_any_page() {
    let Some(assets) = assets() else { return };
    let font = assets
        .fonts
        .get(MushafFontRole::IndoPak)
        .expect("IndoPak font");
    let mut lacks = HashMap::new();
    let mut counts: BTreeMap<char, usize> = BTreeMap::new();
    let oversized = oversized_metrics();
    // Every character of every page, then a sample of the pages shaped.
    for page_number in 1..=604 {
        let layout = assets
            .reader
            .load_page(MushafScript::IndoPak, RewayahId::Hafs, page_number)
            .expect("load mushaf page");
        for ch in layout
            .lines
            .iter()
            .flat_map(|l| &l.words)
            .flat_map(|w| w.text.chars())
        {
            if *lacks.entry(ch).or_insert_with(|| !font.has_glyph(ch)) {
                *counts.entry(ch).or_default() += 1;
            }
        }
        if page_number % 13 == 3 {
            let page = shape(
                &assets.reader,
                &assets.fonts,
                MushafScript::IndoPak,
                RewayahId::Hafs,
                page_number,
                &oversized,
            );
            assert_no_missing_glyph(&page, font, &mut lacks, "IndoPak");
        }
    }
    // Justified lines, which are shaped word by word, including the pages of the rare marks.
    for page_number in [1, 3, 9, 43, 226, 236, 282, 481, 525, 604] {
        let page = indopak_page(&assets, &assets.fonts, page_number);
        assert_no_missing_glyph(&page, font, &mut lacks, "IndoPak justified");
    }
    assert_eq!(
        counts.keys().copied().collect::<BTreeSet<_>>(),
        BTreeSet::from([
            '\u{065C}', '\u{06D7}', '\u{06E0}', '\u{06E3}', '\u{06E5}', '\u{06E7}', '\u{06EC}',
            '\u{08F3}',
        ])
    );
}

#[test]
fn madani_fonts_have_every_character_of_the_eight_rewayat() {
    let Some(assets) = assets() else { return };
    let metrics = oversized_metrics();
    for script in [MushafScript::Madani1405, MushafScript::Madani1421] {
        for rewayah in REWAYAT {
            let role = MushafFontRole::for_script_and_rewayah(script, rewayah);
            let font = assets.fonts.get(role).expect("Madani font");
            let mut lacks = HashMap::new();

            // The words of every page, without the cost of shaping them all.
            for page_number in 1..=604 {
                let layout = assets
                    .reader
                    .load_page(script, rewayah, page_number)
                    .expect("load mushaf page");
                for ch in layout
                    .lines
                    .iter()
                    .flat_map(|l| &l.words)
                    .flat_map(|w| w.text.chars())
                {
                    let lacking = *lacks.entry(ch).or_insert_with(|| !font.has_glyph(ch));
                    assert!(
                        !lacking,
                        "{role:?} lacks {ch:?} ({rewayah:?} p.{page_number})"
                    );
                }
            }

            for page_number in (1..=604).step_by(151) {
                let page = shape(
                    &assets.reader,
                    &assets.fonts,
                    script,
                    rewayah,
                    page_number,
                    &metrics,
                );
                let context = format!("{role:?} {rewayah:?}");
                let missing = assert_no_missing_glyph(&page, font, &mut lacks, &context);
                assert!(missing.is_empty(), "{context}: {missing:?}");
            }
        }
    }
}

/// The first word with `ch` on `page`, its line, and the character's index in the line.
fn word_with(page: &ShapedPage, ch: char) -> (&ShapedLine, &ShapedWordRun, u32) {
    page.lines
        .iter()
        .find_map(|line| {
            let word = line.words.iter().find(|w| w.text.contains(ch))?;
            let cluster = line.text.chars().position(|c| c == ch)?;
            Some((line, word, cluster as u32))
        })
        .expect("page has a word with the character")
}

/// Checks the fallback glyph of the first `ch` on `page_number` and returns its page.
fn assert_fallback_in_word(assets: &Assets, page_number: u16, ch: char) -> ShapedPage {
    let page = indopak_page(assets, &assets.fonts, page_number);
    let madani = assets
        .fonts
        .get(MushafFontRole::DigitalKhattV2)
        .expect("Madani font");
    let (line, word, cluster) = word_with(&page, ch);
    let glyph = line
        .fallback_glyphs
        .iter()
        .find(|g| g.cluster == cluster)
        .expect("fallback glyph");

    assert_eq!(glyph.word_id, Some(word.word_id));
    assert_eq!(
        line.fallback_font_family.as_deref(),
        Some(madani.metrics().family_name.as_str())
    );
    assert_ne!(line.fallback_font_family, line.font_family);
    let isolated = madani.shape_text_rtl(&ch.to_string(), line.effective_font_size, &[]);
    assert_eq!(glyph.glyph_id, isolated[0].glyph_id);

    let tolerance = line.effective_font_size * 0.05;
    assert!(
        glyph.x >= word.x - tolerance && glyph.x <= word.x + word.width + tolerance,
        "{ch:?} at {} outside its word {}..{}",
        glyph.x,
        word.x,
        word.x + word.width
    );

    // The slot is part of the word's width, and the words and spaces fill the line.
    let advances: f32 = word
        .glyphs
        .iter()
        .chain(
            line.fallback_glyphs
                .iter()
                .filter(|g| g.word_id == Some(word.word_id)),
        )
        .map(|g| g.x_advance)
        .sum();
    assert!((advances - word.width).abs() < 0.01);
    assert!((line.width - line.stretch.desired_width).abs() < 0.5);
    page
}

#[test]
fn small_waw_gets_a_slot_of_its_own_width() {
    let Some(assets) = assets() else { return };
    // 2:17 "حَوْلَهُۥ"
    let page = assert_fallback_in_word(&assets, 4, SMALL_WAW);
    let (line, word, cluster) = word_with(&page, SMALL_WAW);
    let waw = line
        .fallback_glyphs
        .iter()
        .find(|g| g.cluster == cluster)
        .expect("small waw");
    let own_width = assets
        .fonts
        .get(MushafFontRole::DigitalKhattV2)
        .and_then(|f| f.glyph_advance_em(SMALL_WAW))
        .expect("small waw advance")
        * line.effective_font_size;
    assert!((waw.x_advance - own_width).abs() < 0.05);
    assert!(waw.y.abs() < 0.01, "sits on the baseline");
    // The letters of the word start where the slot ends.
    for letter in word.glyphs.iter().filter(|g| g.x_advance > 0.0) {
        assert!(letter.x >= waw.x + waw.x_advance - 0.05);
    }
}

/// The React Native app draws the sign above the end of its word, as a mark without a width and
/// at one height: the word takes no more room than its letters, and the sign stays out of the
/// line above however tall the vowel under it is.
fn assert_sign_over_word(line: &ShapedLine, word: &ShapedWordRun, cluster: u32, at: &str) {
    let sign = line
        .fallback_glyphs
        .iter()
        .find(|g| g.cluster == cluster)
        .expect("waqf sign");
    assert!(sign.x_advance.abs() < 0.01, "{at}: {}", sign.x_advance);
    // The line font's own waqf signs come with a blank slot after the word.
    assert!(
        word.glyphs
            .iter()
            .all(|g| g.cluster != cluster || g.x_advance == 0.0),
        "{at}: a slot was opened for the sign"
    );
    assert!(
        (sign.y + 0.7 * line.effective_font_size).abs() < 0.01,
        "{at}: {}",
        sign.y
    );
}

#[test]
fn waqf_sign_sits_above_the_end_of_its_word() {
    let Some(assets) = assets() else { return };
    // Page 293, first line, 17:105 "نَزَلَۗ".
    let page = assert_fallback_in_word(&assets, 293, QAF_LAM_WAQF);
    let (line, word, cluster) = word_with(&page, QAF_LAM_WAQF);
    assert_eq!((word.verse_key.surah, word.verse_key.ayah), (17, 105));
    assert_sign_over_word(line, word, cluster, "17:105");

    let indopak = assets
        .fonts
        .get(MushafFontRole::IndoPak)
        .expect("IndoPak font");
    let letters: f32 = indopak
        .shape_text_rtl(
            &word.text.replace(QAF_LAM_WAQF, ""),
            line.effective_font_size,
            &[],
        )
        .iter()
        .map(|g| g.x_advance)
        .sum();
    assert!(
        (word.width - letters).abs() < 0.05,
        "the sign widens the word: {} for {letters}",
        word.width
    );

    // Over the last letter, a lam.
    let sign = line
        .fallback_glyphs
        .iter()
        .find(|g| g.cluster == cluster)
        .expect("waqf sign");
    let lam = word
        .glyphs
        .iter()
        .find(|g| g.cluster == cluster - 2)
        .expect("lam");
    assert!(sign.x >= lam.x && sign.x < lam.x + lam.x_advance);
}

#[test]
fn waqf_sign_moves_left_off_a_high_vowel() {
    let Some(assets) = assets() else { return };
    // Where the first sign of a page starts from the origin of its word's last letter, in ems,
    // with the vowel of that letter and with the vowel taken out of the word.
    let start = |page_number: u16, with_vowel: bool| {
        let mut layout = assets
            .reader
            .load_page(MushafScript::IndoPak, RewayahId::Hafs, page_number)
            .expect("load mushaf page");
        let word = layout
            .lines
            .iter_mut()
            .flat_map(|l| &mut l.words)
            .find(|w| w.text.contains(QAF_LAM_WAQF))
            .expect("word with the sign");
        if !with_vowel {
            let sign = word.text.find(QAF_LAM_WAQF).expect("waqf sign");
            let (vowel, _) = word.text[..sign].char_indices().next_back().expect("vowel");
            word.text.remove(vowel);
        }
        let page = shape_page_with_role_and_basmala(
            &layout,
            &assets.fonts,
            MushafFontRole::IndoPak,
            None,
            VIEWPORT.0,
            VIEWPORT.1,
            &oversized_metrics(),
        )
        .expect("shape mushaf page");
        let (line, word, cluster) = word_with(&page, QAF_LAM_WAQF);
        let sign = line
            .fallback_glyphs
            .iter()
            .find(|g| g.cluster == cluster)
            .expect("waqf sign");
        let letter = word
            .glyphs
            .iter()
            .find(|g| g.cluster == cluster - 1 - u32::from(with_vowel))
            .expect("last letter");
        (sign.x - letter.x) / line.effective_font_size
    };
    // 17:105 "نَزَلَۗ", and 2:13 "ٱلسُّفَهَآءُۗ", whose damma sits low on a hamza.
    let lam = start(293, true) - start(293, false);
    assert!((lam + 0.2).abs() < 0.005, "{lam}");
    let hamza = start(3, true) - start(3, false);
    assert!(hamza.abs() < 0.005, "{hamza}");
}

#[test]
fn waqf_sign_takes_no_room_in_any_word() {
    let Some(assets) = assets() else { return };
    let metrics = oversized_metrics();
    let (mut signs, mut pages) = (0, 0);
    for page_number in 1..=604 {
        let mut layout = assets
            .reader
            .load_page(MushafScript::IndoPak, RewayahId::Hafs, page_number)
            .expect("load mushaf page");
        // Only the lines with the sign are shaped, which keeps the scan short.
        layout
            .lines
            .retain(|l| l.words.iter().any(|w| w.text.contains(QAF_LAM_WAQF)));
        if layout.lines.is_empty() {
            continue;
        }
        pages += 1;
        let page = shape_page_with_role_and_basmala(
            &layout,
            &assets.fonts,
            MushafFontRole::IndoPak,
            None,
            VIEWPORT.0,
            VIEWPORT.1,
            &metrics,
        )
        .expect("shape mushaf page");
        for line in &page.lines {
            for (cluster, _) in line
                .text
                .chars()
                .enumerate()
                .filter(|&(_, ch)| ch == QAF_LAM_WAQF)
            {
                let sign = line
                    .fallback_glyphs
                    .iter()
                    .find(|g| g.cluster == cluster as u32)
                    .expect("waqf sign");
                let word = line
                    .words
                    .iter()
                    .find(|w| Some(w.word_id) == sign.word_id)
                    .expect("word of the sign");
                let at = format!("p.{page_number} {}", word.text);
                assert_sign_over_word(line, word, cluster as u32, &at);
                signs += 1;
            }
        }
    }
    assert_eq!((signs, pages), (511, 267));
}

#[test]
fn missing_marks_are_dropped_when_the_madani_font_is_not_loaded() {
    let Some(assets) = assets() else { return };
    let mut fonts = FontRegistry::new();
    let indopak = assets
        .fonts
        .get(MushafFontRole::IndoPak)
        .expect("IndoPak font");
    fonts.insert(MushafFontRole::IndoPak, Arc::clone(indopak));
    for page_number in [3, 4, 100] {
        let page = indopak_page(&assets, &fonts, page_number);
        for line in &page.lines {
            assert!(line.fallback_glyphs.is_empty());
            assert!(line.fallback_font_family.is_none());
            assert!(line.glyphs.iter().all(|g| g.glyph_id != 0));
        }
    }
}
