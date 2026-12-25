package com.bayaan.nativeapp.data.bootstrap

import android.content.Context
import android.content.res.AssetManager
import android.os.Build
import android.os.StatFs
import androidx.annotation.RequiresApi
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

/**
 * Abstract read-only access to bundled APK assets so [AssetBootstrapManager] can be
 * exercised deterministically in pure-JVM unit tests without Robolectric.
 */
interface AssetSource {
    /** Lists immediate child names under [path] (empty string for root), or empty if not a directory. */
    fun list(path: String): List<String>

    /** Opens a bundled asset file at [path] relative to `assets/`. */
    fun open(path: String): InputStream

    /** Returns true when a readable file exists at [path]. */
    fun exists(path: String): Boolean
}

/** Production [AssetSource] backed by Android's [AssetManager]. */
class ApkAssetSource(
    private val assetManager: AssetManager,
) : AssetSource {
    override fun list(path: String): List<String> =
        runCatching { assetManager.list(path)?.toList().orEmpty() }.getOrDefault(emptyList())

    override fun open(path: String): InputStream = assetManager.open(path)

    override fun exists(path: String): Boolean = try {
        assetManager.open(path).use { true }
    } catch (_: IOException) {
        false
    }
}

/** Injectable free-space probe (`StatFs` in Android production, fakeable in tests). */
fun interface StorageChecker {
    fun availableBytes(directory: File): Long
}

/** Default Android [StatFs] storage checker. */
object AndroidStorageChecker : StorageChecker {
    override fun availableBytes(directory: File): Long {
        val target = if (directory.exists()) directory else directory.parentFile ?: directory
        if (!target.exists()) {
            target.mkdirs()
        }
        return runCatching { StatFs(target.absolutePath).availableBytes }.getOrDefault(Long.MAX_VALUE)
    }
}

/**
 * Callback interface for installing custom pack descriptors in tests or specialized host flows.
 * Production remote asset downloads are coordinated strictly through Rust `DownloadCoordinator`
 * and [com.bayaan.nativeapp.data.download.BayaanDownloadExecutor].
 */
fun interface AssetPackDownloader {
    suspend fun downloadToTempFile(
        remoteUrl: String,
        tempDestination: File,
        onBytesWritten: (bytesWritten: Long, totalBytes: Long) -> Unit,
    )
}

/** Typed failure reasons emitted by [AssetBootstrapManager]. */
sealed class AssetBootstrapException(
    message: String,
    cause: Throwable? = null,
) : IOException(message, cause) {

    class InsufficientStorage(
        val requiredBytes: Long,
        val availableBytes: Long,
    ) : AssetBootstrapException(
        "Insufficient storage: need $requiredBytes bytes, only $availableBytes bytes free.",
    )

    class ChecksumMismatch(
        val relativePath: String,
        val expectedSha256: String,
        val actualSha256: String,
    ) : AssetBootstrapException(
        "SHA-256 verification failed for $relativePath (expected=$expectedSha256, actual=$actualSha256).",
    )

    class MissingPackDownloader(
        val packId: AssetPackId,
    ) : AssetBootstrapException(
        "Cannot download optional pack ${packId.name}: no AssetPackDownloader configured.",
    )

    class UnknownPack(
        val packId: AssetPackId,
    ) : AssetBootstrapException(
        "No descriptor registered for pack ${packId.name}.",
    )
}

/**
 * First-launch Android APK asset extractor into `context.filesDir/bayaan_data/`.
 *
 * Responsibilities:
 * 1. Extracts bundled `databases/`, `fonts/`, `locales/`, `data/`, `audio/`,
 *    `reciter-images/`, and `adhkar-images/` from APK `assets/` into `filesDir/bayaan_data/`
 *    with atomic `.tmp` swap and manifest digest checks (`asset-manifest.json` emitted by
 *    `scripts/stage-android-assets.sh`).
 * 2. Fast-paths warm launches via an atomic `bootstrap_stamp.json` version stamp so
 *    [BootstrapState.didExtractNewFiles] is `false` and Phase 2 `hydrateBackground` proceeds
 *    immediately without redundant reloads.
 * 3. Runs strictly off the main thread (`Dispatchers.IO`) after Phase 1 `BayaanEngine.openFast`
 *    has already unblocked the first UI frame.
 */
class AssetBootstrapManager(
    val paths: BayaanDataPaths,
    private val assetSource: AssetSource,
    private val storageChecker: StorageChecker = AndroidStorageChecker,
    private val packDownloader: AssetPackDownloader? = null,
    private val optionalPackCatalog: Map<AssetPackId, OptionalPackDescriptor> =
        BayaanOptionalPackCatalog.buildCatalog(),
    private val defaultBundleVersion: Int = DEFAULT_BUNDLE_VERSION,
    private val storageSafetyMarginBytes: Long = DEFAULT_STORAGE_MARGIN_BYTES,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val clockMs: () -> Long = System::currentTimeMillis,
) {
    private val mutex = Mutex()
    private val _state = MutableStateFlow(BootstrapState())
    val state: StateFlow<BootstrapState> = _state.asStateFlow()

    /**
     * Runs first-launch bundled extraction (or warm-launch verification) idempotently.
     * Concurrent invocations coalesce cleanly behind [mutex].
     *
     * [verifyContents] hashes every file instead of trusting the stamp and unpacks only those that
     * differ, for a file that was damaged on the device without a change of length.
     *
     * The files the Mushaf needs come first, and with them [firstFiles], the ones of the saved rewayah and font.
     * [onCoreReady] runs once they are safely stored, while others are still missing: with most of the bytes yet
     * to come, a slow phone would otherwise show no page for minutes.
     */
    suspend fun bootstrap(
        forceReextract: Boolean = false,
        verifyContents: Boolean = false,
        firstFiles: Set<String> = emptySet(),
        onCoreReady: suspend () -> Unit = {},
    ): BootstrapState =
        withContext(ioDispatcher) {
            mutex.withLock {
                val trustStamp = !forceReextract && !verifyContents
                if (trustStamp && _state.value.isReady && isCurrentStampValid()) {
                    return@withLock _state.value.copy(didExtractNewFiles = false)
                }

                var extractedAny = false
                try {
                    paths.ensureBaseDirectories()
                    val manifest = loadOrDiscoverManifest()
                    val targetVersion = manifest.bundleVersion

                    if (trustStamp && isStampUpToDate(targetVersion, manifest.entries)) {
                        val readyState = buildReadyState(
                            extractedCount = manifest.entries.size,
                            totalCount = manifest.entries.size,
                            totalBytes = manifest.entries.sumOf { it.sizeBytes },
                            didExtractNewFiles = false,
                        )
                        _state.value = readyState
                        return@withLock readyState
                    }

                    val stamp = readStamp()
                    val verifiedHashes = stamp?.verifiedFiles.orEmpty().toMutableMap()
                    val (coreEntries, otherEntries) =
                        manifest.entries.partition { it.isCore() || it.relativePath in firstFiles }

                    fun missingOf(entries: List<AssetEntry>): List<AssetEntry> = entries.filterNot { entry ->
                        val isValid = !forceReextract &&
                            (!verifyContents && isStampedFile(entry, stamp) || isExistingFileValid(entry))
                        // Files kept from an interrupted run are not in the stamp yet.
                        if (isValid) entry.sha256?.let { verifiedHashes[entry.sanitizedPath()] = it }
                        isValid
                    }

                    // The core files come first and only need room for themselves, so a nearly full
                    // device still gets the Mushaf, search and adhkar when the rest does not fit.
                    val missingCore = missingOf(coreEntries)
                    // Read before anything else is hashed; what an interrupted run left is sorted out after it.
                    val expectedOthers = otherEntries.filterNot { !forceReextract && hasExpectedSize(it) }
                    var totalCount = missingCore.size + expectedOthers.size
                    var totalBytes = totalSizeBytes(missingCore) + totalSizeBytes(expectedOthers)
                    var extractedCount = 0
                    var processedBytes = 0L

                    _state.value = _state.value.copy(
                        phase = BootstrapPhase.EXTRACTING_BUNDLED,
                        progress = if (totalCount == 0) 1f else 0f,
                        currentAsset = (missingCore + expectedOthers).firstOrNull()?.relativePath,
                        extractedCount = 0,
                        totalCount = totalCount,
                        bytesProcessed = 0L,
                        totalBytes = totalBytes,
                        activePackId = null,
                        errorMessage = null,
                        didExtractNewFiles = false,
                    )

                    fun publish(phase: BootstrapPhase, asset: String) {
                        _state.value = _state.value.copy(
                            phase = phase,
                            currentAsset = asset,
                            extractedCount = extractedCount,
                            totalCount = totalCount,
                            bytesProcessed = processedBytes,
                            totalBytes = totalBytes,
                            progress = computeProgress(extractedCount, totalCount, processedBytes, totalBytes),
                        )
                    }

                    fun unpack(entries: List<AssetEntry>) {
                        if (entries.isEmpty()) return
                        checkStorageOrThrow(totalSizeBytes(entries))
                        val unpacked = ArrayList<File>(entries.size)
                        for (entry in entries) {
                            val sanitized = entry.sanitizedPath()
                            val destination = paths.resolve(sanitized)
                            publish(BootstrapPhase.EXTRACTING_BUNDLED, sanitized)
                            val extraction = extractSingleAssetAtomically(
                                assetRelativePath = sanitized,
                                destination = destination,
                                expectedSha256 = entry.sha256,
                                // The stamp calls this very content good already, so it must be stored
                                // before it takes the old file's place.
                                syncFirst = entry.sha256 != null &&
                                    stamp?.verifiedFiles?.get(sanitized).equals(entry.sha256, ignoreCase = true),
                            )
                            extractedAny = true
                            extractedCount += 1
                            processedBytes += extraction.bytesWritten
                            verifiedHashes[sanitized] = extraction.sha256
                            unpacked += destination
                            publish(BootstrapPhase.VERIFYING, sanitized)
                        }
                        // One after the other at the end: most of them are on their way to the disk by then.
                        // Until the stamp names them, the next start checks their contents.
                        unpacked.forEach(::syncToDisk)
                        writeStampAtomically(
                            BootstrapStamp(
                                bundleVersion = targetVersion,
                                completedAtMs = clockMs(),
                                verifiedFiles = verifiedHashes.toMap(),
                            ),
                        )
                    }

                    unpack(missingCore)
                    if (expectedOthers.isNotEmpty()) onCoreReady()

                    val missingOthers = missingOf(otherEntries)
                    totalCount = missingCore.size + missingOthers.size
                    totalBytes = totalSizeBytes(missingCore) + totalSizeBytes(missingOthers)
                    unpack(missingOthers)
                    if (missingOthers.isEmpty()) {
                        writeStampAtomically(
                            BootstrapStamp(
                                bundleVersion = targetVersion,
                                completedAtMs = clockMs(),
                                verifiedFiles = verifiedHashes,
                            ),
                        )
                    }

                    val readyState = buildReadyState(
                        extractedCount = totalCount,
                        totalCount = totalCount,
                        totalBytes = totalBytes,
                        didExtractNewFiles = extractedAny,
                    )
                    _state.value = readyState
                    readyState
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (err: Throwable) {
                    val errorState = _state.value.copy(
                        phase = BootstrapPhase.ERROR,
                        activePackId = null,
                        errorMessage = err.message ?: err::class.java.simpleName,
                        installedPacks = computeInstalledPacks(),
                        missingOptionalPacks = computeMissingOptionalPacks(),
                        didExtractNewFiles = extractedAny,
                    )
                    _state.value = errorState
                    errorState
                }
            }
        }

    /**
     * Installs an explicit optional pack descriptor when an [AssetPackDownloader] is provided.
     * Production remote downloads should go through Rust `DownloadCoordinator` and
     * [com.bayaan.nativeapp.data.download.BayaanDownloadExecutor].
     */
    suspend fun installPack(packId: AssetPackId): BootstrapState = withContext(ioDispatcher) {
        mutex.withLock {
            val descriptor = optionalPackCatalog[packId]
                ?: return@withLock failPackState(packId, AssetBootstrapException.UnknownPack(packId))

            try {
                paths.ensureBaseDirectories()
                val missingFiles = descriptor.files.filterNot { isExistingFileValid(it) }
                if (missingFiles.isEmpty()) {
                    val readyState = buildReadyState(
                        extractedCount = descriptor.files.size,
                        totalCount = descriptor.files.size,
                        totalBytes = descriptor.estimatedBytes,
                        didExtractNewFiles = false,
                    )
                    _state.value = readyState
                    return@withLock readyState
                }

                val downloader = packDownloader
                    ?: throw AssetBootstrapException.MissingPackDownloader(packId)

                val neededBytes = missingFiles.sumOf { it.sizeBytes.coerceAtLeast(0L) }
                    .let { if (it > 0L) it else descriptor.estimatedBytes }
                checkStorageOrThrow(neededBytes)

                val verifiedHashes = readStamp()?.verifiedFiles.orEmpty().toMutableMap()
                val totalFiles = missingFiles.size
                var completedBytes = 0L

                _state.value = _state.value.copy(
                    phase = BootstrapPhase.DOWNLOADING_PACK,
                    progress = 0f,
                    currentAsset = missingFiles.first().relativePath,
                    extractedCount = 0,
                    totalCount = totalFiles,
                    bytesProcessed = 0L,
                    totalBytes = neededBytes,
                    activePackId = packId,
                    errorMessage = null,
                    didExtractNewFiles = false,
                )

                missingFiles.forEachIndexed { index, entry ->
                    val sanitized = BayaanDataPaths.sanitizeRelativePath(entry.relativePath)
                    val dest = paths.resolve(sanitized)
                    val remoteUrl = entry.remoteUrl
                        ?: throw IOException("No remoteUrl supplied for pack entry $sanitized")
                    val expectedHash = entry.sha256

                    dest.parentFile?.mkdirs()
                    val tempFile = tempFileFor(dest)
                    if (tempFile.exists()) {
                        tempFile.delete()
                    }

                    try {
                        downloader.downloadToTempFile(
                            remoteUrl = remoteUrl,
                            tempDestination = tempFile,
                        ) { fileBytesWritten, _ ->
                            val aggregate = completedBytes + fileBytesWritten
                            _state.value = _state.value.copy(
                                phase = BootstrapPhase.DOWNLOADING_PACK,
                                currentAsset = sanitized,
                                extractedCount = index,
                                totalCount = totalFiles,
                                bytesProcessed = aggregate,
                                totalBytes = neededBytes.coerceAtLeast(aggregate),
                                progress = computeProgress(index, totalFiles, aggregate, neededBytes),
                                activePackId = packId,
                            )
                        }

                        if (!tempFile.isFile || tempFile.length() <= 0L) {
                            throw IOException("Downloaded optional asset is empty: $sanitized")
                        }

                        val actualHash = sha256OfFile(tempFile)
                        if (expectedHash != null && !actualHash.equals(expectedHash, ignoreCase = true)) {
                            throw AssetBootstrapException.ChecksumMismatch(
                                relativePath = sanitized,
                                expectedSha256 = expectedHash,
                                actualSha256 = actualHash,
                            )
                        }

                        atomicReplace(tempFile, dest)
                        val fileLen = dest.length()
                        completedBytes += fileLen
                        verifiedHashes[sanitized] = actualHash
                    } catch (err: Throwable) {
                        tempFile.delete()
                        throw err
                    }
                }

                val existingStamp = readStamp()
                writeStampAtomically(
                    BootstrapStamp(
                        bundleVersion = existingStamp?.bundleVersion ?: defaultBundleVersion,
                        completedAtMs = clockMs(),
                        verifiedFiles = verifiedHashes,
                    ),
                )

                val readyState = buildReadyState(
                    extractedCount = totalFiles,
                    totalCount = totalFiles,
                    totalBytes = completedBytes,
                    didExtractNewFiles = true,
                )
                _state.value = readyState
                readyState
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                failPackState(packId, err)
            }
        }
    }

    /** Installs multiple optional packs sequentially, stopping on the first error. */
    suspend fun installPacks(packIds: List<AssetPackId>): BootstrapState {
        var latest = _state.value
        for (packId in packIds.distinct()) {
            latest = installPack(packId)
            if (latest.phase == BootstrapPhase.ERROR) {
                break
            }
        }
        return latest
    }

    /** Returns true when every file in [packId] is present and non-empty inside `bayaan_data/`. */
    fun isPackInstalled(packId: AssetPackId): Boolean {
        val descriptor = optionalPackCatalog[packId] ?: return false
        return descriptor.files.isNotEmpty() && descriptor.files.all { entry ->
            val file = paths.resolve(entry.relativePath)
            file.isFile && file.length() > 0L
        }
    }

    /** Lists all optional pack descriptors known to this bootstrapper. */
    fun availableOptionalPacks(): List<OptionalPackDescriptor> =
        optionalPackCatalog.values.toList()

    /** Deletes an installed optional pack's files from `bayaan_data/` to free device storage. */
    suspend fun deleteOptionalPack(packId: AssetPackId): Boolean = withContext(ioDispatcher) {
        if (packId.isCoreRequired) return@withContext false
        mutex.withLock {
            val descriptor = optionalPackCatalog[packId] ?: return@withLock false
            var deletedAny = false
            descriptor.files.forEach { entry ->
                val file = paths.resolve(entry.relativePath)
                if (file.exists() && file.delete()) {
                    deletedAny = true
                }
                val tmp = tempFileFor(file)
                if (tmp.exists()) {
                    tmp.delete()
                }
            }
            _state.value = _state.value.copy(
                installedPacks = computeInstalledPacks(),
                missingOptionalPacks = computeMissingOptionalPacks(),
            )
            deletedAny
        }
    }

    /** Computes total bytes currently occupied inside `bayaan_data/`. */
    fun totalExtractedBytes(): Long = directorySizeBytes(paths.rootDir)

    private fun failPackState(packId: AssetPackId, error: Throwable): BootstrapState {
        val failed = _state.value.copy(
            phase = BootstrapPhase.ERROR,
            activePackId = packId,
            errorMessage = error.message ?: error::class.java.simpleName,
            installedPacks = computeInstalledPacks(),
            missingOptionalPacks = computeMissingOptionalPacks(),
            didExtractNewFiles = false,
        )
        _state.value = failed
        return failed
    }

    private fun buildReadyState(
        extractedCount: Int,
        totalCount: Int,
        totalBytes: Long,
        didExtractNewFiles: Boolean,
    ): BootstrapState = BootstrapState(
        phase = BootstrapPhase.READY,
        progress = 1f,
        currentAsset = null,
        extractedCount = extractedCount,
        totalCount = totalCount,
        bytesProcessed = totalBytes,
        totalBytes = totalBytes,
        activePackId = null,
        installedPacks = computeInstalledPacks(),
        missingOptionalPacks = computeMissingOptionalPacks(),
        errorMessage = null,
        didExtractNewFiles = didExtractNewFiles,
    )

    private fun computeInstalledPacks(): Set<AssetPackId> =
        optionalPackCatalog.keys.filterTo(linkedSetOf()) { isPackInstalled(it) }

    private fun computeMissingOptionalPacks(): Set<AssetPackId> =
        optionalPackCatalog.keys.filterNotTo(linkedSetOf()) { isPackInstalled(it) }

    /**
     * Files without which the app is empty; the Mushaf databases are unreadable without their fonts. Word by word
     * and the small study files show in the verse list and in a verse's menu, so they come with them.
     */
    private fun AssetEntry.isCore(): Boolean = required || resolvedPackId() in FIRST_PACKS

    private fun totalSizeBytes(entries: List<AssetEntry>): Long =
        entries.sumOf { it.sizeBytes.coerceAtLeast(0L) }

    private fun checkStorageOrThrow(requiredBytes: Long) {
        _state.value = _state.value.copy(phase = BootstrapPhase.CHECKING_STORAGE)
        val neededWithMargin = requiredBytes.coerceAtLeast(0L) + storageSafetyMarginBytes
        val freeBytes = storageChecker.availableBytes(paths.rootDir)
        if (freeBytes < neededWithMargin) {
            throw AssetBootstrapException.InsufficientStorage(
                requiredBytes = neededWithMargin,
                availableBytes = freeBytes,
            )
        }
    }

    private fun loadOrDiscoverManifest(): BundledAssetManifest {
        if (assetSource.exists(MANIFEST_ASSET_PATH)) {
            val raw = assetSource.open(MANIFEST_ASSET_PATH).bufferedReader(Charsets.UTF_8).use { it.readText() }
            return manifestJson.decodeFromString(BundledAssetManifest.serializer(), raw)
        }

        val discovered = mutableListOf<AssetEntry>()
        for (category in AssetCategory.entries) {
            walkAssetDirectory(category.dirName, category, discovered)
        }
        // Also discover top-level staged media/image trees (`audio/`, `reciter-images/`, `adhkar-images/`).
        for (extraRoot in EXTRA_STAGED_ASSET_DIRS) {
            walkAssetDirectory(extraRoot, AssetCategory.DATA, discovered)
        }
        return BundledAssetManifest(
            bundleVersion = defaultBundleVersion,
            entries = discovered,
        )
    }

    private fun walkAssetDirectory(
        relativeDir: String,
        category: AssetCategory,
        out: MutableList<AssetEntry>,
    ) {
        val children = assetSource.list(relativeDir).sorted()
        for (child in children) {
            if (child == ".gitignore" || child.endsWith(".tmp") || child.endsWith(".part")) {
                continue
            }
            val childPath = if (relativeDir.isEmpty()) child else "$relativeDir/$child"
            val grandChildren = assetSource.list(childPath)
            if (grandChildren.isNotEmpty()) {
                walkAssetDirectory(childPath, category, out)
            } else if (assetSource.exists(childPath)) {
                out.add(
                    AssetEntry(
                        relativePath = childPath,
                        category = category,
                        sha256 = null,
                        sizeBytes = 0L,
                        packId = inferPackId(childPath, category).name,
                        required = true,
                    ),
                )
            }
        }
    }

    private fun inferPackId(relativePath: String, category: AssetCategory): AssetPackId {
        val fileName = relativePath.substringAfterLast('/')
        return when (category) {
            AssetCategory.LOCALES -> AssetPackId.LOCALES_ALL
            AssetCategory.DATA -> AssetPackId.CORE_BUNDLE
            AssetCategory.FONTS -> {
                when {
                    fileName.startsWith("Manrope-") || fileName.startsWith("IBMPlexSansArabic-") ->
                        AssetPackId.FONTS_CORE
                    fileName == "DigitalKhattIndoPak.otf" -> AssetPackId.MUSHAF_INDOPAK
                    else -> AssetPackId.FONTS_MUSHAF
                }
            }
            AssetCategory.DATABASES -> when {
                fileName == "quran-search-v1.db" || fileName == "digital-khatt-15-lines.db" ||
                    fileName == "digital-khatt-v2.db" || fileName == "dk_readings.db" ->
                    AssetPackId.MUSHAF_HAFS
                fileName == "qudratullah-indopak-15-lines.db" ||
                    fileName == "indopak-nastaleeq.db" ||
                    fileName == "dk_words_indopak.db" -> AssetPackId.MUSHAF_INDOPAK
                fileName.startsWith("dk_words_") -> AssetPackId.MUSHAF_REWAYAT_PACK
                fileName.startsWith("qpc-") -> AssetPackId.MUSHAF_QCF
                fileName == "irab-v2.db" -> AssetPackId.WORD_STUDY_IRAB
                fileName == "wbw-en.db" -> AssetPackId.WBW_ENGLISH
                fileName == "timestamps.db" -> AssetPackId.TIMESTAMPS
                else -> AssetPackId.WORD_STUDY_CORE
            }
        }
    }

    private fun isCurrentStampValid(): Boolean {
        val stamp = readStamp() ?: return false
        return stamp.verifiedFiles.keys.all { rel ->
            val file = paths.resolve(rel)
            file.isFile && file.length() > 0L
        }
    }

    private fun isStampUpToDate(targetVersion: Int, entries: List<AssetEntry>): Boolean {
        val stamp = readStamp() ?: return false
        if (stamp.bundleVersion != targetVersion) return false
        return entries.all { entry ->
            val sanitized = BayaanDataPaths.sanitizeRelativePath(entry.relativePath)
            val file = paths.resolve(sanitized)
            if (!file.isFile || file.length() <= 0L) return@all false
            if (entry.sizeBytes > 0L && file.length() != entry.sizeBytes) return@all false
            val expectedHash = entry.sha256
            if (expectedHash != null) {
                val stampedHash = stamp.verifiedFiles[sanitized]
                if (stampedHash == null || !stampedHash.equals(expectedHash, ignoreCase = true)) {
                    return@all false
                }
            }
            true
        }
    }

    private fun AssetEntry.sanitizedPath(): String = BayaanDataPaths.sanitizeRelativePath(relativePath)

    private fun hasExpectedSize(entry: AssetEntry): Boolean {
        val length = paths.resolve(entry.sanitizedPath()).length()
        return length > 0L && (entry.sizeBytes <= 0L || length == entry.sizeBytes)
    }

    /** An earlier run stored and checked this very content. */
    private fun isStampedFile(entry: AssetEntry, stamp: BootstrapStamp?): Boolean =
        entry.sha256 != null &&
            stamp?.verifiedFiles?.get(entry.sanitizedPath()).equals(entry.sha256, ignoreCase = true) &&
            hasExpectedSize(entry)

    private fun syncToDisk(file: File) {
        runCatching { RandomAccessFile(file, "rw").use { it.fd.sync() } }
    }

    private fun isExistingFileValid(entry: AssetEntry): Boolean {
        val sanitized = BayaanDataPaths.sanitizeRelativePath(entry.relativePath)
        val file = paths.resolve(sanitized)
        if (!file.isFile || file.length() <= 0L) return false
        if (entry.sizeBytes > 0L && file.length() != entry.sizeBytes) return false
        val expectedHash = entry.sha256
        if (expectedHash != null) {
            val actualHash = runCatching { sha256OfFile(file) }.getOrNull() ?: return false
            if (!actualHash.equals(expectedHash, ignoreCase = true)) return false
        }
        return true
    }

    private data class ExtractionOutcome(
        val bytesWritten: Long,
        val sha256: String,
    )

    private fun extractSingleAssetAtomically(
        assetRelativePath: String,
        destination: File,
        expectedSha256: String?,
        syncFirst: Boolean,
    ): ExtractionOutcome {
        destination.parentFile?.mkdirs()
        val tempFile = tempFileFor(destination)
        if (tempFile.exists()) {
            tempFile.delete()
        }

        try {
            val digest = MessageDigest.getInstance("SHA-256")
            var written = 0L
            val buffer = ByteArray(COPY_BUFFER_BYTES)

            assetSource.open(assetRelativePath).use { input ->
                FileOutputStream(tempFile).use { output ->
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        if (read > 0) {
                            output.write(buffer, 0, read)
                            digest.update(buffer, 0, read)
                            written += read
                        }
                    }
                    output.flush()
                    if (syncFirst) runCatching { output.fd.sync() }
                }
            }

            val actualHex = bytesToLowerHex(digest.digest())
            if (expectedSha256 != null && !actualHex.equals(expectedSha256, ignoreCase = true)) {
                throw AssetBootstrapException.ChecksumMismatch(
                    relativePath = assetRelativePath,
                    expectedSha256 = expectedSha256,
                    actualSha256 = actualHex,
                )
            }

            atomicReplace(tempFile, destination)
            return ExtractionOutcome(bytesWritten = written, sha256 = actualHex)
        } catch (err: Throwable) {
            tempFile.delete()
            throw err
        }
    }

    private fun readStamp(): BootstrapStamp? {
        val file = paths.stampFile
        if (!file.isFile) return null
        return runCatching {
            manifestJson.decodeFromString(BootstrapStamp.serializer(), file.readText(Charsets.UTF_8))
        }.getOrNull()
    }

    private fun writeStampAtomically(stamp: BootstrapStamp) {
        val stampFile = paths.stampFile
        stampFile.parentFile?.mkdirs()
        val temp = tempFileFor(stampFile)
        try {
            val encoded = manifestJson.encodeToString(BootstrapStamp.serializer(), stamp)
            FileOutputStream(temp).use { out ->
                out.write(encoded.toByteArray(Charsets.UTF_8))
                out.flush()
                runCatching { out.fd.sync() }
            }
            atomicReplace(temp, stampFile)
        } catch (err: Throwable) {
            temp.delete()
            throw err
        }
    }

    private fun computeProgress(
        completedFiles: Int,
        totalFiles: Int,
        processedBytes: Long,
        totalBytes: Long,
    ): Float {
        if (totalFiles <= 0) return 1f
        return if (totalBytes > 0L) {
            (processedBytes.toFloat() / totalBytes.toFloat()).coerceIn(0f, 1f)
        } else {
            (completedFiles.toFloat() / totalFiles.toFloat()).coerceIn(0f, 1f)
        }
    }

    companion object {
        const val MANIFEST_ASSET_PATH: String = "asset-manifest.json"
        const val DEFAULT_BUNDLE_VERSION: Int = 1
        const val DEFAULT_STORAGE_MARGIN_BYTES: Long = 32L * 1024L * 1024L
        private const val COPY_BUFFER_BYTES: Int = 64 * 1024
        private val EXTRA_STAGED_ASSET_DIRS: List<String> = listOf(
            "audio",
            "reciter-images",
            "adhkar-images",
        )

        private val FIRST_PACKS =
            setOf(AssetPackId.FONTS_MUSHAF, AssetPackId.WORD_STUDY_CORE, AssetPackId.WBW_ENGLISH)

        private val manifestJson: Json = Json {
            ignoreUnknownKeys = true
            prettyPrint = true
            encodeDefaults = true
        }

        fun create(
            context: Context,
            packDownloader: AssetPackDownloader? = null,
            optionalPackCatalog: Map<AssetPackId, OptionalPackDescriptor> =
                BayaanOptionalPackCatalog.buildCatalog(),
        ): AssetBootstrapManager = AssetBootstrapManager(
            paths = BayaanDataPaths(
                rootDir = File(context.filesDir, BayaanDataPaths.ROOT_DIR_NAME),
                documentsDir = context.filesDir,
            ),
            assetSource = ApkAssetSource(context.assets),
            storageChecker = AndroidStorageChecker,
            packDownloader = packDownloader,
            optionalPackCatalog = optionalPackCatalog,
        )

        fun tempFileFor(destination: File): File {
            val parent = destination.parentFile
            val name = "${destination.name}.tmp"
            return if (parent != null) File(parent, name) else File(name)
        }

        /**
         * Atomically replaces [destination] with [sourceTemp], safe across `minSdk = 24` through API 36
         * (uses `java.nio.file.Files.move` on API 26+ and POSIX `File.renameTo` on API 24–25 / JVM).
         */
        fun atomicReplace(sourceTemp: File, destination: File) {
            destination.parentFile?.mkdirs()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Api26FileMoveHelper.moveAtomically(sourceTemp, destination)
                return
            }
            // POSIX rename(2) atomically replaces destination on Linux/Android API 24-25.
            if (sourceTemp.renameTo(destination)) return
            if (destination.exists()) {
                destination.delete()
                if (sourceTemp.renameTo(destination)) return
            }
            sourceTemp.copyTo(destination, overwrite = true)
            sourceTemp.delete()
        }

        @RequiresApi(Build.VERSION_CODES.O)
        private object Api26FileMoveHelper {
            fun moveAtomically(sourceTemp: File, destination: File) {
                try {
                    Files.move(
                        sourceTemp.toPath(),
                        destination.toPath(),
                        StandardCopyOption.REPLACE_EXISTING,
                        StandardCopyOption.ATOMIC_MOVE,
                    )
                } catch (_: AtomicMoveNotSupportedException) {
                    Files.move(
                        sourceTemp.toPath(),
                        destination.toPath(),
                        StandardCopyOption.REPLACE_EXISTING,
                    )
                }
            }
        }

        fun sha256OfFile(file: File): String {
            val digest = MessageDigest.getInstance("SHA-256")
            val buffer = ByteArray(COPY_BUFFER_BYTES)
            FileInputStream(file).use { input ->
                while (true) {
                    val read = input.read(buffer)
                    if (read < 0) break
                    if (read > 0) {
                        digest.update(buffer, 0, read)
                    }
                }
            }
            return bytesToLowerHex(digest.digest())
        }

        fun sha256OfBytes(bytes: ByteArray): String =
            bytesToLowerHex(MessageDigest.getInstance("SHA-256").digest(bytes))

        fun directorySizeBytes(root: File): Long {
            if (!root.exists()) return 0L
            if (root.isFile) return root.length()
            var total = 0L
            val children = root.listFiles() ?: return 0L
            for (child in children) {
                total += directorySizeBytes(child)
            }
            return total
        }

        private fun bytesToLowerHex(bytes: ByteArray): String {
            val chars = CharArray(bytes.size * 2)
            val alphabet = "0123456789abcdef"
            for (i in bytes.indices) {
                val byteVal = bytes[i].toInt() and 0xFF
                chars[i * 2] = alphabet[byteVal ushr 4]
                chars[i * 2 + 1] = alphabet[byteVal and 0x0F]
            }
            return String(chars)
        }
    }
}
