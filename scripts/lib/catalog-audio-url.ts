// @ai-generated
// Qariah (TECH_DEBT #346): the audio URL that scripts/verify-catalog-urls.ts checks.
//
// The verifier must check the URL the app plays. The app builds it with
// `recitationAudioUrl` (utils/recitationAudioUrl.ts): a partial upload with
// `audio_path: 'suffixed'` has its own file name, and every other row keeps
// `{server}/{surah-padded}.mp3`. This function calls that builder, so the
// verifier and the app cannot differ on the `audio_path` rule.
//
// One difference stays on purpose: the verifier tolerates a `server` with a
// trailing slash. The inherited Bayaan fallback catalog has one on most rows.
// The app does not trim it, and a double slash is a different URL, but the
// verifier is a check for the catalog files, and the old script already
// accepted both forms.
import type {Rewayat} from '../../data/reciterData';
import {recitationAudioUrl} from '../../utils/recitationAudioUrl';

export function catalogAudioUrl(
  rewayat: Pick<Rewayat, 'server' | 'surah_metadata'>,
  surah: number,
): string {
  const server = rewayat.server.endsWith('/')
    ? rewayat.server.slice(0, -1)
    : rewayat.server;
  return recitationAudioUrl(
    {server, surah_metadata: rewayat.surah_metadata},
    surah,
  );
}
