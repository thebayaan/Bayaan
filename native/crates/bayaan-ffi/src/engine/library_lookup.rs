//! Lookups in the user's library that follow the catalogue's rules.

use bayaan_content::find_download_for_playback;
use bayaan_db::rank_names;
use bayaan_models::BayaanError;

use crate::m5_m6_m7_types::FfiDownloadedSurah;
use crate::user_v2_types::FfiCustomReciter;

use super::{BayaanEngine, read_lock};

#[uniffi::export]
impl BayaanEngine {
    /// The downloaded surah that plays this recitation, or `None` when it has to be streamed.
    ///
    /// `rewayat_id` may be a stream id or slug. A download saved without a rewayah plays only for
    /// the reciter's first rewayah. Play the row's own `local_path`: files saved before two
    /// reciters were merged keep the old id in their name.
    #[uniffi::method(default(rewayat_id = None))]
    pub fn find_download_for_playback(
        &self,
        reciter_id: String,
        surah_number: u16,
        rewayat_id: Option<String>,
    ) -> Result<Option<FfiDownloadedSurah>, BayaanError> {
        self.ensure_reciters()?;
        let (rewayat_id, first_rewayat_id) = {
            let guard = read_lock(&self.reciters, "reciters")?;
            let streams = guard
                .as_ref()
                .and_then(|catalog| catalog.get(&reciter_id))
                .map_or(&[][..], |reciter| &reciter.rewayat);
            let stream_id = rewayat_id.map(|wanted| {
                streams
                    .iter()
                    .find(|stream| stream.id == wanted || stream.slug == wanted)
                    .map_or(wanted, |stream| stream.id.clone())
            });
            (stream_id, streams.first().map(|stream| stream.id.clone()))
        };
        let downloads = self.user_db.list_downloaded_surahs()?;
        Ok(find_download_for_playback(
            &downloads,
            &reciter_id,
            surah_number,
            rewayat_id.as_deref(),
            first_rewayat_id.as_deref(),
        )
        .cloned()
        .map(Into::into))
    }

    /// Custom reciters whose name matches `query`, best first, with the catalogue's matcher
    /// (Arabic folding, accents, typos).
    #[uniffi::method(default(limit = None))]
    pub fn search_custom_reciters(
        &self,
        query: String,
        limit: Option<u32>,
    ) -> Result<Vec<FfiCustomReciter>, BayaanError> {
        let reciters = self.user_db.list_custom_reciters()?;
        let names: Vec<String> = reciters.iter().map(|r| r.name.clone()).collect();
        let ranked = rank_names(&names, &query, limit.map(|l| l as usize), None)?;
        Ok(ranked
            .into_iter()
            .filter_map(|index| reciters.get(index).cloned())
            .map(Into::into)
            .collect())
    }
}
