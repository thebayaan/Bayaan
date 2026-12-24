package com.bayaan.nativeapp.data.bootstrap

import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.atomic.AtomicInteger

class AssetBootstrapManagerTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    private class FakeAssetSource(
        private val files: Map<String, ByteArray>,
    ) : AssetSource {
        val openCalls = AtomicInteger(0)

        override fun list(path: String): List<String> {
            val prefix = if (path.isEmpty()) "" else "${path.trimEnd('/')}/"
            return files.keys
                .filter { it.startsWith(prefix) }
                .map { it.removePrefix(prefix).substringBefore('/') }
                .distinct()
                .sorted()
        }

        override fun open(path: String): InputStream {
            openCalls.incrementAndGet()
            val bytes = files[path] ?: throw IOException("Asset not found: $path")
            return ByteArrayInputStream(bytes)
        }

        override fun exists(path: String): Boolean = files.containsKey(path)
    }

    private fun buildManifestAsset(version: Int, entries: List<AssetEntry>): ByteArray {
        val json = Json { prettyPrint = true; encodeDefaults = true }
        val text = json.encodeToString(
            BundledAssetManifest.serializer(),
            BundledAssetManifest(bundleVersion = version, entries = entries),
        )
        return text.toByteArray(Charsets.UTF_8)
    }

    @Test
    fun bootstrapExtractsBundledAssetsWithSha256VerificationAndVersionStamp() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val dataRoot = File(tempFolder.root, BayaanDataPaths.ROOT_DIR_NAME)
        val paths = BayaanDataPaths(dataRoot)

        val dbBytes = "SQLite format 3\u0000search-index".toByteArray()
        val fontBytes = "OTTO-fake-manrope-font-payload".toByteArray()
        val localeBytes = """{"actions":{"save":"Save"}}""".toByteArray()
        val adhkarBytes = """{"version":1,"categories":[]}""".toByteArray()

        val entries = listOf(
            AssetEntry(
                relativePath = "databases/quran-search-v1.db",
                category = AssetCategory.DATABASES,
                sha256 = AssetBootstrapManager.sha256OfBytes(dbBytes),
                sizeBytes = dbBytes.size.toLong(),
                packId = AssetPackId.MUSHAF_HAFS.name,
            ),
            AssetEntry(
                relativePath = "fonts/Manrope-Regular.ttf",
                category = AssetCategory.FONTS,
                sha256 = AssetBootstrapManager.sha256OfBytes(fontBytes),
                sizeBytes = fontBytes.size.toLong(),
                packId = AssetPackId.FONTS_CORE.name,
            ),
            AssetEntry(
                relativePath = "locales/en/common.json",
                category = AssetCategory.LOCALES,
                sha256 = AssetBootstrapManager.sha256OfBytes(localeBytes),
                sizeBytes = localeBytes.size.toLong(),
                packId = AssetPackId.LOCALES_ALL.name,
            ),
            AssetEntry(
                relativePath = "data/adhkar.json",
                category = AssetCategory.DATA,
                sha256 = AssetBootstrapManager.sha256OfBytes(adhkarBytes),
                sizeBytes = adhkarBytes.size.toLong(),
                packId = AssetPackId.CORE_BUNDLE.name,
            ),
        )

        val source = FakeAssetSource(
            mapOf(
                AssetBootstrapManager.MANIFEST_ASSET_PATH to buildManifestAsset(version = 2, entries = entries),
                "databases/quran-search-v1.db" to dbBytes,
                "fonts/Manrope-Regular.ttf" to fontBytes,
                "locales/en/common.json" to localeBytes,
                "data/adhkar.json" to adhkarBytes,
            ),
        )

        val manager = AssetBootstrapManager(
            paths = paths,
            assetSource = source,
            storageChecker = StorageChecker { 512L * 1024L * 1024L },
            ioDispatcher = dispatcher,
            clockMs = { 1_700_000_000_000L },
        )

        val result = manager.bootstrap()
        assertEquals(BootstrapPhase.READY, result.phase)
        assertEquals(1f, result.progress, 0.001f)
        assertEquals(4, result.extractedCount)
        assertNull(result.errorMessage)
        assertTrue(paths.stampFile.isFile)
        assertArrayEquals(dbBytes, paths.databaseFile("quran-search-v1.db").readBytes())
        assertArrayEquals(fontBytes, paths.fontFile("Manrope-Regular.ttf").readBytes())
        assertArrayEquals(adhkarBytes, paths.dataFile("adhkar.json").readBytes())

        // Warm launch with matching stamp skips re-extracting bundled files.
        val opensAfterFirstRun = source.openCalls.get()
        val warmManager = AssetBootstrapManager(
            paths = paths,
            assetSource = source,
            storageChecker = StorageChecker { 512L * 1024L * 1024L },
            ioDispatcher = dispatcher,
        )
        val warmResult = warmManager.bootstrap()
        assertEquals(BootstrapPhase.READY, warmResult.phase)
        // Only the manifest file itself is opened on warm boot check (not the 4 assets).
        assertEquals(opensAfterFirstRun + 1, source.openCalls.get())
    }

    @Test
    fun bootstrapRejectsSha256MismatchAndLeavesNoTempOrCorruptFile() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = BayaanDataPaths(File(tempFolder.root, BayaanDataPaths.ROOT_DIR_NAME))

        val payload = "corrupted-db-bytes".toByteArray()
        val entries = listOf(
            AssetEntry(
                relativePath = "databases/quran-search-v1.db",
                category = AssetCategory.DATABASES,
                sha256 = "0000000000000000000000000000000000000000000000000000000000000000",
                sizeBytes = payload.size.toLong(),
                packId = AssetPackId.MUSHAF_HAFS.name,
            ),
        )
        val source = FakeAssetSource(
            mapOf(
                AssetBootstrapManager.MANIFEST_ASSET_PATH to buildManifestAsset(version = 1, entries = entries),
                "databases/quran-search-v1.db" to payload,
            ),
        )

        val manager = AssetBootstrapManager(
            paths = paths,
            assetSource = source,
            storageChecker = StorageChecker { 512L * 1024L * 1024L },
            ioDispatcher = dispatcher,
        )

        val state = manager.bootstrap()
        assertEquals(BootstrapPhase.ERROR, state.phase)
        assertTrue(state.errorMessage.orEmpty().contains("SHA-256"))
        val dest = paths.databaseFile("quran-search-v1.db")
        assertFalse(dest.exists())
        assertFalse(AssetBootstrapManager.tempFileFor(dest).exists())
        assertFalse(paths.stampFile.exists())
    }

    @Test
    fun bootstrapFailsCleanlyWhenStorageSpaceIsInsufficient() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = BayaanDataPaths(File(tempFolder.root, BayaanDataPaths.ROOT_DIR_NAME))

        val payload = ByteArray(4096) { 0x42 }
        val entries = listOf(
            AssetEntry(
                relativePath = "data/adhkar.json",
                category = AssetCategory.DATA,
                sha256 = AssetBootstrapManager.sha256OfBytes(payload),
                sizeBytes = payload.size.toLong(),
            ),
        )
        val source = FakeAssetSource(
            mapOf(
                AssetBootstrapManager.MANIFEST_ASSET_PATH to buildManifestAsset(version = 1, entries = entries),
                "data/adhkar.json" to payload,
            ),
        )

        val manager = AssetBootstrapManager(
            paths = paths,
            assetSource = source,
            storageChecker = StorageChecker { 1024L },
            storageSafetyMarginBytes = 1024L * 1024L,
            ioDispatcher = dispatcher,
        )

        val state = manager.bootstrap()
        assertEquals(BootstrapPhase.ERROR, state.phase)
        assertTrue(state.errorMessage.orEmpty().contains("Insufficient storage"))
        assertFalse(paths.dataFile("adhkar.json").exists())
    }

    // @ai-start
    @Test
    fun bootstrapUnpacksCoreFilesFirstWhenTheRestDoesNotFitAndCompletesLater() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = BayaanDataPaths(File(tempFolder.root, BayaanDataPaths.ROOT_DIR_NAME))

        val imageBytes = ByteArray(4096) { 0x42 }
        val fontBytes = "OTTO-mushaf-font".toByteArray()
        val dbBytes = "SQLite format 3 search".toByteArray()
        fun entry(path: String, category: AssetCategory, bytes: ByteArray, pack: AssetPackId, required: Boolean) =
            AssetEntry(
                relativePath = path,
                category = category,
                sha256 = AssetBootstrapManager.sha256OfBytes(bytes),
                sizeBytes = bytes.size.toLong(),
                packId = pack.name,
                required = required,
            )
        val entries = listOf(
            entry("adhkar-images/morning.png", AssetCategory.DATA, imageBytes, AssetPackId.CORE_BUNDLE, false),
            entry("fonts/DigitalKhattFont.otf", AssetCategory.FONTS, fontBytes, AssetPackId.FONTS_MUSHAF, false),
            entry("databases/quran-search-v1.db", AssetCategory.DATABASES, dbBytes, AssetPackId.MUSHAF_HAFS, true),
        )
        val source = FakeAssetSource(
            mapOf(
                AssetBootstrapManager.MANIFEST_ASSET_PATH to buildManifestAsset(version = 1, entries = entries),
                "adhkar-images/morning.png" to imageBytes,
                "fonts/DigitalKhattFont.otf" to fontBytes,
                "databases/quran-search-v1.db" to dbBytes,
            ),
        )
        var freeBytes = 1024L
        val manager = AssetBootstrapManager(
            paths = paths,
            assetSource = source,
            storageChecker = StorageChecker { freeBytes },
            storageSafetyMarginBytes = 0L,
            ioDispatcher = dispatcher,
        )

        val partial = manager.bootstrap()
        assertEquals(BootstrapPhase.ERROR, partial.phase)
        assertTrue(partial.errorMessage.orEmpty().contains("Insufficient storage"))
        assertTrue(partial.didExtractNewFiles)
        assertArrayEquals(dbBytes, paths.databaseFile("quran-search-v1.db").readBytes())
        assertArrayEquals(fontBytes, paths.fontFile("DigitalKhattFont.otf").readBytes())
        assertFalse(paths.adhkarImageFile("morning.png").exists())
        assertFalse(paths.stampFile.exists())

        freeBytes = 1024L * 1024L
        val complete = manager.bootstrap()
        assertEquals(BootstrapPhase.READY, complete.phase)
        assertEquals(1, complete.extractedCount)
        val stamp = Json.decodeFromString(BootstrapStamp.serializer(), paths.stampFile.readText())
        assertEquals(
            "Files kept from the interrupted run must be in the stamp, or every launch hashes them again",
            entries.associate { it.relativePath to it.sha256 },
            stamp.verifiedFiles,
        )
    }
    // @ai-end

    @Test
    fun optionalPackInstallDownloadsVerifiesAndAllowsDeletion() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = BayaanDataPaths(File(tempFolder.root, BayaanDataPaths.ROOT_DIR_NAME))

        val irabPayload = "SQLite format 3\u0000irab-v2-content".toByteArray()
        val irabSha = AssetBootstrapManager.sha256OfBytes(irabPayload)
        val customCatalog = mapOf(
            AssetPackId.WORD_STUDY_IRAB to OptionalPackDescriptor(
                id = AssetPackId.WORD_STUDY_IRAB,
                estimatedBytes = irabPayload.size.toLong(),
                files = listOf(
                    AssetEntry(
                        relativePath = "databases/irab-v2.db",
                        category = AssetCategory.DATABASES,
                        sha256 = irabSha,
                        sizeBytes = irabPayload.size.toLong(),
                        packId = AssetPackId.WORD_STUDY_IRAB.name,
                        required = false,
                        remoteUrl = "https://cdn.thebayaan.com/assets/databases/irab-v2.db",
                    ),
                ),
            ),
        )

        val downloader = AssetPackDownloader { _, tempDest, onProgress ->
            FileOutputStream(tempDest).use { out ->
                out.write(irabPayload)
            }
            onProgress(irabPayload.size.toLong(), irabPayload.size.toLong())
        }

        val manager = AssetBootstrapManager(
            paths = paths,
            assetSource = FakeAssetSource(emptyMap()),
            storageChecker = StorageChecker { 128L * 1024L * 1024L },
            packDownloader = downloader,
            optionalPackCatalog = customCatalog,
            storageSafetyMarginBytes = 1024L,
            ioDispatcher = dispatcher,
        )

        assertFalse(manager.isPackInstalled(AssetPackId.WORD_STUDY_IRAB))

        val installedState = manager.installPack(AssetPackId.WORD_STUDY_IRAB)
        assertEquals(BootstrapPhase.READY, installedState.phase)
        assertTrue(manager.isPackInstalled(AssetPackId.WORD_STUDY_IRAB))
        assertTrue(AssetPackId.WORD_STUDY_IRAB in installedState.installedPacks)
        assertArrayEquals(irabPayload, paths.databaseFile("irab-v2.db").readBytes())

        val deleted = manager.deleteOptionalPack(AssetPackId.WORD_STUDY_IRAB)
        assertTrue(deleted)
        assertFalse(manager.isPackInstalled(AssetPackId.WORD_STUDY_IRAB))
        assertTrue(AssetPackId.WORD_STUDY_IRAB in manager.state.value.missingOptionalPacks)
    }

    @Test
    fun bootstrapDiscoversAssetsWithoutManifestAndCoalescesConcurrentCalls() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = BayaanDataPaths(File(tempFolder.root, BayaanDataPaths.ROOT_DIR_NAME))

        val surahBytes = """[{"id":1,"name":"Al-Fatihah"}]""".toByteArray()
        val source = FakeAssetSource(
            mapOf("data/surahData.json" to surahBytes),
        )

        val manager = AssetBootstrapManager(
            paths = paths,
            assetSource = source,
            storageChecker = StorageChecker { 256L * 1024L * 1024L },
            ioDispatcher = dispatcher,
        )

        val results = listOf(
            async { manager.bootstrap() },
            async { manager.bootstrap() },
            async { manager.bootstrap() },
        ).awaitAll()

        assertTrue(results.all { it.phase == BootstrapPhase.READY })
        assertArrayEquals(surahBytes, paths.dataFile("surahData.json").readBytes())
        // Concurrent calls coalesce under mutex; asset opened once.
        assertEquals(1, source.openCalls.get())
    }

    @Test(expected = IllegalArgumentException::class)
    fun pathSanitizerRejectsDirectoryTraversal() {
        BayaanDataPaths.sanitizeRelativePath("databases/../../etc/passwd")
    }

    @Test
    fun indoPakOptionalPackMatchesStagedLegacyIndoPakDatabasesAndFont() = runTest {
        val dispatcher = StandardTestDispatcher(testScheduler)
        val paths = BayaanDataPaths(File(tempFolder.root, BayaanDataPaths.ROOT_DIR_NAME))

        val layoutDb = "SQLite format 3\u0000qudratullah".toByteArray()
        val nastaleeqDb = "SQLite format 3\u0000nastaleeq".toByteArray()
        val fontBytes = "OTTO-indopak-font".toByteArray()

        val source = FakeAssetSource(
            mapOf(
                "databases/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db" to layoutDb,
                "databases/mushaf/legacy/indopak/indopak-nastaleeq.db" to nastaleeqDb,
                "fonts/DigitalKhattIndoPak.otf" to fontBytes,
            ),
        )

        val manager = AssetBootstrapManager(
            paths = paths,
            assetSource = source,
            storageChecker = StorageChecker { 256L * 1024L * 1024L },
            ioDispatcher = dispatcher,
        )

        assertFalse(manager.isPackInstalled(AssetPackId.MUSHAF_INDOPAK))
        val state = manager.bootstrap()
        assertEquals(BootstrapPhase.READY, state.phase)
        assertTrue(
            "MUSHAF_INDOPAK must be detected as installed when legacy/indopak DBs + DigitalKhattIndoPak.otf exist",
            manager.isPackInstalled(AssetPackId.MUSHAF_INDOPAK),
        )
        assertTrue(AssetPackId.MUSHAF_INDOPAK in state.installedPacks)
    }
}
