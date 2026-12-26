//! Share card studio plans for every rewayah.

use bayaan_hifz::share::plan_studio_share_card as core_plan_studio_share_card;
use bayaan_models::{MushafScript, RewayahId, VerseKey};
use bayaan_quran::rewayah_meta;

use crate::engine::{BayaanEngine, read_lock, read_verse_words_with_script_fallback};
use crate::hifz::{FfiStudioShareCardPlan, FfiStudioShareCardRequest};

use super::widgets::trailing_ayah_marker;

#[uniffi::export]
impl BayaanEngine {
    /// Returns the exact Digital Khatt font filename (`DigitalKhattQuranicV1.otf`,
    /// `DigitalKhattIndoPak.otf`, or `DigitalKhattFont.otf`) matching `getDkFontFamily(renderer, rewayah)`.
    #[uniffi::method(default(script = None))]
    pub fn studio_font_filename_for_rewayah(
        &self,
        rewayah: RewayahId,
        script: Option<MushafScript>,
    ) -> String {
        match script {
            Some(MushafScript::Madani1405) => "DigitalKhattQuranicV1.otf".to_owned(),
            Some(MushafScript::IndoPak) if rewayah == RewayahId::Hafs => {
                "DigitalKhattIndoPak.otf".to_owned()
            }
            _ => "DigitalKhattFont.otf".to_owned(),
        }
    }

    /// Plans an authoritative `origin/develop` dynamic-height 1080px 2-theme Share Card Studio
    /// layout, automatically resolving each surah's rewayah-specific Basmallah opening text,
    /// missing rewayah-accurate ayah-end markers (`\u{06DD}` + digits), and non-Hafs rewayah
    /// short label from Rust's Mushaf/Quran metadata when omitted by the caller.
    pub fn plan_studio_share_card_for_rewayah(
        &self,
        rewayah: RewayahId,
        mut request: FfiStudioShareCardRequest,
    ) -> FfiStudioShareCardPlan {
        let meta = rewayah_meta(rewayah);
        if request.rewayah_slug.trim().is_empty() {
            request.rewayah_slug = meta.slug.to_owned();
        }
        if request.rewayah_short_label.is_none() && rewayah != RewayahId::Hafs {
            request.rewayah_short_label = Some(meta.short_name_en.to_owned());
        }
        // Restore the ayah-end marker for callers that passed stripped `get_verse_arabic_text`
        // strings instead of `get_verse_share_text`. Only the rewayah's own marker is used: where
        // it reads a Hafs verse on into the next one, the verse has no end and gets no number.
        let needs_marker = |text: &str| {
            let trimmed = text.trim();
            !trimmed.is_empty() && !ends_with_ayah_marker_or_digits(trimmed)
        };
        if request.verses.iter().any(|v| needs_marker(&v.text)) {
            let _ = self.ensure_mushaf();
            let mushaf_guard = read_lock(&self.mushaf, "mushaf").ok();
            let mushaf_ref = mushaf_guard.as_ref().and_then(|g| g.as_ref());
            for entry in request.verses.iter_mut().filter(|v| needs_marker(&v.text)) {
                let Ok(vk) = VerseKey::parse(&entry.verse_key) else {
                    continue;
                };
                let last_word = mushaf_ref
                    .and_then(|m| read_verse_words_with_script_fallback(m, rewayah, vk).ok())
                    .and_then(|words| {
                        words
                            .into_iter()
                            .rev()
                            .map(|w| w.text)
                            .find(|t| !t.trim().is_empty())
                    });
                let marker = match last_word {
                    Some(word) => trailing_ayah_marker(&word).map(str::to_owned),
                    // Hafs verse keys are their own numbers, so no words are needed.
                    None if rewayah == RewayahId::Hafs => {
                        Some(format!("\u{06DD}{}", to_arabic_indic_digits(vk.ayah)))
                    }
                    None => None,
                };
                if let Some(marker) = marker {
                    entry.text = format!("{} {marker}", entry.text.trim());
                }
            }
        }
        if request.show_basmallah {
            for entry in &mut request.verses {
                if entry.surah_number != 1
                    && entry.surah_number != 9
                    && entry
                        .basmallah_text
                        .as_deref()
                        .is_none_or(|t| t.trim().is_empty())
                    && let Ok(text) =
                        self.get_rewayah_basmala_text(rewayah, Some(entry.surah_number))
                    && !text.trim().is_empty()
                {
                    entry.basmallah_text = Some(text);
                }
            }
        }
        let core_req: bayaan_hifz::share::StudioShareCardRequest = request.into();
        core_plan_studio_share_card(&core_req).into()
    }
}

fn ends_with_ayah_marker_or_digits(text: &str) -> bool {
    text.trim_end()
        .chars()
        .next_back()
        .is_some_and(|ch| ('\u{0660}'..='\u{0669}').contains(&ch) || ch == '\u{06DD}')
}

fn to_arabic_indic_digits(num: u16) -> String {
    num.to_string()
        .chars()
        .map(|c| match c {
            '0'..='9' => char::from_u32(0x0660 + (c as u32 - '0' as u32)).unwrap_or(c),
            _ => c,
        })
        .collect()
}
