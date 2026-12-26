//! UniFFI CLI bindings generator for Kotlin and Swift.
//!
//! Usage:
//!   cargo build -p bayaan-ffi
//!   cargo run -p bayaan-ffi --bin uniffi-bindgen -- generate \
//!     --library target/debug/libbayaan_ffi.dylib \
//!     --language kotlin --out-dir bindings/kotlin

fn main() {
    uniffi::uniffi_bindgen_main();
}
