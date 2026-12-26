//! Listener seeks, seek settling and timing-entry lookup.

use super::{MushafAyahTiming, MushafPlaybackController, MushafPlayerEffect};
use crate::timing_numbering::{TimingNumberingMode, is_in_basmala_intro};

impl MushafPlaybackController {
    /// A listener's seek within the surah (lock screen, progress bar). The jump itself ends
    /// neither a verse nor the range: both apply from the verse reached.
    pub(crate) fn seek_to(&mut self, position_ms: u64) -> Vec<MushafPlayerEffect> {
        if !self.active || self.is_loading() || self.duration_ms == 0 {
            return Vec::new();
        }
        let target = position_ms.min(self.duration_ms);
        let from = std::mem::replace(&mut self.position_ms, target);
        let tracked = self.numbering_mode != TimingNumberingMode::Disabled;
        let intro = tracked
            && is_in_basmala_intro(&self.raw_timings_snapshot(), target, self.current_surah);
        // Before the first verse, the verse reached is the one that comes next.
        let reached = self.find_ayah_at_ms(target).or_else(|| {
            self.timestamps
                .iter()
                .find(|t| t.ayah != 0 && t.start_ms >= target)
                .copied()
        });
        if tracked && let Some(reached) = reached {
            let (first, last) = self.verse_loop_unit(self.current_ayah);
            if !(first..=last).contains(&reached.ayah) {
                self.verse_play_count = 1;
            }
            self.current_ayah = reached.ayah;
        }
        self.arm_seek_settle(target, Some(from));
        self.listener_seek_ms = target;

        let mut effects = vec![MushafPlayerEffect::SeekToMs {
            position_ms: target,
            surah: self.current_surah,
            ayah: self.current_ayah,
        }];
        if tracked && !intro {
            effects.push(self.emit_current_ayah());
        }
        if intro != self.in_basmala_intro {
            self.in_basmala_intro = intro;
            effects.push(MushafPlayerEffect::EmitBasmalaIntro {
                surah: if intro { self.current_surah } else { 0 },
            });
        }
        effects
    }

    pub(super) fn emit_current_ayah(&self) -> MushafPlayerEffect {
        let verse_key = self
            .current_verse_keys()
            .into_iter()
            .next()
            .unwrap_or_else(|| format!("{}:{}", self.current_surah, self.current_ayah));
        MushafPlayerEffect::EmitAyah {
            surah: self.current_surah,
            ayah: self.current_ayah,
            verse_key,
        }
    }

    pub(super) fn effective_end_margin_ms(t: MushafAyahTiming) -> u64 {
        let duration = t.end_ms.saturating_sub(t.start_ms);
        60u64.min(duration / 4)
    }

    pub(super) fn eof_seek_trigger_ms(&self) -> Option<u64> {
        self.timing_for_ayah(self.current_ayah)
            .map(|t| t.end_ms.saturating_sub(Self::effective_end_margin_ms(t)))
            .or_else(|| (self.position_ms > 0).then_some(self.position_ms))
    }

    pub(super) fn is_seek_landed(&self, position_ms: u64, target_ms: u64) -> bool {
        if let Some(trig) = self.pending_seek_trigger_ms
            && trig > target_ms
            && position_ms >= trig
        {
            return false;
        }
        let back_tol = 50u64.min(target_ms / 2);
        if position_ms < target_ms.saturating_sub(back_tol) {
            return false;
        }
        // A seek into the middle of a verse may land anywhere after it: only a jump to a verse's
        // start is bounded by that verse's end.
        if let Some(cur) = self.timing_for_ayah(self.current_ayah)
            && cur.end_ms > cur.start_ms
            && cur.start_ms >= target_ms
        {
            let margin = Self::effective_end_margin_ms(cur);
            let end_trigger = cur.end_ms.saturating_sub(margin);
            if position_ms >= end_trigger {
                return false;
            }
            let safe_span = end_trigger.saturating_sub(target_ms);
            let forward_tol = 500u64.min(safe_span.saturating_mul(3) / 4).max(1);
            let max_landed = if safe_span > 1_000 {
                end_trigger.saturating_sub(1)
            } else {
                target_ms.saturating_add(forward_tol)
            };
            return position_ms <= max_landed;
        }
        position_ms.abs_diff(target_ms) <= 500
    }

    pub(super) fn arm_seek_settle(&mut self, target_ms: u64, trigger_ms: Option<u64>) {
        let target_duration = self
            .timing_for_ayah(self.current_ayah)
            .map(|t| t.end_ms.saturating_sub(t.start_ms))
            .unwrap_or(u64::MAX);
        self.seek_settle_ticks = if target_duration <= 200 { 1 } else { 2 };
        self.pending_seek_target_ms = Some(target_ms);
        self.pending_seek_trigger_ms = trigger_ms;
        self.stale_seek_ticks_remaining = crate::repeat_studio::REPEAT_SEEK_SETTLE_MAX_TICKS;
        self.listener_seek_ms = 0;
    }

    pub(super) fn clear_seek_settle(&mut self) {
        self.seek_settle_ticks = 0;
        self.pending_seek_target_ms = None;
        self.pending_seek_trigger_ms = None;
        self.stale_seek_ticks_remaining = 0;
    }

    pub(super) fn timing_for_ayah(&self, ayah: u16) -> Option<MushafAyahTiming> {
        let fast = usize::from(ayah.saturating_sub(1));
        if let Some(t) = self.timestamps.get(fast)
            && t.ayah == ayah
        {
            return Some(*t);
        }
        self.timestamps.iter().find(|t| t.ayah == ayah).copied()
    }

    /// Last entry of `ayah`'s first run of consecutive entries: a verse recited twice in a row has
    /// two entries with its number, and it ends with the second.
    pub(super) fn last_timing_for_ayah(&self, ayah: u16) -> Option<MushafAyahTiming> {
        self.timestamps
            .iter()
            .skip_while(|t| t.ayah != ayah)
            .take_while(|t| t.ayah == ayah)
            .last()
            .copied()
    }

    pub(super) fn find_ayah_at_ms(&self, position_ms: u64) -> Option<MushafAyahTiming> {
        let first = self.timestamps.first()?;
        if position_ms < first.start_ms {
            return None;
        }
        let idx = self
            .timestamps
            .partition_point(|t| t.start_ms <= position_ms);
        let candidate = self.timestamps.get(idx.saturating_sub(1)).copied()?;
        if candidate.ayah == 0 {
            return None;
        }
        Some(candidate)
    }
}
