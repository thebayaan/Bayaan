//! The translations of the RN app since it moved to Quran Foundation: their numeric ids, their
//! markup and their footnotes, brought to what the native apps read.

use std::collections::BTreeMap;

use bayaan_db::user_migrate::RN_QF_SAHEEH_TRANSLATION_ID;

use super::language::english_translation_language_display_name;
use super::markup::decode_html_entities;
use super::{CLEAR_QURAN_ID, SAHEEH_ID};
use crate::catalog_data::AVAILABLE_TRANSLATIONS;

/// `data/translationCrosswalk.ts`: AlQuran.cloud edition id and the Quran Foundation id of the
/// same text. The RN app renames its selection and its downloads by it.
const QF_CROSSWALK: [(&str, &str); 55] = [
    ("am.sadiq", "87"),
    ("az.mammadaliyev", "23"),
    ("az.musayev", "75"),
    ("ba.mehanovic", "25"),
    ("ber.mensur", "236"),
    ("bg.theophanov", "237"),
    ("bs.korkut", "126"),
    ("ce.magomedov", "106"),
    ("cs.hrbek", "26"),
    ("de.aburida", "208"),
    ("de.bubenheim", "27"),
    ("dv.divehi", "86"),
    ("en.hilali", "203"),
    ("en.pickthall", "19"),
    ("en.yusufali", "22"),
    ("es.garcia", "83"),
    ("fr.hamidullah", "31"),
    ("ha.gumi", "32"),
    ("id.indonesian", "134"),
    ("it.piccardo", "153"),
    ("ja.japanese", "35"),
    ("ko.korean", "36"),
    ("ku.asan", "81"),
    ("ml.abdulhameed", "37"),
    ("ml.karakunnu", "80"),
    ("ms.basmeih", "39"),
    ("nl.siregar", "144"),
    ("no.berg", "41"),
    ("pl.bielawskiego", "42"),
    ("ps.abdulwali", "118"),
    ("pt.elhayek", "43"),
    ("ro.grigore", "44"),
    ("ru.abuadel", "79"),
    ("ru.kuliev", "45"),
    ("ru.muntahab", "78"),
    ("sd.amroti", "238"),
    ("so.abduh", "46"),
    ("sq.ahmeti", "89"),
    ("sv.bernstrom", "48"),
    ("sw.barwani", "49"),
    ("ta.tamil", "50"),
    ("tg.ayati", "74"),
    ("th.thai", "51"),
    ("tr.diyanet", "77"),
    ("tr.yazir", "52"),
    ("tt.nugman", "53"),
    ("ug.saleh", "76"),
    ("ur.jalandhry", "234"),
    ("ur.junagarhi", "54"),
    ("ur.maududi", "97"),
    ("uz.sodik", "127"),
    ("zh.jian", "56"),
    ("zh.majian", "56"),
    ("saheeh", RN_QF_SAHEEH_TRANSLATION_ID),
    // `resource_id` in `data/clear-quran-translation.json`.
    ("clear-quran", "131"),
];

/// Whether `id` is a Quran Foundation translation id (a bare number).
pub fn is_qf_translation_id(id: &str) -> bool {
    !id.is_empty() && id.bytes().all(|b| b.is_ascii_digit())
}

/// The edition the native apps show for `selected`, the RN app's chosen translation.
/// `on_device` are the editions imported from the RN app.
///
/// An AlQuran.cloud or bundled id stays. A Quran Foundation id that was downloaded stays too.
/// Saheeh International is the bundled `saheeh`. Any other Quran Foundation id is given the
/// AlQuran.cloud edition of the same text, which the native apps can download.
pub fn native_translation_id(selected: &str, on_device: &[String]) -> String {
    if selected == RN_QF_SAHEEH_TRANSLATION_ID {
        return SAHEEH_ID.to_owned();
    }
    if !is_qf_translation_id(selected) || on_device.iter().any(|id| id == selected) {
        return selected.to_owned();
    }
    let same_text = || {
        QF_CROSSWALK
            .iter()
            .filter(|(_, qf)| *qf == selected)
            .map(|(id, _)| *id)
    };
    same_text()
        .find(|id| *id == CLEAR_QURAN_ID || on_device.iter().any(|d| d == id))
        .or_else(|| {
            same_text().find(|id| AVAILABLE_TRANSLATIONS.iter().any(|e| e.identifier == *id))
        })
        .unwrap_or(selected)
        .to_owned()
}

/// The language code of a saved translation. The RN app stores the English name of the language
/// for what it downloads from Quran Foundation, and the code for older downloads.
pub fn translation_language_code(language: &str) -> String {
    let lower = language.trim().to_ascii_lowercase();
    if lower.len() <= 3 {
        return lower;
    }
    // Names that have no entry in the app's own table (`services/content/contentLanguage.ts`).
    let other = match lower.as_str() {
        "amazigh" => Some("ber"),
        "azeri" => Some("az"),
        "bashkir" => Some("ba"),
        "bulgarian" => Some("bg"),
        "burmese" => Some("my"),
        "chechen" => Some("ce"),
        "divehi" => Some("dv"),
        "farsi" => Some("fa"),
        "pashto" => Some("ps"),
        "sindhi" => Some("sd"),
        "sinhala" | "sinhalese" => Some("si"),
        "tajik" => Some("tg"),
        _ => None,
    };
    other
        .or_else(|| {
            AVAILABLE_TRANSLATIONS
                .iter()
                .map(|e| e.language)
                .find(|code| {
                    english_translation_language_display_name(code).to_lowercase() == lower
                })
        })
        .map_or_else(|| language.trim().to_owned(), str::to_owned)
}

/// The name of the tag that starts `rest` and the length of the whole tag.
fn tag_at(rest: &str) -> Option<(String, usize)> {
    let inner = rest.strip_prefix('<')?;
    let inner = inner.strip_prefix('/').unwrap_or(inner);
    if !inner.starts_with(|c: char| c.is_ascii_alphabetic()) {
        return None;
    }
    let name: String = inner
        .chars()
        .take_while(char::is_ascii_alphanumeric)
        .collect();
    Some((name.to_ascii_lowercase(), rest.find('>')? + 1))
}

/// The value of `foot_note` in an opening tag, quoted or not.
fn footnote_id_of(tag: &str) -> Option<&str> {
    let value = &tag[tag.find("foot_note=")? + "foot_note=".len()..];
    let value = value.trim_start_matches(['"', '\'']);
    let end = value
        .find(|c: char| c == '"' || c == '\'' || c == '>' || c == '/' || c.is_whitespace())
        .unwrap_or(value.len());
    (end > 0).then(|| &value[..end])
}

/// Decodes entities in text that still holds markup: `&lt;` and `&gt;` stay, so that they cannot
/// turn into tags.
fn decode_keeping_angles(text: &str) -> String {
    let guarded = text.replace("&lt;", "\u{1}").replace("&gt;", "\u{2}");
    decode_html_entities(&guarded)
        .replace('\u{1}', "&lt;")
        .replace('\u{2}', "&gt;")
}

/// Quran Foundation translation text (`utils/translationText.ts`) with the markup the native apps
/// read: bare `b`, `i`, `u` and `sup` tags, and `<sup foot_note="ID">` with the id quoted. Other
/// tags, such as the `<a class=f>` around a footnote's number, are left out as in the RN app.
pub fn normalize_qf_translation_markup(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut rest = raw;
    while let Some(start) = rest.find('<') {
        out.push_str(&rest[..start]);
        rest = &rest[start..];
        let Some((name, len)) = tag_at(rest) else {
            out.push('<');
            rest = &rest[1..];
            continue;
        };
        let tag = &rest[..len];
        if matches!(name.as_str(), "b" | "i" | "u" | "sup") {
            if tag.starts_with("</") {
                out.push_str(&format!("</{name}>"));
            } else if let Some(id) = footnote_id_of(tag).filter(|_| name == "sup") {
                out.push_str(&format!("<sup foot_note=\"{id}\">"));
            } else {
                out.push_str(&format!("<{name}>"));
            }
        }
        rest = &rest[len..];
    }
    out.push_str(rest);
    decode_keeping_angles(&out)
}

/// The bodies, out of `bodies`, of the footnotes that `text` refers to, as plain text with a blank
/// line between paragraphs (`getRemoteFootnote` in `utils/translationLookup.ts`).
pub fn footnotes_of_verse(
    text: &str,
    bodies: &BTreeMap<String, String>,
) -> BTreeMap<String, String> {
    let mut out = BTreeMap::new();
    let mut rest = text;
    while let Some(start) = rest.find("<sup") {
        rest = &rest[start..];
        let end = rest.find('>').map_or(rest.len(), |i| i + 1);
        if let Some(id) = footnote_id_of(&rest[..end])
            && let Some(body) = bodies.get(id)
        {
            out.insert(id.to_owned(), footnote_plain_text(body));
        }
        rest = &rest[end..];
    }
    out
}

/// A footnote body, which Quran Foundation gives as HTML, as plain text.
fn footnote_plain_text(html: &str) -> String {
    let mut text = String::with_capacity(html.len());
    let mut rest = html;
    while let Some(start) = rest.find('<') {
        text.push_str(&rest[..start]);
        rest = &rest[start..];
        let Some((name, len)) = tag_at(rest) else {
            text.push('<');
            rest = &rest[1..];
            continue;
        };
        if name == "br" || (rest.starts_with("</") && matches!(name.as_str(), "p" | "h2" | "div")) {
            text.push_str("\n\n");
        }
        rest = &rest[len..];
    }
    text.push_str(rest);
    decode_html_entities(&text)
        .split("\n\n")
        .map(str::trim)
        .filter(|paragraph| !paragraph.is_empty())
        .collect::<Vec<_>>()
        .join("\n\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn qf_markup_keeps_the_footnotes_and_drops_the_rest() {
        assert_eq!(
            normalize_qf_translation_markup(
                "In the name<a class=f><sup foot_note=254011>1</sup></a> of <span class=\"x\">\
                 <i class=\"s\">God</i></span>, &quot;the&quot; Merciful &lt;sic&gt; 3 < 4",
            ),
            "In the name<sup foot_note=\"254011\">1</sup> of <i>God</i>, \"the\" Merciful \
             &lt;sic&gt; 3 < 4"
        );
        // Text without markup is not touched.
        assert_eq!(normalize_qf_translation_markup("الحمد لله"), "الحمد لله");
    }

    #[test]
    fn a_verse_gets_the_bodies_of_its_own_footnotes() {
        let bodies = BTreeMap::from([
            (
                "7".to_owned(),
                "<p>First &amp; more</p><p>Second</p>".to_owned(),
            ),
            ("8".to_owned(), "Another verse's".to_owned()),
        ]);
        let text = "A<sup foot_note=\"7\">1</sup> B<sup foot_note=\"9\">2</sup> C<sup>th</sup>";
        assert_eq!(
            footnotes_of_verse(text, &bodies),
            BTreeMap::from([("7".to_owned(), "First & more\n\nSecond".to_owned())])
        );
    }

    #[test]
    fn a_quran_foundation_selection_becomes_an_edition_the_native_apps_know() {
        let on_device = ["19".to_owned()];
        // The bundled edition, downloaded again under its new id or not yet.
        assert_eq!(native_translation_id("20", &on_device), "saheeh");
        assert_eq!(native_translation_id("19", &on_device), "19");
        assert_eq!(native_translation_id("234", &on_device), "ur.jalandhry");
        assert_eq!(native_translation_id("131", &on_device), "clear-quran");
        // Chosen but not yet renamed in the old app's downloads.
        assert_eq!(
            native_translation_id("56", &["zh.majian".to_owned()]),
            "zh.majian"
        );
        assert_eq!(native_translation_id("99999", &on_device), "99999");
        assert_eq!(native_translation_id("en.pickthall", &[]), "en.pickthall");
        assert_eq!(native_translation_id("clear-quran", &[]), "clear-quran");
    }

    #[test]
    fn every_crosswalk_edition_is_one_the_native_apps_can_show() {
        for (id, qf) in QF_CROSSWALK {
            assert!(is_qf_translation_id(qf), "{qf}");
            assert!(
                [SAHEEH_ID, CLEAR_QURAN_ID].contains(&id)
                    || AVAILABLE_TRANSLATIONS.iter().any(|e| e.identifier == id),
                "{id}"
            );
        }
    }

    #[test]
    fn a_language_name_becomes_its_code() {
        assert_eq!(translation_language_code("English"), "en");
        assert_eq!(translation_language_code("Urdu"), "ur");
        assert_eq!(translation_language_code("Sinhala"), "si");
        assert_eq!(translation_language_code("ur"), "ur");
        assert_eq!(translation_language_code("Klingon"), "Klingon");
    }
}
