//! Audio, timestamps and artwork URLs, offline file names and the audio cache-buster versions.

use super::*;

/// Default Bayaan Reciters API base URL (`services/dataService.ts`).
pub const BAYAAN_API_BASE_URL: &str = "https://api.thebayaan.com";
/// Default Bayaan Timestamps CDN base URL (`services/timestamps/TimestampFetchService.ts`).
pub const BAYAAN_TIMESTAMPS_CDN_BASE: &str = "https://cdn.thebayaan.com/timestamps";
/// Current timestamps CDN cache-buster version (`TIMESTAMP_DATA_VERSION = 2`).
pub const TIMESTAMP_DATA_VERSION: u32 = 2;
/// Default Bayaan Car / Android Auto Surah Artwork CDN base URL.
pub const BAYAAN_CAR_SURAH_ARTWORK_BASE: &str = "https://cdn.thebayaan.com/assets/car/surah";
/// Default QuranCDN Word-by-Word audio base URL.
pub const QURANCDN_WBW_AUDIO_BASE: &str = "https://audio.qurancdn.com/wbw";

impl ReciterCatalog {
    /// Returns sorted available surah numbers for `(reciter_id, rewayat_id)`.
    pub fn available_surahs(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
    ) -> BayaanResult<Vec<u16>> {
        let stream =
            self.resolve_stream_or(reciter_id, rewayat_id, CatalogReciter::default_rewayah)?;
        if stream.surah_list.is_empty() {
            Ok((1..=114).collect())
        } else {
            Ok(stream.surah_list.clone())
        }
    }

    /// Returns `true` if `surah` is available for `(reciter_id, rewayat_id)`, or in any of the
    /// reciter's rewayat when `rewayat_id` is `None` or blank.
    pub fn has_surah(&self, reciter_id: &str, rewayat_id: Option<&str>, surah: u16) -> bool {
        self.resolve_stream_for_surah(reciter_id, rewayat_id, surah)
            .is_ok_and(|stream| stream.has_surah(surah))
    }

    // ── Audio & Artwork URL Builders ────────────────────────────────────────

    /// Builds the authoritative MP3 streaming URL for `(reciter_id, surah, rewayat_id)`,
    /// checking surah availability and appending Bayaan's exact R2 `?v=` cache-buster.
    /// Without a rewayah (`None` or blank) it uses [`CatalogReciter::rewayah_for_surah`].
    pub fn surah_audio_url(
        &self,
        reciter_id: &str,
        surah: u16,
        rewayat_id: Option<&str>,
    ) -> BayaanResult<String> {
        self.resolve_stream_for_surah(reciter_id, rewayat_id, surah)?
            .audio_url(surah)
    }

    /// Builds the authoritative MP3 streaming URL directly from a `rewayat_id` (Mushaf player).
    pub fn surah_audio_url_for_rewayat(
        &self,
        rewayat_id: &str,
        surah: u16,
    ) -> BayaanResult<String> {
        let (_, stream) = self
            .find_rewayat(rewayat_id)
            .ok_or_else(|| BayaanError::NotFound {
                entity: "rewayat".to_owned(),
                key: rewayat_id.to_owned(),
            })?;
        stream.audio_url(surah)
    }

    /// Resolves HTTPS-normalized artwork URL & local asset key for `reciter_id`.
    pub fn reciter_artwork(
        &self,
        reciter_id: &str,
        cdn_base: Option<&str>,
    ) -> Option<ReciterArtwork> {
        let reciter = self.get(reciter_id)?;
        let remote_url = reciter.image_url.as_deref().and_then(normalize_https_url);
        let local_asset_key = format_reciter_asset_slug(&reciter.name);
        let cdn_fallback_url =
            cdn_base.map(|base| format!("{}/{}.jpg", base.trim_end_matches('/'), local_asset_key));
        Some(ReciterArtwork {
            reciter_id: reciter.id.clone(),
            remote_url,
            local_asset_key,
            cdn_fallback_url,
        })
    }

    fn resolve_stream_for_surah(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        surah: u16,
    ) -> BayaanResult<&CatalogRewayahStream> {
        self.resolve_stream_or(reciter_id, rewayat_id, |r| r.rewayah_for_surah(surah))
    }

    /// Finds the stream, or takes `fallback` when `rewayat_id` is `None` or blank.
    fn resolve_stream_or<'a>(
        &'a self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        fallback: impl FnOnce(&'a CatalogReciter) -> Option<&'a CatalogRewayahStream>,
    ) -> BayaanResult<&'a CatalogRewayahStream> {
        let reciter = self.get(reciter_id).ok_or_else(|| BayaanError::NotFound {
            entity: "reciter".to_owned(),
            key: reciter_id.to_owned(),
        })?;
        let rewayat_id = rewayat_id.filter(|id| !id.trim().is_empty());
        match rewayat_id {
            Some(rid) => reciter.rewayat.iter().find(|r| r.id == rid),
            None => fallback(reciter),
        }
        .ok_or_else(|| BayaanError::NotFound {
            entity: "rewayat".to_owned(),
            key: rewayat_id.unwrap_or(reciter_id).to_owned(),
        })
    }
}

// ── Standalone Production Audio & CDN URL Builders ──────────────────────────

/// Builds a surah streaming MP3 URL with trailing-slash normalization and Bayaan's exact
/// `AUDIO_FILE_VERSIONS` cache-buster query string (`utils/audioFileUrl.ts`).
pub fn build_surah_audio_url(server_url: &str, rewayat_id: &str, surah: u16) -> String {
    let base = server_url.trim_end_matches('/');
    let url = format!("{base}/{surah:03}.mp3");
    match audio_file_cache_version(rewayat_id, surah) {
        Some(ver) => format!("{url}?v={ver}"),
        None => url,
    }
}

/// Builds a verse-by-verse MP3 audio URL from a [`VerseAudioSource`] and validated [`VerseKey`].
pub fn verse_audio_url(source: &VerseAudioSource, verse: VerseKey) -> BayaanResult<String> {
    verse.validate()?;
    let surah_p = format!("{:03}", verse.surah);
    let ayah_p = format!("{:03}", verse.ayah);
    let url = match source {
        VerseAudioSource::EveryAyah { folder } => {
            let f = folder.trim_matches('/');
            format!("https://everyayah.com/data/{f}/{surah_p}{ayah_p}.mp3")
        }
        VerseAudioSource::QuranCdn { reciter_path } => {
            let p = reciter_path.trim_matches('/');
            format!("https://verses.quran.com/{p}/{surah_p}{ayah_p}.mp3")
        }
        VerseAudioSource::BaseUrl { base_url } => {
            let b = base_url.trim_end_matches('/');
            format!("{b}/{surah_p}{ayah_p}.mp3")
        }
        VerseAudioSource::Template { template } => template
            .replace("{surah_padded}", &surah_p)
            .replace("{ayah_padded}", &ayah_p)
            .replace("{surah}", &verse.surah.to_string())
            .replace("{ayah}", &verse.ayah.to_string())
            .replace("{verse_key}", &verse.as_key_string()),
    };
    Ok(url)
}

/// Builds the exact QuranCDN Word-by-Word audio URL from 1-based word-only `position`:
/// `https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3` (matches production Bayaan —
/// intentionally uses word-only position rather than `wbw-en.db`'s stop-mark-shifted `audio_url`).
pub fn wbw_word_audio_url(verse: VerseKey, word_position: u16) -> BayaanResult<String> {
    verse.validate()?;
    if word_position == 0 {
        return Err(BayaanError::InvalidArgument {
            message: "word_position must be >= 1".to_owned(),
        });
    }
    Ok(format!(
        "{QURANCDN_WBW_AUDIO_BASE}/{:03}_{:03}_{:03}.mp3",
        verse.surah, verse.ayah, word_position
    ))
}

/// Builds the Ayah Follow-Along Timestamps CDN URL:
/// `https://cdn.thebayaan.com/timestamps/{rewayat_id}/{surah:03}.json?v=2`.
pub fn timestamps_cdn_url(
    rewayat_id: &str,
    surah: u16,
    base_override: Option<&str>,
) -> BayaanResult<String> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let base = base_override
        .unwrap_or(BAYAAN_TIMESTAMPS_CDN_BASE)
        .trim_end_matches('/');
    Ok(format!(
        "{base}/{rewayat_id}/{surah:03}.json?v={TIMESTAMP_DATA_VERSION}"
    ))
}

/// Builds the Android Auto / Car Surah Artwork CDN URL:
/// `https://cdn.thebayaan.com/assets/car/surah/{surah}.png`.
pub fn car_surah_artwork_url(surah: u16, base_override: Option<&str>) -> BayaanResult<String> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let base = base_override
        .unwrap_or(BAYAAN_CAR_SURAH_ARTWORK_BASE)
        .trim_end_matches('/');
    Ok(format!("{base}/{surah}.png"))
}

/// Computes Bayaan's exact offline downloaded surah filename (`services/downloadService.ts`):
/// `${padded3}_${sanitizedReciterId}_${sanitizedRewayatId}.mp3`.
pub fn offline_surah_filename(
    reciter_id: &str,
    surah: u16,
    rewayat_id: Option<&str>,
) -> BayaanResult<String> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let clean_rec = sanitize_fs_token(reciter_id);
    match rewayat_id.filter(|s| !s.trim().is_empty()) {
        Some(rw) => Ok(format!(
            "{surah:03}_{clean_rec}_{}.mp3",
            sanitize_fs_token(rw)
        )),
        None => Ok(format!("{surah:03}_{clean_rec}.mp3")),
    }
}

/// Formats a reciter name into Bayaan's canonical local image key (`artworkUtils.ts`).
pub fn format_reciter_asset_slug(name: &str) -> String {
    let mut out = String::with_capacity(name.len());
    let mut last_dash = true;
    for ch in name.trim().chars() {
        if ch.is_whitespace() || ch == '-' {
            if !last_dash {
                out.push('-');
                last_dash = true;
            }
        } else {
            for lc in ch.to_lowercase() {
                out.push(lc);
            }
            last_dash = false;
        }
    }
    while out.ends_with('-') {
        out.pop();
    }
    out
}

/// Returns Bayaan's Cloudflare R2 `?v=` cache-buster version for re-encoded surahs
/// (`Bayaan-hifz/utils/audioFileUrl.ts`).
pub fn audio_file_cache_version(rewayat_id: &str, surah: u16) -> Option<u32> {
    match rewayat_id {
        // Whole rewayat re-encoded
        "65962996-0864-4ef9-9001-932fdc87c8f8" => Some(2),
        // Individual surah overrides
        "f877d4f8-0834-4401-a169-f1435a7dff09"
        | "5af3ea9b-bfb5-4018-9365-c6daf7827c65"
        | "e8c4e00b-b84b-4f1f-982f-09fc155b0d3c"
        | "319a2586-d93e-4494-9f27-6b3e9f6b654b"
        | "15424ace-0623-4ebb-b08b-ff502e974e52"
        | "0e7944ac-de91-4bc2-a6a1-4976140e7eb7"
        | "a762d292-6fd1-4120-a55a-4c18d289f6e4"
        | "d7f42caf-d6ee-4f21-a7c9-4b5c25ccd34a"
        | "697eddea-178e-4c4b-b3e9-04d381c92d59"
        | "b958d3cf-47b3-4e47-863c-87c81c355e73"
        | "6757f5cc-4c08-4268-8906-ed89757e8247"
        | "8c892091-6307-4489-828d-7f255d1d0028"
            if surah == 1 =>
        {
            Some(2)
        }
        "5b2ffba0-d38c-4e96-9b95-4b5edb58477a" | "824d6212-06c3-4e9f-9a74-fd977b69b3de"
            if matches!(surah, 1 | 26) =>
        {
            Some(2)
        }
        "bfafeb7e-1cde-491e-b816-6e530fbf34f8" if matches!(surah, 1 | 2) => Some(2),
        "81b8f244-577d-457e-b175-2a79afc0f03b" if matches!(surah, 1 | 16 | 45 | 50) => Some(2),
        "acf9420e-a268-4951-abfc-050df35e0f11" if matches!(surah, 1 | 10 | 11) => Some(2),
        "887424f7-9146-46db-b144-a8b40a6949cf" if matches!(surah, 1 | 3) => Some(2),
        "8335b8d3-2589-489e-a472-67f27c7fe128" if matches!(surah, 2 | 5 | 6 | 9) => Some(2),
        "5f7348eb-e244-49dd-bf76-d4c03ff9b4f4" | "0d974769-52bb-4eb2-b9e4-b29f42b2f9c2"
            if surah == 36 =>
        {
            Some(2)
        }
        "e432c4f8-eaab-4572-8971-95e4f40b3326" if matches!(surah, 9 | 11) => Some(2),
        "367a93cd-da44-4b2d-b462-9f070c5c5402" if surah == 17 => Some(2),
        "61e0357f-9ce6-4922-a3b2-e78c6d9b5771" if matches!(surah, 2 | 6) => Some(2),
        "5046099d-1642-4141-85ca-d96750956742" if matches!(surah, 27 | 73) => Some(2),
        "e260feb9-fe2d-46ea-99f3-8deeb87eba50" if matches!(surah, 2 | 56) => Some(2),
        "1df87e0d-bb9e-447d-be78-8e8c4dbfeb34"
            if matches!(surah, 2 | 3 | 4 | 5 | 7 | 8 | 9 | 11 | 13) =>
        {
            Some(2)
        }
        "3009ea23-319a-44c2-b1b6-d69c71aa7ff4" if surah == 41 => Some(2),
        "b9fd0aef-7cbd-4ed6-af1e-d74264a1f1ad" if matches!(surah, 48 | 50) => Some(2),
        "accf6db5-b752-4790-8010-60d459c4568d" if matches!(surah, 106..=108) => Some(2),
        "cdd6d877-da42-4d6a-b930-8827ae488be3"
            if matches!(surah, 12 | 18 | 19 | 31 | 36 | 55 | 56 | 67) =>
        {
            Some(2)
        }
        "5879a2a0-8a8c-40e9-b6d0-b57ac6130025" if surah == 114 => Some(2),
        "0260ba5c-c685-48b2-b65b-18566e1c4bf7" if surah == 6 => Some(2),
        "4b4c0de9-da86-4ba1-a674-c51e17db05ff" if matches!(surah, 28 | 30..=41 | 43 | 45 | 47..=50 | 52..=58 | 60 | 61 | 63..=85 | 87..=114) => {
            Some(2)
        }
        "f25a53df-2d91-4cf3-96a5-03179a5601bc" if matches!(surah, 11 | 12 | 14) => Some(2),
        "91b3ad0c-2a19-40a0-80eb-525e37b05c4e" if matches!(surah, 97 | 98) => Some(2),
        "087ec556-62b2-459b-ba78-772ccbd2a2b7" if surah == 75 => Some(2),
        "a56ed215-6e3d-4a36-b66a-8de197bd1759" if surah == 71 => Some(2),
        "457d026c-d446-4e8e-9022-cbdf39c479fd"
            if matches!(
                surah,
                5 | 7 | 9 | 13 | 19 | 23 | 25 | 27 | 32 | 36 | 40 | 47 | 48 | 49 | 59 | 79
            ) =>
        {
            Some(2)
        }
        "7817c401-043c-4341-934d-88ab778b6dcf" if surah == 49 => Some(2),
        "f94a83c3-5b0f-4ddf-9cf7-cfb92d052d6e" if surah == 89 => Some(2),
        "9d0dd776-d36a-47ec-9ee6-8c3bc6461948" if matches!(surah, 35 | 64 | 65) => Some(2),
        "30253aae-29d1-405e-9c5d-8c67d9d2d3b6"
        | "f815e248-134d-4668-814e-7e230bcdb70e"
        | "1ca454ad-989c-44a5-af2a-d0e30bf47515"
        | "bfaf1998-8b6a-43fa-a3e9-79072189e2ad"
        | "f0ddadf9-6185-4247-9754-45af67b70985"
            if surah == 2 =>
        {
            Some(2)
        }
        "b1fba2c8-3d11-4c42-b87d-78970a310264" if matches!(surah, 32 | 41) => Some(2),
        "3d53658a-3968-4459-8596-29cf88f86449" if surah == 11 => Some(2),
        "5cee1ad1-533f-49e0-8b91-b9527144bcf2" if surah == 23 => Some(2),
        "c5072c2e-8648-479c-a6f6-fce8843403b8" if surah == 3 => Some(2),
        "49ba827c-3779-43de-9ae0-9c12ee137ec6" if matches!(surah, 20 | 54) => Some(2),
        "d6269c23-f948-4bab-a4fd-f9fd9284f337" if surah == 31 => Some(2),
        "7d362eda-bb33-4520-a3e2-516b504eb397" if matches!(surah, 57 | 70) => Some(2),
        "212a0c74-e0fe-4cff-8a1f-3aae8de29d04" if surah == 53 => Some(2),
        "72fd02c5-e6a0-4a5e-8ea7-98ebc939a62d" if surah == 30 => Some(2),
        "b4f5c67b-b723-42c1-94d7-3098ec3f128c" if matches!(surah, 6 | 7) => Some(2),
        "a62802cc-5dff-4dcf-85aa-c8182e032f6a" if matches!(surah, 2 | 39) => Some(2),
        _ => None,
    }
}

pub(super) fn normalize_https_url(url: &str) -> Option<String> {
    let trimmed = url.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.starts_with("https://") {
        Some(trimmed.to_owned())
    } else if let Some(rest) = trimmed.strip_prefix("http://") {
        Some(format!("https://{rest}"))
    } else {
        Some(trimmed.to_owned())
    }
}

fn sanitize_fs_token(raw: &str) -> String {
    raw.chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect()
}
