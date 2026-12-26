import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI
import XCTest

final class MushafStudyTests: XCTestCase {
    @MainActor
    func testWbwWordOnlyAudioUrl2_2RegressionAndStudyStore() throws {
        // 1. Direct Rust FFI wordAudioUrl (1-based word-only, never DB total-token audio_url)
        XCTAssertEqual(
            try BayaanFFI.wordAudioUrl(surah: 2, ayah: 2, wordPosition: 5),
            "https://audio.qurancdn.com/wbw/002_002_005.mp3"
        )
        XCTAssertEqual(
            try BayaanFFI.wordAudioUrl(surah: 2, ayah: 2, wordPosition: 6),
            "https://audio.qurancdn.com/wbw/002_002_006.mp3"
        )
        XCTAssertEqual(
            try BayaanFFI.wordAudioUrl(surah: 2, ayah: 2, wordPosition: 7),
            "https://audio.qurancdn.com/wbw/002_002_007.mp3"
        )
        XCTAssertEqual(
            try BayaanFFI.wordAudioUrl(surah: 114, ayah: 6, wordPosition: 3),
            "https://audio.qurancdn.com/wbw/114_006_003.mp3"
        )
        XCTAssertThrowsError(try BayaanFFI.wordAudioUrl(surah: 2, ayah: 2, wordPosition: 0))

        // 2. Real assets verification for 2:2 (7 words; stops skipped!)
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live 2:2 WBW test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        let v2_2 = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        let wbw = adapter.getWbwWords(verseKey: v2_2, language: .en)
        XCTAssertEqual(wbw.count, 7, "2:2 has 7 content words in wbw-en.db")

        let studyStore = VerseStudyStore(
            initialVerseKey: v2_2,
            initialWordPosition: 5,
            engine: rust,
            dataSource: adapter
        )
        studyStore.loadForVerse()
        XCTAssertEqual(studyStore.wbwWords.count, 7)

        for idx in 0..<7 {
            let expected = String(format: "https://audio.qurancdn.com/wbw/002_002_%03d.mp3", idx + 1)
            XCTAssertEqual(studyStore.wbwAudioUrl(for: studyStore.wbwWords[idx]), expected)
        }
        // Explicitly guard the notorious 2:2 mu'anaqah stop-mark words (5, 6, 7 — NEVER 006/008/009!)
        XCTAssertEqual(studyStore.wbwAudioUrl(for: studyStore.wbwWords[4]), "https://audio.qurancdn.com/wbw/002_002_005.mp3")
        XCTAssertEqual(studyStore.wbwAudioUrl(for: studyStore.wbwWords[5]), "https://audio.qurancdn.com/wbw/002_002_006.mp3")
        XCTAssertEqual(studyStore.wbwAudioUrl(for: studyStore.wbwWords[6]), "https://audio.qurancdn.com/wbw/002_002_007.mp3")
    }

    @MainActor
    func testDistinctSimilarVersesAndSharedPhrasesScreens() throws {
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live similar/phrases test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        // 1. 'similar' screen (`matching-ayah.db`) on 2:1
        let v2_1 = BayaanCoreModels.VerseKey(surah: 2, ayah: 1)
        XCTAssertTrue(adapter.hasSimilarVerses(verseKey: v2_1))
        let similarStore = VerseStudyStore(initialVerseKey: v2_1, engine: rust, dataSource: adapter)
        similarStore.loadForVerse()
        XCTAssertTrue(similarStore.hasSimilarVerses)
        similarStore.openScreen(.similarVerses)
        XCTAssertEqual(similarStore.activeScreen, .similarVerses)
        XCTAssertFalse(similarStore.similarVerseMatches.isEmpty, "'similar' screen must load matching-ayah matches")

        // 2. 'phrases' screen (`mutashabihat.db`) on 2:255 — completely distinct from 'similar'
        let v2_255 = BayaanCoreModels.VerseKey(surah: 2, ayah: 255)
        XCTAssertTrue(adapter.hasSharedPhrases(verseKey: v2_255))
        let phrasesStore = VerseStudyStore(initialVerseKey: v2_255, engine: rust, dataSource: adapter)
        phrasesStore.loadForVerse()
        XCTAssertTrue(phrasesStore.hasSharedPhrases)
        phrasesStore.openScreen(.sharedPhrases)
        XCTAssertEqual(phrasesStore.activeScreen, .sharedPhrases)
        XCTAssertFalse(phrasesStore.sharedPhraseGroups.isEmpty, "'phrases' screen must load mutashabihat groups")
        XCTAssertTrue(phrasesStore.sharedPhraseGroups.allSatisfy { $0.totalOccurrences >= 2 })
    }

    @MainActor
    // @ai-start
    func testWordStudyWordsAndBooksTabsRootsBackStackAndSharePresenter() async throws {
        // @ai-end
        guard let assetsDir = locateRepoAssetsDir() else {
            throw XCTSkip("assets-linked directory not available for live Word Study test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        let v1_1 = BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        let v2_2 = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        let v2_255 = BayaanCoreModels.VerseKey(surah: 2, ayah: 255)

        // 1. Word Study 'words' tab + lazy 'books' (classical I'rab) tab across multiple verses
        let store = VerseStudyStore(
            initialVerseKey: v2_2,
            initialWordPosition: 1,
            initialScreen: .hub,
            hafsKeys: [v1_1, v2_255],
            rangeLabel: "1:1, 2:255",
            engine: rust,
            dataSource: adapter
        )
        store.loadForVerse()
        XCTAssertEqual(store.activeScreen, .menu)
        let wordsTab = try XCTUnwrap(store.wordStudyWordsTab)
        XCTAssertEqual(wordsTab.wbwWords.count, 7)
        XCTAssertFalse(wordsTab.irabWords.isEmpty, "Word Study 'words' tab must carry Rust I'rab words")
        XCTAssertFalse(wordsTab.transliteration.isEmpty, "Word Study 'words' tab must carry transliteration")
        XCTAssertFalse(adapter.getIrabBooks().isEmpty)
        XCTAssertFalse(store.gharibSources.isEmpty)
        XCTAssertFalse(store.rasmSources.isEmpty)

        // Lazy books tab loads classical I'rab books grouped across selected hafsKeys
        XCTAssertNil(store.wordStudyBooksTab)
        store.openScreen(.wordStudy)
        store.selectWordStudyTab(.books)
        XCTAssertNotNil(store.wordStudyBooksTab)
        XCTAssertFalse(store.wordStudyBooksTab?.books.isEmpty ?? true)
        XCTAssertTrue(store.wordStudyBooksTab?.books.allSatisfy { !$0.bookNameAr.isEmpty && !$0.passages.isEmpty } ?? false)

        // 2. Root Explorer backed by Rust `searchRoot` / `searchRootById` postings index
        let allRoots = adapter.searchAllRoots(query: nil)
        XCTAssertFalse(allRoots.isEmpty)
        let rhmRoot = try allRoots.first { $0.root == "ر ح م" } ?? XCTUnwrap(allRoots.first)
        store.openRootSearch(root: rhmRoot.root)
        // @ai-start
        await store.rootSearchTask?.value
        // @ai-end
        XCTAssertEqual(store.activeScreen, .rootSearch)
        XCTAssertEqual(store.matchedRoot?.root, rhmRoot.root)
        XCTAssertFalse(store.rootLemmas.isEmpty)
        XCTAssertFalse(store.rootSearchHits.isEmpty, "Rust root postings search MUST return non-empty morphological hits")
        let allHitsCount = store.rootSearchHits.count
        if let firstLemma = store.rootLemmas.first(where: { ($0.lemma ?? "").isEmpty == false }) {
            store.filterRootByLemmaId(firstLemma.id, lemmaText: firstLemma.lemma)
            // @ai-start
            await store.rootSearchTask?.value
            // @ai-end
            XCTAssertFalse(store.rootSearchHits.isEmpty, "Filtering by Rust lemma_id MUST return non-empty hits")
            XCTAssertLessThanOrEqual(store.rootSearchHits.count, allHitsCount)
            store.filterRootByLemmaId(nil, lemmaText: nil)
            // @ai-start
            await store.rootSearchTask?.value
            // @ai-end
            XCTAssertEqual(store.rootSearchHits.count, allHitsCount)
        }

        // 3. Exact origin/develop Back navigation stack:
        //    rootSearch -> wordStudy -> (hub OR wordByWord) -> dismiss (false)
        XCTAssertTrue(store.navigateBack())
        XCTAssertEqual(store.activeScreen, .wordStudy)
        XCTAssertTrue(store.navigateBack())
        XCTAssertEqual(store.activeScreen, .menu)
        XCTAssertFalse(store.navigateBack(), "Pressing Back on Hub dismisses sheet")

        // WBW -> Word Study -> Back returns to WBW
        store.openScreen(.wordByWord)
        store.openScreen(.wordStudy, wordPosition: 2, fromWbw: true)
        XCTAssertEqual(store.activeScreen, .wordStudy)
        XCTAssertEqual(store.selectedWordPosition, 2)
        XCTAssertTrue(store.navigateBack())
        XCTAssertEqual(store.activeScreen, .wordByWord)

        // RTL Word stepping stays bounded within 1...wbwWords.count (out-of-bounds returns nil without moving)
        XCTAssertNotNil(store.stepWord(delta: 1))
        XCTAssertEqual(store.selectedWordPosition, 3)
        XCTAssertNotNil(store.stepWord(delta: -1))
        XCTAssertEqual(store.selectedWordPosition, 2)
        XCTAssertNotNil(store.stepWord(delta: -1))
        XCTAssertEqual(store.selectedWordPosition, 1)
        XCTAssertNil(store.stepWord(delta: -1), "Stepping before first word must return nil")
        XCTAssertEqual(store.selectedWordPosition, 1)

        // wordStudyOnly mode (unnumbered Fatiha Basmala 1:0) opens directly on .wordStudy and Back dismisses
        let basmalaStore = VerseStudyStore(
            initialVerseKey: v1_1,
            initialWordPosition: 1,
            initialScreen: .words,
            wordStudyOnly: true,
            engine: rust,
            dataSource: adapter
        )
        XCTAssertEqual(basmalaStore.activeScreen, .wordStudy)
        XCTAssertTrue(basmalaStore.wordStudyOnly)
        XCTAssertFalse(basmalaStore.navigateBack(), "wordStudyOnly must dismiss immediately on Back without showing Hub")

        // 4. ShareCardPresenter handoff (M1 ShareCardPresenter protocol)
        let sharePresenter = CapturingShareCardPresenter()
        let request = store.makeShareCardRequest(readingThemeId: ReadingThemeId.trueBlackOled.rawValue)
        sharePresenter.presentShare(for: request)
        XCTAssertEqual(sharePresenter.capturedRequests.count, 1)
        XCTAssertEqual(sharePresenter.capturedRequests.first?.surahNumber, v1_1.surah)
        XCTAssertEqual(sharePresenter.capturedRequests.first?.ayahStart, v1_1.ayah)
        XCTAssertEqual(sharePresenter.capturedRequests.first?.readingThemeId, ReadingThemeId.trueBlackOled.rawValue)
        XCTAssertFalse(sharePresenter.capturedRequests.first?.arabicText.isEmpty ?? true)
        XCTAssertFalse(sharePresenter.formattedShareText(for: request).isEmpty)
    }

    // MARK: - Gate 2 Round 2 Repair Regression Tests (MAJOR-1..4 & MINOR-1..2)

    @MainActor
    func testGate2R2Major1ExactQpcWordPositionTajweedAndMultiVersePreview() throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available for live QPC Tajweed word-position test")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)

        // 1. Al-Fatihah 1:1 — exact per-word QPC alignment (word 1 = 0 rules; words 2..4 keep their real rules!)
        let v1_1 = BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        let study1_1 = VerseStudyStore(initialVerseKey: v1_1, engine: rust, dataSource: adapter)
        study1_1.loadForVerse()
        XCTAssertEqual(study1_1.wbwWords.count, 4)

        let map1_1 = study1_1.rustWordTajweedSpansByPosition(darkMode: false)
        XCTAssertEqual(map1_1[1]?.count ?? 0, 0, "1:1 word 1 (بِسْمِ) has 0 QPC Tajweed rules")

        let rules1_1_w2 = Set((map1_1[2] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules1_1_w2.contains(TajweedRule.hamWasl.rawValue), "1:1 word 2 (ٱللَّهِ) MUST emit ham_wasl, got \(rules1_1_w2)")

        let rules1_1_w3 = Set((map1_1[3] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules1_1_w3.contains(TajweedRule.hamWasl.rawValue), "1:1 word 3 (ٱلرَّحْمَـٰنِ) MUST emit ham_wasl")
        XCTAssertTrue(rules1_1_w3.contains(TajweedRule.laamShamsiyah.rawValue), "1:1 word 3 MUST emit laam_shamsiyah")
        XCTAssertTrue(rules1_1_w3.contains(TajweedRule.maddaNormal.rawValue), "1:1 word 3 MUST emit madda_normal")

        let rules1_1_w4 = Set((map1_1[4] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules1_1_w4.contains(TajweedRule.hamWasl.rawValue), "1:1 word 4 (ٱلرَّحِيمِ) MUST emit ham_wasl")
        XCTAssertTrue(rules1_1_w4.contains(TajweedRule.laamShamsiyah.rawValue), "1:1 word 4 MUST emit laam_shamsiyah")
        XCTAssertTrue(rules1_1_w4.contains(TajweedRule.maddaPermissible.rawValue), "1:1 word 4 MUST emit madda_permissible")

        // 2. Al-Baqarah 2:2 — exact per-word QPC alignment (zero bogus madda_normal stamped from pos 1 onto words 2..7!)
        let v2_2 = BayaanCoreModels.VerseKey(surah: 2, ayah: 2)
        let study2_2 = VerseStudyStore(initialVerseKey: v2_2, engine: rust, dataSource: adapter)
        study2_2.loadForVerse()
        XCTAssertEqual(study2_2.wbwWords.count, 7)

        let map2_2 = study2_2.rustWordTajweedSpansByPosition(darkMode: false)
        let rules2_2_w2 = Set((map2_2[2] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules2_2_w2.contains(TajweedRule.hamWasl.rawValue), "2:2 word 2 (ٱلْكِتَـٰبُ) MUST emit ham_wasl, got \(rules2_2_w2)")

        let rules2_2_w3 = Set((map2_2[3] ?? []).map(\.ruleKey))
        XCTAssertFalse(
            rules2_2_w3.contains(TajweedRule.maddaNormal.rawValue),
            "2:2 word 3 (لَا) MUST NOT inherit bogus madda_normal from pos 1 (ذَٰلِكَ), got \(rules2_2_w3)"
        )

        let rules2_2_w6 = Set((map2_2[6] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules2_2_w6.contains(TajweedRule.idghamWoGhunnah.rawValue), "2:2 word 6 (هُدًى) MUST emit idgham_wo_ghunnah, got \(rules2_2_w6)")
        XCTAssertFalse(rules2_2_w6.contains(TajweedRule.maddaNormal.rawValue), "2:2 word 6 MUST NOT receive bogus madda_normal")

        let rules2_2_w7 = Set((map2_2[7] ?? []).map(\.ruleKey))
        XCTAssertTrue(rules2_2_w7.contains(TajweedRule.idghamWoGhunnah.rawValue), "2:2 word 7 (لِّلْمُتَّقِينَ) MUST emit idgham_wo_ghunnah")
        XCTAssertTrue(rules2_2_w7.contains(TajweedRule.maddaPermissible.rawValue), "2:2 word 7 MUST emit madda_permissible")

        // Single-word focusedWordCard helper matches exact position
        let w7 = try XCTUnwrap(study2_2.wbwWords.first { $0.position == 7 })
        let focusedW7 = study2_2.rustWordTajweedSpans(forText: w7.textUthmani, verseKey: v2_2, wordPosition: 7, darkMode: false)
        XCTAssertEqual(focusedW7, map2_2[7])

        // 3. Multi-verse preview (`2:1–3`) aligns each constituent verse against its own VerseKey with scalar offsets
        let payload2_1_3 = VerseSelectionPayload(
            verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
            rewayah: .hafs,
            unitKeys: ["2:1", "2:2", "2:3"],
            hafsKeys: [
                BayaanCoreModels.VerseKey(surah: 2, ayah: 1),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 2),
                BayaanCoreModels.VerseKey(surah: 2, ayah: 3),
            ],
            rangeLabel: "2:1–3",
            initialScreen: .hub,
            wordStudyOnly: false
        )
        let studyRange = VerseStudyStore(payload: payload2_1_3, engine: rust, dataSource: adapter)
        studyRange.loadForVerse()
        let multiSpans = studyRange.rustSelectionArabicTajweedSpans(darkMode: false)
        let v1Len = UInt32((studyRange.verseArabicByKey[BayaanCoreModels.VerseKey(surah: 2, ayah: 1)] ?? "").unicodeScalars.count)
        let v2Len = UInt32((studyRange.verseArabicByKey[BayaanCoreModels.VerseKey(surah: 2, ayah: 2)] ?? "").unicodeScalars.count)
        XCTAssertTrue(multiSpans.contains { $0.startChar < v1Len }, "2:1–3 preview must contain Tajweed spans inside verse 2:1")
        XCTAssertTrue(
            multiSpans.contains { $0.startChar > v1Len && $0.endChar <= v1Len + 1 + v2Len && $0.ruleKey == TajweedRule.idghamWoGhunnah.rawValue },
            "2:1–3 preview must align verse 2:2 idgham_wo_ghunnah accurately after scalar offset"
        )
        XCTAssertTrue(
            multiSpans.contains { $0.startChar > v1Len + 1 + v2Len },
            "2:1–3 preview must contain Tajweed spans inside verse 2:3 after combined scalar offset"
        )
    }

    // @ai-start
    @MainActor
    func testSharedPhrasesShowTheWordsOfTheirSourceVerse() throws {
        guard let assetsDir = locateStagedIosBayaanDataDir() else {
            throw XCTSkip("Staged bayaan_data directory not available")
        }
        let rust = try UniFfiBayaanEngine.openAssetsDir(assetsDir.path)
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        let study = VerseStudyStore(
            initialVerseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 107),
            engine: rust,
            dataSource: adapter
        )
        study.loadSharedPhrases()

        // Phrase 50 is words 15-17 of 2:23, not of the open verse 2:107.
        let source = adapter.getMushafWordSlots(verseKey: BayaanCoreModels.VerseKey(surah: 2, ayah: 23), rewayah: .hafs)
        let expected = source.filter { (15...17).contains($0.position) }.map(\.text).joined(separator: " ")
        XCTAssertFalse(expected.isEmpty)
        XCTAssertEqual(study.sharedPhraseTexts[50], expected)
    }
    // @ai-end

    // MARK: - Swift Fix Batch 3A Regression Tests (D3-01, D1-02/03/08, D3-02/03/07/17/18, D4-03, D6-03/06)

    @MainActor
    func testRegressionD301CollidingGharibAndRasmSourceIdsDoNotCrashOrDrop() throws {
        let rust = try UniFfiBayaanEngine.inMemory()
        // Independent gharib-v1.db and rasm-v1.db both start `sources.id` at 1, 2, ...
        let gharib = [
            WordStudySourceModel(id: 1, ord: 1, nameAr: "تفسير غريب القرآن", nameEn: "Gharib Source 1", authorAr: "ابن قتيبة", authorEn: "Ibn Qutaybah"),
            WordStudySourceModel(id: 2, ord: 2, nameAr: "المفردات في غريب القرآن", nameEn: "Gharib Source 2", authorAr: "الراغب الأصفهاني", authorEn: "Al-Raghib"),
        ]
        let rasm = [
            WordStudySourceModel(id: 1, ord: 1, nameAr: "المقنع في رسم مصاحف الأمصار", nameEn: "Rasm Source 1", authorAr: "أبو عمرو الداني", authorEn: "Al-Dani"),
            WordStudySourceModel(id: 2, ord: 2, nameAr: "مختصر التبيين لهجاء التنزيل", nameEn: "Rasm Source 2", authorAr: "أبو داود سليمان", authorEn: "Abu Dawud"),
        ]
        let adapter = LiveRustMushafStudyAdapter(
            rust: rust,
            stubGharibSources: gharib,
            stubRasmSources: rasm
        )
        let verse = BayaanCoreModels.VerseKey(surah: 1, ayah: 1)
        let studyStore = VerseStudyStore(
            initialVerseKey: verse,
            initialWordPosition: 1,
            engine: rust,
            dataSource: adapter
        )
        studyStore.loadForVerse(verse)

        // Separate collision-safe dictionaries MUST preserve BOTH Gharib & Rasm id=1/id=2 without trapping!
        XCTAssertEqual(studyStore.gharibSourcesById[1]?.nameEn, "Gharib Source 1")
        XCTAssertEqual(studyStore.gharibSourcesById[2]?.nameEn, "Gharib Source 2")
        XCTAssertEqual(studyStore.rasmSourcesById[1]?.nameEn, "Rasm Source 1")
        XCTAssertEqual(studyStore.rasmSourcesById[2]?.nameEn, "Rasm Source 2")

        // Combined WordStudyBundleModel.sources retains all 4 colliding entries (zero dropped Rasm citations).
        XCTAssertEqual(studyStore.wordStudy?.sources.count, 4)

        // Constructing GharibStudyView with combined colliding sources MUST NOT trap on Dictionary(uniqueKeysWithValues:).
        let gharibBundle = WordStudyBundleModel(
            verseKey: verse,
            gharibEntries: [
                GharibEntryModel(
                    verseKey: verse,
                    sourceId: 1,
                    ord: 1,
                    wordFrom: 1,
                    wordTo: 1,
                    tier: 1,
                    headword: "بِسْمِ",
                    gloss: "أبدأ باسم الله",
                    note: "",
                    part: "",
                    page: "1"
                ),
            ],
            sources: gharib + rasm
        )
        let view = GharibStudyView(
            bundle: gharibBundle,
            gharibSources: studyStore.gharibSources,
            themeSpec: MushafReadingThemeSpec.spec(for: .cream),
            fontScale: 1.0,
            engine: rust
        )
        _ = view.body
    }
}
