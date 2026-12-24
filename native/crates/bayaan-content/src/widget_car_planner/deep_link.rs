//! Canonical deep-link and universal-link router: route types, URL parsing and
//! link building.

use super::*;

// ═════════════════════════════════════════════════════════════════════════════
// 2. Canonical Deep-Link, Universal-Link & Widget Command Router
// ═════════════════════════════════════════════════════════════════════════════

/// Source transport of an incoming deep link.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DeepLinkSource {
    /// `bayaan://...`
    CustomScheme,
    /// `exp+bayaan://...`
    DevScheme,
    /// `https://[app.|www.]thebayaan.com/...`
    UniversalLink,
}

/// Optional theme query hint carried on shared Mushaf / Quran links (`?theme=light|dark`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum DeepLinkThemeHint {
    Light,
    Dark,
}

/// Discriminator covering all 15 canonical deep-link patterns plus widget action URIs
/// and reciter profile share links.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DeepLinkPatternKind {
    Player,
    AdhkarPlaying,
    AdhkarRoot,
    AdhkarCategory,
    AdhkarCategoryFocused,
    AdhkarReader,
    MushafPage,
    MushafQuery,
    QuranSurah,
    QuranVerse,
    ReciterRecitation,
    CollectionDownloads,
    CollectionPlaylists,
    ShareExtensionHandoff,
    DevRecitationSpike,
    WidgetAction,
    ReciterProfile,
}

/// Ordered list of the exact 15 canonical contract deep-link patterns (`MANIFEST.json`).
pub const CANONICAL_DEEP_LINK_PATTERNS: [DeepLinkPatternKind; DEEP_LINK_PATTERN_COUNT] = [
    DeepLinkPatternKind::Player,
    DeepLinkPatternKind::AdhkarPlaying,
    DeepLinkPatternKind::AdhkarRoot,
    DeepLinkPatternKind::AdhkarCategory,
    DeepLinkPatternKind::AdhkarCategoryFocused,
    DeepLinkPatternKind::AdhkarReader,
    DeepLinkPatternKind::MushafPage,
    DeepLinkPatternKind::MushafQuery,
    DeepLinkPatternKind::QuranSurah,
    DeepLinkPatternKind::QuranVerse,
    DeepLinkPatternKind::ReciterRecitation,
    DeepLinkPatternKind::CollectionDownloads,
    DeepLinkPatternKind::CollectionPlaylists,
    DeepLinkPatternKind::ShareExtensionHandoff,
    DeepLinkPatternKind::DevRecitationSpike,
];

/// Parsed route target produced by [`parse_deep_link`] / [`parse_deep_link_with_context`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum DeepLinkRoute {
    /// `bayaan://player`
    Player,
    /// `bayaan://adhkar-playing`
    AdhkarPlaying,
    /// `bayaan://adhkar`
    AdhkarRoot,
    /// `bayaan://adhkar/<superId>[?dhikr=<dhikrId>]`
    AdhkarCategory {
        super_id: String,
        focus_dhikr_id: Option<String>,
    },
    /// `bayaan://adhkar/<superId>/<dhikrId>`
    AdhkarReader { super_id: String, dhikr_id: String },
    /// `bayaan://mushaf/<page>[?theme=light|dark]`
    MushafPage {
        page: u16,
        theme: Option<DeepLinkThemeHint>,
    },
    /// `bayaan://mushaf` (no query: resume reading) or
    /// `bayaan://mushaf?page=<page>&surah=<surah>&ayah=<ayah>[&rewayah=<id>&anchor=<key>&theme=light|dark]`
    MushafQuery {
        page: Option<u16>,
        surah: Option<u16>,
        ayah: Option<u16>,
        anchor: Option<String>,
        rewayah: Option<RewayahId>,
        theme: Option<DeepLinkThemeHint>,
    },
    /// `bayaan://quran/<surah>[?ayah=<ayah>|?v=<ayah>&rewayah=<id>&theme=light|dark]`
    QuranSurah {
        surah: u16,
        ayah: Option<u16>,
        rewayah: Option<RewayahId>,
        theme: Option<DeepLinkThemeHint>,
    },
    /// `bayaan://quran/<surah>/<ayah>[?rewayah=<id>&word=<W>&theme=light|dark]`
    QuranVerse {
        surah: u16,
        ayah: u16,
        rewayah: Option<RewayahId>,
        word: Option<u16>,
        theme: Option<DeepLinkThemeHint>,
    },
    /// `bayaan://reciter/<slug>/<surah>[?rewayah=<id>&t=<seconds>]`
    ReciterRecitation {
        slug: String,
        surah: u16,
        rewayah_id: Option<String>,
        start_seconds: Option<u32>,
    },
    /// `https://app.thebayaan.com/reciter/<slug>` (profile share link)
    ReciterProfile { slug: String },
    /// `bayaan://collection/downloads`
    CollectionDownloads,
    /// `bayaan://collection/playlists`
    CollectionPlaylists,
    /// `bayaan://dataUrl=bayaanShareKey?nonce=<uuid>#<media|text|weburl|file>`
    ShareExtensionHandoff {
        defaults_key: String,
        nonce: Option<String>,
        redirect_type: Option<String>,
    },
    /// `bayaan://recitation-spike` (dev-only diagnostic screen)
    DevRecitationSpike,
    /// `bayaan://widget/<action>?...` or `bayaan://widget-command?...`
    WidgetAction { command: WidgetCommand },
}

/// Complete canonical parse output returned by [`parse_deep_link`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ParsedDeepLink {
    pub route: DeepLinkRoute,
    pub pattern: DeepLinkPatternKind,
    pub source: DeepLinkSource,
    /// Canonical `bayaan://...` representation.
    pub canonical_url: String,
    /// True only for developer diagnostic routes (`bayaan://recitation-spike`).
    pub is_dev_only: bool,
    /// True for Mushaf/Quran links that hand off to an already-open reader (`ReaderLinkRedirect`).
    pub reuses_single_mushaf_instance: bool,
    /// True when opening this link must cancel cold-launch Mushaf restoration (`app/_layout.tsx`).
    pub cancels_cold_mushaf_restore: bool,
}

/// Exact 1:1 Rust port of `app/+native-intent.tsx` (`redirectSystemPath`).
///
/// When `!is_initial` (warm link) and `path` matches `^([^?]*/|)mushaf\?([^#]*)$` with
/// strictly numeric values:
/// - `mushaf?page=N` (only param) -> `${prefix}mushaf/N`
/// - `mushaf?surah=S` -> `${prefix}quran/S`
/// - `mushaf?surah=S&ayah=A` -> `${prefix}quran/S?ayah=A`
///
/// Cold launches (`is_initial == true`) and any non-matching query return `path` unchanged.
pub fn rewrite_warm_native_intent(path: &str, is_initial: bool) -> String {
    if is_initial || path.contains('#') {
        return path.to_owned();
    }
    let Some((before_q, query)) = path.split_once('?') else {
        return path.to_owned();
    };
    let prefix = if before_q == "mushaf" {
        ""
    } else if let Some(p) = before_q.strip_suffix("/mushaf") {
        // Keep the trailing slash so `${prefix}mushaf/${page}` matches JS capture group 1.
        &before_q[..p.len() + 1]
    } else {
        return path.to_owned();
    };

    if query.is_empty() {
        return path.to_owned();
    }

    let mut params: BTreeMap<&str, &str> = BTreeMap::new();
    for pair in query.split('&') {
        let Some((k, v)) = pair.split_once('=') else {
            return path.to_owned();
        };
        if v.is_empty() || !v.bytes().all(|b| b.is_ascii_digit()) {
            return path.to_owned();
        }
        params.insert(k, v);
    }

    if let Some(page) = params.get("page")
        && params.len() == 1
    {
        return format!("{prefix}mushaf/{page}");
    }
    if let Some(surah) = params.get("surah") {
        let ayah = params.get("ayah").copied();
        let expected_len = if ayah.is_some() { 2 } else { 1 };
        if params.len() == expected_len {
            return match ayah {
                Some(a) => format!("{prefix}quran/{surah}?ayah={a}"),
                None => format!("{prefix}quran/{surah}"),
            };
        }
    }

    path.to_owned()
}

/// Parses a deep link or universal link assuming cold-launch semantics (`is_initial = true`).
///
/// Use [`parse_deep_link_with_context`] when handling a warm incoming link so
/// `app/+native-intent.tsx` rewrites (`mushaf?page=N` -> `mushaf/N`,
/// `mushaf?surah=S&ayah=A` -> `quran/S?ayah=A`) apply automatically.
pub fn parse_deep_link(raw_url: &str) -> BayaanResult<ParsedDeepLink> {
    parse_deep_link_with_context(raw_url, true)
}

/// Parses a deep link, universal link, ShareExtension handoff URL, or widget action URI
/// with warm/cold launch context matching `app/+native-intent.tsx`.
pub fn parse_deep_link_with_context(
    raw_url: &str,
    is_initial: bool,
) -> BayaanResult<ParsedDeepLink> {
    if raw_url.len() > MAX_DEEP_LINK_BYTES {
        return Err(BayaanError::InvalidArgument {
            message: format!("deep link URL exceeds {MAX_DEEP_LINK_BYTES} bytes"),
        });
    }
    validate_no_control_or_traversal(raw_url)?;
    let trimmed = raw_url.trim();
    if trimmed.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "deep link URL cannot be empty".to_owned(),
        });
    }

    let rewritten = rewrite_warm_native_intent(trimmed, is_initial);
    let url = rewritten.as_str();

    // Split scheme vs remainder.
    let (scheme_raw, after_scheme) =
        url.split_once("://")
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: "deep link URL missing '://' scheme delimiter".to_owned(),
            })?;
    let scheme_lower = scheme_raw.to_ascii_lowercase();

    let (source, route_input) = match scheme_lower.as_str() {
        APP_URL_SCHEME => (DeepLinkSource::CustomScheme, after_scheme),
        DEV_URL_SCHEME => (DeepLinkSource::DevScheme, after_scheme),
        "https" => {
            let (authority, path_and_more) = match after_scheme.find(['/', '?', '#']) {
                Some(idx) => (&after_scheme[..idx], &after_scheme[idx..]),
                None => (after_scheme, ""),
            };
            if authority.contains('@') || authority.contains(':') {
                return Err(BayaanError::InvalidArgument {
                    message: "universal link authority must not contain userinfo or port"
                        .to_owned(),
                });
            }
            let host_lower = authority.to_ascii_lowercase();
            if !TRUSTED_UNIVERSAL_LINK_HOSTS.contains(&host_lower.as_str()) {
                return Err(BayaanError::InvalidArgument {
                    message: format!("untrusted universal link host '{authority}'"),
                });
            }
            let path_only = path_and_more
                .split(['?', '#'])
                .next()
                .unwrap_or(path_and_more);
            if is_forbidden_shell_route(path_only) {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "forbidden route '{path_only}': Hifz and Khatmah routes are disabled"
                    ),
                });
            }
            let allowed_prefix = UNIVERSAL_LINK_PATH_PREFIXES.iter().any(|p| {
                path_only.eq_ignore_ascii_case(p)
                    || path_only
                        .get(..p.len())
                        .is_some_and(|head| head.eq_ignore_ascii_case(p))
                        && path_only.as_bytes().get(p.len()) == Some(&b'/')
            });
            if !allowed_prefix {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "universal link path '{path_only}' is outside allowed prefixes {:?}",
                        UNIVERSAL_LINK_PATH_PREFIXES
                    ),
                });
            }
            (
                DeepLinkSource::UniversalLink,
                path_and_more.trim_start_matches('/'),
            )
        }
        other => {
            return Err(BayaanError::InvalidArgument {
                message: format!("unsupported URL scheme '{other}'"),
            });
        }
    };

    // Intercept ShareExtension handoff (`bayaan://dataUrl=bayaanShareKey?nonce=<uuid>#<type>`).
    if source != DeepLinkSource::UniversalLink && route_input.starts_with("dataUrl=") {
        return parse_share_handoff_deep_link(url, source);
    }

    // Separate fragment and query from path segments.
    let (before_fragment, _fragment) = match route_input.split_once('#') {
        Some((left, frag)) => (left, Some(frag)),
        None => (route_input, None),
    };
    let (raw_path, raw_query) = match before_fragment.split_once('?') {
        Some((p, q)) => (p, Some(q)),
        None => (before_fragment, None),
    };

    if is_forbidden_shell_route(raw_path) {
        return Err(BayaanError::InvalidArgument {
            message: format!("forbidden route '{raw_path}': Hifz and Khatmah routes are disabled"),
        });
    }

    let query = parse_query_params(raw_query)?;
    let segments = split_and_validate_segments(raw_path)?;
    if segments.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "deep link has empty route path".to_owned(),
        });
    }

    let first = segments[0].to_ascii_lowercase();
    let (route, pattern) = match first.as_str() {
        "player" if segments.len() == 1 => (DeepLinkRoute::Player, DeepLinkPatternKind::Player),
        "adhkar-playing" if segments.len() == 1 => (
            DeepLinkRoute::AdhkarPlaying,
            DeepLinkPatternKind::AdhkarPlaying,
        ),
        "adhkar" => parse_adhkar_route(&segments, &query)?,
        "mushaf" => parse_mushaf_route(&segments, &query)?,
        "quran" => parse_quran_route(&segments, &query)?,
        "reciter" => parse_reciter_route(&segments, &query)?,
        "collection" => parse_collection_route(&segments)?,
        "recitation-spike" if segments.len() == 1 => (
            DeepLinkRoute::DevRecitationSpike,
            DeepLinkPatternKind::DevRecitationSpike,
        ),
        "widget" | "widget-command" if source != DeepLinkSource::UniversalLink => {
            let cmd = parse_widget_command_from_uri_parts(&segments, &query)?;
            (
                DeepLinkRoute::WidgetAction { command: cmd },
                DeepLinkPatternKind::WidgetAction,
            )
        }
        _ => {
            return Err(BayaanError::InvalidArgument {
                message: format!("unrecognized deep link path '{raw_path}'"),
            });
        }
    };

    let is_dev_only = matches!(route, DeepLinkRoute::DevRecitationSpike);
    let reuses_single_mushaf_instance = matches!(
        route,
        DeepLinkRoute::MushafPage { .. }
            | DeepLinkRoute::MushafQuery { .. }
            | DeepLinkRoute::QuranSurah { .. }
            | DeepLinkRoute::QuranVerse { .. }
    );
    let canonical_url = build_deep_link_url(&route);

    Ok(ParsedDeepLink {
        route,
        pattern,
        source,
        canonical_url,
        is_dev_only,
        reuses_single_mushaf_instance,
        cancels_cold_mushaf_restore: true,
    })
}

/// Builds the canonical `bayaan://...` deep link URL for a [`DeepLinkRoute`].
pub fn build_deep_link_url(route: &DeepLinkRoute) -> String {
    match route {
        DeepLinkRoute::Player => format!("{APP_URL_SCHEME}://player"),
        DeepLinkRoute::AdhkarPlaying => format!("{APP_URL_SCHEME}://adhkar-playing"),
        DeepLinkRoute::AdhkarRoot => format!("{APP_URL_SCHEME}://adhkar"),
        DeepLinkRoute::AdhkarCategory {
            super_id,
            focus_dhikr_id,
        } => match focus_dhikr_id {
            Some(dhikr_id) => format!("{APP_URL_SCHEME}://adhkar/{super_id}?dhikr={dhikr_id}"),
            None => format!("{APP_URL_SCHEME}://adhkar/{super_id}"),
        },
        DeepLinkRoute::AdhkarReader { super_id, dhikr_id } => {
            format!("{APP_URL_SCHEME}://adhkar/{super_id}/{dhikr_id}")
        }
        DeepLinkRoute::MushafPage { page, theme } => match theme {
            Some(DeepLinkThemeHint::Light) => {
                format!("{APP_URL_SCHEME}://mushaf/{page}?theme=light")
            }
            Some(DeepLinkThemeHint::Dark) => {
                format!("{APP_URL_SCHEME}://mushaf/{page}?theme=dark")
            }
            None => format!("{APP_URL_SCHEME}://mushaf/{page}"),
        },
        DeepLinkRoute::MushafQuery {
            page,
            surah,
            ayah,
            anchor,
            rewayah,
            theme,
        } => {
            let mut parts = Vec::new();
            if let Some(p) = page {
                parts.push(format!("page={p}"));
            }
            if let Some(s) = surah {
                parts.push(format!("surah={s}"));
            }
            if let Some(a) = ayah {
                parts.push(format!("ayah={a}"));
            }
            if let Some(anc) = anchor {
                parts.push(format!("anchor={anc}"));
            }
            if let Some(rw) = rewayah {
                parts.push(format!("rewayah={}", rw.canonical_slug()));
            }
            if let Some(t) = theme {
                parts.push(format!(
                    "theme={}",
                    match t {
                        DeepLinkThemeHint::Light => "light",
                        DeepLinkThemeHint::Dark => "dark",
                    }
                ));
            }
            if parts.is_empty() {
                format!("{APP_URL_SCHEME}://mushaf")
            } else {
                format!("{APP_URL_SCHEME}://mushaf?{}", parts.join("&"))
            }
        }
        DeepLinkRoute::QuranSurah {
            surah,
            ayah,
            rewayah,
            theme,
        } => {
            let mut parts = Vec::new();
            if let Some(a) = ayah {
                parts.push(format!("ayah={a}"));
            }
            if let Some(rw) = rewayah {
                parts.push(format!("rewayah={}", rw.canonical_slug()));
            }
            if let Some(t) = theme {
                parts.push(format!(
                    "theme={}",
                    match t {
                        DeepLinkThemeHint::Light => "light",
                        DeepLinkThemeHint::Dark => "dark",
                    }
                ));
            }
            if parts.is_empty() {
                format!("{APP_URL_SCHEME}://quran/{surah}")
            } else {
                format!("{APP_URL_SCHEME}://quran/{surah}?{}", parts.join("&"))
            }
        }
        DeepLinkRoute::QuranVerse {
            surah,
            ayah,
            rewayah,
            word,
            theme,
        } => {
            let mut parts = Vec::new();
            if let Some(t) = theme {
                parts.push(format!(
                    "theme={}",
                    match t {
                        DeepLinkThemeHint::Light => "light",
                        DeepLinkThemeHint::Dark => "dark",
                    }
                ));
            }
            if let Some(rw) = rewayah {
                parts.push(format!("rewayah={}", rw.canonical_slug()));
            }
            if let Some(w) = word {
                parts.push(format!("word={w}"));
            }
            if parts.is_empty() {
                format!("{APP_URL_SCHEME}://quran/{surah}/{ayah}")
            } else {
                format!(
                    "{APP_URL_SCHEME}://quran/{surah}/{ayah}?{}",
                    parts.join("&")
                )
            }
        }
        DeepLinkRoute::ReciterRecitation {
            slug,
            surah,
            rewayah_id,
            start_seconds,
        } => {
            let mut parts = Vec::new();
            if let Some(rw) = rewayah_id {
                parts.push(format!("rewayah={rw}"));
            }
            if let Some(t) = start_seconds {
                parts.push(format!("t={t}"));
            }
            if parts.is_empty() {
                format!("{APP_URL_SCHEME}://reciter/{slug}/{surah}")
            } else {
                format!(
                    "{APP_URL_SCHEME}://reciter/{slug}/{surah}?{}",
                    parts.join("&")
                )
            }
        }
        DeepLinkRoute::ReciterProfile { slug } => format!("{APP_URL_SCHEME}://reciter/{slug}"),
        DeepLinkRoute::CollectionDownloads => format!("{APP_URL_SCHEME}://collection/downloads"),
        DeepLinkRoute::CollectionPlaylists => format!("{APP_URL_SCHEME}://collection/playlists"),
        DeepLinkRoute::ShareExtensionHandoff {
            defaults_key,
            nonce,
            redirect_type,
        } => {
            let mut out = format!("{APP_URL_SCHEME}://dataUrl={defaults_key}");
            if let Some(n) = nonce {
                out.push_str(&format!("?nonce={n}"));
            }
            if let Some(rt) = redirect_type {
                out.push('#');
                out.push_str(rt);
            }
            out
        }
        DeepLinkRoute::DevRecitationSpike => format!("{APP_URL_SCHEME}://recitation-spike"),
        DeepLinkRoute::WidgetAction { command } => build_widget_command_uri(command),
    }
}

/// Builds a public Universal Link (`https://app.thebayaan.com/...`) when the route has one
/// (`utils/shareUtils.ts`), or `None` for app-internal routes (`player`, `collection/*`, etc.).
pub fn build_universal_link_url(route: &DeepLinkRoute) -> Option<String> {
    match route {
        DeepLinkRoute::AdhkarCategory {
            super_id,
            focus_dhikr_id,
        } => Some(match focus_dhikr_id {
            Some(dhikr) => format!("{SHARE_BASE_URL}/adhkar/{super_id}?dhikr={dhikr}"),
            None => format!("{SHARE_BASE_URL}/adhkar/{super_id}"),
        }),
        DeepLinkRoute::AdhkarReader { super_id, dhikr_id } => {
            Some(format!("{SHARE_BASE_URL}/adhkar/{super_id}/{dhikr_id}"))
        }
        DeepLinkRoute::MushafPage { page, theme } => Some(match theme {
            Some(DeepLinkThemeHint::Light) => format!("{SHARE_BASE_URL}/mushaf/{page}?theme=light"),
            _ => format!("{SHARE_BASE_URL}/mushaf/{page}"),
        }),
        DeepLinkRoute::QuranSurah { surah, ayah, .. } => Some(match ayah {
            Some(a) => format!("{SHARE_BASE_URL}/quran/{surah}?v={a}"),
            None => format!("{SHARE_BASE_URL}/quran/{surah}"),
        }),
        DeepLinkRoute::QuranVerse {
            surah,
            ayah,
            rewayah,
            word,
            theme,
        } => {
            let mut parts = Vec::new();
            if matches!(theme, Some(DeepLinkThemeHint::Light)) {
                parts.push("theme=light".to_owned());
            }
            if let Some(rw) = rewayah
                && *rw != RewayahId::Hafs
            {
                parts.push(format!("rewayah={}", rw.canonical_slug()));
                if let Some(w) = word
                    && *w > 1
                {
                    parts.push(format!("word={w}"));
                }
            }
            Some(if parts.is_empty() {
                format!("{SHARE_BASE_URL}/quran/{surah}/{ayah}")
            } else {
                format!("{SHARE_BASE_URL}/quran/{surah}/{ayah}?{}", parts.join("&"))
            })
        }
        DeepLinkRoute::ReciterRecitation {
            slug,
            surah,
            rewayah_id,
            start_seconds,
        } => {
            let mut parts = Vec::new();
            if let Some(rw) = rewayah_id {
                parts.push(format!("rewayah={rw}"));
            }
            if let Some(t) = start_seconds
                && *t > 0
            {
                parts.push(format!("t={t}"));
            }
            Some(if parts.is_empty() {
                format!("{SHARE_BASE_URL}/reciter/{slug}/{surah}")
            } else {
                format!(
                    "{SHARE_BASE_URL}/reciter/{slug}/{surah}?{}",
                    parts.join("&")
                )
            })
        }
        DeepLinkRoute::ReciterProfile { slug } => Some(format!("{SHARE_BASE_URL}/reciter/{slug}")),
        _ => None,
    }
}
