//! The Basmala and isti'adha openings in free recitation.

use super::*;

/// Canonical Isti'adha (`أَعُوذُ بِٱللَّهِ مِنَ ٱلشَّيْطَـٰنِ ٱلرَّجِيمِ`) in `tilawa-atomic-v3`
/// compact phoneme IDs.
pub(crate) fn istiadha_phonemes() -> Vec<u8> {
    "ءaعUذuبiلAهiمiنaشaيطAنiرaجIم"
        .chars()
        .filter_map(crate::tokens::id_of)
        .collect()
}

impl HifzPipeline {
    fn basmala_phonemes(&self) -> Vec<u8> {
        let Some((b0, b1)) = self.reference.ayah_word_range(1, 1) else {
            return Vec::new();
        };
        (b0..b1)
            .flat_map(|g| self.reference.primary_form(g).iter().copied())
            .collect()
    }

    /// Strips leading non-Quran opening phrases (`Isti'adha` and/or `Basmala`) from `hyp_ids`.
    /// Returns `(after_opening_idx, basmala_start_idx, saw_istiadha)`.
    pub(super) fn strip_opening_phrases(&self, hyp_ids: &[u8]) -> (usize, Option<usize>, bool) {
        let istiadha = istiadha_phonemes();
        let basmala = self.basmala_phonemes();
        let mut offset = 0usize;
        let mut basmala_start = None;
        let mut saw_istiadha = false;

        for _ in 0..3 {
            let rem = &hyp_ids[offset..];
            if !saw_istiadha
                && !istiadha.is_empty()
                && let Some((_, end)) =
                    align_prefix_phrase(&istiadha, rem, FREE_ISTIADHA_PREFIX_MAX_COST)
            {
                offset += end;
                saw_istiadha = true;
                continue;
            }
            if !basmala.is_empty()
                && let Some((_, end)) =
                    align_prefix_phrase(&basmala, rem, FREE_BASMALA_PREFIX_MAX_COST)
            {
                basmala_start = Some(offset);
                offset += end;
                continue;
            }
            break;
        }

        (offset, basmala_start, saw_istiadha)
    }

    pub(super) fn recent_tail_ends_with_basmala(&self) -> Option<usize> {
        let ff = self.free_follow.as_ref()?;
        let basmala = self.basmala_phonemes();
        if basmala.is_empty() || ff.recent_tokens.len() * 3 < basmala.len() * 2 {
            return None;
        }
        let ids: Vec<u8> = ff.recent_tokens.iter().map(|t| t.id).collect();
        align_suffix_phrase(&basmala, &ids, 0.28).map(|(_, start)| start)
    }

    fn next_words_start_with_bism(&self) -> bool {
        let basmala = self.basmala_phonemes();
        if basmala.len() < 4 {
            return false;
        }
        let bism_prefix = &basmala[..4];
        let cursor = self.aligner.cursor();
        let n = self.aligner.word_count();
        for w in cursor..(cursor + 2).min(n) {
            let form = self
                .reference
                .primary_form(self.aligner.first_global() + w as u32);
            if form.len() >= 4 && form[..4] == *bism_prefix {
                return true;
            }
        }
        false
    }

    fn matches_basmala_prefix(basmala: &[u8], cand_ids: &[u8]) -> bool {
        if basmala.len() < 4 || cand_ids.len() < 3 || cand_ids.len() > basmala.len() + 2 {
            return false;
        }
        if cand_ids.len() == 3 {
            cand_ids == &basmala[..3]
        } else {
            align_prefix_phrase(cand_ids, basmala, 0.30).is_some()
        }
    }

    pub(super) fn flush_pending_basmala_into_aligner(&mut self) {
        let held = self
            .free_follow
            .as_mut()
            .map(|ff| std::mem::take(&mut ff.pending_basmala_tokens))
            .unwrap_or_default();
        if !held.is_empty() {
            self.aligner.push_tokens(&held, &mut self.ev_scratch);
        }
    }

    /// Holds streaming mid-take Basmala prefix tokens (`بِسْمِ...`) until the full Basmala
    /// completes (triggering `drop_lock_to_acquire`) or speech diverges (flushing immediately
    /// into `aligner`). Prevents `Aligner::try_restart` on `1:1..` from snapping back to index 0
    /// mid-Basmala and wiping earlier recited ayahs.
    pub(super) fn filter_or_hold_basmala_prefix(&mut self) -> Vec<DecodedToken> {
        let basmala = self.basmala_phonemes();
        if basmala.len() < 4 {
            return self.tok_scratch.clone();
        }
        let incoming: Vec<DecodedToken> = self
            .tok_scratch
            .iter()
            .copied()
            .filter(|t| t.id != WORD_BOUNDARY)
            .collect();
        if incoming.is_empty() {
            return Vec::new();
        }
        let expecting_bism = self.next_words_start_with_bism();
        let Some(ff) = self.free_follow.as_mut() else {
            return incoming;
        };

        if !ff.pending_basmala_tokens.is_empty() {
            for &t in &incoming {
                if let Some(last) = ff.pending_basmala_tokens.last_mut()
                    && last.id == t.id
                    && t.start_frame.saturating_sub(last.end_frame) <= 3
                {
                    last.end_frame = t.end_frame;
                    last.conf = last.conf.max(t.conf);
                    continue;
                }
                ff.pending_basmala_tokens.push(t);
            }
            let cand_ids: Vec<u8> = ff.pending_basmala_tokens.iter().map(|t| t.id).collect();
            if Self::matches_basmala_prefix(&basmala, &cand_ids) {
                return Vec::new();
            }
            return std::mem::take(&mut ff.pending_basmala_tokens);
        }

        if expecting_bism {
            return incoming;
        }
        for s in 0..incoming.len() {
            if incoming[s].id == basmala[0] && incoming.len() - s >= 3 {
                let cand_ids: Vec<u8> = incoming[s..].iter().map(|t| t.id).collect();
                if Self::matches_basmala_prefix(&basmala, &cand_ids) {
                    ff.pending_basmala_tokens.extend_from_slice(&incoming[s..]);
                    return incoming[..s].to_vec();
                }
            }
        }
        incoming
    }
}
