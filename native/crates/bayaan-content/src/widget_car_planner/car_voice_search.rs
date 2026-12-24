//! CarPlay Siri and Android Auto voice search over the car snapshot.

use super::*;

/// Which voice assistant asked. The RN app answers two cases differently per platform
/// (`CarVoiceSearch.swift` and `CarSearch.kt`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CarVoiceSurface {
    /// A reciter that is not in the catalog falls back to the user's usual reciter.
    Siri,
    /// Results are shown as a list: a reciter that is not in the catalog finds nothing, and a
    /// surah alone is also offered by each favorite reciter who has it.
    AndroidAuto,
}

/// Unified Siri / Android Auto voice search against [`CarSnapshotDocument`].
pub fn car_voice_search(
    snapshot: &CarSnapshotDocument,
    surface: CarVoiceSurface,
    media_name: Option<&str>,
    artist_name: Option<&str>,
    wants_playlist: bool,
    shuffle: bool,
    max_results: usize,
) -> Vec<CarVoiceMatch> {
    let limit = max_results.clamp(1, 10);
    let trimmed_name = media_name.map(str::trim).unwrap_or("");
    let mut name = trimmed_name.to_owned();
    let mut artist = artist_name
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned);

    // RN Android Auto reads only the query. There the Assistant's artist hint is a fallback: it is
    // used when the query names no reciter and the hint is a reciter we have.
    if surface == CarVoiceSurface::AndroidAuto {
        let query_names_reciter = car_voice_split_reciter(&name)
            .1
            .is_some_and(|tail| !tail.trim().is_empty());
        artist = artist
            .filter(|hint| !query_names_reciter && best_voice_reciter(hint, snapshot).is_some());
    }
    let artist_is_android_hint = surface == CarVoiceSurface::AndroidAuto && artist.is_some();

    if artist.is_none() && !name.is_empty() {
        let (head, tail) = car_voice_split_reciter(&name);
        name = head.trim().to_owned();
        artist = tail.map(|s| s.trim().to_owned()).filter(|s| !s.is_empty());
    }

    let reciter = artist
        .as_deref()
        .and_then(|a| best_voice_reciter(a, snapshot));
    if surface == CarVoiceSurface::AndroidAuto && artist.is_some() && reciter.is_none() {
        return Vec::new();
    }

    if name.is_empty() {
        if let Some(r) = reciter
            && let Some(m) = voice_reciter_match(r, snapshot, 90)
        {
            return vec![m];
        }
        if let Some(m) = voice_resume_match(snapshot) {
            return vec![m];
        }
        return Vec::new();
    }

    let mut list_hits: Vec<(&CarList, u32)> = snapshot
        .lists
        .values()
        .map(|l| {
            (
                l,
                car_voice_list_score(&name, l, &snapshot.voice_search.list_aliases),
            )
        })
        .filter(|(_, score)| *score >= 70)
        .collect();
    list_hits.sort_by_key(|b| std::cmp::Reverse(b.1));

    let mut surah_hits: Vec<(&CarSurah, u32)> = snapshot
        .surahs
        .iter()
        .map(|s| (s, car_voice_surah_score(&name, s)))
        .filter(|(_, score)| *score >= 70)
        .collect();
    surah_hits.sort_by_key(|b| std::cmp::Reverse(b.1));

    let top_list_score = list_hits.first().map_or(0, |(_, s)| *s);
    let top_surah_score = surah_hits.first().map_or(0, |(_, s)| *s);
    let prefer_lists = wants_playlist || top_list_score > top_surah_score;

    let list_results: Vec<CarVoiceMatch> = list_hits
        .iter()
        .filter_map(|(list, score)| voice_list_match(list, shuffle, *score))
        .collect();
    let surah_results: Vec<CarVoiceMatch> = surah_hits
        .iter()
        .take(3)
        .flat_map(|(surah, score)| {
            let mut matches: Vec<CarVoiceMatch> =
                voice_surah_match(surah, reciter, snapshot, *score)
                    .into_iter()
                    .collect();
            if surface == CarVoiceSurface::AndroidAuto && reciter.is_none() {
                for favorite in snapshot.reciters.iter().filter(|r| r.is_favorite) {
                    if let Some(m) = voice_surah_match_by(surah, favorite, *score)
                        && matches.iter().all(|seen| seen.request != m.request)
                    {
                        matches.push(m);
                    }
                }
            }
            matches
        })
        .collect();

    let mut results = Vec::new();
    if prefer_lists {
        results.extend(list_results);
        results.extend(surah_results);
    } else {
        results.extend(surah_results);
        results.extend(list_results);
    }

    if results.is_empty()
        && (artist.is_none() || artist_is_android_hint)
        && let Some(spoken) = best_voice_reciter(&name, snapshot)
        && let Some(m) = voice_reciter_match(spoken, snapshot, 85)
    {
        results.push(m);
    }

    results.truncate(limit);
    results
}

fn best_voice_reciter<'a>(
    query: &str,
    snapshot: &'a CarSnapshotDocument,
) -> Option<&'a CarReciter> {
    let mut best: Option<(&'a CarReciter, u32)> = None;
    for r in &snapshot.reciters {
        let score = car_voice_reciter_score(query, r);
        if score < 60 {
            continue;
        }
        let replace = match best {
            None => true,
            Some((prev, prev_score)) => {
                score > prev_score || (score == prev_score && r.is_favorite && !prev.is_favorite)
            }
        };
        if replace {
            best = Some((r, score));
        }
    }
    best.map(|(r, _)| r)
}

fn fullest_rewayah_for_surah(reciter: &CarReciter, surah_id: u16) -> Option<&CarRewayah> {
    first_fullest(
        reciter
            .rewayat
            .iter()
            .filter(|rw| rw.surah_ids.contains(&surah_id)),
        |rw| rw.surah_ids.len(),
    )
}

fn voice_surah_match_by(
    surah: &CarSurah,
    reciter: &CarReciter,
    score: u32,
) -> Option<CarVoiceMatch> {
    let rw = fullest_rewayah_for_surah(reciter, surah.id)?;
    Some(CarVoiceMatch {
        request: CarPlayRequest::Surah {
            reciter_id: reciter.id.clone(),
            rewayat_id: rw.id.clone(),
            surah_id: surah.id,
            start_at: None,
        },
        identifier: format!("surah:{}:{}:{}", reciter.id, rw.id, surah.id),
        title: surah.name.clone(),
        artist: Some(reciter.name.clone()),
        artwork: CarArtwork::Surah { surah_id: surah.id },
        kind: CarVoiceMatchKind::Item,
        score,
    })
}

fn voice_surah_match(
    surah: &CarSurah,
    preferred: Option<&CarReciter>,
    snapshot: &CarSnapshotDocument,
    score: u32,
) -> Option<CarVoiceMatch> {
    let mut candidates: Vec<&CarReciter> = Vec::new();
    if let Some(p) = preferred {
        candidates.push(p);
    }
    if let Some(top_id) = snapshot.top_reciter_id.as_deref()
        && let Some(top) = snapshot.reciters.iter().find(|r| r.id == top_id)
    {
        candidates.push(top);
    }
    candidates.extend(snapshot.reciters.iter().filter(|r| r.is_favorite));
    candidates.extend(snapshot.reciters.iter());

    candidates
        .into_iter()
        .find_map(|r| voice_surah_match_by(surah, r, score))
}

fn voice_list_match(list: &CarList, shuffle: bool, score: u32) -> Option<CarVoiceMatch> {
    let first = list.items.first()?;
    let CarItemAction::Play { request } = &first.action else {
        return None;
    };
    let adjusted = match request {
        CarPlayRequest::Loved { .. } => CarPlayRequest::Loved {
            shuffle: shuffle.then_some(true),
            start_index: Some(0),
        },
        CarPlayRequest::Downloads { .. } => CarPlayRequest::Downloads {
            start_index: Some(0),
        },
        CarPlayRequest::Uploads { .. } => CarPlayRequest::Uploads {
            start_index: Some(0),
        },
        CarPlayRequest::Playlist {
            playlist_id,
            system,
            ..
        } => CarPlayRequest::Playlist {
            playlist_id: playlist_id.clone(),
            system: *system,
            start_index: Some(0),
        },
        other => other.clone(),
    };
    Some(CarVoiceMatch {
        request: adjusted,
        identifier: format!("list:{}", list.id),
        title: list.title.clone(),
        artist: None,
        artwork: first.artwork.clone(),
        kind: CarVoiceMatchKind::Playlist,
        score,
    })
}

fn voice_reciter_match(
    reciter: &CarReciter,
    snapshot: &CarSnapshotDocument,
    score: u32,
) -> Option<CarVoiceMatch> {
    if let Some(sec) = snapshot
        .home
        .sections
        .iter()
        .find(|s| s.id == "jump-back-in")
    {
        for item in &sec.items {
            if item.subtitle.as_deref() == Some(reciter.name.as_str())
                && let CarItemAction::Play { ref request } = item.action
            {
                return Some(CarVoiceMatch {
                    request: request.clone(),
                    identifier: format!("recent:{}", item.id),
                    title: item.title.clone(),
                    artist: Some(reciter.name.clone()),
                    artwork: item.artwork.clone(),
                    kind: CarVoiceMatchKind::Item,
                    score,
                });
            }
        }
    }
    let rw = first_fullest(reciter.rewayat.iter(), |w| w.surah_ids.len())?;
    let &surah_id = rw.surah_ids.iter().min()?;
    let surah = snapshot.surahs.iter().find(|s| s.id == surah_id)?;
    voice_surah_match(surah, Some(reciter), snapshot, score)
}

fn voice_resume_match(snapshot: &CarSnapshotDocument) -> Option<CarVoiceMatch> {
    let first = snapshot
        .home
        .sections
        .iter()
        .find(|s| s.id == "jump-back-in")
        .and_then(|s| s.items.first())?;
    Some(CarVoiceMatch {
        request: CarPlayRequest::Resume {
            recitation_id: None,
        },
        identifier: "resume".to_owned(),
        title: first.title.clone(),
        artist: first.subtitle.clone(),
        artwork: first.artwork.clone(),
        kind: CarVoiceMatchKind::Item,
        score: 100,
    })
}
