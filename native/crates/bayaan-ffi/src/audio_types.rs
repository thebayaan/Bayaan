//! UniFFI DTOs for M4 native audio: `TimingNumberingService`, word/verse timestamp
//! lookup, queue management, repeat/speed/sleep-timer presets, CarPlay track controls,
//! and rewayah/playback notices (`FFI_SPEC.md` §3.5).

use bayaan_audio::{
    AdhkarTrackControls, AudioNotice, AudioNoticeKind, AudioNoticePreset, AudioUnitRange,
    AudioUnitTarget, CanonicalRewayah, EntryAyahRange, RawAyahTimestamp, RepeatStudioSnapshot,
    ResolvedTrackRewayah, TimingNumberingMode, TimingSetClass, TrackedAyahMatch, WordTimingSegment,
};
use bayaan_db::RawAyahTiming;
use bayaan_i18n::{LocaleStore, language_config};
use bayaan_models::{AudioSourceKind, AudioTrack, BayaanError, RepeatMode, RewayahId, VerseKey};

/// Resolved per-surah verse numbering mode (`TimingNumberingService`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiTimingNumberingMode {
    Hafs,
    Riwayah,
    Disabled,
}

impl From<TimingNumberingMode> for FfiTimingNumberingMode {
    fn from(m: TimingNumberingMode) -> Self {
        match m {
            TimingNumberingMode::Hafs => Self::Hafs,
            TimingNumberingMode::Riwayah => Self::Riwayah,
            TimingNumberingMode::Disabled => Self::Disabled,
        }
    }
}

impl From<FfiTimingNumberingMode> for TimingNumberingMode {
    fn from(m: FfiTimingNumberingMode) -> Self {
        match m {
            FfiTimingNumberingMode::Hafs => Self::Hafs,
            FfiTimingNumberingMode::Riwayah => Self::Riwayah,
            FfiTimingNumberingMode::Disabled => Self::Disabled,
        }
    }
}

/// Set-level numbering classification voted over discriminating surahs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiTimingSetClass {
    Hafs,
    Riwayah,
    Unknown,
}

impl From<TimingSetClass> for FfiTimingSetClass {
    fn from(c: TimingSetClass) -> Self {
        match c {
            TimingSetClass::Hafs => Self::Hafs,
            TimingSetClass::Riwayah => Self::Riwayah,
            TimingSetClass::Unknown => Self::Unknown,
        }
    }
}

/// Raw millisecond ayah timing entry preserving `ayah == 0` pre-roll and rewayah counts > Hafs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiRawAyahTiming {
    pub surah: u16,
    pub ayah: u16,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
    pub duration_ms: u64,
}

impl From<RawAyahTimestamp> for FfiRawAyahTiming {
    fn from(t: RawAyahTimestamp) -> Self {
        Self {
            surah: t.surah_number,
            ayah: t.ayah_number,
            timestamp_from_ms: t.timestamp_from_ms,
            timestamp_to_ms: t.timestamp_to_ms,
            duration_ms: t.duration_ms,
        }
    }
}

impl From<FfiRawAyahTiming> for RawAyahTimestamp {
    fn from(t: FfiRawAyahTiming) -> Self {
        Self {
            surah_number: t.surah,
            ayah_number: t.ayah,
            timestamp_from_ms: t.timestamp_from_ms,
            timestamp_to_ms: t.timestamp_to_ms,
            duration_ms: t.duration_ms,
        }
    }
}

impl From<RawAyahTiming> for FfiRawAyahTiming {
    fn from(t: RawAyahTiming) -> Self {
        Self {
            surah: t.surah,
            ayah: t.ayah,
            timestamp_from_ms: t.timestamp_from_ms,
            timestamp_to_ms: t.timestamp_to_ms,
            duration_ms: t.duration_ms,
        }
    }
}

/// Word-level timing segment inside an ayah for O(log n) word synchronization.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiWordTimingSegment {
    pub word_position: u16,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
}

impl From<WordTimingSegment> for FfiWordTimingSegment {
    fn from(s: WordTimingSegment) -> Self {
        Self {
            word_position: s.word_position,
            timestamp_from_ms: s.timestamp_from_ms,
            timestamp_to_ms: s.timestamp_to_ms,
        }
    }
}

impl From<FfiWordTimingSegment> for WordTimingSegment {
    fn from(s: FfiWordTimingSegment) -> Self {
        Self {
            word_position: s.word_position,
            timestamp_from_ms: s.timestamp_from_ms,
            timestamp_to_ms: s.timestamp_to_ms,
        }
    }
}

/// One timing entry translated through `TimingNumberingService` for Hafs & displayed Rewayah.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiMappedAyahTiming {
    pub surah: u16,
    pub entry_ayah: u16,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
    pub duration_ms: u64,
    pub reciter_verse_key: String,
    pub primary_hafs_ayah: u16,
    pub primary_hafs_key: String,
    pub hafs_keys: Vec<String>,
    pub unit_keys: Vec<String>,
    pub display_label: Option<String>,
}

impl From<TrackedAyahMatch> for FfiMappedAyahTiming {
    fn from(m: TrackedAyahMatch) -> Self {
        Self {
            surah: m.surah,
            entry_ayah: m.entry_ayah,
            timestamp_from_ms: m.timestamp_from_ms,
            timestamp_to_ms: m.timestamp_to_ms,
            duration_ms: m.duration_ms,
            reciter_verse_key: m.reciter_verse_key,
            primary_hafs_ayah: m.primary_hafs_ayah,
            primary_hafs_key: m.primary_hafs_key,
            hafs_keys: m.hafs_keys,
            unit_keys: m.unit_keys,
            display_label: m.display_label,
        }
    }
}

/// Complete resolved per-surah timing translation table returned by `TimingNumberingService`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSurahTimingMapping {
    pub surah: u16,
    pub mode: FfiTimingNumberingMode,
    pub reciter_rewayah_slug: Option<String>,
    pub reason: String,
    pub needs_set_class: bool,
    pub has_basmala_intro: bool,
    pub entries: Vec<FfiMappedAyahTiming>,
}

/// Inclusive range of timing-entry ayah numbers covering one Hafs verse or rewayah unit.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiEntryAyahRange {
    pub start_entry_ayah: u16,
    pub end_entry_ayah: u16,
}

impl From<EntryAyahRange> for FfiEntryAyahRange {
    fn from(r: EntryAyahRange) -> Self {
        Self {
            start_entry_ayah: r.start,
            end_entry_ayah: r.end,
        }
    }
}

/// Resolved display rewayah and fallback flag for an audio track (`useCurrentTrackRewayah.ts`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedTrackRewayah {
    pub rewayah: RewayahId,
    pub canonical_slug: Option<String>,
    pub short_label: String,
    pub is_fallback: bool,
}

impl From<ResolvedTrackRewayah> for FfiResolvedTrackRewayah {
    fn from(r: ResolvedTrackRewayah) -> Self {
        Self {
            rewayah: r.rewayah,
            canonical_slug: r.canonical_slug,
            short_label: r.short_label,
            is_fallback: r.is_fallback,
        }
    }
}

/// Toast visual preset for Swift/Kotlin audio & rewayah notices.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAudioNoticePreset {
    Done,
    Error,
    None,
}

impl From<AudioNoticePreset> for FfiAudioNoticePreset {
    fn from(p: AudioNoticePreset) -> Self {
        match p {
            AudioNoticePreset::Done => Self::Done,
            AudioNoticePreset::Error => Self::Error,
            AudioNoticePreset::None => Self::None,
        }
    }
}

/// Structured notice kind emitted on discrete audio/rewayah transitions.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAudioNoticeKind {
    PlayingRewayahSwitch,
    PlayingRewayahFallbackToHafs,
    SavedRewayahFallback,
    MushafUntrackedSurah,
    PlaybackFailure,
}

impl From<AudioNoticeKind> for FfiAudioNoticeKind {
    fn from(k: AudioNoticeKind) -> Self {
        match k {
            AudioNoticeKind::PlayingRewayahSwitch => Self::PlayingRewayahSwitch,
            AudioNoticeKind::PlayingRewayahFallbackToHafs => Self::PlayingRewayahFallbackToHafs,
            AudioNoticeKind::SavedRewayahFallback => Self::SavedRewayahFallback,
            AudioNoticeKind::MushafUntrackedSurah => Self::MushafUntrackedSurah,
            AudioNoticeKind::PlaybackFailure => Self::PlaybackFailure,
        }
    }
}

/// User-facing toast / notice payload for Swift UI (`usePlayingRewayahObserver`,
/// `rewayahFallbackNotice`, `PlaybackFailureNotice`, `MushafPlayerBar`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAudioNotice {
    pub kind: FfiAudioNoticeKind,
    pub preset: FfiAudioNoticePreset,
    pub title: String,
    pub message: Option<String>,
    pub rewayah: Option<RewayahId>,
    pub surah: Option<u16>,
    pub dedupe_key: String,
}

impl From<AudioNotice> for FfiAudioNotice {
    fn from(n: AudioNotice) -> Self {
        Self {
            kind: n.kind.into(),
            preset: n.preset.into(),
            title: n.title,
            message: n.message,
            rewayah: n.rewayah,
            surah: n.surah,
            dedupe_key: n.dedupe_key,
        }
    }
}

// @ai-start
impl FfiAudioNotice {
    /// Rewrites `title` and `message` in the app language, with the keys the RN toasts use. The
    /// audio state machine has no locale and fills them in English.
    ///
    /// `skipped_start_verse` is true when an untracked surah plays from its beginning although
    /// playback was asked to start at a later verse.
    pub(crate) fn localize(&mut self, locales: &LocaleStore, skipped_start_verse: bool) {
        let short_label = |rewayah: RewayahId| {
            locales.t(&format!(
                "content:rewayah.short.{}",
                rewayah.canonical_slug()
            ))
        };
        match self.kind {
            FfiAudioNoticeKind::PlayingRewayahSwitch => {
                self.title = locales.t("content:toasts.nowReading");
                self.message = self.rewayah.map(short_label);
            }
            FfiAudioNoticeKind::PlayingRewayahFallbackToHafs => {
                self.title = locales.t("content:toasts.showingInHafs");
            }
            FfiAudioNoticeKind::SavedRewayahFallback => {
                let from = short_label(self.rewayah.unwrap_or(RewayahId::Hafs));
                let shown = short_label(RewayahId::Hafs);
                self.title = locales.t_with(
                    "settings:mushafSettings.fallback.title",
                    &[("rewayah", &from)],
                );
                self.message = Some(locales.t_with(
                    "settings:mushafSettings.rewayahNotice.showingInstead",
                    &[("rewayah", &shown)],
                ));
            }
            FfiAudioNoticeKind::MushafUntrackedSurah => {
                let surah = match self.surah.map(bayaan_quran::surah) {
                    Some(Ok(meta))
                        if language_config(locales.active_language()).script_name_is_arabic =>
                    {
                        meta.name_arabic.clone()
                    }
                    Some(Ok(meta)) => meta.name.clone(),
                    _ => locales.t("reader:playback.surah"),
                };
                let message_key = if skipped_start_verse {
                    "reader:playback.fromBeginning"
                } else {
                    "reader:playback.untracked"
                };
                self.title = locales.t("reader:playback.trackingUnavailable");
                self.message = Some(locales.t_with(message_key, &[("surah", &surah)]));
            }
            FfiAudioNoticeKind::PlaybackFailure => {
                self.title = locales.t("player:playback.failedTitle");
                self.message = Some(locales.t("player:playback.failedHint"));
            }
        }
    }
}
// @ai-end

/// Explicit Adhkar Play-All lock-screen Next/Previous controls (`LockScreenService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiTrackControls {
    pub previous: bool,
    pub next: bool,
}

impl From<AdhkarTrackControls> for FfiTrackControls {
    fn from(c: AdhkarTrackControls) -> Self {
        Self {
            previous: c.previous,
            next: c.next,
        }
    }
}

/// Complete snapshot of a primary channel's audio queue (`Main` or `Mushaf`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAudioQueueSnapshot {
    pub tracks: Vec<AudioTrack>,
    pub current_index: u32,
    pub shuffled: bool,
    pub repeat_mode: RepeatMode,
}

/// Exact `origin/develop` playback speed presets (`ListeningMenus.tsx` & `CarNowPlaying.swift`).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPlaybackSpeedPresets {
    pub options: Vec<f32>,
    pub carplay_cycle_rates: Vec<f32>,
    pub min_rate: f32,
    pub max_rate: f32,
    pub default_rate: f32,
}

/// Exact `origin/develop` sleep timer presets (`constants/playback.ts` & `ListeningMenus.tsx`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSleepTimerPresets {
    pub preset_minutes: Vec<u32>,
    pub tolerance_minutes: u32,
    pub supports_end_of_surah: bool,
}

/// Offline availability & data-version freshness status for one `(rewayat_id, surah)` in local
/// `timestamps_v5.db` / bundled `timestamps.db` (`audio_contract_reference.json:592`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLocalTimestampsStatus {
    pub is_cached: bool,
    pub is_fresh: bool,
    pub data_version: u32,
    pub source: Option<String>,
}

/// Single-call O(log n) cached position tracking result for 20 Hz Follow-Along ticks (`BLOCKER-4`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTrackedPositionResult {
    pub mode: FfiTimingNumberingMode,
    pub in_basmala_intro: bool,
    pub active_ayah: Option<FfiMappedAyahTiming>,
}

/// One verse of a rewayah to play or repeat on its own, such as one half of a Hafs verse the
/// rewayah divides.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiAudioUnitTarget {
    /// The mushaf whose numbering `ayah` is in.
    pub rewayah: RewayahId,
    /// Target surah (`1..=114`).
    pub surah: u16,
    /// Verse number in `rewayah`'s own count, from 1.
    pub ayah: u16,
    /// First Hafs ayah with words in this verse.
    pub hafs_first_ayah: u16,
    /// Last Hafs ayah with words in this verse (`>= hafs_first_ayah`).
    pub hafs_last_ayah: u16,
}

impl TryFrom<FfiAudioUnitTarget> for AudioUnitTarget {
    type Error = BayaanError;

    fn try_from(u: FfiAudioUnitTarget) -> Result<Self, BayaanError> {
        let first = VerseKey::new(u.surah, u.hafs_first_ayah)?;
        VerseKey::new(u.surah, u.hafs_last_ayah)?;
        // `ayah` counts in the rewayah, which can have more verses than Hafs: no upper bound.
        if u.ayah == 0 || u.hafs_last_ayah < first.ayah {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "invalid verse unit {}:{} (Hafs {}..={})",
                    u.surah, u.ayah, u.hafs_first_ayah, u.hafs_last_ayah
                ),
            });
        }
        Ok(Self::new(
            CanonicalRewayah::from_rewayah_id(u.rewayah),
            u.surah,
            u.ayah,
            u.hafs_first_ayah,
            u.hafs_last_ayah,
        ))
    }
}

/// The verse-unit range `first..=last`; one end alone is no unit range.
pub(crate) fn audio_unit_range(
    first: Option<FfiAudioUnitTarget>,
    last: Option<FfiAudioUnitTarget>,
) -> Result<Option<AudioUnitRange>, BayaanError> {
    let (Some(first), Some(last)) = (first, last) else {
        return Ok(None);
    };
    Ok(Some(AudioUnitRange {
        first: first.try_into()?,
        last: last.try_into()?,
    }))
}

/// Request to start or reconfigure Rust-owned Main/Queue Verse A-B Repeat Studio (`MAJOR-3`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRepeatStudioRequest {
    /// Target coordinator channel (`Main` or queue-mode `Mushaf`).
    pub source: AudioSourceKind,
    /// Target surah (`1..=114`).
    pub surah: u16,
    /// Inclusive starting Hafs ayah (`1..=max_ayah`).
    pub from_ayah: u16,
    /// Inclusive ending Hafs ayah (`from_ayah..=max_ayah`).
    pub to_ayah: u16,
    /// Per-verse pass count: `0` = infinite, `1` = play once, `N` = play `N` times total.
    pub verse_repeat_count: u32,
    /// Full-range pass count: `0` = infinite, `1` = play once, `N` = play `N` times total.
    pub range_repeat_count: u32,
    /// Optional rewayat/timestamp set ID (inferred from active track when omitted).
    pub rewayat_id: Option<String>,
    /// Optional catalog reciter rewayah name (resolved from catalog / `RewayahMemory` when omitted).
    pub reciter_rewayah_name: Option<String>,
    /// Displayed Mushaf rewayah (defaults to `Hafs` when `None`).
    pub mushaf_rewayah: Option<RewayahId>,
    /// Optional caller-supplied raw timings (used when not yet stored in local `timestamps_v5.db`).
    pub raw_timings: Vec<FfiRawAyahTiming>,
    /// When `true` and timings resolve `from_ayah`, emits `AudioEffect::SeekToMs` and arms the
    /// 2,000 ms seek-settle window.
    pub seek_to_start: bool,
    /// First verse of a range given as verse units. With `range_end_unit`, both in `surah`, the
    /// units replace `from_ayah` / `to_ayah` with their Hafs verses; otherwise they are ignored.
    /// The same unit at both ends repeats that verse alone.
    #[uniffi(default = None)]
    pub range_start_unit: Option<FfiAudioUnitTarget>,
    /// Last verse of the unit range.
    #[uniffi(default = None)]
    pub range_end_unit: Option<FfiAudioUnitTarget>,
}

/// Immutable snapshot of Rust-owned Main/Queue Verse A-B Repeat Studio (`MAJOR-3`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiRepeatStudioSnapshot {
    pub active: bool,
    pub source: AudioSourceKind,
    pub surah: u16,
    pub from_ayah: u16,
    pub to_ayah: u16,
    /// `0` = infinite, `1` = once, `N` = N total passes.
    pub verse_repeat_count: u32,
    /// `0` = infinite, `1` = once, `N` = N total passes.
    pub range_repeat_count: u32,
    pub verse_play_count: u32,
    pub range_play_count: u32,
    pub current_entry_ayah: u16,
    pub numbering_mode: FfiTimingNumberingMode,
    pub pending_seek_target_ms: Option<u64>,
    pub pending_initial_seek: bool,
}

impl From<RepeatStudioSnapshot> for FfiRepeatStudioSnapshot {
    fn from(s: RepeatStudioSnapshot) -> Self {
        Self {
            active: s.active,
            source: s.source,
            surah: s.surah,
            from_ayah: s.from_ayah,
            to_ayah: s.to_ayah,
            verse_repeat_count: s.verse_repeat_count,
            range_repeat_count: s.range_repeat_count,
            verse_play_count: s.verse_play_count,
            range_play_count: s.range_play_count,
            current_entry_ayah: s.current_entry_ayah,
            numbering_mode: s.numbering_mode.into(),
            pending_seek_target_ms: s.pending_seek_target_ms,
            pending_initial_seek: s.pending_initial_seek,
        }
    }
}
