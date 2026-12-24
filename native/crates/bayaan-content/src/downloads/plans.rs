//! Download plan and spec builders for QCF fonts, surah audio, translations, tafseer chapters and
//! follow-along timestamps.

use std::collections::HashSet;
use std::path::Path;

use bayaan_models::{
    BayaanError, BayaanResult, DownloadKind, DownloadPlan, DownloadSpec, VerseKey,
};

use super::paths::{path_to_string, sanitize_path_token};
use super::{
    QCF_V4_LEGACY_CLEANUP_PATTERN, part_staging_path, qcf_v4_cdn_url, qcf_v4_relative_path,
};
use crate::reciters::{build_surah_audio_url, offline_surah_filename, timestamps_cdn_url};
use crate::tafseer::quran_com_chapter_tafseer_url;
use crate::translations::alquran_cloud_download_url;

// ── Download Plan & Spec Builders ───────────────────────────────────────────

/// Builds a QCF V4 font download plan for one Mushaf page (`1..=604`).
///
/// Fetches `https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p{page}.ttf`
/// and stages atomically to `{documents_dir}/qcf-fonts/p{page}-v4.ttf.part` ->
/// `{documents_dir}/qcf-fonts/p{page}-v4.ttf`.
pub fn plan_qcf_font_download(documents_dir: &Path, page: u16) -> BayaanResult<DownloadPlan> {
    let spec = build_qcf_font_spec(documents_dir, page)?;
    Ok(DownloadPlan {
        plan_id: format!("plan:qcf-v4:p{page}"),
        kind: DownloadKind::QcfFont,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: vec![QCF_V4_LEGACY_CLEANUP_PATTERN.to_owned()],
    })
}

/// Builds a deduplicated batch download plan for multiple QCF V4 font pages.
pub fn plan_qcf_font_batch(documents_dir: &Path, pages: &[u16]) -> BayaanResult<DownloadPlan> {
    if pages.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "pages list must be non-empty".to_owned(),
        });
    }
    let mut seen = HashSet::new();
    let mut specs = Vec::with_capacity(pages.len());
    for &page in pages {
        if seen.insert(page) {
            specs.push(build_qcf_font_spec(documents_dir, page)?);
        }
    }
    Ok(DownloadPlan {
        plan_id: format!("plan:qcf-v4:batch:{}", specs.len()),
        kind: DownloadKind::QcfFont,
        specs,
        total_expected_bytes: None,
        legacy_cleanup_patterns: vec![QCF_V4_LEGACY_CLEANUP_PATTERN.to_owned()],
    })
}

fn build_qcf_font_spec(documents_dir: &Path, page: u16) -> BayaanResult<DownloadSpec> {
    let url = qcf_v4_cdn_url(page)?;
    let relative_path = qcf_v4_relative_path(page)?;
    let final_path = documents_dir.join(&relative_path);
    let part_path = part_staging_path(&final_path);
    Ok(DownloadSpec {
        task_id: format!("qcf-v4:p{page}"),
        kind: DownloadKind::QcfFont,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json: format!(r#"{{"page":{page},"version":"v4"}}"#),
    })
}

/// Builds an offline surah MP3 download plan:
/// - Remote URL built with [`build_surah_audio_url`] (including all Cloudflare R2 `?v=2` overrides)
/// - Local final path `Documents/{padded3}_{reciterId}[_{rewayatId}].mp3` (`downloadService.ts`)
/// - Atomic `.part` staging path adjacent to final path
pub fn plan_surah_download(
    documents_dir: &Path,
    server_url: &str,
    reciter_id: &str,
    rewayat_id: Option<&str>,
    surah: u16,
) -> BayaanResult<DownloadPlan> {
    let spec = build_surah_spec(documents_dir, server_url, reciter_id, rewayat_id, surah)?;
    Ok(DownloadPlan {
        plan_id: format!("plan:{}", spec.task_id),
        kind: DownloadKind::SurahAudio,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}

/// Builds a bulk download plan for multiple surahs of a `(reciter_id, rewayat_id)` stream.
pub fn plan_bulk_surah_downloads(
    documents_dir: &Path,
    server_url: &str,
    reciter_id: &str,
    rewayat_id: Option<&str>,
    surahs: &[u16],
) -> BayaanResult<DownloadPlan> {
    if surahs.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "surahs list must be non-empty".to_owned(),
        });
    }
    let mut seen = HashSet::new();
    let mut specs = Vec::with_capacity(surahs.len());
    for &surah in surahs {
        if seen.insert(surah) {
            specs.push(build_surah_spec(
                documents_dir,
                server_url,
                reciter_id,
                rewayat_id,
                surah,
            )?);
        }
    }
    let rw_tag = rewayat_id.unwrap_or("default");
    Ok(DownloadPlan {
        plan_id: format!("plan:surah-bulk:{reciter_id}:{rw_tag}:{}", specs.len()),
        kind: DownloadKind::SurahAudio,
        specs,
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}

fn build_surah_spec(
    documents_dir: &Path,
    server_url: &str,
    reciter_id: &str,
    rewayat_id: Option<&str>,
    surah: u16,
) -> BayaanResult<DownloadSpec> {
    if server_url.trim().is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "server_url must be non-empty".to_owned(),
        });
    }
    if reciter_id.trim().is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "reciter_id must be non-empty".to_owned(),
        });
    }
    let filename = offline_surah_filename(reciter_id, surah, rewayat_id)?;
    let url = build_surah_audio_url(server_url, rewayat_id.unwrap_or(""), surah);
    let final_path = documents_dir.join(&filename);
    let part_path = part_staging_path(&final_path);
    let rw_id = rewayat_id.unwrap_or("");
    let task_id = if rw_id.is_empty() {
        format!("surah:{reciter_id}:{surah:03}")
    } else {
        format!("surah:{reciter_id}:{rw_id}:{surah:03}")
    };
    let metadata_json = serde_json::json!({
        "reciter_id": reciter_id,
        "rewayat_id": rewayat_id,
        "surah": surah,
    })
    .to_string();

    Ok(DownloadSpec {
        task_id,
        kind: DownloadKind::SurahAudio,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path: filename,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json,
    })
}

/// Builds a full-Quran AlQuran.cloud translation JSON download plan.
pub fn plan_translation_download(
    documents_dir: &Path,
    edition_id: &str,
) -> BayaanResult<DownloadPlan> {
    let safe_id = sanitize_path_token(edition_id)?;
    let url = alquran_cloud_download_url(edition_id);
    let relative_path = format!("downloads/translations/{safe_id}.json");
    let final_path = documents_dir.join(&relative_path);
    let part_path = part_staging_path(&final_path);
    let spec = DownloadSpec {
        task_id: format!("translation:{safe_id}"),
        kind: DownloadKind::Translation,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json: serde_json::json!({ "edition_id": edition_id }).to_string(),
    };
    Ok(DownloadPlan {
        plan_id: format!("plan:translation:{safe_id}"),
        kind: DownloadKind::Translation,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}

/// Page size requested for a tafseer chapter. The longest surah has 286 ayahs, so every chapter
/// arrives whole in one response; the API default is 10 records per page.
const TAFSEER_CHAPTER_PER_PAGE: u16 = 300;

/// Builds a single-chapter Quran.com v4 tafseer JSON download plan.
///
/// The one spec asks for the whole chapter, because a host may import its body as the complete
/// surah. `page=1` stays in the URL exactly once: iOS rewrites it to follow `next_page`.
pub fn plan_tafseer_chapter_download(
    documents_dir: &Path,
    edition_id: &str,
    surah: u16,
) -> BayaanResult<DownloadPlan> {
    let safe_id = sanitize_path_token(edition_id)?;
    let mut url = quran_com_chapter_tafseer_url(edition_id, surah, 1)?;
    if !url.contains("per_page=") {
        url.push_str(&format!("&per_page={TAFSEER_CHAPTER_PER_PAGE}"));
    }
    let relative_path = format!("downloads/tafseer/{safe_id}/{surah:03}.json");
    let final_path = documents_dir.join(&relative_path);
    let part_path = part_staging_path(&final_path);
    let spec = DownloadSpec {
        task_id: format!("tafseer:{safe_id}:{surah:03}"),
        kind: DownloadKind::TafseerChapter,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json: serde_json::json!({ "edition_id": edition_id, "surah": surah }).to_string(),
    };
    Ok(DownloadPlan {
        plan_id: format!("plan:tafseer:{safe_id}:{surah:03}"),
        kind: DownloadKind::TafseerChapter,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}

/// Builds a Follow-Along timestamps CDN JSON download plan (`?v=2`).
pub fn plan_timestamps_download(
    documents_dir: &Path,
    rewayat_id: &str,
    surah: u16,
) -> BayaanResult<DownloadPlan> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let safe_rw = sanitize_path_token(rewayat_id)?;
    let url = timestamps_cdn_url(rewayat_id, surah, None)?;
    let relative_path = format!("downloads/timestamps/{safe_rw}/{surah:03}.json");
    let final_path = documents_dir.join(&relative_path);
    let part_path = part_staging_path(&final_path);
    let spec = DownloadSpec {
        task_id: format!("timestamps:{safe_rw}:{surah:03}"),
        kind: DownloadKind::Timestamps,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json: serde_json::json!({ "rewayat_id": rewayat_id, "surah": surah }).to_string(),
    };
    Ok(DownloadPlan {
        plan_id: format!("plan:timestamps:{safe_rw}:{surah:03}"),
        kind: DownloadKind::Timestamps,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}
