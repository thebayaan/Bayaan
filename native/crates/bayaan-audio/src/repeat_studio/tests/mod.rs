//! Unit tests for Repeat Studio.

use super::*;
use crate::mushaf_player::ayah_count_for_surah;
use crate::timing_numbering::{
    AudioUnitTarget, RewayahVerseMapService, SurahNumberingInput, TimingSetClass,
    decide_surah_numbering,
};
use crate::timing_numbering::{CanonicalRewayah, RawAyahTimestamp};

mod playback;
mod units;

pub(super) fn make_raw_surah(
    surah: u16,
    count: u16,
    step_ms: u64,
    offset_ms: u64,
) -> Vec<RawAyahTimestamp> {
    (1..=count)
        .map(|a| {
            let from = offset_ms + u64::from(a - 1) * step_ms;
            let to = offset_ms + u64::from(a) * step_ms;
            RawAyahTimestamp {
                surah_number: surah,
                ayah_number: a,
                timestamp_from_ms: from,
                timestamp_to_ms: to,
                duration_ms: step_ms,
            }
        })
        .collect()
}

pub(super) fn build_numbering(
    surah: u16,
    reciter_rw: Option<CanonicalRewayah>,
    set_class: Option<TimingSetClass>,
    raw: &[RawAyahTimestamp],
) -> Arc<TimingNumbering> {
    let vm = RewayahVerseMapService::new();
    let dec = decide_surah_numbering(
        SurahNumberingInput {
            reciter_rewayah: reciter_rw,
            surah,
            entries: raw,
            set_class,
        },
        &vm,
    );
    Arc::new(TimingNumbering::create(
        surah, dec.mode, reciter_rw, dec.reason, raw, &vm,
    ))
}
