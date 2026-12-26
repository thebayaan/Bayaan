// @ai-generated
/**
 * A download's ID is `reciterId-surahId` or `reciterId-surahId-rewayatId`
 * (see `buildDownloadId` in bulkDownloadSurahs.ts and the download sheets).
 * Reciter and rewayah IDs are UUIDs that hold dashes themselves, so the ID
 * cannot be split on '-': the surah is the 1 to 3 digit number between them.
 * No UUID group is that short, so the first such number is the surah.
 */
export interface DownloadIdParts {
  reciterId: string;
  surahId: number;
  rewayatId?: string;
}

const DOWNLOAD_ID = /^(.+?)-(\d{1,3})(?:-(.+))?$/;

/** The parts of a download ID, or null when it is not one. */
export function parseDownloadId(id: string): DownloadIdParts | null {
  const match = DOWNLOAD_ID.exec(id);
  if (!match) return null;
  return {
    reciterId: match[1],
    surahId: Number(match[2]),
    ...(match[3] ? {rewayatId: match[3]} : {}),
  };
}
