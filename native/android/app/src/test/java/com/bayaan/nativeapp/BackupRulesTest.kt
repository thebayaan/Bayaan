// @ai-generated
package com.bayaan.nativeapp

import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.data.bootstrap.BayaanDataPaths
import com.bayaan.nativeapp.migration.AndroidLegacyMigrationDiscovery
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import org.w3c.dom.Node

/** A cloud backup over 25 MB is dropped as a whole, so the rules must hold the user's data and nothing big. */
class BackupRulesTest {

    private data class Rule(val tag: String, val domain: String, val path: String, val requiredFlags: String = "")

    private val cloudRules = rules(
        parse("res/xml/data_extraction_rules.xml").childElements().single { it.tagName == "cloud-backup" },
    )

    @Test
    fun manifestUsesBothRuleFiles() {
        val application = parse("AndroidManifest.xml").childElements().single { it.tagName == "application" }

        assertEquals("true", application.getAttribute("android:allowBackup"))
        assertEquals("@xml/data_extraction_rules", application.getAttribute("android:dataExtractionRules"))
        assertEquals("@xml/full_backup_content", application.getAttribute("android:fullBackupContent"))
    }

    @Test
    fun olderAndroidVersionsBackUpTheSameFiles() {
        assertEquals(cloudRules, rules(parse("res/xml/full_backup_content.xml")))
    }

    /** Android 9 to 11 read these rules for a direct transfer too, where own recordings have to come along. */
    @Test
    fun aDirectTransferFromAndroid9TakesTheFilesThatTheCloudBackupLeavesOut() {
        val rules = rules(parse("res/xml-v28/full_backup_content.xml"))
        val transferOnly = listOf(
            Rule("include", "file", ".", requiredFlags = "deviceToDeviceTransfer"),
            Rule("exclude", "file", "${BayaanDataPaths.ROOT_DIR_NAME}/"),
        )
        assertEquals(cloudRules, rules - transferOnly.toSet())
        assertTrue(rules.containsAll(transferOnly))
    }

    @Test
    fun cloudBackupHoldsTheUserData() {
        val userDb = UniFfiBayaanNativeEngine.USER_DB_FILENAME
        assertTrue(isInCloudBackup("file", userDb))
        assertTrue(isInCloudBackup("file", "$userDb-wal"))
        assertTrue(isInCloudBackup("sharedpref", "bayaan_widgets.xml"))
    }

    @Test
    fun cloudBackupHoldsWhatTheUpgradeImportReads() {
        for (name in listOf("verse-annotations.db", "playlists.db", "adhkar.db", "uploads.db", "recitation-log.db")) {
            assertTrue(name in AndroidLegacyMigrationDiscovery.LEGACY_USER_SQLITE_DBS)
            assertTrue(name, isInCloudBackup("file", "SQLite/$name"))
            assertTrue("$name-wal", isInCloudBackup("file", "SQLite/$name-wal"))
        }
        for (store in AndroidLegacyMigrationDiscovery.MIGRATABLE_MMKV_STORE_IDS) {
            assertTrue(store, isInCloudBackup("file", "mmkv/$store"))
            assertTrue("$store.crc", isInCloudBackup("file", "mmkv/$store.crc"))
        }
        assertTrue(isInCloudBackup("database", AndroidLegacyMigrationDiscovery.RK_STORAGE_DB_NAME))
    }

    @Test
    fun cloudBackupLeavesOutLargeFilesThatCanBeRestoredOtherwise() {
        val large = listOf(
            "${BayaanDataPaths.ROOT_DIR_NAME}/data/reciters.json",
            "001_reciter.mp3",
            "user-recitations/recording.mp3",
            "qcf-fonts/p1-v4.ttf",
            "SQLite/wbw-en.db",
        ) + AndroidLegacyMigrationDiscovery.DISPOSABLE_MMKV_CACHE_STORE_IDS.flatMap {
            listOf("mmkv/$it", "mmkv/$it.crc")
        }
        for (path in large) assertFalse(path, isInCloudBackup("file", path))
    }

    @Test
    fun deviceTransferLeavesOutOnlyTheUnpackedAssets() {
        val transfer = parse("res/xml/data_extraction_rules.xml").childElements()
            .single { it.tagName == "device-transfer" }

        assertEquals(listOf(Rule("exclude", "file", "${BayaanDataPaths.ROOT_DIR_NAME}/")), rules(transfer))
    }

    private fun isInCloudBackup(domain: String, path: String): Boolean {
        fun matches(tag: String) = cloudRules.any { rule ->
            rule.tag == tag && rule.domain == domain &&
                (rule.path == "." || rule.path == path || path.startsWith(rule.path.trimEnd('/') + "/"))
        }
        return matches("include") && !matches("exclude")
    }

    private fun rules(parent: Element): List<Rule> = parent.childElements().map {
        Rule(it.tagName, it.getAttribute("domain"), it.getAttribute("path"), it.getAttribute("requireFlags"))
    }

    private fun parse(path: String): Element =
        DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File("src/main/$path"))
            .documentElement

    private fun Element.childElements(): List<Element> =
        (0 until childNodes.length).map(childNodes::item)
            .filter { it.nodeType == Node.ELEMENT_NODE }
            .map { it as Element }
}
