//! Builders of the widget snapshot, content and catalogue documents, including the
//! tasbeeh catalogue.

use super::*;

/// Builds `snapshot.json` v1 deterministically from [`WidgetBundleInput`] and [`LocalTimeContext`].
pub fn build_widget_snapshot_document(
    input: &WidgetBundleInput,
    time: &LocalTimeContext,
) -> BayaanResult<WidgetSnapshotDocument> {
    time.validate()?;
    let today = time.date_ymd();
    let sotd = widget_surah_of_the_day(time);

    let default_reciter = input
        .default_reciter_id
        .as_deref()
        .and_then(|id| {
            input
                .reciters
                .iter()
                .find(|r| r.id == id && !r.id.is_empty())
        })
        .map(|r| WidgetReciter {
            id: r.id.clone(),
            name: r.name.clone(),
            artwork_file: input
                .cached_reciter_artwork_ids
                .contains(&r.id)
                .then(|| widget_reciter_artwork_filename(&r.id)),
        });

    let track_artwork = |surah_id: u16, reciter_id: &str, is_upload: bool| -> Option<String> {
        if let Some(card_id) = widget_card_surah_id(surah_id, is_upload)
            && input.cached_surah_artwork_ids.contains(&card_id)
        {
            return Some(widget_surah_artwork_filename(card_id));
        }
        if !reciter_id.is_empty() && input.cached_reciter_artwork_ids.contains(reciter_id) {
            return Some(widget_reciter_artwork_filename(reciter_id));
        }
        None
    };

    let to_widget_track = |t: &PlannerTrackInput| -> WidgetTrack {
        let name = if !t.is_user_upload && (1..=TOTAL_SURAHS).contains(&t.surah_id) {
            let catalog_name = surah_name_or_empty(t.surah_id);
            if catalog_name.is_empty() {
                t.surah_name.clone().unwrap_or_default()
            } else {
                catalog_name
            }
        } else {
            t.surah_name.clone().unwrap_or_default()
        };
        WidgetTrack {
            surah_id: t.surah_id,
            surah_name: name,
            reciter_id: t.reciter_id.clone(),
            reciter_name: t.reciter_name.clone(),
            rewayat_id: t.rewayat_id.clone(),
            artwork_file: track_artwork(t.surah_id, &t.reciter_id, t.is_user_upload),
            is_user_upload: t.is_user_upload,
        }
    };

    let current = input.queue_tracks.get(input.current_index);

    let mut recent_sorted = input.recent_tracks.clone();
    recent_sorted.sort_by_key(|b| std::cmp::Reverse(b.timestamp_ms));
    let all_recent: Vec<WidgetTrack> = recent_sorted.iter().map(to_widget_track).collect();

    let mut up_next: Vec<WidgetTrack> = input
        .queue_tracks
        .iter()
        .skip(input.current_index.saturating_add(1))
        .take(WIDGET_UP_NEXT_LIMIT)
        .map(to_widget_track)
        .collect();

    if current.is_none()
        && up_next.is_empty()
        && all_recent.is_empty()
        && let Some(ref def) = default_reciter
    {
        up_next.push(WidgetTrack {
            surah_id: sotd,
            surah_name: surah_name_or_empty(sotd),
            reciter_id: def.id.clone(),
            reciter_name: def.name.clone(),
            rewayat_id: None,
            artwork_file: track_artwork(sotd, &def.id, false),
            is_user_upload: false,
        });
    }

    let mut reciter_recents: BTreeMap<String, Vec<WidgetTrack>> = BTreeMap::new();
    for track in &all_recent {
        if track.is_user_upload || track.reciter_id.is_empty() {
            continue;
        }
        let list = reciter_recents.entry(track.reciter_id.clone()).or_default();
        if list.len() < WIDGET_RECITER_RECENT_LIMIT {
            list.push(track.clone());
        }
    }

    let last_read = input.last_read_page.and_then(|page| {
        if !(1..=MADANI_TOTAL_PAGES).contains(&page) {
            return None;
        }
        let surah_id = resolve_last_read_surah(page, input.last_read_surah_id);
        let juz = juz_for_madani_page(page).unwrap_or(1);
        Some(WidgetLastRead {
            page,
            surah_id,
            surah_name: surah_name_or_empty(surah_id),
            juz,
            opening_text: input.last_read_opening_text.clone(),
        })
    });

    // Only expose counts belonging to `today` (`buildCatalog.ts:countsOfToday`).
    let active_counts = if input.tasbeeh_counts_day.as_deref() == Some(today.as_str()) {
        Some(&input.tasbeeh_counts)
    } else {
        None
    };
    let mut tasbeeh: BTreeMap<String, WidgetTasbeehEntry> = BTreeMap::new();
    for dhikr in build_widget_tasbeeh_catalog(&input.catalog_adhkar) {
        let count = active_counts
            .and_then(|m| m.get(&dhikr.id).copied())
            .unwrap_or(0);
        tasbeeh.insert(
            dhikr.id,
            WidgetTasbeehEntry {
                count,
                target: dhikr.repeat_count,
                day: today.clone(),
            },
        );
    }
    // Always ensure the default Tasbeeh dhikr ("91") exists when counts were provided directly.
    if tasbeeh.is_empty()
        && let Some(counts) = active_counts
    {
        for (dhikr_id, &count) in counts {
            tasbeeh.insert(
                dhikr_id.clone(),
                WidgetTasbeehEntry {
                    count,
                    target: TASBEEH_BEADS_IN_RING,
                    day: today.clone(),
                },
            );
        }
    }

    let now_playing = current.map(|t| WidgetNowPlaying {
        track: to_widget_track(t),
        is_playing: input.is_playing,
        position_sec: finite_or(input.position_sec, 0.0).max(0.0),
        duration_sec: finite_or(input.duration_sec, 0.0).max(0.0),
        rate: safe_playback_rate(input.rate),
    });

    Ok(WidgetSnapshotDocument {
        version: WIDGET_SNAPSHOT_VERSION,
        generated_at: input.now_unix_ms,
        theme: input.theme,
        now_playing,
        up_next,
        recent: all_recent.into_iter().take(WIDGET_RECENT_LIMIT).collect(),
        default_reciter,
        reciter_recents,
        last_read,
        tasbeeh,
        adhkar: input.adhkar_playback.clone(),
    })
}

/// Builds `content.json` v1 (`services/widgets/buildContent.ts`).
pub fn build_widget_content_document(input: &WidgetBundleInput) -> WidgetContentDocument {
    let reciter_name_map: BTreeMap<&str, &str> = input
        .reciters
        .iter()
        .map(|r| (r.id.as_str(), r.name.as_str()))
        .collect();

    let mut completed: Vec<&PlannerDownloadInput> =
        input.downloads.iter().filter(|d| d.completed).collect();
    completed.sort_by_key(|b| std::cmp::Reverse(b.download_date_ms));
    let download_count = completed.len();

    let downloads: Vec<WidgetShelfItem> = completed
        .into_iter()
        .filter(|d| (1..=TOTAL_SURAHS).contains(&d.surah_id))
        .take(WIDGET_SHELF_ITEM_LIMIT)
        .map(|d| WidgetShelfItem {
            surah_id: d.surah_id,
            surah_name: surah_name_or_empty(d.surah_id),
            reciter_id: d.reciter_id.clone(),
            reciter_name: reciter_name_map
                .get(d.reciter_id.as_str())
                .copied()
                .unwrap_or("")
                .to_owned(),
            rewayat_id: non_empty_opt(Some(&d.rewayat_id)),
            item_id: None,
        })
        .collect();

    let mut playlists_sorted: Vec<&PlannerUserPlaylistInput> = input.playlists.iter().collect();
    playlists_sorted.sort_by_key(|b| std::cmp::Reverse(b.updated_at_ms));
    let playlists: Vec<WidgetPlaylist> = playlists_sorted
        .into_iter()
        .take(WIDGET_PLAYLIST_LIMIT)
        .map(|p| {
            let mut sorted_items = p.items.clone();
            sorted_items.sort_by_key(|i| i.order_index);
            let items: Vec<WidgetShelfItem> = sorted_items
                .into_iter()
                .filter(|i| {
                    i.user_recitation_id.is_none() && (1..=TOTAL_SURAHS).contains(&i.surah_id)
                })
                .take(WIDGET_SHELF_ITEM_LIMIT)
                .map(|i| WidgetShelfItem {
                    surah_id: i.surah_id,
                    surah_name: surah_name_or_empty(i.surah_id),
                    reciter_id: i.reciter_id.clone(),
                    reciter_name: reciter_name_map
                        .get(i.reciter_id.as_str())
                        .copied()
                        .unwrap_or("")
                        .to_owned(),
                    rewayat_id: i.rewayat_id,
                    item_id: Some(i.id),
                })
                .collect();
            WidgetPlaylist {
                id: p.id.clone(),
                name: p.name.clone(),
                item_count: p.items.len(),
                items,
            }
        })
        .collect();

    let mut seen_spotlight: HashSet<&str> = HashSet::new();
    let mut spotlight: Vec<WidgetSpotlightReciter> = Vec::new();
    for r in input
        .reciters
        .iter()
        .filter(|r| r.is_spotlight_candidate && !r.id.is_empty())
    {
        if !seen_spotlight.insert(r.id.as_str()) {
            continue;
        }
        spotlight.push(WidgetSpotlightReciter {
            id: r.id.clone(),
            name: r.name.clone(),
            artwork_file: widget_reciter_artwork_filename(&r.id),
            surah_ids: spotlight_surah_ids_for_reciter(r),
        });
    }

    let sleep_timer_ends_at = input
        .sleep_timer_ends_at_ms
        .filter(|&ends| ends > input.now_unix_ms);

    WidgetContentDocument {
        version: WIDGET_CONTENT_VERSION,
        generated_at: input.now_unix_ms,
        downloads,
        download_count,
        playlists,
        spotlight,
        sleep_timer_ends_at,
    }
}

/// Replaces every innermost `open ... close` group with a space.
fn replace_innermost_groups(text: &str, open: char, close: char) -> String {
    let mut out = String::with_capacity(text.len());
    let mut group_start = None;
    for ch in text.chars() {
        if ch == open {
            group_start = Some(out.len());
        } else if ch == close
            && let Some(start) = group_start.take()
        {
            out.truncate(start);
            out.push(' ');
            continue;
        }
        out.push(ch);
    }
    out
}

/// Drops `( )` and `[ ]` groups, innermost first, and tidies the whitespace they leave
/// (`services/widgets/dhikrText.ts:withoutParentheticals`).
fn without_parentheticals(text: &str) -> String {
    let mut current = text.to_owned();
    loop {
        let next =
            replace_innermost_groups(&replace_innermost_groups(&current, '(', ')'), '[', ']');
        if next == current {
            break;
        }
        current = next;
    }
    let mut out = String::with_capacity(current.len());
    for word in current.split_whitespace() {
        if !out.is_empty() && !word.starts_with([',', '.', ';', ':', '!', '?', '،']) {
            out.push(' ');
        }
        out.push_str(word);
    }
    out
}

/// The dhikr itself: the `(( ))` segments of a row that opens with one, without narration,
/// additions or counts (`services/widgets/dhikrText.ts:tasbeehDisplayText`).
///
/// A row with no `((` at all is already clean text (the built-in default dhikr) and is kept.
fn tasbeeh_display_text(arabic: &str) -> Option<String> {
    let text = arabic.trim();
    if text.contains("((") && !text.starts_with("((") {
        return None;
    }
    let dhikr = parse_adhkar_arabic_segments(text, &[])
        .into_iter()
        .filter(|segment| segment.kind == AdhkarSegmentKind::Dhikr)
        .map(|segment| without_parentheticals(&segment.text))
        .filter(|segment| !segment.is_empty())
        .collect::<Vec<_>>()
        .join(" ");
    let dhikr =
        dhikr.trim_end_matches(|c: char| c.is_whitespace() || matches!(c, '.' | '،' | ',' | ':'));
    (!dhikr.is_empty()).then(|| dhikr.to_owned())
}

/// The translated dhikr without narration, counts or wrapping quotes
/// (`services/widgets/dhikrText.ts:tasbeehTranslation`).
fn tasbeeh_translation(translation: &str) -> Option<String> {
    let dhikr = segment_adhkar_translation(translation)
        .into_iter()
        .filter(|segment| segment.kind == AdhkarTranslationSegmentKind::Dhikr)
        .map(|segment| segment.text)
        .collect::<Vec<_>>()
        .join(" ");
    let cleaned = without_parentheticals(&dhikr);
    let cleaned = cleaned.trim_matches(['‘', '’', '\'', '"']).trim();
    (!cleaned.is_empty()).then(|| cleaned.to_owned())
}

/// Filters seed adhkar into the Tasbeeh widget pick list (`buildCatalog.ts:tasbeehAdhkar`).
/// Drops `repeat_count <= 1`, non-recited instruction ID `"114"`, rows that open with narration,
/// and rows whose cleaned text is empty or > 180 chars.
pub fn build_widget_tasbeeh_catalog(seed: &[PlannerDhikrCatalogInput]) -> Vec<WidgetCatalogDhikr> {
    seed.iter()
        .filter(|d| d.repeat_count > 1 && d.id != "114")
        .filter_map(|d| {
            let arabic = tasbeeh_display_text(&d.arabic)?;
            if arabic.chars().count() > WIDGET_MAX_DHIKR_CHARS {
                return None;
            }
            Some(WidgetCatalogDhikr {
                id: d.id.clone(),
                arabic,
                translation: d.translation.as_deref().and_then(tasbeeh_translation),
                repeat_count: d.repeat_count,
            })
        })
        .collect()
}

/// Builds `catalog.json` v1 + Android/iOS configuration pick lists for all 5 configure activities.
pub fn build_widget_catalog_document(
    input: &WidgetBundleInput,
    content: &WidgetContentDocument,
) -> WidgetCatalogDocument {
    let mut reciters: Vec<WidgetCatalogReciter> = input
        .reciters
        .iter()
        .filter(|r| !r.id.is_empty())
        .map(|r| WidgetCatalogReciter {
            id: r.id.clone(),
            name: r.name.clone(),
            artwork_file: widget_reciter_artwork_filename(&r.id),
        })
        .collect();
    reciters.sort_by_key(|a| a.name.to_ascii_lowercase());

    let mut library_sources = vec![WidgetLibrarySourceOption {
        id: "downloads".to_owned(),
        title: "Downloads".to_owned(),
    }];
    for pl in &content.playlists {
        library_sources.push(WidgetLibrarySourceOption {
            id: format!("playlist:{}", pl.id),
            title: pl.name.clone(),
        });
    }

    let mut ambient_options = vec!["off".to_owned()];
    ambient_options.extend(
        WidgetAmbientSound::ALL
            .iter()
            .map(|s| s.as_str().to_owned()),
    );

    WidgetCatalogDocument {
        version: WIDGET_CATALOG_VERSION,
        reciters,
        adhkar: build_widget_tasbeeh_catalog(&input.catalog_adhkar),
        surah_defaults: WIDGET_QUICK_SURAH_DEFAULTS,
        sleep_minute_options: WIDGET_SLEEP_MINUTE_OPTIONS,
        ambient_options,
        library_sources,
    }
}
