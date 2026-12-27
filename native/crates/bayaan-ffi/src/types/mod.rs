//! Records, enums and conversions that cross the UniFFI boundary, one file per subject.

mod adhkar;
mod annotations;
mod audio;
mod car;
mod downloads;
mod engine;
mod events;
mod home;
mod language;
mod migration;
mod mushaf_pages;
mod mushaf_text;
mod pages;
mod recent_reads;
mod reciters;
mod reminders;
mod search;
mod settings;
mod settings_pages;
mod shell;
mod snapshots;
mod surah_lists;
mod uploads;
mod widget_documents;
mod widgets;

pub use adhkar::*;
pub use annotations::*;
pub use audio::*;
pub use car::*;
pub use downloads::*;
pub use engine::*;
pub use events::*;
pub use home::*;
pub use language::*;
pub use migration::*;
pub use mushaf_pages::*;
pub use mushaf_text::*;
pub(crate) use mushaf_text::{canonical_tajweed_rule_definitions, convert_tajweed_spans};
pub use pages::*;
pub use recent_reads::*;
pub use reciters::*;
pub use reminders::*;
pub use search::*;
pub use settings::*;
pub use settings_pages::*;
pub use shell::*;
pub use snapshots::*;
pub use surah_lists::*;
pub use uploads::*;
pub use widget_documents::*;
pub use widgets::*;

pub(crate) fn clamp_u32(v: usize) -> u32 {
    v.min(u32::MAX as usize) as u32
}
