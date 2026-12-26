//! Per-route parsers, percent decoding and field validators used by the deep-link
//! router and the widget command parser.

use super::*;

// ── Deep-Link & Command Internal Helpers ────────────────────────────────────

pub(super) fn parse_share_handoff_deep_link(
    full_url: &str,
    source: DeepLinkSource,
) -> BayaanResult<ParsedDeepLink> {
    // Normalize `exp+bayaan://` to `bayaan://` so `bayaan_db::parse_share_extension_handoff_url`
    // handles both schemes uniformly.
    let normalized = if source == DeepLinkSource::DevScheme {
        match full_url.split_once("://") {
            Some((_, rest)) => format!("{APP_URL_SCHEME}://{rest}"),
            None => full_url.to_owned(),
        }
    } else {
        full_url.to_owned()
    };

    let (defaults_key, nonce, redirect_type) = parse_share_extension_handoff_url(&normalized)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: "invalid ShareExtension handoff URL".to_owned(),
        })?;
    validate_safe_slug(&defaults_key, "dataUrl")?;
    if let Some(ref n) = nonce {
        validate_safe_slug(n, "nonce")?;
    }
    if let Some(ref rt) = redirect_type {
        let lower = rt.to_ascii_lowercase();
        if !matches!(lower.as_str(), "media" | "text" | "weburl" | "file") {
            return Err(BayaanError::InvalidArgument {
                message: format!("invalid ShareExtension redirect type '#{rt}'"),
            });
        }
    }

    let route = DeepLinkRoute::ShareExtensionHandoff {
        defaults_key,
        nonce,
        redirect_type,
    };
    let canonical_url = build_deep_link_url(&route);
    Ok(ParsedDeepLink {
        route,
        pattern: DeepLinkPatternKind::ShareExtensionHandoff,
        source,
        canonical_url,
        is_dev_only: false,
        reuses_single_mushaf_instance: false,
        cancels_cold_mushaf_restore: true,
    })
}

pub(super) fn parse_adhkar_route(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    match segments.len() {
        1 => Ok((DeepLinkRoute::AdhkarRoot, DeepLinkPatternKind::AdhkarRoot)),
        2 => {
            let super_id = segments[1].clone();
            validate_safe_slug(&super_id, "superId")?;
            let focus_dhikr_id = match query.get("dhikr") {
                Some(raw) => {
                    validate_safe_slug(raw, "dhikr")?;
                    Some(raw.clone())
                }
                None => None,
            };
            let pattern = if focus_dhikr_id.is_some() {
                DeepLinkPatternKind::AdhkarCategoryFocused
            } else {
                DeepLinkPatternKind::AdhkarCategory
            };
            Ok((
                DeepLinkRoute::AdhkarCategory {
                    super_id,
                    focus_dhikr_id,
                },
                pattern,
            ))
        }
        3 => {
            let super_id = segments[1].clone();
            let dhikr_id = segments[2].clone();
            validate_safe_slug(&super_id, "superId")?;
            validate_safe_slug(&dhikr_id, "dhikrId")?;
            Ok((
                DeepLinkRoute::AdhkarReader { super_id, dhikr_id },
                DeepLinkPatternKind::AdhkarReader,
            ))
        }
        _ => Err(BayaanError::InvalidArgument {
            message: "adhkar deep link has too many path segments".to_owned(),
        }),
    }
}

pub(super) fn parse_mushaf_route(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    let theme = parse_theme_hint(query.get("theme").map(String::as_str));
    match segments.len() {
        2 => {
            let page = parse_strict_u16(&segments[1], "page")?;
            validate_mushaf_page(page)?;
            Ok((
                DeepLinkRoute::MushafPage { page, theme },
                DeepLinkPatternKind::MushafPage,
            ))
        }
        1 => {
            let page = match query.get("page") {
                Some(raw) => {
                    let p = parse_strict_u16(raw, "page")?;
                    validate_mushaf_page(p)?;
                    Some(p)
                }
                None => None,
            };
            let surah = match query.get("surah") {
                Some(raw) => {
                    let s = parse_strict_u16(raw, "surah")?;
                    validate_surah_id(s)?;
                    Some(s)
                }
                None => None,
            };
            let ayah = match query.get("ayah") {
                Some(raw) => {
                    let a = parse_strict_u16(raw, "ayah")?;
                    if let Some(s) = surah {
                        validate_ayah_for_surah(s, a)?;
                    } else if a == 0 {
                        return Err(BayaanError::InvalidArgument {
                            message: "ayah must be >= 1".to_owned(),
                        });
                    }
                    Some(a)
                }
                None => None,
            };
            let anchor = match query.get("anchor") {
                Some(raw) => {
                    validate_safe_anchor(raw)?;
                    Some(raw.clone())
                }
                None => None,
            };
            let rewayah = query.get("rewayah").and_then(|raw| parse_rewayah(raw).ok());
            if !query.is_empty() && page.is_none() && surah.is_none() && anchor.is_none() {
                return Err(BayaanError::InvalidArgument {
                    message: "mushaf query deep link requires page, surah, or anchor".to_owned(),
                });
            }
            Ok((
                DeepLinkRoute::MushafQuery {
                    page,
                    surah,
                    ayah,
                    anchor,
                    rewayah,
                    theme,
                },
                DeepLinkPatternKind::MushafQuery,
            ))
        }
        _ => Err(BayaanError::InvalidArgument {
            message: "mushaf deep link has too many path segments".to_owned(),
        }),
    }
}

pub(super) fn parse_quran_route(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    let theme = parse_theme_hint(query.get("theme").map(String::as_str));
    let rewayah = query.get("rewayah").and_then(|raw| parse_rewayah(raw).ok());

    match segments.len() {
        2 => {
            let surah = parse_strict_u16(&segments[1], "surah")?;
            validate_surah_id(surah)?;
            // Custom scheme & widget links use `?ayah=N`; universal links (`surahShareUrl`) use `?v=N`.
            let ayah_raw = query.get("ayah").or_else(|| query.get("v"));
            let ayah = ayah_raw
                .and_then(|raw| parse_strict_u16(raw, "ayah").ok())
                .filter(|a| validate_ayah_for_surah(surah, *a).is_ok());
            Ok((
                DeepLinkRoute::QuranSurah {
                    surah,
                    ayah,
                    rewayah,
                    theme,
                },
                DeepLinkPatternKind::QuranSurah,
            ))
        }
        3 => {
            let surah = parse_strict_u16(&segments[1], "surah")?;
            validate_surah_id(surah)?;
            let ayah = parse_strict_u16(&segments[2], "ayah")?;
            validate_ayah_for_surah(surah, ayah)?;
            let word = query
                .get("word")
                .and_then(|raw| parse_strict_u16(raw, "word").ok())
                .filter(|w| *w > 0);
            Ok((
                DeepLinkRoute::QuranVerse {
                    surah,
                    ayah,
                    rewayah,
                    word,
                    theme,
                },
                DeepLinkPatternKind::QuranVerse,
            ))
        }
        _ => Err(BayaanError::InvalidArgument {
            message: "quran deep link expects /quran/<surah> or /quran/<surah>/<ayah>".to_owned(),
        }),
    }
}

pub(super) fn parse_reciter_route(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    match segments.len() {
        2 => {
            let slug = segments[1].clone();
            validate_safe_slug(&slug, "slug")?;
            Ok((
                DeepLinkRoute::ReciterProfile { slug },
                DeepLinkPatternKind::ReciterProfile,
            ))
        }
        3 => {
            let slug = segments[1].clone();
            validate_safe_slug(&slug, "slug")?;
            let surah = parse_strict_u16(&segments[2], "surah")?;
            validate_surah_id(surah)?;
            let rewayah_id = match query.get("rewayah") {
                Some(raw) => {
                    validate_safe_slug(raw, "rewayah")?;
                    Some(raw.clone())
                }
                None => None,
            };
            let start_seconds = query.get("t").and_then(|raw| parse_start_seconds(raw));
            Ok((
                DeepLinkRoute::ReciterRecitation {
                    slug,
                    surah,
                    rewayah_id,
                    start_seconds,
                },
                DeepLinkPatternKind::ReciterRecitation,
            ))
        }
        _ => Err(BayaanError::InvalidArgument {
            message: "reciter deep link expects /reciter/<slug> or /reciter/<slug>/<surah>"
                .to_owned(),
        }),
    }
}

pub(super) fn parse_collection_route(
    segments: &[String],
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    if segments.len() != 2 {
        return Err(BayaanError::InvalidArgument {
            message: "collection deep link expects /collection/downloads or /collection/playlists"
                .to_owned(),
        });
    }
    match segments[1].to_ascii_lowercase().as_str() {
        "downloads" => Ok((
            DeepLinkRoute::CollectionDownloads,
            DeepLinkPatternKind::CollectionDownloads,
        )),
        "playlists" => Ok((
            DeepLinkRoute::CollectionPlaylists,
            DeepLinkPatternKind::CollectionPlaylists,
        )),
        other => Err(BayaanError::InvalidArgument {
            message: format!("unsupported collection deep link '/collection/{other}'"),
        }),
    }
}

pub(super) fn validate_no_control_or_traversal(raw: &str) -> BayaanResult<()> {
    if raw.bytes().any(|b| b < 0x20 || b == 0x7f || b == b'\\') {
        return Err(BayaanError::InvalidArgument {
            message: "URL contains disallowed control character or backslash".to_owned(),
        });
    }
    let lower = raw.to_ascii_lowercase();
    if lower.contains("%00")
        || lower.contains("%0d")
        || lower.contains("%0a")
        || lower.contains("%5c")
        || lower.contains("%2e%2e")
        || lower.contains("/../")
        || lower.ends_with("/..")
        || lower.starts_with("../")
    {
        return Err(BayaanError::InvalidArgument {
            message: "URL contains disallowed traversal or encoded control sequence".to_owned(),
        });
    }
    Ok(())
}

fn percent_decode(input: &str, plus_as_space: bool) -> BayaanResult<String> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0usize;
    while i < bytes.len() {
        match bytes[i] {
            b'%' => {
                if i + 2 >= bytes.len() {
                    return Err(BayaanError::InvalidArgument {
                        message: "truncated percent-encoding in URL".to_owned(),
                    });
                }
                let hi = hex_val(bytes[i + 1]).ok_or_else(|| BayaanError::InvalidArgument {
                    message: "invalid hex digit in URL percent-encoding".to_owned(),
                })?;
                let lo = hex_val(bytes[i + 2]).ok_or_else(|| BayaanError::InvalidArgument {
                    message: "invalid hex digit in URL percent-encoding".to_owned(),
                })?;
                let decoded = (hi << 4) | lo;
                if decoded < 0x20 || decoded == 0x7f {
                    return Err(BayaanError::InvalidArgument {
                        message: "decoded control character in URL".to_owned(),
                    });
                }
                out.push(decoded);
                i += 3;
            }
            b'+' if plus_as_space => {
                out.push(b' ');
                i += 1;
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8(out).map_err(|_| BayaanError::InvalidArgument {
        message: "URL contains invalid UTF-8 percent-encoding".to_owned(),
    })
}

const fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

pub(super) fn split_and_validate_segments(raw_path: &str) -> BayaanResult<Vec<String>> {
    let trimmed = raw_path.trim_matches('/');
    if trimmed.is_empty() {
        return Ok(Vec::new());
    }
    let mut segments = Vec::new();
    for seg in trimmed.split('/') {
        if seg.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "URL path contains empty segment".to_owned(),
            });
        }
        let decoded = percent_decode(seg, false)?;
        if decoded == "." || decoded == ".." || decoded.contains('/') || decoded.contains('\\') {
            return Err(BayaanError::InvalidArgument {
                message: format!("URL path contains disallowed segment '{decoded}'"),
            });
        }
        segments.push(decoded);
    }
    Ok(segments)
}

pub(super) fn parse_query_params(
    raw_query: Option<&str>,
) -> BayaanResult<BTreeMap<String, String>> {
    let mut map = BTreeMap::new();
    let Some(q) = raw_query else {
        return Ok(map);
    };
    if q.is_empty() {
        return Ok(map);
    }
    for pair in q.split('&') {
        if pair.is_empty() {
            continue;
        }
        let (raw_k, raw_v) = pair.split_once('=').unwrap_or((pair, ""));
        let k = percent_decode(raw_k, true)?;
        let v = percent_decode(raw_v, true)?;
        if !k.is_empty() {
            map.insert(k, v);
        }
    }
    Ok(map)
}

/// The theme of a link. Like every optional parameter, an unknown value is ignored, as RN does: it
/// must not stop the link from opening.
fn parse_theme_hint(raw: Option<&str>) -> Option<DeepLinkThemeHint> {
    match raw {
        Some("light") => Some(DeepLinkThemeHint::Light),
        Some("dark") => Some(DeepLinkThemeHint::Dark),
        _ => None,
    }
}

/// Seconds of a `t` parameter, read as RN's `parseInt(t, 10)`: leading digits count (`90s`), and
/// anything else starts from the beginning.
fn parse_start_seconds(raw: &str) -> Option<u32> {
    let digits = raw.bytes().take_while(u8::is_ascii_digit).count();
    raw[..digits].parse().ok().filter(|seconds| *seconds > 0)
}

pub(super) fn parse_strict_u16(raw: &str, field: &str) -> BayaanResult<u16> {
    if raw.is_empty() || raw.len() > 5 || !raw.bytes().all(|b| b.is_ascii_digit()) {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid integer for {field}: '{raw}'"),
        });
    }
    raw.parse::<u16>()
        .map_err(|_| BayaanError::InvalidArgument {
            message: format!("integer overflow for {field}: '{raw}'"),
        })
}

pub(super) fn parse_strict_bool(raw: Option<&str>, field: &str) -> BayaanResult<bool> {
    match raw.map(|s| s.to_ascii_lowercase()).as_deref() {
        Some("true") | Some("1") => Ok(true),
        Some("false") | Some("0") => Ok(false),
        _ => Err(BayaanError::InvalidArgument {
            message: format!("invalid boolean for {field}"),
        }),
    }
}

pub(super) fn validate_surah_id(surah_id: u16) -> BayaanResult<()> {
    if !(1..=TOTAL_SURAHS).contains(&surah_id) {
        return Err(BayaanError::InvalidArgument {
            message: format!("surah {surah_id} out of range 1..={TOTAL_SURAHS}"),
        });
    }
    Ok(())
}

pub(super) fn validate_ayah_for_surah(surah_id: u16, ayah: u16) -> BayaanResult<()> {
    validate_surah_id(surah_id)?;
    let max_ayah = SURAH_VERSE_COUNTS[usize::from(surah_id - 1)];
    if ayah == 0 || ayah > max_ayah {
        return Err(BayaanError::InvalidArgument {
            message: format!("ayah {ayah} out of range 1..={max_ayah} for surah {surah_id}"),
        });
    }
    Ok(())
}

fn validate_mushaf_page(page: u16) -> BayaanResult<()> {
    if !(1..=MADANI_TOTAL_PAGES).contains(&page) {
        return Err(BayaanError::InvalidArgument {
            message: format!("mushaf page {page} out of range 1..={MADANI_TOTAL_PAGES}"),
        });
    }
    Ok(())
}

pub(super) fn validate_safe_slug(raw: &str, field: &str) -> BayaanResult<()> {
    if raw.is_empty() || raw.len() > 128 {
        return Err(BayaanError::InvalidArgument {
            message: format!("{field} must be 1..=128 characters"),
        });
    }
    let valid = raw
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.'));
    if !valid || raw.contains("..") {
        return Err(BayaanError::InvalidArgument {
            message: format!("{field} '{raw}' contains disallowed characters"),
        });
    }
    Ok(())
}

fn validate_safe_anchor(raw: &str) -> BayaanResult<()> {
    let parts: Vec<&str> = raw.split(':').collect();
    if parts.len() != 2 && parts.len() != 3 {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid Hafs anchor '{raw}': expected S:A or S:A:W"),
        });
    }
    let surah = parse_strict_u16(parts[0], "anchor.surah")?;
    let ayah = parse_strict_u16(parts[1], "anchor.ayah")?;
    validate_ayah_for_surah(surah, ayah)?;
    if let Some(word_raw) = parts.get(2) {
        let word = parse_strict_u16(word_raw, "anchor.word")?;
        if word == 0 {
            return Err(BayaanError::InvalidArgument {
                message: "anchor word must be >= 1".to_owned(),
            });
        }
    }
    Ok(())
}

pub(super) fn validate_non_empty_id(raw: &str, field: &str) -> BayaanResult<()> {
    if raw.trim().is_empty() || raw.len() > 256 || raw.bytes().any(|b| b < 0x20 || b == 0x7f) {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid {field}"),
        });
    }
    Ok(())
}

pub(super) fn validate_optional_non_empty_id(raw: Option<&str>, field: &str) -> BayaanResult<()> {
    if let Some(s) = raw {
        validate_non_empty_id(s, field)?;
    }
    Ok(())
}

pub(super) fn non_empty_opt(raw: Option<&str>) -> Option<String> {
    raw.filter(|s| !s.trim().is_empty()).map(str::to_owned)
}

pub(super) fn value_as_i64(v: &Value) -> Option<i64> {
    if let Some(n) = v.as_i64() {
        return Some(n);
    }
    v.as_f64()
        .filter(|f| f.is_finite() && *f >= i64::MIN as f64 && *f <= i64::MAX as f64)
        .map(|f| f as i64)
}

pub(super) fn json_required_bool(
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> BayaanResult<bool> {
    obj.get(key)
        .and_then(Value::as_bool)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("missing boolean '{key}'"),
        })
}

pub(super) fn json_required_string(
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> BayaanResult<String> {
    let s = obj
        .get(key)
        .and_then(Value::as_str)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("missing string '{key}'"),
        })?;
    Ok(s.to_owned())
}

pub(super) fn json_optional_nullable_string(
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> BayaanResult<Option<String>> {
    match obj.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::String(s)) => Ok(Some(s.clone())),
        Some(_) => Err(BayaanError::InvalidArgument {
            message: format!("field '{key}' must be string or null"),
        }),
    }
}

pub(super) fn json_required_u16(
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> BayaanResult<u16> {
    let raw = obj
        .get(key)
        .and_then(Value::as_u64)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("missing integer '{key}'"),
        })?;
    u16::try_from(raw).map_err(|_| BayaanError::InvalidArgument {
        message: format!("field '{key}' out of u16 range"),
    })
}

pub(super) fn json_optional_nullable_u16(
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> BayaanResult<Option<u16>> {
    match obj.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(v) => {
            let raw = v.as_u64().ok_or_else(|| BayaanError::InvalidArgument {
                message: format!("field '{key}' must be integer or null"),
            })?;
            let n = u16::try_from(raw).map_err(|_| BayaanError::InvalidArgument {
                message: format!("field '{key}' out of u16 range"),
            })?;
            Ok(Some(n))
        }
    }
}

pub(super) fn json_required_u32(
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> BayaanResult<u32> {
    let raw = obj
        .get(key)
        .and_then(Value::as_u64)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("missing integer '{key}'"),
        })?;
    u32::try_from(raw).map_err(|_| BayaanError::InvalidArgument {
        message: format!("field '{key}' out of u32 range"),
    })
}
