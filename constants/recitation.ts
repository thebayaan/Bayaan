import {SECOND_LOOK_ENABLED} from '@/services/recitation/secondLook/config';
import {
  V1_FULL_DOWNLOAD_MB,
  V1_LITE_DOWNLOAD_MB,
  v1DownloadMb,
} from '@/services/recitation/v1/assets';

/** The legacy v0 recognition model and phoneme corpus, as the UI states them. */
export const RECITATION_FOLLOWER_MB = 75;

/** Those and the second look's model together, as the UI states them (legacy v0). */
export const RECITATION_DOWNLOAD_MB = SECOND_LOOK_ENABLED
  ? 111
  : RECITATION_FOLLOWER_MB;

/** Tilawa v5 full-tier bundle (v3 full + V5 verifier + ref-v3, MIT). */
export const RECITATION_V1_FULL_DOWNLOAD_MB = V1_FULL_DOWNLOAD_MB;

/** Tilawa v5 lite-tier bundle (v3 lite + V5 verifier + ref-v3, MIT). */
export const RECITATION_V1_LITE_DOWNLOAD_MB = V1_LITE_DOWNLOAD_MB;

/** Tilawa v5 download size for the current device tier (79 MB full / 36 MB lite). */
export const RECITATION_V1_FOLLOWER_MB = v1DownloadMb();

/** Tilawa v5 needs no secondLook model, so its total download matches the v5 bundle. */
export const RECITATION_V1_DOWNLOAD_MB = RECITATION_V1_FOLLOWER_MB;

/** What follow-along downloads with this follower, as the UI states it. */
export function recitationDownloadMb(choice: 'v0' | 'v1'): number {
  return choice === 'v1' ? v1DownloadMb() : RECITATION_DOWNLOAD_MB;
}
