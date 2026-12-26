//! Pure-Rust `rusqlite` persistence for Bayaan RN's live `verse-annotations.db`
//! plus read-only helpers for RN's live downloaded `translations.db`, `tafaseer.db`,
//! and `timestamps_v5.db` in `Documents/SQLite/`.
//!
//! Ensures Rust owns 100% of SQLite I/O (zero C `sqlite3` in Swift or Kotlin) while
//! remaining byte-for-byte schema-compatible with existing RN user databases.

mod connection;
mod downloads;
mod marks;
mod notes;
mod records;
mod rows;
#[cfg(test)]
mod tests;

pub use connection::*;
pub use downloads::*;
pub use records::*;
use rows::*;
