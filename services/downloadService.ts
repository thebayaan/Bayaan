import * as FileSystem from 'expo-file-system/legacy';
import {fetchAudioUrl} from './dataService';
import {DownloadedSurah} from './player/store/downloadStore';
// @ai Report-only: why a download did not work.
import {
  DOWNLOAD_STALL_MS,
  reportDownloadFailed,
  reportDownloadStalled,
} from './analytics/failureTelemetry';

interface DownloadResult {
  filePath: string; // This is now a RELATIVE path (just the filename)
  fileSize: number;
}

/**
 * Resolves a relative file path (filename) to an absolute path.
 * This is necessary because iOS changes the app container UUID on updates,
 * so we store only the filename and reconstruct the full path at runtime.
 * @param relativePath - The filename or relative path
 * @returns The full absolute path using the current documentDirectory
 */
export function resolveFilePath(relativePath: string): string {
  // If it's already an absolute path (legacy data), extract just the filename
  if (relativePath.startsWith('file://') || relativePath.startsWith('/')) {
    const filename = relativePath.split('/').pop() || relativePath;
    return `${FileSystem.documentDirectory}${filename}`;
  }
  // Otherwise, it's already a relative path (just filename)
  return `${FileSystem.documentDirectory}${relativePath}`;
}

/**
 * Extracts just the filename from a path (for migration purposes)
 * @param filePath - Full path or filename
 * @returns Just the filename
 */
export function extractFilename(filePath: string): string {
  if (filePath.startsWith('file://') || filePath.startsWith('/')) {
    return filePath.split('/').pop() || filePath;
  }
  return filePath;
}

/**
 * Downloads a Surah MP3 for offline playback
 * @param surahId - The Surah number (1-114)
 * @param reciterId - The reciter's unique identifier
 * @param rewayatId - Optional: the rewayat ID (reading style)
 * @param onProgress - Optional: callback for download progress (0-1)
 * @returns Promise resolving to download result with file path and size
 * @throws {Error} When download fails or invalid parameters provided
 */
export async function downloadSurah(
  surahId: number,
  reciterId: string,
  rewayatId?: string,
  onProgress?: (progress: number) => void,
): Promise<DownloadResult> {
  // Validate inputs
  if (!surahId || surahId < 1 || surahId > 114) {
    throw new Error(`Invalid surah ID: ${surahId}. Must be between 1 and 114.`);
  }

  if (!reciterId || typeof reciterId !== 'string') {
    throw new Error('Invalid reciter ID provided');
  }

  // Sanitize file name components to prevent path injection
  const sanitizedReciterId = reciterId.replace(/[^a-zA-Z0-9_-]/g, '');
  const sanitizedRewayatId = rewayatId?.replace(/[^a-zA-Z0-9_-]/g, '');

  // @ai-start Report-only: what the failure report needs.
  const startedAt = Date.now();
  let stage: 'url_lookup' | 'transfer' | 'http_status' = 'url_lookup';
  let reportUrl: string | null = null;
  let httpStatus: number | null = null;
  let bytesReceived = 0;
  let bytesExpected: number | null = null;
  let stallTimer: ReturnType<typeof setTimeout> | null = null;
  // @ai-end

  try {
    // Get the remote URL using the data service
    const remoteUrl = await fetchAudioUrl(surahId, reciterId, rewayatId);
    reportUrl = remoteUrl; // @ai
    stage = 'transfer'; // @ai

    // Generate safe file name
    const padded = surahId.toString().padStart(3, '0');
    const fileName = sanitizedRewayatId
      ? `${padded}_${sanitizedReciterId}_${sanitizedRewayatId}.mp3`
      : `${padded}_${sanitizedReciterId}.mp3`;
    const localPath = `${FileSystem.documentDirectory}${fileName}`;

    // Check if file already exists
    const fileInfo = await FileSystem.getInfoAsync(localPath);
    if (fileInfo.exists) {
      console.log('File already exists:', localPath);
      // Return only the filename (relative path) for storage
      return {
        filePath: fileName,
        fileSize: fileInfo.size || 0,
      };
    }

    console.log(`Downloading Surah ${surahId}...`);

    // Use downloadResumable for progress tracking
    const downloadResumable = FileSystem.createDownloadResumable(
      remoteUrl,
      localPath,
      {},
      // @ai Always listen: the failure report needs the bytes received.
      downloadProgress => {
        bytesReceived = downloadProgress.totalBytesWritten;
        if (downloadProgress.totalBytesExpectedToWrite > 0)
          bytesExpected = downloadProgress.totalBytesExpectedToWrite;
        if (!onProgress) return;
        const progress =
          downloadProgress.totalBytesWritten /
          downloadProgress.totalBytesExpectedToWrite;
        onProgress(progress);
      },
    );

    // @ai-start Report-only: a download with no byte after DOWNLOAD_STALL_MS. It keeps running.
    stallTimer = setTimeout(() => {
      stallTimer = null;
      if (bytesReceived > 0) return;
      reportDownloadStalled({
        reciterId,
        rewayahId: rewayatId,
        surahId,
        url: remoteUrl,
        waitedMs: Date.now() - startedAt,
      });
    }, DOWNLOAD_STALL_MS);
    // @ai-end

    const result = await downloadResumable.downloadAsync();

    if (!result) {
      throw new Error('Download failed: no result returned');
    }

    // @ai-start downloadAsync() does not reject on an HTTP error: it saves the error body as the
    // .mp3. Delete that body and fail, so the surah is not marked downloaded and the status is sent.
    if (result.status < 200 || result.status >= 300) {
      stage = 'http_status';
      httpStatus = result.status;
      await FileSystem.deleteAsync(localPath, {idempotent: true}).catch(
        () => undefined,
      );
      throw new Error(`Download failed: HTTP ${result.status}`);
    }
    // @ai-end

    const fileSize = result.headers['Content-Length']
      ? parseInt(result.headers['Content-Length'], 10)
      : 0;

    console.log('Download complete:', localPath, `Size: ${fileSize} bytes`);

    // Return only the filename (relative path) for storage
    // This ensures paths remain valid after app updates on iOS
    return {
      filePath: fileName,
      fileSize,
    };
  } catch (error) {
    console.error('Download failed:', error);
    // @ai Report-only.
    reportDownloadFailed({
      reciterId,
      rewayahId: rewayatId,
      surahId,
      stage,
      url: reportUrl,
      httpStatus,
      error,
      bytesReceived,
      bytesExpected,
      elapsedMs: Date.now() - startedAt,
    });
    const errorMessage =
      error instanceof Error ? error.message : 'Unknown error occurred';
    throw new Error(`Failed to download Surah ${surahId}: ${errorMessage}`);
  } finally {
    if (stallTimer) clearTimeout(stallTimer); // @ai
  }
}

export async function clearAllDownloads(
  downloads: DownloadedSurah[],
): Promise<void> {
  const errors: string[] = [];

  // Delete all files in parallel for better performance
  const deletePromises = downloads.map(async download => {
    try {
      // Resolve the relative path to absolute path
      const absolutePath = resolveFilePath(download.filePath);
      const fileInfo = await FileSystem.getInfoAsync(absolutePath);
      if (fileInfo.exists) {
        await FileSystem.deleteAsync(absolutePath);
        console.log('Deleted file:', absolutePath);
      }
    } catch (error) {
      const errorMessage =
        error instanceof Error ? error.message : 'Unknown error occurred';
      const errorMsg = `Failed to delete ${download.filePath}: ${errorMessage}`;
      console.error(errorMsg);
      errors.push(errorMsg);
    }
  });

  // Wait for all deletions to complete
  await Promise.all(deletePromises);

  // If any deletions failed, throw an error with details
  if (errors.length > 0) {
    throw new Error(
      `Failed to delete ${errors.length} files:\n${errors.join('\n')}`,
    );
  }
}

export async function removeDownload(download: DownloadedSurah): Promise<void> {
  try {
    // Resolve the relative path to absolute path
    const absolutePath = resolveFilePath(download.filePath);
    const fileInfo = await FileSystem.getInfoAsync(absolutePath);
    if (fileInfo.exists) {
      await FileSystem.deleteAsync(absolutePath);
      console.log('Deleted file:', absolutePath);
    }
  } catch (error) {
    console.error('Error deleting file:', download.filePath, error);
    const errorMessage =
      error instanceof Error ? error.message : 'Unknown error occurred';
    throw new Error(
      `Failed to delete file ${download.filePath}: ${errorMessage}`,
    );
  }
}
