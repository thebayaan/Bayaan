//! Starting a session and activating a surah once its timings are known.

use super::{
    MushafAyahTiming, MushafPlaybackConfig, MushafPlaybackController, MushafPlayerEffect,
    MushafVerseEndpoint, SurahTimings, VERSE_TIMING_UNAVAILABLE_ERROR, ayah_count_for_surah,
};
use crate::queue::clamp_playback_speed;
use crate::timing_numbering::{
    CanonicalRewayah, RawAyahTimestamp, RewayahVerseMapService, SurahNumberingInput,
    TimingNumbering, TimingNumberingMode, TimingNumberingService, TimingSetClass,
    decide_surah_numbering,
};
use bayaan_content::build_surah_audio_url;
use bayaan_models::VerseKey;

impl MushafPlaybackController {
    /// Starts a new playback session, consulting `local_lookup(rewayat_id, surah)` before
    /// falling back to CDN [`MushafPlayerEffect::FetchTimestamps`].
    pub fn start_with_lookup<F>(
        &mut self,
        config: MushafPlaybackConfig,
        mut local_lookup: F,
    ) -> Vec<MushafPlayerEffect>
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        let surah = config.surah.clamp(1, 114);
        let preloaded = local_lookup(&config.rewayat_id, surah);
        self.start(config, preloaded)
    }

    /// Starts a new playback session. If `preloaded_timestamps` is non-empty, emits
    /// `LoadSurahAudio` immediately; otherwise emits `FetchTimestamps` so the host
    /// downloads CDN timings and calls [`Self::provide_timestamps`].
    pub fn start(
        &mut self,
        config: MushafPlaybackConfig,
        preloaded_timestamps: Option<SurahTimings>,
    ) -> Vec<MushafPlayerEffect> {
        let surah = config.surah.clamp(1, 114);
        let max_ayah = ayah_count_for_surah(surah);
        let start_ayah = config.start_ayah.clamp(1, max_ayah);

        let outgoing_audible = self.begin_surah_load();
        self.active = true;
        self.paused = false;
        self.buffering = false;
        self.pending_target_last_entry = false;
        self.starting = true;
        self.rewayat_id = config.rewayat_id;
        self.reciter_id = config.reciter_id.and_then(|id| {
            let trimmed = id.trim();
            if trimmed.is_empty() {
                None
            } else {
                Some(trimmed.to_owned())
            }
        });
        self.reciter_name = config.reciter_name;
        self.reciter_rewayah = config
            .reciter_rewayah_name
            .as_deref()
            .and_then(CanonicalRewayah::resolve_from_name);
        self.mushaf_rewayah = config.mushaf_rewayah;
        self.server_url = config.server_url;
        self.current_surah = surah;
        self.current_ayah = start_ayah;
        self.pending_target_ayah = start_ayah;
        (self.range_start, self.range_end) = match &config.range_units {
            Some(units) => (
                Some(MushafVerseEndpoint {
                    surah: units.first.surah,
                    ayah: units.first.hafs_first_ayah,
                }),
                Some(MushafVerseEndpoint {
                    surah: units.last.surah,
                    ayah: units.last.hafs_last_ayah,
                }),
            ),
            None => (config.range_start, config.range_end),
        };
        self.start_unit = config.start_unit;
        self.range_units = config.range_units;
        self.verse_repeat_count = config.verse_repeat;
        self.range_repeat_count = config.range_repeat;
        self.verse_play_count = 1;
        self.range_play_count = 1;
        self.rate = self
            .idle_rate
            .take()
            .unwrap_or_else(|| clamp_playback_speed(config.rate));
        self.duration_ms = 0;
        self.position_ms = 0;
        self.timestamps.clear();
        self.pending_vote_timings = None;
        self.numbering = None;
        self.numbering_mode = TimingNumberingMode::Hafs;
        self.ignored_start_verse_key = None;
        self.in_basmala_intro = false;
        self.clear_seek_settle();

        let mut effects = vec![MushafPlayerEffect::EmitState {
            playback_state: "loading".to_owned(),
            surah,
            ayah: start_ayah,
        }];

        if let Some(ts) = preloaded_timestamps
            && !ts.is_empty()
        {
            effects.extend(self.activate_surah_with_timings(surah, start_ayah, ts));
        } else {
            effects.push(self.fetch_current_surah_timestamps());
        }
        self.pause_outgoing_if_waiting(outgoing_audible, &mut effects);
        effects
    }

    /// Feeds fetched/loaded timestamps for `(rewayat_id, surah)` into the active session.
    pub fn provide_timestamps(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        timings: Vec<MushafAyahTiming>,
    ) -> Vec<MushafPlayerEffect> {
        if !self.active || self.rewayat_id != rewayat_id || self.current_surah != surah {
            return Vec::new();
        }
        self.activate_surah_with_timings(surah, self.pending_target_ayah, timings)
    }

    pub(super) fn activate_surah_with_timings(
        &mut self,
        surah: u16,
        target_ayah: u16,
        mut timings: Vec<MushafAyahTiming>,
    ) -> Vec<MushafPlayerEffect> {
        timings.sort_by_key(|t| (t.start_ms, t.ayah));
        let target_last_entry = self.pending_target_last_entry;
        self.pending_target_last_entry = false;
        self.pending_vote_timings = None;

        // Build per-surah TimingNumbering passing `self.reciter_rewayah` directly (an unresolvable
        // rewayah is unknown `None`, NEVER coerced to Hafs, matching `timestampNumbering.ts:115`).
        let raw_entries: Vec<RawAyahTimestamp> = timings
            .iter()
            .map(|t| RawAyahTimestamp {
                surah_number: surah,
                ayah_number: t.ayah,
                timestamp_from_ms: t.start_ms,
                timestamp_to_ms: t.end_ms,
                duration_ms: t.end_ms.saturating_sub(t.start_ms),
            })
            .collect();
        let verse_map = RewayahVerseMapService::new();
        let set_class = self
            .timing_set_class
            .as_ref()
            .filter(|(id, _)| id == &self.rewayat_id)
            .map(|(_, cls)| *cls);
        let decision = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: self.reciter_rewayah,
                surah,
                entries: &raw_entries,
                set_class,
            },
            &verse_map,
        );

        // If this surah has ambiguous equal counts and no set-level verdict yet, request
        // discriminating sample surahs (respecting catalog `has_surah` for partial reciters)
        // before committing numbering mode or refusing repeat.
        let decision = if decision.needs_set_class
            && let Some(rw) = self.reciter_rewayah
        {
            let svc = TimingNumberingService::with_verse_map(verse_map);
            let surahs = svc.discriminating_sample_surahs(rw, |s| self.has_catalog_surah(s));
            if !surahs.is_empty() {
                let cdn_urls: Vec<String> = surahs
                    .iter()
                    .map(|&s| {
                        format!(
                            "https://cdn.thebayaan.com/timestamps/{}/{s:03}.json?v=2",
                            self.rewayat_id
                        )
                    })
                    .collect();
                self.pending_vote_timings = Some((surah, target_ayah, target_last_entry, timings));
                return vec![MushafPlayerEffect::FetchTimingVoteSamples {
                    rewayat_id: self.rewayat_id.clone(),
                    surahs,
                    cdn_urls,
                }];
            }
            // Partial reciter has zero discriminating surahs in its catalog -> finalize cleanly as Unknown.
            let vm = RewayahVerseMapService::new();
            decide_surah_numbering(
                SurahNumberingInput {
                    reciter_rewayah: self.reciter_rewayah,
                    surah,
                    entries: &raw_entries,
                    set_class: Some(TimingSetClass::Unknown),
                },
                &vm,
            )
        } else {
            decision
        };
        let verse_map = RewayahVerseMapService::new();

        let numbering = TimingNumbering::create(
            surah,
            decision.mode,
            self.reciter_rewayah,
            decision.reason,
            &raw_entries,
            &verse_map,
        );

        // Enforce `mushafPlayerStore.ts`: refuse to start a verse/range repeat on an untracked surah.
        if std::mem::take(&mut self.starting)
            && numbering.mode() == TimingNumberingMode::Disabled
            && (self.verse_repeat_count != 1 || self.range_repeat_count != 1)
        {
            let mut fx = self.stop();
            fx.push(MushafPlayerEffect::EmitError {
                message: VERSE_TIMING_UNAVAILABLE_ERROR.to_owned(),
            });
            return fx;
        }

        self.numbering_mode = numbering.mode();
        self.timestamps = timings;
        self.current_surah = surah;
        self.in_basmala_intro = false;
        self.buffering = false;
        self.duration_ms = self.timestamps.last().map(|t| t.end_ms).unwrap_or(0);
        // The start, and a return to the start of the range, go to the verse unit itself.
        let start_unit = self.start_unit.take();
        let unit = start_unit
            .as_ref()
            .or(self.range_units.as_ref().map(|r| &r.first))
            .filter(|u| u.surah == surah && u.hafs_first_ayah == target_ayah);

        // A unit that is verse 1 of its own count skips no verse, though it can start at Hafs 2.
        self.ignored_start_verse_key = if numbering.mode() == TimingNumberingMode::Disabled
            && target_ayah > 1
            && unit.is_none_or(|u| u.ayah != 1)
        {
            Some(format!("{surah}:{target_ayah}"))
        } else {
            None
        };

        let displayed = CanonicalRewayah::from_rewayah_id(self.mushaf_rewayah);
        let resolved_entry_ayah = match numbering.mode() {
            TimingNumberingMode::Riwayah => {
                if target_last_entry && numbering.numbers_verses_of(displayed) {
                    numbering.max_entry_ayah().max(1)
                } else {
                    unit.and_then(|u| numbering.start_entry_for_unit(u))
                        .or_else(|| numbering.start_entry_for_hafs_ayah(target_ayah))
                        .map(|e| e.ayah_number)
                        .unwrap_or(1)
                }
            }
            TimingNumberingMode::Hafs => target_ayah,
            TimingNumberingMode::Disabled => 0,
        };
        self.current_ayah = resolved_entry_ayah;
        self.numbering = Some(numbering);

        if self.server_url.trim_end_matches('/').is_empty() {
            self.active = false;
            return vec![
                MushafPlayerEffect::EmitError {
                    message: "Invalid audio server URL".to_owned(),
                },
                MushafPlayerEffect::EmitState {
                    playback_state: "idle".to_owned(),
                    surah: 0,
                    ayah: 0,
                },
            ];
        }

        let url = build_surah_audio_url(&self.server_url, &self.rewayat_id, surah);
        // Verse 1 too starts at its own entry, after any isti'adha / basmala intro.
        let seek_ms = if self.numbering_mode == TimingNumberingMode::Disabled {
            0
        } else {
            self.timing_for_ayah(resolved_entry_ayah)
                .map(|t| t.start_ms)
                .unwrap_or(0)
        };
        self.position_ms = seek_ms;
        if seek_ms > 0 {
            self.arm_seek_settle(seek_ms, None);
        }

        self.audio_loaded = true;
        // The live flag decides: the user may have paused or resumed while the timings loaded.
        let state_label = if self.paused { "paused" } else { "playing" };

        let mut effects = vec![MushafPlayerEffect::LoadSurahAudio {
            url,
            surah,
            ayah: resolved_entry_ayah,
            seek_ms,
            rate: self.rate,
            reciter_name: self.reciter_name.clone(),
            reciter_id: self.reciter_id.clone(),
            auto_play: !self.paused,
        }];
        effects.push(MushafPlayerEffect::EmitState {
            playback_state: state_label.to_owned(),
            surah,
            ayah: resolved_entry_ayah,
        });
        if self.numbering_mode != TimingNumberingMode::Disabled && resolved_entry_ayah > 0 {
            let primary_key = self
                .current_verse_keys()
                .into_iter()
                .next()
                .unwrap_or_else(|| {
                    VerseKey {
                        surah,
                        ayah: resolved_entry_ayah,
                    }
                    .as_key_string()
                });
            effects.push(MushafPlayerEffect::EmitAyah {
                surah,
                ayah: resolved_entry_ayah,
                verse_key: primary_key,
            });
        }
        effects
    }
}
