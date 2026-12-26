//! Which reciter and stream to play: the default reciter, playlist and widget resolution,
//! featured collections and time-based spotlights.

use super::*;

/// Mishary Alafasi: the default reciter until the user picks one (`store/reciterStore.ts`).
pub const BUILT_IN_DEFAULT_RECITER_ID: &str =
    crate::widget_car_planner::CAR_BUILT_IN_DEFAULT_RECITER_ID;

/// Authoritative 22 featured reciter names used for search tie-breaking and
/// playlist reciter resolution (`data/featuredReciters.ts` `FEATURED_RECITER_NAMES`).
pub const SEARCH_FEATURED_RECITER_NAMES: [&str; 22] = [
    "Albaraa Basfar",
    "Mishary Alafasi",
    "Abdulbasit Abdulsamad",
    "Mahmoud Khalil Al-Hussary",
    "Mohammed Siddiq Al-Minshawi",
    "Abdulrahman Alsudaes",
    "Saud Al-Shuraim",
    "Mohammed Ayyub",
    "Mohammed Jibreel",
    "Maher Al Meaqly",
    "Hazem Hassan",
    "Ahmad Deban",
    "Mohammed Hamed",
    "Ahmad Talib bin Humaid",
    "Idrees Abkr",
    "Abdullah Al-Johany",
    "Ahmad Al-Ajmy",
    "Saad Al-Ghamdi",
    "Mahmoud Ali Albanna",
    "Yasser Al-Dosari",
    "Ayyub Asif",
    "Haitham Aldukhain",
];

/// Sorts a reciter's rewayat for profile tabs (`ReciterProfile.tsx:115-142`):
/// 1. Hafs + Murattal
/// 2. Hafs (any other style)
/// 3. Any rewayah with Murattal style
/// 4. Original array order preserved (stable sort).
pub fn sort_rewayat_for_profile(rewayat: &[CatalogRewayahStream]) -> Vec<&CatalogRewayahStream> {
    let mut out: Vec<&CatalogRewayahStream> = rewayat.iter().collect();
    out.sort_by_key(|rw| {
        let is_hafs = rw.slug == "hafs";
        let is_murattal = rw.style == RecitationStyle::Murattal;
        match (is_hafs, is_murattal) {
            (true, true) => 0u8,
            (true, false) => 1u8,
            (false, true) => 2u8,
            (false, false) => 3u8,
        }
    });
    out
}

/// Picks the first rewayah stream on `reciter` containing every surah in `surah_ids`
/// (an empty `surah_list` counts as complete), falling back to the reciter's first stream
/// (`SystemPlaylistDetail.tsx` `findBestRewayat`).
pub fn best_rewayah_for_surahs<'a>(
    reciter: &'a CatalogReciter,
    surah_ids: &[u16],
) -> Option<&'a CatalogRewayahStream> {
    reciter
        .rewayat
        .iter()
        .find(|rw| stream_covers_all_surahs(rw, surah_ids))
        .or_else(|| reciter.rewayat.first())
}

fn stream_covers_all_surahs(stream: &CatalogRewayahStream, surah_ids: &[u16]) -> bool {
    stream.surah_list.is_empty() || surah_ids.iter().all(|&s| stream.has_surah(s))
}

/// Time-aware situational surah prompt emitted for Home, CarPlay, and Widgets.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct SituationalSurahPrompt {
    pub surah: u16,
    /// Stable reason identifier (`"friday_kahf"` or `"bedtime_mulk"`).
    pub reason_key: &'static str,
}

/// Deterministic situational surah rule using [`LocalTimeContext`]:
/// - Friday Al-Kahf (`18`) during Thu 18:00..Fri 18:59
/// - Bedtime Al-Mulk (`67`) during 21:00..03:59
pub const fn situational_surah_for_time(time: &LocalTimeContext) -> Option<SituationalSurahPrompt> {
    if time.is_friday_kahf_window() {
        Some(SituationalSurahPrompt {
            surah: 18,
            reason_key: "friday_kahf",
        })
    } else if time.is_bedtime_mulk_window() {
        Some(SituationalSurahPrompt {
            surah: 67,
            reason_key: "bedtime_mulk",
        })
    } else {
        None
    }
}

/// Deterministic 1..=114 Surah of the Day rotated by `time.local_epoch_day()`.
pub const fn surah_of_the_day(time: &LocalTimeContext) -> u16 {
    let day = time.local_epoch_day();
    (day.rem_euclid(114) as u16) + 1
}

impl ReciterCatalog {
    /// Resolves the best `(CatalogReciter, CatalogRewayahStream)` for a surah-only
    /// curated system playlist (`SystemPlaylistDetail.tsx:96-156`):
    /// 1. Scans [`SEARCH_FEATURED_RECITER_NAMES`] in order for a reciter having a
    ///    rewayah that covers every surah in `surah_ids`.
    /// 2. Falls back to [`ReciterCollectionKind::Featured`] and then the full catalog.
    pub fn resolve_reciter_for_playlist(
        &self,
        surah_ids: &[u16],
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        self.first_reciter_covering(&SEARCH_FEATURED_RECITER_NAMES, surah_ids)
    }

    /// Like [`Self::resolve_reciter_for_playlist`], but scans the featured names in an order
    /// shuffled by `seed`: RN offers another featured reciter each time a playlist is opened
    /// (`data/featuredReciters.ts` `getFeaturedReciters`). Keep one seed per opened screen.
    pub fn resolve_reciter_for_playlist_seeded(
        &self,
        surah_ids: &[u16],
        seed: i64,
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let names = crate::recommended::seeded_shuffle(&SEARCH_FEATURED_RECITER_NAMES, seed);
        self.first_reciter_covering(&names, surah_ids)
    }

    fn first_reciter_covering(
        &self,
        featured_names: &[&str],
        surah_ids: &[u16],
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let featured = featured_names.iter().filter_map(|name| {
            let norm = normalize_alnum(name);
            self.reciters
                .iter()
                .find(|r| normalize_alnum(&r.name) == norm)
        });
        featured
            .chain(self.collection(ReciterCollectionKind::Featured, None))
            .chain(&self.reciters)
            .find_map(|rec| {
                rec.rewayat
                    .iter()
                    .find(|rw| stream_covers_all_surahs(rw, surah_ids))
                    .map(|rw| (rec, rw))
            })
    }

    /// The default reciter: `picked_id` (the user's choice) when it is in the catalog, else
    /// [`BUILT_IN_DEFAULT_RECITER_ID`], else the first reciter with a Hafs rewayah, else the
    /// first (`store/reciterStore.ts` `resolveDefaultReciter`). `None` while the catalog is empty.
    pub fn resolve_default_reciter(&self, picked_id: Option<&str>) -> Option<&CatalogReciter> {
        picked_id
            .and_then(|id| self.get(id))
            .or_else(|| self.get(BUILT_IN_DEFAULT_RECITER_ID))
            .or_else(|| {
                self.reciters
                    .iter()
                    .find(|r| r.rewayat.iter().any(|rw| rw.slug == "hafs"))
            })
            .or_else(|| self.reciters.first())
    }

    /// What "Use default reciter" plays for `surah`: the default reciter in
    /// `preferred_rewayat_id` (the rewayah the user last chose for this reciter) when that has the
    /// surah, else in the first stream that has it, Hafs first (`hooks/useReciterSelection.ts`).
    /// `None` when the default reciter has not recorded the surah: ask for another reciter.
    pub fn default_playback(
        &self,
        picked_id: Option<&str>,
        preferred_rewayat_id: Option<&str>,
        surah: u16,
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let reciter = self.resolve_default_reciter(picked_id)?;
        let mut streams = reciter.hafs_first_rewayat();
        streams.retain(|rw| rw.has_surah(surah));
        let stream = streams
            .iter()
            .find(|rw| Some(rw.id.as_str()) == preferred_rewayat_id)
            .or_else(|| streams.first())?;
        Some((reciter, *stream))
    }

    /// What a widget command without a rewayah plays: the fullest stream that has `surah`, the
    /// first on a tie. `has_ayah` prefers a Hafs stream, because a widget sends a Hafs ayah number
    /// (`services/widgets/handleWidgetCommand.ts` `rewayatForSurah`). A blank `reciter_id` means
    /// the default reciter, whose ties go to Hafs. `None` when the reciter is unknown or has not
    /// recorded the surah.
    pub fn widget_playback(
        &self,
        reciter_id: Option<&str>,
        picked_default_id: Option<&str>,
        surah: u16,
        has_ayah: bool,
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let (reciter, mut streams) = match reciter_id.filter(|id| !id.is_empty()) {
            Some(id) => {
                let reciter = self.get(id)?;
                (reciter, reciter.rewayat.iter().collect())
            }
            None => {
                let reciter = self.resolve_default_reciter(picked_default_id)?;
                (reciter, reciter.hafs_first_rewayat())
            }
        };
        streams.retain(|rw| rw.has_surah(surah));
        if has_ayah && streams.iter().any(|rw| rw.slug == "hafs") {
            streams.retain(|rw| rw.slug == "hafs");
        }
        // Reversed because `max_by_key` keeps the last of equals and RN keeps the first.
        let stream = streams.into_iter().rev().max_by_key(|rw| rw.surah_total)?;
        Some((reciter, stream))
    }

    /// The Reciter Spotlight widget's pool in rotation order: Featured, then Bayaan Originals,
    /// then Trending, each reciter once (`services/widgets/syncContentWidgets.ts`).
    pub fn spotlight_reciters(&self) -> Vec<&CatalogReciter> {
        let mut seen: HashSet<&str> = HashSet::new();
        [
            ReciterCollectionKind::Featured,
            ReciterCollectionKind::BayaanOriginals,
            ReciterCollectionKind::Trending,
        ]
        .into_iter()
        .flat_map(|kind| self.collection(kind, None))
        .filter(|r| seen.insert(r.id.as_str()))
        .collect()
    }

    /// Returns a deterministic daily spotlight reciter for `time` (rotated across Featured reciters).
    pub fn spotlight_reciter_for_time(&self, time: &LocalTimeContext) -> Option<&CatalogReciter> {
        let pool = self.collection(ReciterCollectionKind::Featured, None);
        if !pool.is_empty() {
            let idx = time.local_epoch_day().rem_euclid(pool.len() as i64) as usize;
            return pool.get(idx).copied();
        }
        if self.reciters.is_empty() {
            return None;
        }
        let idx = time
            .local_epoch_day()
            .rem_euclid(self.reciters.len() as i64) as usize;
        self.reciters.get(idx)
    }

    /// Returns up to `limit` reciters tailored to `time` (prioritizing Featured reciters who
    /// have the situational surah — Al-Kahf on Friday or Al-Mulk at bedtime — when in-window).
    pub fn situational_reciters_for_time(
        &self,
        time: &LocalTimeContext,
        limit: usize,
    ) -> Vec<&CatalogReciter> {
        if limit == 0 {
            return Vec::new();
        }
        let featured = self.collection(ReciterCollectionKind::Featured, None);
        let Some(prompt) = situational_surah_for_time(time) else {
            return featured.into_iter().take(limit).collect();
        };

        let mut out = Vec::with_capacity(limit);
        let mut seen = HashSet::new();
        for rec in featured {
            if rec.rewayat.iter().any(|rw| rw.has_surah(prompt.surah))
                && seen.insert(rec.id.as_str())
            {
                out.push(rec);
                if out.len() >= limit {
                    return out;
                }
            }
        }
        for rec in &self.reciters {
            if rec.rewayat.iter().any(|rw| rw.has_surah(prompt.surah))
                && seen.insert(rec.id.as_str())
            {
                out.push(rec);
                if out.len() >= limit {
                    break;
                }
            }
        }
        out
    }

    /// Returns reciters belonging to one of Bayaan's 7 curated collections.
    pub fn collection(
        &self,
        kind: ReciterCollectionKind,
        limit: Option<usize>,
    ) -> Vec<&CatalogReciter> {
        let names = collection_names(kind);
        let mut out = Vec::new();
        for name in names {
            let norm = normalize_alnum(name);
            if let Some(rec) = self
                .reciters
                .iter()
                .find(|r| normalize_alnum(&r.name) == norm)
            {
                out.push(rec);
                if let Some(max) = limit
                    && out.len() >= max
                {
                    break;
                }
            }
        }
        out
    }
}

fn collection_names(kind: ReciterCollectionKind) -> &'static [&'static str] {
    match kind {
        ReciterCollectionKind::Featured => &[
            "Abdullah Qarafi",
            "Bandar Balilah",
            "Abdulrasheed Soufi",
            "Ahmad Talib bin Humaid",
            "Ahmad Alhuthaifi",
            "Abdulrahman Al-Majed",
            "Albaraa Basfar",
            "Hasan Saleh",
        ],
        ReciterCollectionKind::Trending => &[
            "Ahmad Talib bin Humaid",
            "Haitham Aldukhain",
            "Yasser Al-Dosari",
            "Mohammed Al-Lohaidan",
            "Abdullah Al-Johany",
        ],
        ReciterCollectionKind::BayaanOriginals => &[
            "Albaraa Basfar",
            "Hazem Hassan",
            "Mohammed Hamed",
            "Malik Ahmad",
            "Hani Alhussaini",
            "Ayyub Asif",
            "Abdulrahman Mosad",
        ],
        ReciterCollectionKind::Tajweed => &[
            "Mahmoud Khalil Al-Hussary",
            "Mohammed Ayyub",
            "Mohammed Siddiq Al-Minshawi",
            "Abdulbasit Abdulsamad",
            "Mahmoud Ali Albanna",
            "Mustafa Ismail",
            "Abdulrasheed Soufi",
        ],
        ReciterCollectionKind::Memorization => &[
            "Mishary Alafasi",
            "Mahmoud Khalil Al-Hussary",
            "Mohammed Siddiq Al-Minshawi Muallim",
            "Khalifa Al-Tunaiji",
            "Mohammed Jibreel",
            "Salah Al-Budair",
            "Abdullah Al-Mattrod",
            "Idrees Abkr",
            "Yassin Al-Jazaery",
            "Abu Bakr Al-Shatri",
        ],
        ReciterCollectionKind::BeginnerFriendly => &[
            "Mishary Alafasi",
            "Maher Al Meaqli",
            "Shaik Abu Bakr Ak Shatri",
            "Abdulrahman Alsudaes",
            "Abdullah Basfer",
            "Saad Al-Ghamdi",
            "Saud Al-Shuraim",
            "Nasser Al-Qatami",
            "Yasser Al-Dosari",
            "Noreen Mohammad Siddiq",
            "Ahmad Al-Ajmy",
        ],
        ReciterCollectionKind::DiverseRewayat => &[
            "Mahmoud Khalil Al-Hussary",
            "Abdulbasit Abdulsamad",
            "Mohammed Siddiq Al-Minshawi",
            "Mohammed Jibreel",
            "Yasser Al-Dosari",
            "Ali Al-Huzaifi",
            "Abdullah Basfar",
            "Ahmed Al-Ajmy",
            "Khalid Al-Qahtani",
        ],
    }
}
