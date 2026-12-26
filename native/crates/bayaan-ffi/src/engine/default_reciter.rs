//! The default reciter, and the recording that plays when nobody names a rewayah.

use bayaan_content::ReciterCatalog;
use bayaan_models::BayaanError;

use crate::content_types::FfiCatalogReciter;

use super::{BayaanEngine, read_lock};

#[uniffi::export]
impl BayaanEngine {
    /// The default reciter: the one picked in Settings, else Mishary Alafasi, else the first with
    /// a Hafs recording (`store/reciterStore.ts` `resolveDefaultReciter`). `None` only while the
    /// catalogue is empty.
    pub fn get_default_reciter(&self) -> Result<Option<FfiCatalogReciter>, BayaanError> {
        self.with_default_pick(|catalog, picked| {
            catalog
                .resolve_default_reciter(picked)
                .cloned()
                .map(Into::into)
        })
    }

    /// The rewayah in which "Use Default Reciter" plays `surah`: `preferred_rewayat_id`, the one
    /// last chosen for this reciter, when it has the surah, else the first that has it, Hafs first
    /// (`hooks/useReciterSelection.ts`). `None` when the default reciter has not recorded the
    /// surah: open the reciter list then.
    #[uniffi::method(default(preferred_rewayat_id = None))]
    pub fn default_reciter_rewayat_id_for_surah(
        &self,
        surah: u16,
        preferred_rewayat_id: Option<String>,
    ) -> Result<Option<String>, BayaanError> {
        self.with_default_pick(|catalog, picked| {
            catalog
                .default_playback(picked, preferred_rewayat_id.as_deref(), surah)
                .map(|(_, stream)| stream.id.clone())
        })
    }

    /// The rewayah that a widget command without one plays, or `None` when the reciter is unknown
    /// or has not recorded `surah` (`services/widgets/handleWidgetCommand.ts` `rewayatForSurah`).
    ///
    /// Leave `reciter_id` out when the command names no reciter: it means the default one. Set
    /// `has_ayah` when the command starts at a verse, whose number is a Hafs one.
    #[uniffi::method(default(reciter_id = None, has_ayah = false))]
    pub fn widget_rewayat_id_for_surah(
        &self,
        surah: u16,
        reciter_id: Option<String>,
        has_ayah: bool,
    ) -> Result<Option<String>, BayaanError> {
        self.with_default_pick(|catalog, picked| {
            catalog
                .widget_playback(reciter_id.as_deref(), picked, surah, has_ayah)
                .map(|(_, stream)| stream.id.clone())
        })
    }
}

impl BayaanEngine {
    /// Runs `read` on the catalogue with the reciter picked in Settings.
    fn with_default_pick<T>(
        &self,
        read: impl FnOnce(&ReciterCatalog, Option<&str>) -> Option<T>,
    ) -> Result<Option<T>, BayaanError> {
        self.ensure_reciters()?;
        let picked = self.get_app_settings()?.default_reciter_id;
        let guard = read_lock(&self.reciters, "reciters")?;
        Ok(guard
            .as_ref()
            .and_then(|catalog| read(catalog, picked.as_deref())))
    }
}
