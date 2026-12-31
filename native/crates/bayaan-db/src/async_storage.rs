//! Pure-Rust, zero-`unsafe`, fuzz-resilient React Native AsyncStorage readers & Zustand parsers
//! for both iOS (`RCTAsyncLocalStorage_V1`) and Android (`RKStorage` / `catalystLocalStorage`).
//!
//! ## Wire Formats
//! - **iOS (`@react-native-async-storage/async-storage` 2.2.0 `RNCAsyncStorage.mm`)**:
//!   - Primary directory: `<Library>/Application Support/com.bayaan.app/RCTAsyncLocalStorage_V1/`
//!   - Legacy fallback directories: `<Documents>/RCTAsyncLocalStorage_V1/`,
//!     `<Documents>/RNCAsyncLocalStorage_V1/`, `<Documents>/RCTAsyncLocalStorage/`
//!   - `manifest.json`: UTF-8 JSON object mapping `key -> string | null`.
//!   - Values with UTF-16 length `<= 1024` are stored inline as JSON strings in `manifest.json`.
//!   - Values with UTF-16 length `> 1024` are stored as `null` in `manifest.json` with the raw
//!     UTF-8 value written to `<storageDir>/<lowercase_md5(utf8(key))>` (32 lowercase hex chars).
//! - **Android (`ReactDatabaseSupplier` / `RKStorage`)**:
//!   - SQLite database at `<databasesDir>/RKStorage` opened strictly with
//!     `SQLITE_OPEN_READ_ONLY` + `PRAGMA query_only = ON`.
//!   - Reads `SELECT key, value FROM catalystLocalStorage` without mutating or creating files.
//!
//! ## Authoritative Store Keys (18 Persisted Zustand Stores + 14 Raw/Legacy Keys = 32 Keys)
//! Matches `user_migration_contract_reference.json` extracted from `origin/develop@e7495f2e`,
//! including all 5 previously misnamed/stale keys fixed for M10 & Android `IR-AND-001`.

#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used, clippy::expect_used)]

mod android;
mod ios;
mod keys;
mod models;
mod parsed;
mod raw_keys;
mod store_parsers;
mod values;

pub use android::*;
pub use ios::*;
pub use keys::*;
pub use models::*;
pub use parsed::*;
use raw_keys::*;
pub use store_parsers::parse_reminders_store;
pub(crate) use store_parsers::saved_repeat_counts_from_v0;
use store_parsers::*;
use values::*;
