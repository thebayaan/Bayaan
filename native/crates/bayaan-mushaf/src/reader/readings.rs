//! Decoding of `dk_readings.db` slots.

use super::*;
use bayaan_models::{BayaanError, BayaanResult, RewayahId, VerseKey};
use rusqlite::Connection;
use serde::Deserialize;
use std::collections::HashMap;

/// Raw JSON shape of `dk_readings.db` `slots.data`.
#[derive(Debug, Deserialize)]
struct RawReadingsData {
    t: Vec<String>,
    g: Vec<(String, usize, Vec<u8>)>,
    #[serde(default)]
    m: HashMap<String, RawMemberOverride>,
    #[serde(default)]
    span: Option<[u32; 2]>,
    #[serde(default)]
    u: Option<Vec<u8>>,
}

#[derive(Debug, Deserialize)]
struct RawMemberOverride {
    #[serde(default)]
    x: Option<usize>,
    #[serde(default)]
    s: Option<Vec<u16>>,
    #[serde(default)]
    v: Option<i32>,
    #[serde(default)]
    w: Option<u16>,
}

pub(super) fn query_readings_info(conn: &Connection) -> BayaanResult<ReadingsDbInfo> {
    let format_str: String = conn
        .query_row("SELECT value FROM info WHERE key = 'format'", [], |r| {
            r.get(0)
        })
        .map_err(map_sqlite_err)?;
    let format = format_str
        .trim()
        .parse::<u32>()
        .map_err(|_| BayaanError::DatabaseError {
            message: format!("invalid dk_readings.db format '{format_str}'"),
        })?;

    let rewayat_str: String = conn
        .query_row("SELECT value FROM info WHERE key = 'rewayat'", [], |r| {
            r.get(0)
        })
        .map_err(map_sqlite_err)?;

    let mut rewayat = Vec::new();
    for slug in rewayat_str.split(',') {
        let trimmed = slug.trim();
        if !trimmed.is_empty() {
            rewayat.push(RewayahId::parse(trimmed)?);
        }
    }

    Ok(ReadingsDbInfo { format, rewayat })
}

pub(super) fn decode_reading_slot(
    verse_key: VerseKey,
    position: u16,
    word_id: u32,
    data_json: &str,
) -> BayaanResult<WordReadingSlot> {
    let raw: RawReadingsData =
        serde_json::from_str(data_json).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to parse dk_readings slot {verse_key}:{position}: {e}"),
        })?;

    let mut groups = Vec::with_capacity(raw.g.len());
    for (kind_code, text_idx, member_indices) in raw.g {
        let kind = match kind_code.as_str() {
            "h" => ReadingGroupKind::AsHafs,
            "d" => ReadingGroupKind::Differs,
            "o" => ReadingGroupKind::Omitted,
            other => {
                return Err(BayaanError::SerializationError {
                    message: format!("unknown reading group kind '{other}'"),
                });
            }
        };
        let text = raw.t.get(text_idx).cloned().unwrap_or_default();
        let members = member_indices
            .into_iter()
            .filter_map(RewayahId::from_readings_member_index)
            .collect();
        groups.push(ReadingGroup {
            kind,
            text,
            members,
        });
    }

    let mut member_overrides = Vec::with_capacity(raw.m.len());
    let mut sorted_keys: Vec<u8> = raw.m.keys().filter_map(|k| k.parse::<u8>().ok()).collect();
    sorted_keys.sort_unstable();
    for member_idx in sorted_keys {
        if let (Some(rewayah), Some(ov)) = (
            RewayahId::from_readings_member_index(member_idx),
            raw.m.get(&member_idx.to_string()),
        ) {
            let own_text = ov.x.and_then(|idx| raw.t.get(idx).cloned());
            member_overrides.push(MemberReadingOverride {
                rewayah,
                own_text,
                silah_indices: ov.s.clone().unwrap_or_default(),
                verse_end_override: ov.v,
                word_count_override: ov.w,
            });
        }
    }

    let merged_span = raw.span.map(|[a, b]| (a, b));
    let unnumbered_basmala_members = raw
        .u
        .unwrap_or_default()
        .into_iter()
        .filter_map(RewayahId::from_readings_member_index)
        .collect();

    Ok(WordReadingSlot {
        verse_key,
        position,
        word_id,
        texts: raw.t,
        groups,
        member_overrides,
        merged_span,
        unnumbered_basmala_members,
    })
}

pub(super) fn parse_word_location(location: &str) -> BayaanResult<(VerseKey, u16)> {
    let mut parts = location.trim().split(':');
    let s = parts
        .next()
        .and_then(|v| v.parse::<u16>().ok())
        .ok_or_else(|| BayaanError::InvalidVerseKey {
            input: location.to_owned(),
        })?;
    let a = parts
        .next()
        .and_then(|v| v.parse::<u16>().ok())
        .ok_or_else(|| BayaanError::InvalidVerseKey {
            input: location.to_owned(),
        })?;
    let w = parts
        .next()
        .and_then(|v| v.parse::<u16>().ok())
        .ok_or_else(|| BayaanError::InvalidVerseKey {
            input: location.to_owned(),
        })?;
    Ok((VerseKey::new(s, a)?, w))
}
