import BayaanCoreModels
import BayaanUI
import Foundation
import XCTest

final class TilawaV5EngineTests: XCTestCase {
    // MARK: - RAM-Aware Model Tiering

    func testRamAwareTieringSeparates6GbFrom4GbDevices() {
        XCTAssertEqual(TilawaV5Tier.resolve(physicalMemoryBytes: 5_500_000_000), .full)
        XCTAssertEqual(TilawaV5Tier.resolve(physicalMemoryBytes: 8_000_000_000), .full)
        XCTAssertEqual(TilawaV5Tier.resolve(physicalMemoryBytes: 4_000_000_000), .lite)
        XCTAssertEqual(TilawaV5Tier.resolve(physicalMemoryBytes: 3_800_000_000), .lite)
        XCTAssertEqual(TilawaV5Tier.full.downloadMB, 79)
        XCTAssertEqual(TilawaV5Tier.lite.downloadMB, 36)
        XCTAssertEqual(TilawaV5Tier.full.acousticArtifact, .tilawaV3Full)
        XCTAssertEqual(TilawaV5Tier.lite.acousticArtifact, .tilawaV3Lite)
    }

    // MARK: - Beta / Alpha Class Partitioning & Explanations

    func testPronunciationGroupingAndExplanations() {
        XCTAssertEqual(TilawaV5Pronunciation.allErrorClasses.count, 23)
        XCTAssertEqual(TilawaV5Pronunciation.tashkeelClasses.count, 4)
        XCTAssertEqual(TilawaV5Pronunciation.tajweedClasses.count, 15)

        XCTAssertNil(TilawaV5Pronunciation.enabledClasses(tashkeel: false, tajweed: false))
        XCTAssertEqual(
            TilawaV5Pronunciation.enabledClasses(tashkeel: true, tajweed: false),
            TilawaV5Pronunciation.tashkeelClasses
        )
        XCTAssertEqual(
            TilawaV5Pronunciation.enabledClasses(tashkeel: false, tajweed: true),
            TilawaV5Pronunciation.tajweedClasses
        )
        XCTAssertEqual(
            TilawaV5Pronunciation.enabledClasses(tashkeel: true, tajweed: true)?.count,
            19
        )

        XCTAssertEqual(TilawaV5Pronunciation.markKind(for: "wrong_word"), .wrong)
        XCTAssertEqual(TilawaV5Pronunciation.markKind(for: "omitted_word"), .missed)
        XCTAssertEqual(TilawaV5Pronunciation.markKind(for: "added_word"), .added)
        XCTAssertEqual(TilawaV5Pronunciation.markKind(for: "short_vowel"), .tashkeel)
        XCTAssertEqual(TilawaV5Pronunciation.markKind(for: "missing_shadda"), .tashkeel)
        XCTAssertEqual(TilawaV5Pronunciation.markKind(for: "madd_natural"), .tajweed)
        XCTAssertEqual(TilawaV5Pronunciation.markKind(for: "consonant_ain_hamza"), .tajweed)

        // Short vowel substitution vs 2.5.1 internal short vowel omission rule
        let sub = TilawaV5Pronunciation.explain(
            errorClass: "short_vowel",
            status: .mistake,
            expected: "kataba",
            observed: "kutiba",
            language: .en
        )
        XCTAssertEqual(sub?.badge, .beta)
        XCTAssertEqual(sub?.label, "Vowel (Harakah)")
        XCTAssertEqual(sub?.text, "A short vowel sounded different on this word.")

        let omit = TilawaV5Pronunciation.explain(
            errorClass: "short_vowel",
            status: .mistake,
            expected: "kataba",
            observed: "katba",
            language: .en
        )
        XCTAssertEqual(omit?.badge, .beta)
        XCTAssertEqual(omit?.text, "A short vowel inside this word sounded missing.")

        let tajweed = TilawaV5Pronunciation.explain(
            errorClass: "ghunna",
            status: .mistake,
            language: .ar
        )
        XCTAssertEqual(tajweed?.badge, .alpha)
        XCTAssertEqual(tajweed?.label, "الغُنّة")
    }

    // MARK: - Direct-Confirmation Mark Book

    func testMarkBookDirectConfirmationPriorityAndRestartRule() {
        var book = TilawaV5MarkBook()

        // Suspected emits nothing
        let s = book.noteMark(
            id: "m1",
            state: "suspected",
            errorClass: "wrong_word",
            surah: 1,
            ayah: 1,
            word0Based: 1,
            totalWords: 4,
            timeMs: 1000,
            expected: nil,
            observed: nil
        )
        XCTAssertFalse(s.changed)
        XCTAssertFalse(s.shownNow)
        XCTAssertTrue(book.shownMarks().isEmpty)

        // Confirmed shows immediately
        let c = book.noteMark(
            id: "t1",
            state: "confirmed",
            errorClass: "ghunna",
            surah: 1,
            ayah: 1,
            word0Based: 1,
            totalWords: 4,
            timeMs: 1200,
            expected: nil,
            observed: nil
        )
        XCTAssertTrue(c.changed)
        XCTAssertTrue(c.shownNow)
        XCTAssertEqual(book.shownMarks().first?.kind, .tajweed)

        // Tashkeel outranks tajweed on same word
        _ = book.noteMark(
            id: "h1",
            state: "confirmed",
            errorClass: "short_vowel",
            surah: 1,
            ayah: 1,
            word0Based: 1,
            totalWords: 4,
            timeMs: 1300,
            expected: "kataba",
            observed: "katba"
        )
        XCTAssertEqual(book.shownMarks().first?.kind, .tashkeel)
        XCTAssertEqual(book.shownMarks().first?.errorClass, "short_vowel")

        // Memorization outranks tashkeel on same word
        _ = book.noteMark(
            id: "m1",
            state: "confirmed",
            errorClass: "wrong_word",
            surah: 1,
            ayah: 1,
            word0Based: 1,
            totalWords: 4,
            timeMs: 1400,
            expected: nil,
            observed: nil
        )
        XCTAssertEqual(book.shownMarks().first?.kind, .wrong)

        // Restart rule corrects marks when reader goes back before word 1 and passes word 1
        _ = book.notePlace(surah: 1, ayah: 1, word0Based: 0)
        let restarted = book.notePlace(surah: 1, ayah: 1, word0Based: 2)
        XCTAssertTrue(restarted)
        XCTAssertEqual(book.shownMarks().first?.status, .corrected)
    }

    // MARK: - Live JavaScriptCore + Bundled `tilawa-embedded.js` Execution

    private final class MockTilawaRawSession: TilawaOrtRawSessionHandle, @unchecked Sendable {
        let modelURL: URL
        private let lock = NSLock()
        private(set) var runCount = 0
        private(set) var closed = false

        init(modelURL: URL) {
            self.modelURL = modelURL
        }

        func run(feeds: [TilawaOrtTensorValue]) throws -> [TilawaOrtTensorValue] {
            lock.withLock { runCount += 1 }
            // Mirror back streaming state tensors (`new_<name>`) + zeroed log_probs for 10 heads
            // so `tilawa-embedded.js` runs its real fbank + CTC + tracker loop end-to-end!
            var outputs: [TilawaOrtTensorValue] = []
            // Exact 10-head Tilawa v3 output shapes (`MODEL_REGISTRY.tiers[0].manifest.heads`)
            let frames40 = 8
            let frames20 = 16
            let vocab = 38
            var probs40 = [Float](repeating: -10.0, count: frames40 * vocab)
            for f in 0..<frames40 { probs40[f * vocab] = 0.0 } // blank token index 0
            let probs40Data = probs40.withUnsafeBytes { Data($0) }
            outputs.append(TilawaOrtTensorValue(name: "log_probs", elementType: "float32", dims: [1, 8, 38], data: probs40Data))
            outputs.append(TilawaOrtTensorValue(name: "inter1_log_probs", elementType: "float32", dims: [1, 8, 38], data: probs40Data))

            var probs20 = [Float](repeating: -10.0, count: frames20 * vocab)
            for f in 0..<frames20 { probs20[f * vocab] = 0.0 }
            let probs20Data = probs20.withUnsafeBytes { Data($0) }
            outputs.append(TilawaOrtTensorValue(name: "timing_log_probs", elementType: "float32", dims: [1, 16, 38], data: probs20Data))

            outputs.append(TilawaOrtTensorValue(name: "gem", elementType: "float32", dims: [1, 16, 2], data: Data(count: 16 * 2 * 4)))
            outputs.append(TilawaOrtTensorValue(name: "boundary", elementType: "float32", dims: [1, 16], data: Data(count: 16 * 4)))
            outputs.append(TilawaOrtTensorValue(name: "conf", elementType: "float32", dims: [1, 16], data: Data(count: 16 * 4)))
            outputs.append(TilawaOrtTensorValue(name: "speech_state", elementType: "float32", dims: [1, 16, 3], data: Data(count: 16 * 3 * 4)))
            outputs.append(TilawaOrtTensorValue(name: "tafkheem", elementType: "float32", dims: [1, 16, 3], data: Data(count: 16 * 3 * 4)))
            outputs.append(TilawaOrtTensorValue(name: "ghunna", elementType: "float32", dims: [1, 16, 3], data: Data(count: 16 * 3 * 4)))
            outputs.append(TilawaOrtTensorValue(name: "qalqalah", elementType: "float32", dims: [1, 16, 3], data: Data(count: 16 * 3 * 4)))

            for feed in feeds where feed.name != "x" {
                outputs.append(
                    TilawaOrtTensorValue(
                        name: "new_\(feed.name)",
                        elementType: feed.elementType,
                        dims: feed.dims,
                        data: feed.data
                    )
                )
            }
            return outputs
        }

        func close() {
            lock.withLock { closed = true }
        }

        var snapshot: (runs: Int, closed: Bool) {
            lock.withLock { (runCount, closed) }
        }
    }

    private final class MockTilawaOrtRuntime: TilawaOrtRuntime, @unchecked Sendable {
        let isRawOrtAvailable = true
        private let lock = NSLock()
        private(set) var openedSessions: [MockTilawaRawSession] = []

        func openRawSession(modelURL: URL, intraOpThreads: Int) throws -> any TilawaOrtRawSessionHandle {
            let session = MockTilawaRawSession(modelURL: modelURL)
            lock.withLock { openedSessions.append(session) }
            return session
        }

        var sessions: [MockTilawaRawSession] {
            lock.withLock { openedSessions }
        }
    }

    func testBundledTilawaEmbeddedJsLoadsRunsAudioAndReleasesAllSessionsInJSC() async throws {
        // Verify bundled patched tilawa-embedded.js is accessible from Bundle.module
        let scriptURL = try XCTUnwrap(TilawaV5Engine.embeddedScriptURL())
        let scriptText = try String(contentsOf: scriptURL, encoding: .utf8)
        XCTAssertTrue(
            scriptText.contains("phraseCut = 0;"),
            "Bundled tilawa-embedded.js must contain Bayaan's post-basmala phraseCut = 0 fix"
        )

        // Write a minimal valid ref-v3.json to a temp file
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tilawa_v5_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let refURL = tempDir.appendingPathComponent("ref-v3.json")
        let refJson = """
        {
          "version": "ref-v3",
          "inventory": {
            "id": "tilawa-atomic-v3",
            "size": 38,
            "compact_tokens": "|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"
          },
          "ayahs": [
            {
              "s": 1,
              "a": 1,
              "w": ["بِسْمِ", "ٱللَّهِ", "ٱلرَّحْمَـٰنِ", "ٱلرَّحِيمِ"],
              "p": "بiسمi|لAهi|رaحمAنi|رaحIم",
              "o": [0, 6, 11, 19],
              "aux": {
                "gem": "000000100001000000010000",
                "madd": "000000010000000100000050",
                "tafkheem": "000000000002000000020000",
                "ghunna": "000100000000001010000001",
                "qalqalah": "000000000000000000000000"
              },
              "waqf": [["بiسم"], ["لAه"], ["رaحمAن"], ["رaحIم"]],
              "wm": [0, 5, 5, 5],
              "iso": [["بiسم"], ["ءaلAه"], ["ءaرaحمAن"], ["ءaرaحIم"]],
              "we": "رaحIمi"
            },
            {
              "s": 1,
              "a": 2,
              "w": ["ٱلْحَمْدُ", "لِلَّهِ", "رَبِّ", "ٱلْعَـٰلَمِينَ"],
              "p": "لaحمدu|لiلAهi|رaبi|لعAلaمIن",
              "o": [0, 7, 13, 18],
              "aux": {
                "gem": "00000000010000001000000000",
                "madd": "00000000001000000000100050",
                "tafkheem": "00000000000000200000000000",
                "ghunna": "00001000000000000000000101",
                "qalqalah": "00000000000000000000000000"
              },
              "waqf": [["لaحمد"], ["لiلAه"], ["رaب"], ["لعAلaمIن"]],
              "wm": [0, 5, 0, 5],
              "iso": [["ءaلحaمد"], ["لiلAه"], ["رaب"], ["ءaلعAلaمIن"]],
              "we": "لعAلaمIنa"
            }
          ]
        }
        """
        try refJson.write(to: refURL, atomically: true, encoding: .utf8)

        let modelURL = tempDir.appendingPathComponent("tilawa-v3-full-c16-l256-int8-1.onnx")
        let verifierURL = tempDir.appendingPathComponent("tilawa-v5-word-microscope-int8-1.onnx")

        let runtime = MockTilawaOrtRuntime()
        let engine = TilawaV5Engine(runtime: runtime)

        try await engine.load(
            tier: .full,
            modelURL: modelURL,
            verifierURL: verifierURL,
            referenceURL: refURL,
            intraOpThreads: 2
        )

        XCTAssertTrue(engine.isLoaded)
        XCTAssertEqual(engine.wordCount(surah: 1, ayah: 1), 4)
        XCTAssertEqual(engine.wordCount(surah: 1, ayah: 2), 4)
        // Both acoustic model and V5 word verifier sessions must be opened via the shared ORT runtime
        XCTAssertEqual(runtime.sessions.count, 2)
        XCTAssertEqual(runtime.sessions[0].modelURL.lastPathComponent, modelURL.lastPathComponent)
        XCTAssertEqual(runtime.sessions[1].modelURL.lastPathComponent, verifierURL.lastPathComponent)

        final class EventBox: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [TilawaV5Event] = []
            func append(_ e: TilawaV5Event) { lock.withLock { items.append(e) } }
            var count: Int { lock.withLock { items.count } }
        }
        let received = EventBox()
        try await engine.startFreeRecitation(
            pronunciationClasses: TilawaV5Pronunciation.tashkeelClasses
        ) { event in
            received.append(event)
        }

        // Push 1.0 s of 16 kHz Int16 LE PCM audio (16,000 samples = 32,000 bytes) in 160 ms chunks
        let chunkPcm = Data(count: 2_560 * MemoryLayout<Int16>.size)
        for _ in 0..<7 {
            try await engine.pushAudio(pcmInt16Le: chunkPcm, sampleRate: 16_000)
        }
        await engine.endSession()

        // Acoustic model must have executed multiple streaming windows through JSC ArrayBuffer bridge
        XCTAssertGreaterThan(runtime.sessions[0].snapshot.runs, 0)

        await engine.dispose()
        XCTAssertFalse(engine.isLoaded)
        // Both acoustic model and V5 verifier sessions must be cleanly released on dispose
        XCTAssertTrue(runtime.sessions[0].snapshot.closed)
        XCTAssertTrue(runtime.sessions[1].snapshot.closed)
    }
}
