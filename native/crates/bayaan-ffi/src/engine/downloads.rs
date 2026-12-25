//! Download coordinator commands and completed-download records.

use std::path::Path;

use bayaan_content::{
    TILAWA_SECOND_LOOK_SPEC, TILAWA_V0_MODEL_SPEC, TILAWA_V0_REFERENCE_SPEC, TILAWA_V1_MODEL_SPEC,
    TILAWA_V1_REFERENCE_SPEC, canonical_reciter_id, part_staging_path, plan_qcf_font_batch,
    plan_qcf_font_download, plan_surah_download, plan_tafseer_chapter_download,
    plan_tilawa_asset_download, plan_tilawa_v1_bundle, plan_translation_download, qcf_v4_cdn_url,
    qcf_v4_relative_path,
};
use bayaan_db::DownloadedSurah;
use bayaan_models::{
    BayaanError, DownloadCommitAction, DownloadKind, DownloadPlan, DownloadRetryDecision,
    DownloadSpec, DownloadState, DownloadStatus, OrphanSweepPlan,
};

use crate::types::FfiUserDataDomain;

use super::reciters::stream_for_surah;
use super::{BayaanEngine, current_unix_ms, read_lock};

#[uniffi::export]
impl BayaanEngine {
    /// Plans a single QCF V4 Tajweed font download (`p{page}.ttf` -> `{documents_dir}/qcf-fonts/p{page}-v4.ttf`).
    pub fn download_plan_qcf_font(
        &self,
        page: u16,
        documents_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_qcf_font_download(Path::new(&documents_dir), page)
    }

    /// Builds the exact QCF V4 font [`DownloadSpec`] targeting `{fonts_dir}/p{page}-v4.ttf`
    /// (`FFI_SPEC.md` §3.3 — `Documents/qcf-fonts/p{page}-v4.ttf`).
    pub fn qcf_font_download_spec(
        &self,
        page_number: u16,
        fonts_dir: String,
    ) -> Result<DownloadSpec, BayaanError> {
        let url = qcf_v4_cdn_url(page_number)?;
        let relative_path = qcf_v4_relative_path(page_number)?;
        let final_path = Path::new(&fonts_dir).join(format!("p{page_number}-v4.ttf"));
        let part_path = part_staging_path(&final_path);
        Ok(DownloadSpec {
            task_id: format!("qcf-v4:p{page_number}"),
            kind: bayaan_models::DownloadKind::QcfFont,
            url,
            part_path: part_path.to_string_lossy().into_owned(),
            final_path: final_path.to_string_lossy().into_owned(),
            relative_path,
            expected_bytes: None,
            expected_sha256: None,
            allow_cellular: true,
            metadata_json: format!(r#"{{"page":{page_number},"version":"v4"}}"#),
        })
    }

    /// Plans a deduplicated batch download of multiple QCF V4 font pages.
    pub fn download_plan_qcf_font_batch(
        &self,
        pages: Vec<u16>,
        documents_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_qcf_font_batch(Path::new(&documents_dir), &pages)
    }

    /// Plans a Tilawa asset/bundle download (`"v1"`, `"v1+second-look"`, `"tilawa-v1-model"`,
    /// `"tilawa-v1-reference"`, `"tilawa-second-look"`, `"v0"`, `"tilawa-v0-model"`, `"tilawa-v0-reference"`).
    pub fn download_plan_tilawa_model(
        &self,
        model_id: String,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        let docs = Path::new(&docs_dir);
        match model_id.trim().to_ascii_lowercase().as_str() {
            "v1" => Ok(plan_tilawa_v1_bundle(docs, false)),
            "v1+second-look" | "v1_second_look" => Ok(plan_tilawa_v1_bundle(docs, true)),
            "tilawa-v1-model" | "v1-model" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V1_MODEL_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v1-model".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-v1-reference" | "v1-reference" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V1_REFERENCE_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v1-reference".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-second-look" | "second-look" | "secondlook" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_SECOND_LOOK_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-second-look".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "v0" => {
                let m = plan_tilawa_asset_download(docs, &TILAWA_V0_MODEL_SPEC);
                let r = plan_tilawa_asset_download(docs, &TILAWA_V0_REFERENCE_SPEC);
                let total =
                    TILAWA_V0_MODEL_SPEC.expected_bytes + TILAWA_V0_REFERENCE_SPEC.expected_bytes;
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa:v0".to_owned(),
                    kind: m.kind,
                    specs: vec![m, r],
                    total_expected_bytes: Some(total),
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-v0-model" | "v0-model" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V0_MODEL_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v0-model".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-v0-reference" | "v0-reference" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V0_REFERENCE_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v0-reference".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            _ => Err(BayaanError::NotFound {
                entity: "tilawa_model".to_owned(),
                key: model_id,
            }),
        }
    }

    /// Plans the complete Tilawa `'v1'` bundle (plus optional `secondLook` judge model).
    pub fn download_plan_tilawa_v1_bundle(
        &self,
        docs_dir: String,
        include_second_look: bool,
    ) -> DownloadPlan {
        plan_tilawa_v1_bundle(Path::new(&docs_dir), include_second_look)
    }

    /// Plans an offline surah MP3 download by resolving the reciter's stream server from `ReciterCatalog`.
    ///
    /// Without a `rewayat_id`, saves the rewayah that [`Self::build_surah_audio_url`] plays. Fails
    /// when the reciter does not have the given one, or it does not have the surah.
    pub fn download_plan_surah(
        &self,
        reciter_id: String,
        rewayat_id: Option<String>,
        surah: u16,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        self.ensure_reciters()?;
        let rewayat_id = rewayat_id.filter(|id| !id.trim().is_empty());
        let (canonical_id, stream_id, server_url) = {
            let guard = read_lock(&self.reciters, "reciters")?;
            let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "reciters-fallback.json".to_owned(),
            })?;
            let reciter = catalog
                .get(&reciter_id)
                .or_else(|| catalog.get(canonical_reciter_id(&reciter_id)))
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "reciter".to_owned(),
                    key: reciter_id.clone(),
                })?;
            let stream = stream_for_surah(reciter, rewayat_id.as_deref(), surah)?;
            (
                reciter.id.clone(),
                stream.id.clone(),
                stream.server_url.clone(),
            )
        };
        plan_surah_download(
            Path::new(&docs_dir),
            &server_url,
            &canonical_id,
            Some(&stream_id),
            surah,
        )
    }

    /// Plans an offline surah MP3 download directly from an explicit `server_url`.
    pub fn download_plan_surah_with_server(
        &self,
        server_url: String,
        reciter_id: String,
        rewayat_id: Option<String>,
        surah: u16,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_surah_download(
            Path::new(&docs_dir),
            &server_url,
            &reciter_id,
            rewayat_id.as_deref(),
            surah,
        )
    }

    /// Plans a full-Quran AlQuran.cloud translation JSON download.
    pub fn download_plan_translation(
        &self,
        edition_id: String,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_translation_download(Path::new(&docs_dir), &edition_id)
    }

    /// Plans a single-chapter Quran.com v4 tafseer JSON download.
    pub fn download_plan_tafseer_chapter(
        &self,
        edition_id: String,
        surah: u16,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_tafseer_chapter_download(Path::new(&docs_dir), &edition_id, surah)
    }

    /// Enqueues a single [`DownloadSpec`] into Rust's download coordinator (deduplicating active tasks).
    pub fn download_enqueue(&self, spec: DownloadSpec) -> Result<DownloadStatus, BayaanError> {
        self.downloads.enqueue(spec, current_unix_ms())
    }

    /// Enqueues every spec inside a [`DownloadPlan`] into Rust's download coordinator.
    pub fn download_enqueue_plan(
        &self,
        plan: DownloadPlan,
    ) -> Result<Vec<DownloadStatus>, BayaanError> {
        self.downloads.enqueue_plan(&plan, current_unix_ms())
    }

    /// Marks `task_id` as actively downloading, incrementing its attempt counter.
    pub fn download_mark_started(&self, task_id: String) -> Result<DownloadStatus, BayaanError> {
        let status = self.downloads.mark_started(&task_id, current_unix_ms())?;
        self.emit_download_status(&status);
        Ok(status)
    }

    /// Records byte progress from the platform HTTP executor, coalescing emissions at
    /// `<= 10 Hz` (`100 ms`) or `>= 2%` delta.
    pub fn download_on_progress(
        &self,
        task_id: String,
        bytes_done: u64,
        bytes_total: Option<u64>,
    ) -> Result<Option<DownloadStatus>, BayaanError> {
        let maybe_status =
            self.downloads
                .on_progress(&task_id, bytes_done, bytes_total, current_unix_ms())?;
        if let Some(ref status) = maybe_status {
            self.emit_download_status(status);
        }
        Ok(maybe_status)
    }

    /// Verifies the staged `.part` file (size + pure-Rust SHA-256), promotes it atomically
    /// to `final_path` (or deletes corrupt `.part`), records completed surah downloads
    /// authoritatively into `UserDb.downloaded_surahs`, and emits terminal observer events.
    pub fn download_on_completed(
        &self,
        task_id: String,
        header_expected_bytes: Option<u64>,
    ) -> Result<DownloadCommitAction, BayaanError> {
        let now_ms = current_unix_ms();
        let (action, status) =
            self.downloads
                .on_completed(&task_id, header_expected_bytes, now_ms)?;
        self.emit_download_status(&status);
        match &action {
            DownloadCommitAction::CommitAtomicRename {
                final_path,
                verified_bytes,
                ..
            }
            | DownloadCommitAction::AlreadyComplete {
                final_path,
                verified_bytes,
                ..
            } if status.state == DownloadState::Completed => {
                if status.kind == DownloadKind::SurahAudio
                    && let Ok(Some(spec)) = self.downloads.spec(&task_id)
                {
                    // The React Native app downloads a batch one after another. Several transfers
                    // at once finish in any order, so the time of queueing keeps that order.
                    let queued_at_ms = self.downloads.queued_at_ms(&task_id)?.unwrap_or(now_ms);
                    self.record_completed_surah_download(
                        &spec,
                        final_path,
                        *verified_bytes,
                        queued_at_ms,
                    )?;
                }
                self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
            }
            _ => {}
        }
        Ok(action)
    }

    /// Records a transfer failure and evaluates Rust's exponential retry/backoff state machine.
    pub fn download_on_failed(
        &self,
        task_id: String,
        error_code: String,
        error_message: String,
        http_status: Option<u16>,
    ) -> Result<DownloadRetryDecision, BayaanError> {
        let (decision, status) = self.downloads.on_failed(
            &task_id,
            http_status,
            &error_code,
            &error_message,
            current_unix_ms(),
        )?;
        self.emit_download_status(&status);
        Ok(decision)
    }

    /// Pauses an active or pending download.
    pub fn download_pause(&self, task_id: String) -> Result<DownloadStatus, BayaanError> {
        let status = self.downloads.pause(&task_id, current_unix_ms())?;
        self.emit_download_status(&status);
        Ok(status)
    }

    /// Resumes a paused download back to `Pending`, or starts a failed one over.
    pub fn download_resume(&self, task_id: String) -> Result<DownloadStatus, BayaanError> {
        let now_ms = current_unix_ms();
        let mut status = self.downloads.resume(&task_id, now_ms)?;
        // Failed is final to the coordinator: it ignores the task's progress and throws its file
        // away. Only a new entry can finish.
        if status.state == DownloadState::Failed
            && let Some(spec) = self.downloads.spec(&task_id)?
        {
            status = self.downloads.enqueue(spec, now_ms)?;
        }
        self.emit_download_status(&status);
        Ok(status)
    }

    /// Cancels a download, deletes its staged `.part` file, and releases its destination lock.
    pub fn download_cancel(&self, task_id: String) -> Result<DownloadStatus, BayaanError> {
        let status = self.downloads.cancel(&task_id, current_unix_ms())?;
        self.emit_download_status(&status);
        Ok(status)
    }

    /// Lists all tracked download statuses sorted by `task_id`.
    pub fn download_list_tasks(&self) -> Result<Vec<DownloadStatus>, BayaanError> {
        self.downloads.list_tasks()
    }

    /// Plans a safe orphan sweep (legacy `QCF2\d{3}.ttf(.download)?`, stale `.part`/`.download`
    /// excluding active transfers, and iOS `CFNetworkDownload_*.tmp`) plus protected cache entries.
    pub fn download_plan_orphan_sweep(
        &self,
        docs_dir: String,
        caches_dir: Option<String>,
    ) -> Result<OrphanSweepPlan, BayaanError> {
        self.downloads
            .plan_orphan_sweep(Path::new(&docs_dir), caches_dir.as_deref().map(Path::new))
    }
}

impl BayaanEngine {
    fn record_completed_surah_download(
        &self,
        spec: &DownloadSpec,
        final_path: &str,
        verified_bytes: u64,
        downloaded_at_ms: i64,
    ) -> Result<(), BayaanError> {
        let (reciter_id, rewayat_id, surah_number) = parse_surah_download_identity(spec)
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: format!(
                    "completed SurahAudio task '{}' missing reciter_id/surah metadata",
                    spec.task_id
                ),
            })?;
        let local_path = if !spec.relative_path.trim().is_empty() {
            spec.relative_path.clone()
        } else {
            final_path.to_owned()
        };
        self.user_db.record_downloaded_surah(&DownloadedSurah {
            reciter_id,
            rewayat_id,
            surah_number,
            local_path,
            file_size_bytes: verified_bytes,
            downloaded_at_ms,
        })
    }
}

fn parse_surah_download_identity(spec: &DownloadSpec) -> Option<(String, String, u16)> {
    if let Ok(val) = serde_json::from_str::<serde_json::Value>(&spec.metadata_json)
        && let Some(reciter_id) = val
            .get("reciter_id")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
        && let Some(surah_u64) = val.get("surah").and_then(|v| v.as_u64())
        && let Ok(surah) = u16::try_from(surah_u64)
        && (1..=114).contains(&surah)
    {
        let rewayat_id = val
            .get("rewayat_id")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .unwrap_or("")
            .to_owned();
        return Some((reciter_id.to_owned(), rewayat_id, surah));
    }

    // Fallback: parse canonical task_id `"surah:{reciter_id}:{surah:03}"` or
    // `"surah:{reciter_id}:{rewayat_id}:{surah:03}"`.
    let rest = spec.task_id.strip_prefix("surah:")?;
    let parts: Vec<&str> = rest.split(':').collect();
    match parts.as_slice() {
        [reciter_id, surah_str] => {
            let surah = surah_str.parse::<u16>().ok()?;
            if reciter_id.is_empty() || !(1..=114).contains(&surah) {
                return None;
            }
            Some(((*reciter_id).to_owned(), String::new(), surah))
        }
        [reciter_id, rewayat_id, surah_str] => {
            let surah = surah_str.parse::<u16>().ok()?;
            if reciter_id.is_empty() || !(1..=114).contains(&surah) {
                return None;
            }
            Some(((*reciter_id).to_owned(), (*rewayat_id).to_owned(), surah))
        }
        _ => None,
    }
}
