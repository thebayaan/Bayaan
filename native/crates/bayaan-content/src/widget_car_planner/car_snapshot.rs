//! Car snapshot builder and snapshot coverage validation.

use super::*;

/// Builds the deterministic CarPlay & Android Auto snapshot (`IR-AND-003` + M9).
pub fn build_car_snapshot(
    input: &CarSnapshotInput,
    time: &LocalTimeContext,
) -> BayaanResult<CarSnapshotDocument> {
    time.validate()?;

    let surahs: Vec<CarSurah> = all_surahs()
        .iter()
        .map(|s| CarSurah {
            id: s.id,
            name: s.name.clone(),
            name_arabic: s.name_arabic.clone(),
            translation: s.translated_name_english.clone(),
            verses_count: s.verses_count,
        })
        .collect();
    let surah_name_of = |id: u16| -> String {
        surahs
            .get(usize::from(id.saturating_sub(1)))
            .map_or_else(|| format!("Surah {id}"), |s| s.name.clone())
    };

    // Build downloaded keys set for O(1) per-item download status checks.
    let mut downloaded_set: BTreeSet<String> = BTreeSet::new();
    for d in input.downloads.iter().filter(|d| d.completed) {
        if (1..=TOTAL_SURAHS).contains(&d.surah_id) {
            downloaded_set.insert(car_download_key(&d.reciter_id, &d.rewayat_id, d.surah_id));
        }
    }
    let downloaded_keys: Vec<String> = downloaded_set.iter().cloned().collect();

    // Favorites first, then non-favorites alphabetically, hard-capped at CAR_MAX_RECITERS (250).
    let mut fav_reciters: Vec<&PlannerReciterInput> =
        input.reciters.iter().filter(|r| r.is_favorite).collect();
    let mut non_fav_reciters: Vec<&PlannerReciterInput> =
        input.reciters.iter().filter(|r| !r.is_favorite).collect();
    non_fav_reciters.sort_by_key(|a| a.name.to_ascii_lowercase());

    let total_reciters_before_cap = fav_reciters.len() + non_fav_reciters.len();
    fav_reciters.extend(non_fav_reciters);
    let reciters: Vec<CarReciter> = fav_reciters
        .into_iter()
        .take(CAR_MAX_RECITERS)
        .map(|r| CarReciter {
            id: r.id.clone(),
            name: r.name.clone(),
            artwork: reciter_car_artwork(r),
            is_favorite: r.is_favorite,
            rewayat: r
                .rewayat
                .iter()
                .map(|rw| CarRewayah {
                    id: rw.id.clone(),
                    name: rw.name.clone(),
                    style: rw.style.clone(),
                    surah_ids: available_surah_ids(rw),
                })
                .collect(),
        })
        .collect();

    // Recent cards, newest first: one per reciter and one per playable upload
    // (`recentlyPlayedStore.ts`, `uploads.ts:isCarRecent`). Listening history has a row per surah,
    // so one long sitting would otherwise fill the whole row with a single reciter.
    let mut recent_sorted: Vec<&PlannerTrackInput> = input.recent_tracks.iter().collect();
    recent_sorted.sort_by_key(|b| std::cmp::Reverse(b.timestamp_ms));
    let mut seen_recents: HashSet<(bool, &str)> = HashSet::new();
    let recent_cards: Vec<&PlannerTrackInput> = recent_sorted
        .into_iter()
        .enumerate()
        .filter(|(row, t)| {
            if t.is_user_upload {
                t.user_recitation_id.as_deref().is_some_and(|uid| {
                    *row < CAR_RESUME_HISTORY_ROWS
                        && input.uploads.iter().any(|u| u.id == uid && u.playable)
                        && seen_recents.insert((true, uid))
                })
            } else {
                (1..=TOTAL_SURAHS).contains(&t.surah_id)
                    && seen_recents.insert((false, t.reciter_id.as_str()))
            }
        })
        .map(|(_, t)| t)
        .collect();

    // Top reciter: the latest catalog recent's, else the default reciter.
    let last_played = recent_cards
        .iter()
        .copied()
        .find(|t| !t.is_user_upload)
        .and_then(|t| {
            let rec = input.reciters.iter().find(|r| r.id == t.reciter_id)?;
            let rw = find_best_rewayah(rec, t.rewayat_id.as_deref())?;
            Some((t, rec, rw))
        });
    let top_reciter_pair: Option<(&PlannerReciterInput, &PlannerRewayahInput)> =
        last_played.map(|(_, rec, rw)| (rec, rw)).or_else(|| {
            let rec = default_car_reciter(input)?;
            Some((rec, find_best_rewayah(rec, None)?))
        });

    let top_reciter_id = top_reciter_pair.map(|(r, _)| r.id.clone());
    let top_rewayat_id = top_reciter_pair.map(|(_, rw)| rw.id.clone());

    // Build Jump Back In (max 10) with completion status + download status.
    let mut jump_back_in: Vec<CarItem> = Vec::new();
    for t in recent_cards.iter().take(CAR_JUMP_BACK_IN_LIMIT) {
        let (completion_status, clamped_progress) = car_completion_for_progress(Some(t.progress));
        let duration = t
            .duration_sec
            .is_finite()
            .then_some(t.duration_sec.max(0.0));
        if t.is_user_upload {
            let Some(uid) = t.user_recitation_id.as_deref() else {
                continue;
            };
            let Some(upload) = input.uploads.iter().find(|u| u.id == uid && u.playable) else {
                continue;
            };
            jump_back_in.push(CarItem {
                id: format!("recent:upload:{}", upload.id),
                title: upload_title(upload),
                subtitle: Some(upload_subtitle(upload, &input.reciters)),
                artwork: upload_artwork(upload),
                progress: clamped_progress,
                duration,
                completion_status,
                is_downloaded: true,
                action: CarItemAction::Play {
                    request: CarPlayRequest::Resume {
                        recitation_id: Some(upload.id.clone()),
                    },
                },
            });
            continue;
        }
        let rewayat_id = t
            .rewayat_id
            .clone()
            .or_else(|| {
                input
                    .reciters
                    .iter()
                    .find(|r| r.id == t.reciter_id)
                    .and_then(|r| r.rewayat.first().map(|rw| rw.id.clone()))
            })
            .unwrap_or_default();
        let is_downloaded =
            downloaded_set.contains(&car_download_key(&t.reciter_id, &rewayat_id, t.surah_id));
        let start_at = clamped_progress
            .zip(duration)
            .map(|(p, d)| (p * d).max(0.0));
        jump_back_in.push(CarItem {
            id: format!("recent:{}:{}:{}", t.reciter_id, rewayat_id, t.surah_id),
            title: surah_name_of(t.surah_id),
            subtitle: Some(t.reciter_name.clone()).filter(|name| !name.is_empty()),
            artwork: CarArtwork::Surah {
                surah_id: t.surah_id,
            },
            progress: clamped_progress,
            duration,
            completion_status,
            is_downloaded,
            action: CarItemAction::Play {
                request: CarPlayRequest::Surah {
                    reciter_id: t.reciter_id.clone(),
                    rewayat_id,
                    surah_id: t.surah_id,
                    start_at,
                },
            },
        });
    }

    // Build Loved list.
    let mut loved_sorted: Vec<&PlannerLovedTrackInput> = input
        .loved_tracks
        .iter()
        .filter(|t| !t.is_user_upload)
        .collect();
    loved_sorted.sort_by_key(|b| std::cmp::Reverse(b.timestamp_ms));
    let mut loved_items = Vec::new();
    for l in loved_sorted {
        let Some(rec) = input.reciters.iter().find(|r| r.id == l.reciter_id) else {
            continue;
        };
        if !(1..=TOTAL_SURAHS).contains(&l.surah_id) {
            continue;
        }
        let idx = loved_items.len();
        loved_items.push(CarItem {
            id: format!("loved:{}:{}:{}", l.reciter_id, l.rewayat_id, l.surah_id),
            title: surah_name_of(l.surah_id),
            subtitle: Some(rec.name.clone()),
            artwork: CarArtwork::Surah {
                surah_id: l.surah_id,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: downloaded_set.contains(&car_download_key(
                &l.reciter_id,
                &l.rewayat_id,
                l.surah_id,
            )),
            action: CarItemAction::Play {
                request: CarPlayRequest::Loved {
                    shuffle: None,
                    start_index: Some(idx),
                },
            },
        });
    }
    let loved_list = CarList {
        id: "loved".to_owned(),
        title: "Loved".to_owned(),
        items: loved_items,
    };

    // Build Downloads list.
    let mut download_items = Vec::new();
    for d in input.downloads.iter().filter(|d| d.completed) {
        let Some(rec) = input.reciters.iter().find(|r| r.id == d.reciter_id) else {
            continue;
        };
        if !(1..=TOTAL_SURAHS).contains(&d.surah_id) {
            continue;
        }
        let idx = download_items.len();
        download_items.push(CarItem {
            id: format!("download:{}:{}:{}", d.reciter_id, d.rewayat_id, d.surah_id),
            title: surah_name_of(d.surah_id),
            subtitle: Some(rec.name.clone()),
            artwork: CarArtwork::Surah {
                surah_id: d.surah_id,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: true,
            action: CarItemAction::Play {
                request: CarPlayRequest::Downloads {
                    start_index: Some(idx),
                },
            },
        });
    }
    let downloads_list = CarList {
        id: "downloads".to_owned(),
        title: "Downloads".to_owned(),
        items: download_items,
    };

    // Build Uploads list.
    let playable_uploads: Vec<(&PlannerUploadInput, String, String)> = input
        .uploads
        .iter()
        .filter(|u| u.playable)
        .map(|u| (u, upload_title(u), upload_subtitle(u, &input.reciters)))
        .collect();
    let mut upload_label_counts: BTreeMap<(&str, &str), usize> = BTreeMap::new();
    for (_, title, subtitle) in &playable_uploads {
        *upload_label_counts.entry((title, subtitle)).or_default() += 1;
    }
    let upload_items: Vec<CarItem> = playable_uploads
        .iter()
        .enumerate()
        .map(|(idx, (u, title, subtitle))| CarItem {
            id: format!("upload:{}", u.id),
            title: title.clone(),
            // Rows that read the same get their upload date, so the driver can tell them apart.
            subtitle: Some(
                if upload_label_counts
                    .get(&(title.as_str(), subtitle.as_str()))
                    .is_some_and(|&n| n > 1)
                {
                    let date = format_upload_date(u.created_at_ms, time.tz_offset_seconds);
                    format!("{subtitle} \u{b7} {date}")
                } else {
                    subtitle.clone()
                },
            ),
            artwork: upload_artwork(u),
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: true,
            action: CarItemAction::Play {
                request: CarPlayRequest::Uploads {
                    start_index: Some(idx),
                },
            },
        })
        .collect();
    let uploads_list = CarList {
        id: "uploads".to_owned(),
        title: "Uploads".to_owned(),
        items: upload_items,
    };

    // Build user & system playlist lists.
    let mut playlist_lists: Vec<CarList> = Vec::new();
    for p in &input.user_playlists {
        let mut sorted = p.items.clone();
        sorted.sort_by_key(|i| i.order_index);
        let mut items = Vec::new();
        for it in sorted
            .into_iter()
            .filter(|i| i.user_recitation_id.is_none())
        {
            let Some(rec) = input.reciters.iter().find(|r| r.id == it.reciter_id) else {
                continue;
            };
            if !(1..=TOTAL_SURAHS).contains(&it.surah_id) {
                continue;
            }
            let rw_id = it.rewayat_id.as_deref().unwrap_or("");
            let idx = items.len();
            items.push(CarItem {
                id: format!("pl:{}:{}", p.id, it.id),
                title: surah_name_of(it.surah_id),
                subtitle: Some(rec.name.clone()),
                artwork: CarArtwork::Surah {
                    surah_id: it.surah_id,
                },
                progress: None,
                duration: None,
                completion_status: CarCompletionStatus::NotPlayed,
                is_downloaded: downloaded_set.contains(&car_download_key(
                    &it.reciter_id,
                    rw_id,
                    it.surah_id,
                )),
                action: CarItemAction::Play {
                    request: CarPlayRequest::Playlist {
                        playlist_id: p.id.clone(),
                        system: false,
                        start_index: Some(idx),
                    },
                },
            });
        }
        playlist_lists.push(CarList {
            id: format!("playlist:{}", p.id),
            title: p.name.clone(),
            items,
        });
    }

    let mut sys_sorted = input.system_playlists.clone();
    sys_sorted.sort_by_key(|p| p.order);
    let top_surah_ids: Vec<u16> = top_reciter_pair
        .map(|(_, rw)| available_surah_ids(rw))
        .unwrap_or_default();
    for p in &sys_sorted {
        let mut items = Vec::new();
        for (sid, maybe_rid) in &p.items {
            if !(1..=TOTAL_SURAHS).contains(sid) {
                continue;
            }
            let rec_id = match maybe_rid.as_deref() {
                Some(r) => r,
                None => match top_reciter_id.as_deref() {
                    Some(top) if top_surah_ids.contains(sid) => top,
                    _ => continue,
                },
            };
            let Some(rec) = input.reciters.iter().find(|r| r.id == rec_id) else {
                continue;
            };
            let idx = items.len();
            items.push(CarItem {
                id: format!("sys:{}:{sid}", p.id),
                title: surah_name_of(*sid),
                subtitle: Some(rec.name.clone()),
                artwork: CarArtwork::Surah { surah_id: *sid },
                progress: None,
                duration: None,
                completion_status: CarCompletionStatus::NotPlayed,
                is_downloaded: false,
                action: CarItemAction::Play {
                    request: CarPlayRequest::Playlist {
                        playlist_id: p.id.clone(),
                        system: true,
                        start_index: Some(idx),
                    },
                },
            });
        }
        playlist_lists.push(CarList {
            id: format!("system:{}", p.id),
            title: p.title.clone(),
            items,
        });
    }

    let non_empty_playlist_ids: HashSet<String> = playlist_lists
        .iter()
        .filter(|l| !l.items.is_empty())
        .map(|l| l.id.clone())
        .collect();

    let mut playlist_entries: Vec<CarItem> = input
        .user_playlists
        .iter()
        .filter(|p| non_empty_playlist_ids.contains(&format!("playlist:{}", p.id)))
        .map(|p| CarItem {
            id: format!("playlist:{}", p.id),
            title: p.name.clone(),
            subtitle: Some(count_label(p.items.len(), "surah")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Playlist,
                hex: Some(p.color.clone()),
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: format!("playlist:{}", p.id),
                },
            },
        })
        .collect();
    for p in &sys_sorted {
        let lid = format!("system:{}", p.id);
        if non_empty_playlist_ids.contains(&lid) {
            playlist_entries.push(CarItem {
                id: lid.clone(),
                title: p.title.clone(),
                subtitle: Some(p.subtitle.clone()).filter(|s| !s.is_empty()),
                artwork: CarArtwork::Icon {
                    name: CarIconName::Playlist,
                    hex: Some(p.background_color.clone()),
                },
                progress: None,
                duration: None,
                completion_status: CarCompletionStatus::NotPlayed,
                is_downloaded: false,
                action: CarItemAction::Browse {
                    target: CarBrowseTarget::List { list_id: lid },
                },
            });
        }
    }

    // Build Favorite Reciters browse items.
    let favorite_reciter_items: Vec<CarItem> = reciters
        .iter()
        .filter(|r| r.is_favorite)
        .map(|r| CarItem {
            id: format!("reciter:{}", r.id),
            title: r.name.clone(),
            subtitle: None,
            artwork: r.artwork.clone(),
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::Reciter {
                    reciter_id: r.id.clone(),
                },
            },
        })
        .collect();

    // Situational "For right now" cards (`situational.ts`).
    let mut for_now: Vec<CarItem> = Vec::new();
    if let Some(first_recent) = jump_back_in.first() {
        for_now.push(CarItem {
            id: "now:resume".to_owned(),
            title: first_recent.title.clone(),
            subtitle: Some("Resume".to_owned()),
            artwork: first_recent.artwork.clone(),
            progress: first_recent.progress,
            duration: first_recent.duration,
            completion_status: first_recent.completion_status,
            is_downloaded: first_recent.is_downloaded,
            action: CarItemAction::Play {
                request: CarPlayRequest::Resume {
                    recitation_id: None,
                },
            },
        });
    }
    let surah_card = |id: String,
                      surah_id: u16,
                      subtitle: String,
                      rec: &PlannerReciterInput,
                      rw: &PlannerRewayahInput| CarItem {
        id,
        title: surah_name_of(surah_id),
        subtitle: Some(subtitle),
        artwork: CarArtwork::Surah { surah_id },
        progress: None,
        duration: None,
        completion_status: CarCompletionStatus::NotPlayed,
        is_downloaded: downloaded_set.contains(&car_download_key(&rec.id, &rw.id, surah_id)),
        action: CarItemAction::Play {
            request: CarPlayRequest::Surah {
                reciter_id: rec.id.clone(),
                rewayat_id: rw.id.clone(),
                surah_id,
                start_at: None,
            },
        },
    };
    let top_surah_card = |id: &str, surah_id: u16, subtitle: &str| {
        top_reciter_pair
            .filter(|_| top_surah_ids.contains(&surah_id))
            .map(|(rec, rw)| surah_card(id.to_owned(), surah_id, subtitle.to_owned(), rec, rw))
    };
    let playlist_card = |id: &str, playlist_id: &str| {
        let playlist = sys_sorted.iter().find(|p| p.id == playlist_id)?;
        let list_id = format!("system:{playlist_id}");
        let list = playlist_lists
            .iter()
            .find(|l| l.id == list_id && !l.items.is_empty())?;
        Some(CarItem {
            id: id.to_owned(),
            title: playlist.title.clone(),
            subtitle: Some(count_label(list.items.len(), "surah")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Playlist,
                hex: Some(playlist.background_color.clone()),
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Play {
                request: CarPlayRequest::Playlist {
                    playlist_id: playlist.id.clone(),
                    system: true,
                    start_index: None,
                },
            },
        })
    };
    if time.is_friday_kahf_window() {
        for_now.extend(top_surah_card("now:kahf", 18, "Friday"));
    }
    match time.hour {
        4..=10 => for_now.extend(playlist_card("now:morning", "morning-reflections")),
        11..=16 => for_now.extend(playlist_card("now:afternoon", "quick-listen")),
        17..=20 => for_now.extend(playlist_card("now:evening", "evening-serenity")),
        _ => {
            for_now.extend(top_surah_card("now:mulk", 67, "Bedtime"));
            for_now.extend(playlist_card("now:evening", "evening-serenity"));
        }
    }
    if let Some((track, rec, rw)) = last_played
        && car_completion_for_progress(Some(track.progress)).0 == CarCompletionStatus::FullyPlayed
        && let Some(next) = available_surah_ids(rw)
            .into_iter()
            .find(|id| *id > track.surah_id)
    {
        let card = surah_card("now:upnext".to_owned(), next, "Up next".to_owned(), rec, rw);
        for_now.push(card);
    }
    if !loved_list.items.is_empty() {
        for_now.push(CarItem {
            id: "now:shuffle-loved".to_owned(),
            title: "Loved".to_owned(),
            subtitle: Some("Shuffle".to_owned()),
            artwork: CarArtwork::Icon {
                name: CarIconName::Loved,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Play {
                request: CarPlayRequest::Loved {
                    shuffle: Some(true),
                    start_index: None,
                },
            },
        });
    }

    let surprise_items = if !reciters.is_empty() {
        vec![CarItem {
            id: "surprise:random".to_owned(),
            title: "Surprise me".to_owned(),
            subtitle: Some("Any surah, any reciter".to_owned()),
            artwork: CarArtwork::Icon {
                name: CarIconName::Random,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Play {
                request: CarPlayRequest::Random,
            },
        }]
    } else {
        Vec::new()
    };

    // "On repeat": the surahs listened to on the most days, each with the reciter it was last
    // played with, else the top reciter.
    let mut on_repeat_counts: Vec<PlannerSurahPlayCount> = input
        .play_counts
        .iter()
        .copied()
        .filter(|c| c.days >= CAR_ON_REPEAT_MIN_DAYS && (1..=TOTAL_SURAHS).contains(&c.surah_id))
        .collect();
    on_repeat_counts.sort_by_key(|c| std::cmp::Reverse((c.days, c.last_played_ms)));
    let on_repeat: Vec<CarItem> = on_repeat_counts
        .iter()
        .filter_map(|c| {
            let (rec, rw) = recent_cards
                .iter()
                .find(|t| !t.is_user_upload && t.surah_id == c.surah_id)
                .and_then(|t| {
                    let rec = input.reciters.iter().find(|r| r.id == t.reciter_id)?;
                    Some((rec, find_best_rewayah(rec, t.rewayat_id.as_deref())?))
                })
                .filter(|(_, rw)| available_surah_ids(rw).contains(&c.surah_id))
                .or_else(|| top_reciter_pair.filter(|_| top_surah_ids.contains(&c.surah_id)))?;
            let id = format!("repeat:{}", c.surah_id);
            Some(surah_card(id, c.surah_id, rec.name.clone(), rec, rw))
        })
        .take(CAR_PERSONALIZED_CARD_LIMIT)
        .collect();

    // "More from <top reciter>": well-known surahs that are not already a recent card.
    let recent_surah_ids: HashSet<u16> = recent_cards
        .iter()
        .filter(|t| !t.is_user_upload)
        .take(CAR_JUMP_BACK_IN_LIMIT)
        .map(|t| t.surah_id)
        .collect();
    let (more_from_title, more_from) = match top_reciter_pair {
        Some((rec, rw)) => (
            format!("More from {}", rec.name),
            CAR_POPULAR_SURAH_IDS
                .into_iter()
                .filter(|id| top_surah_ids.contains(id) && !recent_surah_ids.contains(id))
                .take(CAR_PERSONALIZED_CARD_LIMIT)
                .map(|id| {
                    let translation = surahs
                        .get(usize::from(id - 1))
                        .map_or_else(String::new, |s| s.translation.clone());
                    surah_card(format!("more:{}:{id}", rec.id), id, translation, rec, rw)
                })
                .collect(),
        ),
        None => (String::new(), Vec::new()),
    };

    let sections: Vec<CarSection> = vec![
        CarSection {
            id: "for-now".to_owned(),
            title: "For right now".to_owned(),
            style: CarSectionStyle::Cards,
            items: for_now,
        },
        CarSection {
            id: "surprise".to_owned(),
            title: String::new(),
            style: CarSectionStyle::Rows,
            items: surprise_items,
        },
        CarSection {
            id: "jump-back-in".to_owned(),
            title: "Jump back in".to_owned(),
            style: CarSectionStyle::Rows,
            items: jump_back_in.clone(),
        },
        CarSection {
            id: "on-repeat".to_owned(),
            title: "On repeat".to_owned(),
            style: CarSectionStyle::Cards,
            items: on_repeat,
        },
        CarSection {
            id: "more-from".to_owned(),
            title: more_from_title,
            style: CarSectionStyle::Cards,
            items: more_from,
        },
        CarSection {
            id: "your-reciters".to_owned(),
            title: "Your reciters".to_owned(),
            style: CarSectionStyle::Circles,
            items: favorite_reciter_items.clone(),
        },
        CarSection {
            id: "your-playlists".to_owned(),
            title: "Your playlists".to_owned(),
            style: CarSectionStyle::Rows,
            items: playlist_entries.clone(),
        },
    ]
    .into_iter()
    .filter(|s| !s.items.is_empty())
    .collect();

    // Library root entries.
    let mut library = vec![
        CarItem {
            id: "lib:loved".to_owned(),
            title: "Loved".to_owned(),
            subtitle: Some(count_label(loved_list.items.len(), "surah")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Loved,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: "loved".to_owned(),
                },
            },
        },
        CarItem {
            id: "lib:playlists".to_owned(),
            title: "Playlists".to_owned(),
            subtitle: Some(count_label(playlist_entries.len(), "playlist")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Playlists,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: "playlists".to_owned(),
                },
            },
        },
        CarItem {
            id: "lib:downloads".to_owned(),
            title: "Downloads".to_owned(),
            subtitle: Some(count_label(downloads_list.items.len(), "surah")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Downloads,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: "downloads".to_owned(),
                },
            },
        },
    ];
    if input.uploads_enabled {
        library.push(CarItem {
            id: "lib:uploads".to_owned(),
            title: "Uploads".to_owned(),
            subtitle: Some(count_label(uploads_list.items.len(), "recitation")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Uploads,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: "uploads".to_owned(),
                },
            },
        });
    }
    library.push(CarItem {
        id: "lib:favorite-reciters".to_owned(),
        title: "Favorite reciters".to_owned(),
        subtitle: Some(count_label(favorite_reciter_items.len(), "reciter")),
        artwork: CarArtwork::Icon {
            name: CarIconName::Reciters,
            hex: None,
        },
        progress: None,
        duration: None,
        completion_status: CarCompletionStatus::NotPlayed,
        is_downloaded: false,
        action: CarItemAction::Browse {
            target: CarBrowseTarget::List {
                list_id: "favorite-reciters".to_owned(),
            },
        },
    });

    let mut lists: BTreeMap<String, CarList> = BTreeMap::new();
    lists.insert("loved".to_owned(), loved_list);
    lists.insert("downloads".to_owned(), downloads_list);
    if input.uploads_enabled {
        lists.insert("uploads".to_owned(), uploads_list);
    }
    lists.insert(
        "playlists".to_owned(),
        CarList {
            id: "playlists".to_owned(),
            title: "Playlists".to_owned(),
            items: playlist_entries,
        },
    );
    lists.insert(
        "favorite-reciters".to_owned(),
        CarList {
            id: "favorite-reciters".to_owned(),
            title: "Favorite reciters".to_owned(),
            items: favorite_reciter_items,
        },
    );
    for pl in playlist_lists {
        if !pl.items.is_empty() {
            lists.insert(pl.id.clone(), pl);
        }
    }

    let search_recents: Vec<CarItem> = jump_back_in
        .into_iter()
        .take(CAR_SEARCH_RECENTS_LIMIT)
        .collect();

    let mut voice_search = build_car_voice_search_metadata(&reciters, &lists, surahs.len() as u16);
    // A curated playlist listed under a translated name still answers to its English one.
    for p in &sys_sorted {
        let list_id = format!("system:{}", p.id);
        if let Some(spec) = system_playlist_by_id(&p.id)
            && spec.title != p.title
            && lists.contains_key(&list_id)
        {
            voice_search
                .list_aliases
                .insert(list_id, vec![car_voice_normalize(spec.title)]);
        }
    }

    Ok(CarSnapshotDocument {
        version: CAR_SNAPSHOT_VERSION,
        generated_at_ms: input.now_unix_ms,
        local_ymd: time.date_ymd(),
        tabs: [
            CarTabKind::Home,
            CarTabKind::Library,
            CarTabKind::Reciters,
            CarTabKind::Surahs,
        ],
        top_reciter_id,
        top_rewayat_id,
        home: CarHome { sections },
        library,
        lists,
        reciters,
        total_reciters_before_cap,
        surahs,
        juz: build_car_juz_groups(),
        juz_30: build_car_all_30_juz_groups(),
        downloaded_keys,
        surah_artwork_base: normalize_surah_artwork_base(input.surah_artwork_base.as_deref()),
        search_recents,
        voice_search,
    })
}

/// Coverage audit report proving `IR-AND-003` CarPlay & Android Auto snapshot parity.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CarCoverageReport {
    pub root_tabs: Vec<CarTabKind>,
    pub reciters_count: usize,
    pub surahs_count: usize,
    pub juz_span_complete: bool,
    pub juz_30_count: usize,
    pub search_recents_count: usize,
    pub surah_artwork_base: String,
    pub voice_aliases_present: bool,
    pub errors: Vec<String>,
}

impl CarCoverageReport {
    pub fn is_valid(&self) -> bool {
        self.errors.is_empty()
    }
}

/// Validates a [`CarSnapshotDocument`] against every `IR-AND-003` & M9 CarPlay/Auto contract rule.
pub fn validate_car_snapshot_coverage(snapshot: &CarSnapshotDocument) -> CarCoverageReport {
    let mut errors = Vec::new();
    if snapshot.version != CAR_SNAPSHOT_VERSION {
        errors.push(format!("version must be {CAR_SNAPSHOT_VERSION}"));
    }
    if snapshot.tabs
        != [
            CarTabKind::Home,
            CarTabKind::Library,
            CarTabKind::Reciters,
            CarTabKind::Surahs,
        ]
    {
        errors.push("tabs must be exact [Home, Library, Reciters, Surahs]".to_owned());
    }
    if snapshot.reciters.len() > CAR_MAX_RECITERS {
        errors.push(format!(
            "reciters count {} exceeds cap {CAR_MAX_RECITERS}",
            snapshot.reciters.len()
        ));
    }
    if snapshot.surahs.len() != usize::from(TOTAL_SURAHS) {
        errors.push(format!(
            "surahs count {} must equal {TOTAL_SURAHS}",
            snapshot.surahs.len()
        ));
    }
    if !snapshot.surah_artwork_base.starts_with("https://")
        || !snapshot.surah_artwork_base.ends_with('/')
    {
        errors.push(format!(
            "surah_artwork_base '{}' must be https URL ending in '/'",
            snapshot.surah_artwork_base
        ));
    }
    if snapshot.search_recents.len() > CAR_SEARCH_RECENTS_LIMIT {
        errors.push(format!(
            "search_recents count {} exceeds {CAR_SEARCH_RECENTS_LIMIT}",
            snapshot.search_recents.len()
        ));
    }
    let covered_surahs: BTreeSet<u16> = snapshot
        .juz
        .iter()
        .flat_map(|g| g.surah_ids.iter().copied())
        .collect();
    let juz_span_complete = covered_surahs.len() == usize::from(TOTAL_SURAHS)
        && snapshot.juz.first().is_some_and(|g| g.number == 1)
        && snapshot.juz.last().is_some_and(|g| g.end_number == 30);
    if !juz_span_complete {
        errors.push("juz groups must span Juz 1..=30 and cover all 114 surahs".to_owned());
    }
    if snapshot.juz_30.len() != 30 {
        errors.push(format!(
            "juz_30 count {} must equal 30",
            snapshot.juz_30.len()
        ));
    }
    let voice_aliases_present = snapshot.voice_search.list_aliases.contains_key("loved")
        && snapshot.voice_search.list_aliases.contains_key("downloads")
        && snapshot.voice_search.list_aliases.contains_key("uploads");
    if !voice_aliases_present {
        errors.push("voice_search.list_aliases missing loved/downloads/uploads".to_owned());
    }

    CarCoverageReport {
        root_tabs: snapshot.tabs.to_vec(),
        reciters_count: snapshot.reciters.len(),
        surahs_count: snapshot.surahs.len(),
        juz_span_complete,
        juz_30_count: snapshot.juz_30.len(),
        search_recents_count: snapshot.search_recents.len(),
        surah_artwork_base: snapshot.surah_artwork_base.clone(),
        voice_aliases_present,
        errors,
    }
}
