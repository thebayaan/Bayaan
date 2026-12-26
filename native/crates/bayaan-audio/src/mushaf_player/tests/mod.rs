//! Unit tests for the Mushaf playback controller.

use super::*;

mod playback;
mod sessions;
mod verse_units;

pub(super) fn sample_timings() -> Vec<MushafAyahTiming> {
    vec![
        MushafAyahTiming {
            ayah: 1,
            start_ms: 4000,
            end_ms: 9000,
        },
        MushafAyahTiming {
            ayah: 2,
            start_ms: 9000,
            end_ms: 15000,
        },
        MushafAyahTiming {
            ayah: 3,
            start_ms: 15000,
            end_ms: 21000,
        },
    ]
}
