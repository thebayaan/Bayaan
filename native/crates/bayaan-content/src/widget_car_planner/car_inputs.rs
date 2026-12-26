//! Inputs of the car snapshot planner and the helpers that derive artwork, upload
//! labels, rewayat and Juz groups from them.

use super::*;

/// System playlist input entry for CarPlay / Android Auto.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerSystemPlaylistInput {
    pub id: String,
    pub title: String,
    pub subtitle: String,
    pub background_color: String,
    pub order: u32,
    pub items: Vec<(u16, Option<String>)>,
}

/// Loved track input entry for CarPlay / Android Auto.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerLovedTrackInput {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_id: u16,
    pub timestamp_ms: i64,
    pub is_user_upload: bool,
}

/// User upload input entry for CarPlay / Android Auto, as stored. The planner derives the row
/// title and subtitle (`services/car/snapshot/uploads.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PlannerUploadInput {
    pub id: String,
    pub original_filename: String,
    pub title: Option<String>,
    pub upload_type: Option<UserUploadType>,
    pub surah_id: Option<u16>,
    pub reciter_id: Option<String>,
    /// Name of the user's own reciter this upload is tagged with.
    pub custom_reciter_name: Option<String>,
    pub created_at_ms: i64,
    pub playable: bool,
}

/// How many recent days a surah was listened to for at least a minute
/// (`personalized.ts:playCountsFromDailyListening`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PlannerSurahPlayCount {
    pub surah_id: u16,
    pub days: u32,
    pub last_played_ms: i64,
}

/// Complete input bundle for [`build_car_snapshot`].
#[derive(Debug, Clone, Default)]
pub struct CarSnapshotInput {
    pub now_unix_ms: i64,
    pub reciters: Vec<PlannerReciterInput>,
    pub default_reciter_id: Option<String>,
    pub recent_tracks: Vec<PlannerTrackInput>,
    /// Drives the "On repeat" section, which is left out while this is empty.
    pub play_counts: Vec<PlannerSurahPlayCount>,
    pub loved_tracks: Vec<PlannerLovedTrackInput>,
    pub downloads: Vec<PlannerDownloadInput>,
    pub user_playlists: Vec<PlannerUserPlaylistInput>,
    pub system_playlists: Vec<PlannerSystemPlaylistInput>,
    pub uploads: Vec<PlannerUploadInput>,
    pub uploads_enabled: bool,
    pub surah_artwork_base: Option<String>,
}

const MONOGRAM_COLORS: [&str; 6] = [
    "#0F766E", "#1D4ED8", "#7C3AED", "#B45309", "#BE123C", "#15803D",
];

pub(super) fn reciter_car_artwork(reciter: &PlannerReciterInput) -> CarArtwork {
    if let Some(ref url) = reciter.image_url {
        let trimmed = url.trim();
        if !trimmed.is_empty() {
            let upgraded = if let Some(rest) = trimmed.strip_prefix("http://") {
                format!("https://{rest}")
            } else {
                trimmed.to_owned()
            };
            return CarArtwork::Url { url: upgraded };
        }
    }
    let label: String = reciter
        .name
        .split_whitespace()
        .take(2)
        .filter_map(|w| w.chars().next().map(|c| c.to_ascii_uppercase()))
        .collect();
    let mut hash: u32 = 0;
    for ch in reciter.id.encode_utf16() {
        hash = hash.wrapping_mul(31).wrapping_add(u32::from(ch));
    }
    let hex = MONOGRAM_COLORS[(hash as usize) % MONOGRAM_COLORS.len()];
    CarArtwork::Monogram {
        label,
        hex: hex.to_owned(),
    }
}

pub(super) fn available_surah_ids(rw: &PlannerRewayahInput) -> Vec<u16> {
    if rw.surah_ids.is_empty() {
        return (1..=TOTAL_SURAHS).collect();
    }
    let mut ids: Vec<u16> = rw
        .surah_ids
        .iter()
        .copied()
        .filter(|id| (1..=TOTAL_SURAHS).contains(id))
        .collect();
    ids.sort_unstable();
    ids.dedup();
    ids
}

/// The item with the highest `count`; the first one wins a tie. (`max_by_key` alone keeps the
/// last, which would pick another rewayah than the RN app for reciters with several full ones.)
pub(super) fn first_fullest<T>(
    items: impl DoubleEndedIterator<Item = T>,
    count: impl Fn(&T) -> usize,
) -> Option<T> {
    items.rev().max_by_key(count)
}

/// The user's default reciter, else the built-in one, else the first with a Hafs rewayah, else
/// the first (`store/reciterStore.ts:resolveDefaultReciter`).
pub(super) fn default_car_reciter(input: &CarSnapshotInput) -> Option<&PlannerReciterInput> {
    let by_id = |id: &str| input.reciters.iter().find(|r| r.id == id);
    input
        .default_reciter_id
        .as_deref()
        .and_then(by_id)
        .or_else(|| by_id(CAR_BUILT_IN_DEFAULT_RECITER_ID))
        .or_else(|| {
            input.reciters.iter().find(|r| {
                r.rewayat
                    .iter()
                    .any(|rw| rw.name == "Hafs" || rw.name == "Hafs A'n Assem")
            })
        })
        .or_else(|| input.reciters.first())
}

fn strip_file_extension(filename: &str) -> &str {
    match filename.rsplit_once('.') {
        Some((stem, ext)) if !ext.is_empty() && !ext.contains('/') => stem,
        _ => filename,
    }
}

/// The surah an upload is tagged with, if any.
fn upload_surah(upload: &PlannerUploadInput) -> Option<u16> {
    upload.surah_id.filter(|sid| {
        upload.upload_type == Some(UserUploadType::Surah) && (1..=TOTAL_SURAHS).contains(sid)
    })
}

pub(super) fn upload_title(upload: &PlannerUploadInput) -> String {
    if let Some(sid) = upload_surah(upload) {
        return surah_name_or_empty(sid);
    }
    match upload.title.as_deref() {
        Some(title) if upload.upload_type == Some(UserUploadType::Other) && !title.is_empty() => {
            title.to_owned()
        }
        _ => strip_file_extension(&upload.original_filename).to_owned(),
    }
}

pub(super) fn upload_subtitle(
    upload: &PlannerUploadInput,
    reciters: &[PlannerReciterInput],
) -> String {
    let reciter_name = match upload.reciter_id.as_deref().filter(|id| !id.is_empty()) {
        Some(id) => reciters
            .iter()
            .find(|r| r.id == id)
            .map(|r| r.name.as_str()),
        None => upload.custom_reciter_name.as_deref(),
    };
    let untagged = upload.upload_type.is_none().then_some("Untagged");
    let parts: Vec<&str> = reciter_name
        .filter(|name| !name.is_empty())
        .into_iter()
        .chain(untagged)
        .collect();
    if parts.is_empty() {
        strip_file_extension(&upload.original_filename).to_owned()
    } else {
        parts.join(" \u{b7} ")
    }
}

pub(super) fn upload_artwork(upload: &PlannerUploadInput) -> CarArtwork {
    match upload_surah(upload) {
        Some(surah_id) => CarArtwork::Surah { surah_id },
        None => CarArtwork::Icon {
            name: CarIconName::Uploads,
            hex: None,
        },
    }
}

/// `"Mar 18, 2025"` in the user's time zone.
pub(super) fn format_upload_date(created_at_ms: i64, tz_offset_seconds: i32) -> String {
    const MONTHS: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    let date = LocalTimeContext::from_unix_ms_with_offset(created_at_ms, tz_offset_seconds);
    let month = MONTHS
        .get(usize::from(date.month.saturating_sub(1)))
        .copied()
        .unwrap_or_default();
    format!("{month} {}, {}", date.day, date.year)
}

pub(super) fn find_best_rewayah<'a>(
    reciter: &'a PlannerReciterInput,
    preferred_id: Option<&str>,
) -> Option<&'a PlannerRewayahInput> {
    if let Some(pid) = preferred_id
        && let Some(exact) = reciter.rewayat.iter().find(|r| r.id == pid)
    {
        return Some(exact);
    }
    first_fullest(reciter.rewayat.iter(), |r| available_surah_ids(r).len())
}

pub(super) fn count_label(count: usize, singular: &str) -> String {
    match count {
        0 => "None yet".to_owned(),
        1 => format!("1 {singular}"),
        n => format!("{n} {singular}s"),
    }
}

/// Groups all 114 surahs by the Juz they start in, spanning Juz `1..=30` with exact
/// `"Juz 1–2"` range titles when a Juz starts no new surah (`buildCarSnapshot.ts:juzGroups`).
pub fn build_car_juz_groups() -> Vec<CarJuzGroup> {
    let mut by_juz: BTreeMap<u8, Vec<u16>> = BTreeMap::new();
    for s in all_surahs() {
        let juz = juz_start_for_surah(s.id).unwrap_or(1);
        by_juz.entry(juz).or_default().push(s.id);
    }
    let sorted: Vec<(u8, Vec<u16>)> = by_juz.into_iter().collect();
    sorted
        .iter()
        .enumerate()
        .map(|(idx, (number, surah_ids))| {
            let next = sorted.get(idx + 1).map(|(n, _)| *n);
            let end_number = match next {
                Some(n) => n.saturating_sub(1),
                None => 30,
            };
            let title = if end_number > *number {
                format!("Juz {number}\u{2013}{end_number}")
            } else {
                format!("Juz {number}")
            };
            CarJuzGroup {
                number: *number,
                end_number,
                title,
                surah_ids: surah_ids.clone(),
            }
        })
        .collect()
}

/// Builds the complete 30-entry Juz grouping (`1..=30`, one section per Juz).
pub fn build_car_all_30_juz_groups() -> Vec<CarJuzGroup> {
    all_30_juz_sections()
        .into_iter()
        .map(|sec| CarJuzGroup {
            number: sec.juz,
            end_number: sec.juz,
            title: sec.label_en,
            surah_ids: sec.surah_ids,
        })
        .collect()
}
