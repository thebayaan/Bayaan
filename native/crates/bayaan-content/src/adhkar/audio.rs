//! Audio filename resolution with super-category overrides, and the bundled
//! audio audit.

use std::collections::HashSet;

use super::*;

impl AdhkarEngine {
    /// Resolves audio filename & remote fallback URL for `dhikr_id`, applying
    /// `super_category_id` audio overrides (e.g. `evening-adhkar` -> `adhkar_evening_75.mp3`).
    pub fn resolve_audio(
        &self,
        dhikr_id: &str,
        super_category_id: Option<&str>,
    ) -> Option<AdhkarAudioRef> {
        let entry = self.dhikr(dhikr_id)?;
        let overridden_file = super_category_id
            .and_then(|sid| self.super_category(sid))
            .and_then(|sc| sc.audio_overrides.get(dhikr_id))
            .cloned();
        Some(AdhkarAudioRef {
            dhikr_id: entry.id.clone(),
            audio_file: overridden_file.or_else(|| entry.audio_file.clone()),
            remote_url: entry.audio_url.clone(),
        })
    }

    /// Resolves full audio metadata including whether an override was applied and whether
    /// the resulting filename exists in the 425-file bundled MP3 catalog.
    pub fn resolve_audio_detailed(
        &self,
        dhikr_id: &str,
        super_category_id: Option<&str>,
    ) -> Option<ResolvedAdhkarAudio> {
        let entry = self.dhikr(dhikr_id)?;
        let overridden_file = super_category_id
            .and_then(|sid| self.super_category(sid))
            .and_then(|sc| sc.audio_overrides.get(dhikr_id))
            .cloned();
        let is_override = overridden_file.is_some();
        let resolved_file = overridden_file.or_else(|| entry.audio_file.clone());
        let is_bundled = resolved_file
            .as_deref()
            .is_some_and(has_bundled_adhkar_audio);
        let is_evening_file = resolved_file
            .as_deref()
            .is_some_and(|f| BUNDLED_EVENING_AUDIO_FILES.contains(&f));
        Some(ResolvedAdhkarAudio {
            dhikr_id: entry.id.clone(),
            super_category_id: super_category_id.map(str::to_owned),
            audio_file: resolved_file,
            default_audio_file: entry.audio_file.clone(),
            remote_url: entry.audio_url.clone(),
            is_override,
            is_bundled,
            is_evening_file,
        })
    }

    /// Audits the loaded catalog against all 425 bundled MP3 files (406 regular + 19 evening).
    pub fn audit_bundled_audio(&self) -> AdhkarAudioAudit {
        let mut referenced: HashSet<String> = HashSet::new();
        let mut missing_audio_file: Vec<String> = Vec::new();
        let mut unbundled_referenced: Vec<String> = Vec::new();
        let mut evening_variant_row_mp3s: usize = 0;

        for entry in &self.adhkar {
            match entry.audio_file.as_deref().filter(|s| !s.trim().is_empty()) {
                Some(file) => {
                    if BUNDLED_EVENING_AUDIO_FILES.contains(&file) {
                        evening_variant_row_mp3s = evening_variant_row_mp3s.saturating_add(1);
                    }
                    if !has_bundled_adhkar_audio(file) {
                        unbundled_referenced.push(file.to_owned());
                    }
                    referenced.insert(file.to_owned());
                }
                None => missing_audio_file.push(entry.id.clone()),
            }
        }

        let mut active_evening_overrides: usize = 0;
        for sc in &self.super_categories {
            for (dhikr_id, file) in &sc.audio_overrides {
                if self.dhikr_index.contains_key(dhikr_id.as_str()) {
                    if sc.id == "evening-adhkar" {
                        active_evening_overrides = active_evening_overrides.saturating_add(1);
                    }
                    if !has_bundled_adhkar_audio(file) {
                        unbundled_referenced.push(file.clone());
                    }
                    referenced.insert(file.clone());
                }
            }
        }

        let mut unreferenced_bundled: Vec<String> = all_bundled_adhkar_audio_files()
            .into_iter()
            .filter(|f| !referenced.contains(f))
            .collect();
        unbundled_referenced.sort();
        unbundled_referenced.dedup();
        unreferenced_bundled.sort();

        AdhkarAudioAudit {
            total_bundled_mp3s: BUNDLED_ADHKAR_AUDIO_COUNT,
            regular_mp3s: BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT,
            evening_mp3s: BUNDLED_ADHKAR_EVENING_AUDIO_COUNT,
            active_evening_overrides,
            evening_variant_row_mp3s,
            referenced_unique_mp3s: referenced.len(),
            dhikr_with_missing_audio_file: missing_audio_file,
            unbundled_referenced_files: unbundled_referenced,
            unreferenced_bundled_files: unreferenced_bundled,
        }
    }
}
