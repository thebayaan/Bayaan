//! Budget-phone-optimized Hifz / live recitation engine for Bayaan v4.
//!
//! Everything CPU-heavy lives here so 2 GB Android phones only pay for the ONNX forward pass:
//! 16 kHz PCM ring buffer, VAD, Kaldi fbank, CTC decoding, streaming word aligner, Hifz session
//! logic, 2-pass second-look judge, whole-Quran Ayah identification, Ayah practice retry &
//! structural correction loops, reveal/mark hit-testing, and share-card layout.

#![deny(clippy::unwrap_used)]

pub mod aligner;
pub mod constants;
pub mod ctc;
pub mod engine;
pub mod fbank;
pub mod identify;
mod istiadha;
pub mod judge;
pub mod marks;
pub mod practice;
pub mod reference;
pub mod ring;
pub mod session;
pub mod share;
pub mod tokens;
pub mod vad;
