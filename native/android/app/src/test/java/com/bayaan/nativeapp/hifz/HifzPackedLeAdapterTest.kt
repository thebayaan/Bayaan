package com.bayaan.nativeapp.hifz

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.DownloadKind
import com.bayaan.core.models.DownloadState
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.RecitationMistakeKind
import com.bayaan.core.models.RecitationPurpose
import com.bayaan.core.models.RecitationShownFlag
import com.bayaan.core.models.RecitationTakeAyah
import com.bayaan.core.models.RecitationTakeRecord
import com.bayaan.core.models.RecitationWordResult
import com.bayaan.core.models.RecitationWordResultKind
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.PI
import kotlin.math.sin

/**
 * Live host-JNI end-to-end tests exercising [UniFfiHifzEngineAdapter] against the real M3 Rust
 * `libbayaan_ffi.so` (`FfiHifzEngine` + `hifzMarkAtChar` + `BayaanEngine.tilawaAssetManifest`),
 * zero-boxing packed Little-Endian `ByteArray` round-trips, full 2-pass `secondLook` verification,
 * Whole-Quran Identify, Targeted Practice, and dual-lock / zero-reflection ORT idle-unload logic.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class HifzPackedLeAdapterTest {

    @get:Rule
    val tempFolder = TemporaryFolder()

    // Canonical `ref-v3` miniature corpus matching `crates/bayaan-hifz/tests/fixtures/ref-mini.json`.
    private val refMiniJson: String =
        """{"version":"ref-v3","license":"MIT","source":"Tanzil Uthmani via quran-transcript 0.6.4 (MIT)","profile":{"rewaya":"hafs","madd_monfasel_len":4,"madd_mottasel_len":4,"madd_mottasel_waqf":4,"madd_aared_len":2},"inventory":{"id":"tilawa-atomic-v3","size":38,"compact_tokens":"|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"},"ayahs":[{"s":1,"a":1,"w":["بِسْمِ","ٱللَّهِ","ٱلرَّحْمَـٰنِ","ٱلرَّحِيمِ"],"p":"بiسمi|لAهi|رaحمAنi|رaحIم","o":[0,6,11,19],"waqf":[["بiسم"],["لAه"],["رaحمAن"],["رaحIم"]],"wm":[0,5,5,5],"iso":[["بiسم"],["ءaلAه"],["ءaرaحمAن"],["ءaرaحIم"]],"we":"رaحIمi"},{"s":1,"a":2,"w":["ٱلْحَمْدُ","لِلَّهِ","رَبِّ","ٱلْعَـٰلَمِينَ"],"p":"ءaلحaمدu|لiلAهi|رaبi|لعAلaمIن","o":[0,9,16,21],"waqf":[["ءaلحaمد"],["لiلAه"],["رaب"],["لعAلaمIن"]],"wm":[0,5,0,5],"iso":[["ءaلحaمد"],["لiلAه"],["رaب"],["ءaلعAلaمIن"]],"we":"لعAلaمIنa"},{"s":1,"a":3,"w":["ٱلرَّحْمَـٰنِ","ٱلرَّحِيمِ"],"p":"ءaرaحمAنi|رaحIم","o":[0,10],"waqf":[["ءaرaحمAن"],["رaحIم"]],"wm":[5,5],"iso":[["ءaرaحمAن"],["ءaرaحIم"]],"we":"رaحIمi"},{"s":1,"a":4,"w":["مَـٰلِكِ","يَوْمِ","ٱلدِّينِ"],"p":"مAلiكi|يaومi|دIن","o":[0,7,13],"waqf":[["مAلiك"],["يaوم"],["دIن"]],"wm":[0,6,5],"iso":[["مAلiك"],["يaوم"],["ءaدIن"]],"we":"دIنi"},{"s":1,"a":5,"w":["إِيَّاكَ","نَعْبُدُ","وَإِيَّاكَ","نَسْتَعِينُ"],"p":"ءiيAكa|نaعبuدu|وaءiيAكa|نaستaعIن","o":[0,7,15,24],"waqf":[["ءiيAك"],["نaعبuد"],["وaءiيAك"],["نaستaعIن"]],"wm":[5,0,5,5],"iso":[["ءiيAك"],["نaعبuد"],["وaءiيAك"],["نaستaعIن"]],"we":"نaستaعIنu"},{"s":1,"a":6,"w":["ٱهْدِنَا","ٱلصِّرَٰطَ","ٱلْمُسْتَقِيمَ"],"p":"ءiهدiنa|صiرAطa|لمuستaقIم","o":[0,8,15],"waqf":[["ءiهدiنA"],["صiرAط"],["لمuستaقIم"]],"wm":[1,5,5],"iso":[["ءiهدiنA"],["ءaصiرAط"],["ءaلمuستaقIم"]],"we":"لمuستaقIمa"},{"s":1,"a":7,"w":["صِرَٰطَ","ٱلَّذِينَ","أَنْعَمْتَ","عَلَيْهِمْ","غَيْرِ","ٱلْمَغْضُوبِ","عَلَيْهِمْ","وَلَا","ٱلضَّآلِّينَ"],"p":"صiرAطa|لaذIنa|ءaنعaمتa|عaلaيهiم|غaيرi|لمaغضUبi|عaلaيهiم|وaلa|ضAلIن","o":[0,7,14,23,32,38,47,56,61],"waqf":[["صiرAط"],["لaذIن"],["ءaنعaمت"],["عaلaيهiم"],["غaير"],["لمaغضUب"],["عaلaيهiم"],["وaلA"],["ضAلIن"]],"wm":[5,5,0,0,6,5,0,1,5],"iso":[["صiرAط"],["ءaلaذIن"],["ءaنعaمت"],["عaلaيهiم"],["غaير"],["ءaلمaغضUب"],["عaلaيهiم"],["وaلA"],["ءaضAلIن"]],"we":"ضAلIنa"},{"s":2,"a":1,"w":["الٓمٓ"],"p":"ءaلiفلAمIم","o":[0],"waqf":[["ءaلiفلAمIم"]],"wm":[4],"iso":[["ءaلiفلAمIم"]],"we":"ءaلiفلAمIم"},{"s":2,"a":2,"w":["ذَٰلِكَ","ٱلْكِتَـٰبُ","لَا","رَيْبَ","فِيهِ","هُدًۭى","لِّلْمُتَّقِينَ"],"p":"ذAلiكa|لكiتAبu|لA|رaيبa|فIهi|هuدa|لiلمuتaقIن","o":[0,7,15,18,24,29,34],"waqf":[["ذAلiك"],["لكiتAب"],["لA"],["رaيب"],["فIه"],["هuدA"],["لiلمuتaقIن"]],"wm":[0,5,1,6,5,1,5],"iso":[["ذAلiك"],["ءaلكiتAب"],["لA"],["رaيب"],["فIه"],["هuدA"],["لiلمuتaقIن"]],"we":"لiلمuتaقIنa"},{"s":112,"a":1,"w":["قُلْ","هُوَ","ٱللَّهُ","أَحَدٌ"],"p":"قuل|هuوa|لAهu|ءaحaد","o":[0,4,9,14],"waqf":[["قuل"],["هU"],["لAه"],["ءaحaد"]],"wm":[0,1,5,0],"iso":[["قuل"],["هU"],["ءaلAه"],["ءaحaد"]],"we":"ءaحaدuن"},{"s":112,"a":2,"w":["ٱللَّهُ","ٱلصَّمَدُ"],"p":"ءaلAهu|صaمaد","o":[0,7],"waqf":[["ءaلAه"],["صaمaد"]],"wm":[5,0],"iso":[["ءaلAه"],["ءaصaمaد"]],"we":"صaمaدu"},{"s":112,"a":3,"w":["لَمْ","يَلِدْ","وَلَمْ","يُولَدْ"],"p":"لaم|يaلiد|وaلaم|يUلaد","o":[0,4,10,16],"waqf":[["لaم"],["يaلiد"],["وaلaم"],["يUلaد"]],"wm":[0,0,0,0],"iso":[["لaم"],["يaلiد"],["وaلaم"],["يUلaد"]],"we":"يUلaد"},{"s":112,"a":4,"w":["وَلَمْ","يَكُن","لَّهُۥ","كُفُوًا","أَحَدٌۢ"],"p":"وaلaم|يaكu|لaهU|كuفuوaن|ءaحaد","o":[0,6,11,16,24],"waqf":[["وaلaم"],["يaكuن"],["لaه"],["كuفuوA"],["ءaحaد"]],"wm":[0,0,0,1,0],"iso":[["وaلaم"],["يaكuن"],["لaه"],["كuفuوA"],["ءaحaد"]],"we":"ءaحaدuن"}]}"""

    private val fatiha1And2Words = listOf(
        HifzPassageWord(1, 1, 0, "بِسْمِ"),
        HifzPassageWord(1, 1, 1, "ٱللَّهِ"),
        HifzPassageWord(1, 1, 2, "ٱلرَّحْمَـٰنِ"),
        HifzPassageWord(1, 1, 3, "ٱلرَّحِيمِ"),
        HifzPassageWord(1, 2, 0, "ٱلْحَمْدُ"),
        HifzPassageWord(1, 2, 1, "لِلَّهِ"),
        HifzPassageWord(1, 2, 2, "رَبِّ"),
        HifzPassageWord(1, 2, 3, "ٱلْعَـٰلَمِينَ"),
    )

    private val fatihaPrimaryPhonemes = listOf(
        "بiسمi",       // 0: 1:1 w0
        "لAهi",        // 1: 1:1 w1
        "رaحمAنi",     // 2: 1:1 w2
        "رaحIم",       // 3: 1:1 w3
        "ءaلحaمدu",    // 4: 1:2 w0
        "لiلAهi",      // 5: 1:2 w1
        "رaبi",        // 6: 1:2 w2
        "لعAلaمIن",    // 7: 1:2 w3
    )

    private val compactTokens = "|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"
    private val judgeAlphabet = "ءابتثجحخدذرزسشصضطظعغفقكلمنهوي"

    private fun compactTokenIds(phonemeStr: String): IntArray =
        phonemeStr.map { ch ->
            val idx = compactTokens.indexOf(ch)
            require(idx >= 0) { "Unknown compact token: $ch" }
            idx + 1
        }.toIntArray()

    private fun judgeLetterIds(arabicWord: String): IntArray =
        arabicWord.mapNotNull { ch ->
            val folded = when (ch) {
                'أ', 'إ', 'آ', 'ٱ', 'ٲ', 'ٳ' -> 'ا'
                'ى', 'ئ', 'ے', 'ی' -> 'ي'
                'ؤ' -> 'و'
                'ة' -> 'ه'
                'ک' -> 'ك'
                else -> ch
            }
            val idx = judgeAlphabet.indexOf(folded)
            if (idx >= 0) idx + 1 else null
        }.toIntArray()

    private fun encodeF32Le(values: FloatArray): ByteArray {
        val out = ByteArray(values.size * 4)
        ByteBuffer.wrap(out).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer().put(values)
        return out
    }

    private fun silencePcmLe(ms: Int): ByteArray =
        packPcm16Le(ShortArray((TilawaTensorSpec.SAMPLE_RATE * ms) / 1_000))

    private fun speechPcmLe(ms: Int): ByteArray {
        val n = (TilawaTensorSpec.SAMPLE_RATE * ms) / 1_000
        val samples = ShortArray(n) { i ->
            val t = i.toDouble() / TilawaTensorSpec.SAMPLE_RATE.toDouble()
            val v = 0.25 * sin(2.0 * PI * 240.0 * t) + 0.10 * sin(2.0 * PI * 720.0 * t)
            (v * 32_767.0).toInt().toShort()
        }
        return packPcm16Le(samples)
    }

    private fun tilawaLogitsLeFor(tokens: List<Int>): Pair<ByteArray, Int> {
        val seq = ArrayList<Int>(tokens.size * 3 + 4)
        seq.add(0)
        seq.add(0)
        for (t in tokens) {
            seq.add(t)
            seq.add(t)
            seq.add(0)
        }
        seq.add(0)
        seq.add(0)
        val vocab = TilawaTensorSpec.TILAWA_VOCAB_SIZE
        val flat = FloatArray(seq.size * vocab) { -12.0f }
        for (f in seq.indices) {
            flat[f * vocab + seq[f]] = -0.02f
        }
        return encodeF32Le(flat) to seq.size
    }

    private fun judgeLogitsLeFor(tokens: List<Int>): Pair<ByteArray, Int> {
        val seq = ArrayList<Int>(tokens.size * 3 + 6)
        repeat(3) { seq.add(0) }
        for (t in tokens) {
            seq.add(t)
            seq.add(t)
            seq.add(0)
        }
        repeat(3) { seq.add(0) }
        val vocab = TilawaTensorSpec.JUDGE_VOCAB_SIZE
        val flat = FloatArray(seq.size * vocab) { -12.0f }
        for (f in seq.indices) {
            flat[f * vocab + seq[f]] = -0.01f
        }
        return encodeF32Le(flat) to seq.size
    }

    @Test
    fun failClosedBeforeReferenceLoadAndRejectsMisalignedPackedLeArrays() {
        val adapter = UniFfiHifzEngineAdapter()
        assertFalse(adapter.isLoaded)
        assertEquals(0L, adapter.referenceResidentBytes())
        assertThrows(IllegalStateException::class.java) {
            adapter.startFollowSessionV1(fatiha1And2Words, hideText = false, enableSecondLook = false)
        }

        assertTrue(adapter.loadReferenceBytes(refMiniJson.toByteArray(Charsets.UTF_8)))
        assertTrue(adapter.isLoaded)
        assertTrue(adapter.referenceResidentBytes() > 0L)

        // Odd PCM byte count and misaligned float logits must fail cleanly with IllegalArgumentException.
        assertThrows(IllegalArgumentException::class.java) {
            adapter.feedPcmChunkLe(byteArrayOf(1, 2, 3))
        }
        assertThrows(IllegalArgumentException::class.java) {
            adapter.feedCtcLogitsLe(byteArrayOf(1, 2, 3), frames = 1, vocab = 38)
        }
        assertThrows(IllegalArgumentException::class.java) {
            adapter.feedCtcLogitsLe(ByteArray(16), frames = 1, vocab = 38)
        }
        adapter.close()
        assertFalse(adapter.isLoaded)
    }

    @Test
    fun liveHostJniPackedLeTwoPassSecondLookDrainTailAndHideTextRoundTrip() {
        val refFile = File(tempFolder.newFolder("ref_dir"), "ref-mini.json").apply {
            writeText(refMiniJson, Charsets.UTF_8)
        }

        UniFfiHifzEngineAdapter().use { adapter ->
            assertTrue(adapter.loadReference(refFile.absolutePath))
            assertTrue(adapter.referenceResidentBytes() > 0L)

            val altSlots = adapter.loadSecondLookAlternativesJson(
                """{"letters":"الرحيم","lists":"0","ayat":[",,1,"]}""",
            )
            assertEquals(4, altSlots)
            adapter.loadFollowerConstantsJson(
                """{"secondJudge":{"pass2PerLetter":-6.0,"cancelInnerGap":-3.34,"leastLetters":3}}""",
                """{"license":"NPL-1.2"}""",
            )

            // 1. Start Follow-Along v1 with single-boolean hideText=false & secondLook=true.
            val initial = adapter.startFollowSessionV1(
                passageWords = fatiha1And2Words,
                hideText = false,
                enableSecondLook = true,
                checkMistakes = true,
            )
            assertEquals(8, initial.size)
            assertTrue(initial.all { it.visibility == HifzWordVisibility.VISIBLE })
            assertTrue(adapter.isCheckMistakes())

            // Single-boolean setHideText(true) -> false round-trip
            val hiddenWords = adapter.setHideText(true)
            assertTrue(hiddenWords.any { it.visibility == HifzWordVisibility.HIDDEN })
            val visibleAgain = adapter.setHideText(false)
            assertTrue(visibleAgain.all { it.visibility == HifzWordVisibility.VISIBLE })

            // 2. Push packed-LE PCM silence + 3s voiced speech, enough for word 2 and the hold after it, -> verify exact packed-LE fbank dimensions.
            adapter.feedPcmChunkLeAt(silencePcmLe(400), nowMs = 400L)
            val pcmStep = adapter.feedPcmChunkLeAt(speechPcmLe(3_000), nowMs = 3_400L)
            assertTrue("Expected >= 2 Tilawa windows from 3s PCM", pcmStep.windowCount >= 2)
            assertEquals(
                pcmStep.windowCount * TilawaTensorSpec.TILAWA_WINDOW_BYTES,
                pcmStep.fbankWindowsF32Le.size,
            )

            // 3. Drain trailing padded tail windows & verify idempotency.
            adapter.feedPcmChunkLeAt(speechPcmLe(360), nowMs = 3_760L)
            val tail = adapter.drainTailWindows()
            assertTrue("Expected >= 1 tail window", tail.windowCount >= 1)
            assertEquals(
                tail.windowCount * TilawaTensorSpec.TILAWA_WINDOW_BYTES,
                tail.fbankWindowsF32Le.size,
            )
            val tailIdempotent = adapter.drainTailWindows()
            assertEquals(0, tailIdempotent.windowCount)

            // 4. Substitute word 2 (`ٱلرَّحْمَـٰنِ`) with word 4 (`ٱلْحَمْدُ`) -> triggers Pass-1 judge!
            val wrongTokens = ArrayList<Int>()
            for (wordIdx in intArrayOf(0, 1, 4, 3, 4, 5, 6, 7)) {
                for (tok in compactTokenIds(fatihaPrimaryPhonemes[wordIdx])) {
                    wrongTokens.add(tok)
                }
            }
            val (logitsLe, _) = tilawaLogitsLeFor(wrongTokens)
            val chunkBytes = TilawaTensorSpec.TILAWA_VOCAB_SIZE * 8 * TilawaTensorSpec.FLOAT_BYTES
            var pass1Req: HifzJudgeRequestLe? = null
            var offset = 0
            var clock = 3_900L
            while (offset < logitsLe.size) {
                val end = minOf(offset + chunkBytes, logitsLe.size)
                val slice = logitsLe.copyOfRange(offset, end)
                val sliceFrames = slice.size / (TilawaTensorSpec.TILAWA_VOCAB_SIZE * TilawaTensorSpec.FLOAT_BYTES)
                val diff = adapter.feedCtcLogitsLeAt(slice, sliceFrames, TilawaTensorSpec.TILAWA_VOCAB_SIZE, clock)
                diff.judgeRequests.firstOrNull { it.wordIndex == 2 }?.let { pass1Req = it }
                offset = end
                clock += 200L
            }

            val req1 = requireNotNull(pass1Req) { "Live Rust FfiHifzEngine must emit Pass-1 judge request for word 2" }
            assertEquals(HifzJudgePass.FIRST_PASS, req1.pass)
            assertEquals(HifzRecitationController.JUDGE_TIMEOUT_MS, req1.timeoutMs)
            assertTrue(req1.fbankFrames >= 16)
            assertEquals(TilawaTensorSpec.judgeFeatureBytes(req1.fbankFrames), req1.fbankF32Le.size)

            // 5. Submit Pass-1 logits with ONE perturbed inner letter on word 2 -> MUST request Pass-2 PaddedWord!
            val judgeWordSep = 30
            val pass1Tokens = ArrayList<Int>()
            for (w in 0 until 4) {
                if (w > 0) pass1Tokens.add(judgeWordSep)
                val letters = judgeLetterIds(fatiha1And2Words[w].arabicText)
                if (w == 2 && letters.size >= 4) {
                    val perturbed = letters.copyOf()
                    perturbed[2] = if (perturbed[2] == 2) 3 else 2
                    for (l in perturbed) pass1Tokens.add(l)
                } else {
                    for (l in letters) pass1Tokens.add(l)
                }
            }
            val (p1Le, p1Frames) = judgeLogitsLeFor(pass1Tokens)
            val step1 = adapter.submitJudgeLogitsStepForCheckLe(
                wordIndex = req1.wordIndex,
                checkId = req1.checkId,
                isAdded = req1.isAdded,
                logProbsF32Le = p1Le,
                frames = p1Frames,
                nowMs = clock + 100L,
            )
            val req2 = requireNotNull(step1.paddedRequest) {
                "Pass-1 with slightly perturbed inner letter must emit Pass-2 PaddedWord request"
            }
            assertEquals(HifzJudgePass.PADDED_WORD, req2.pass)
            assertEquals(2, req2.wordIndex)
            assertTrue(req2.fbankFrames >= 16)
            assertEquals(TilawaTensorSpec.judgeFeatureBytes(req2.fbankFrames), req2.fbankF32Le.size)

            // 6. Submit clean Pass-2 padded logits saying exact word 2 -> cancels false positive!
            val pass2Tokens = ArrayList<Int>()
            pass2Tokens.add(judgeWordSep)
            for (l in judgeLetterIds(fatiha1And2Words[2].arabicText)) pass2Tokens.add(l)
            pass2Tokens.add(judgeWordSep)
            val (p2Le, p2Frames) = judgeLogitsLeFor(pass2Tokens)
            val diff2 = adapter.submitPaddedJudgeLogitsForCheckLe(
                wordIndex = req2.wordIndex,
                checkId = req2.checkId,
                logProbsF32Le = p2Le,
                frames = p2Frames,
            )
            assertEquals(0, diff2.summary.wrong)
            val stats = adapter.judgeStats()
            assertTrue(stats.firstPasses >= 1)
            assertTrue(stats.paddedLooks >= 1)
            assertTrue(stats.cancelled >= 1)
            assertEquals(0, stats.pendingCount)

            // 7. Live top-level Rust `hifzMarkAtChar` + interruption/hold/watchdog + page turn + finishSessionLe.
            val hit = adapter.markAtChar(
                spans = listOf(HifzLineWordCharSpan(0, 6, 1, 1, 1)),
                charIndex = 2,
                marks = listOf(HifzWordMark(1, 1, 0, 4, HifzWordMarkKind.WRONG, HifzWordMarkStatus.MISTAKE, 100L)),
            )
            assertNotNull(hit)
            assertEquals(HifzWordMarkKind.WRONG, hit?.kind)

            adapter.setCurrentMushafPage(1)
            assertNull(adapter.checkAutoPageTurn(MushafScript.MADANI_1421))
            assertTrue(adapter.holdSession())
            assertEquals(HifzLifecycleState.HELD, adapter.sessionLifecycleState())
            assertTrue(adapter.releaseSession(clock + 300L))
            assertTrue(adapter.onInterruptionBegan(clock + 400L))
            assertNull(adapter.onInterruptionEnded(clock + 500L, micResumed = true))
            assertNull(adapter.checkWatchdog(clock + 600L))

            val finalDiff = adapter.finishSessionLe()
            assertEquals(8, finalDiff.summary.totalWords)
        }
    }

    // @ai-start
    @Test
    fun aTakeOnTheRealEngineFindsAReaderWhoIsNotOnTheOpenPage() = runTest {
        val dir = tempFolder.newFolder("free_follow")
        File(dir, "ref-v3.json").writeText(refMiniJson, Charsets.UTF_8)
        val model = File(dir, "tilawa.onnx").apply { writeBytes(byteArrayOf(1)) }
        val judge = File(dir, "judge.onnx").apply { writeBytes(byteArrayOf(1)) }
        val baqarah2 = listOf("ذAلiكa", "لكiتAبu", "لA", "رaيبa", "فIهi", "هuدa", "لiلمuتaقIن")
        val (logits, frames) = tilawaLogitsLeFor(baqarah2.flatMap { compactTokenIds(it).toList() })
        val dispatcher = StandardTestDispatcher(testScheduler)
        val log = HifzRecitationControllerTestBase.FakeRecitationLogSink()
        val controller = HifzRecitationController(
            audioCapture = HifzRecitationControllerTestBase.FakeCapture(),
            engine = UniFfiHifzEngineAdapter(),
            inference = HifzRecitationControllerTestBase.FakeInference(TilawaLogitsLe(logits, frames)),
            assetPathsProvider = {
                TilawaAssetPaths(File(dir, "ref-v3.json").path, model.path, judge.path)
            },
            recitationLog = log,
            isRecitationAvailable = { true },
            computeDispatcher = dispatcher,
            judgeDispatcher = dispatcher,
            monotonicNowMs = { 1L + testScheduler.currentTime },
        )
        try {
            controller.setOpenPage(1, fatiha1And2Words, MushafScript.MADANI_1421)
            controller.setHideText(true)
            assertTrue(controller.startRecitation())
            runCurrent()
            assertEquals(HifzRecitationPhase.LISTENING, controller.uiState.value.phase)
            assertFalse(controller.uiState.value.isLocked)

            // A peek while searching shows the page's first word and does not decide the reader's place.
            controller.peekNextWord()
            assertEquals(HifzRevealedThrough(1, 1, 1), controller.uiState.value.revealedThrough)
            assertFalse(controller.uiState.value.isLocked)

            controller.processPcmFrameLeForTest(silencePcmLe(400))
            controller.processPcmFrameLeForTest(speechPcmLe(1_500))
            controller.stopRecitationAndAwait()
            val state = controller.uiState.value
            assertEquals(2 to 2, state.words.first().surah to state.words.first().ayah)
            assertEquals(listOf(HifzVerseRef(2, 2)), state.recitedAyat)
            assertTrue("nothing was left out: ${state.activeMarks}", state.activeMarks.isEmpty())
            assertEquals(List(7) { 2 }, log.loggedTakes.single().words.map { it.surah.toInt() })

            // Another kind of session replaces the take in the engine; its marks can still be answered.
            controller.startWhichAyah()
            runCurrent()
            controller.stopWhichAyahAndAwait()
            controller.dismissMistake(-1, 2, 2, 3, HifzWordMarkKind.WRONG)
        } finally {
            controller.close()
        }
    }

    @Test
    fun takesAndDismissalsReachTheLogOnThePhone() {
        val root = tempFolder.newFolder("log")
        BayaanEngine.openFast(
            assetsDir = root.absolutePath,
            userDbPath = File(root, "bayaan_user.db").absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        ).use { rust ->
            val sink = RecitationLogEngineSink { rust }
            val word = RecitationWordResult(
                takeId = "follow-1",
                surah = 2u,
                ayah = 5u,
                word = 3u,
                result = RecitationWordResultKind.MISTAKE,
                kind = RecitationMistakeKind.WRONG,
                hidden = true,
                atMs = 1_000L,
                added = false,
            )
            assertTrue(
                sink.logRecitationTakeV4(
                    RecitationTakeRecord(
                        id = "follow-1",
                        purpose = RecitationPurpose.FOLLOW,
                        startedAtMs = 0L,
                        endedAtMs = 2_000L,
                        hidden = true,
                        stopReason = "user",
                        expectedJson = null,
                        ayat = listOf(RecitationTakeAyah(2u, 5u, null)),
                        flags = emptyList(),
                        peeks = emptyList(),
                        stalls = emptyList(),
                        words = listOf(word),
                    ),
                ),
            )
            assertEquals("follow-1", rust.listRecitationTakes(10u, 0u).single().id)
            assertTrue(sink.dismissRecitationWord("follow-1", 2, 5, 3, added = false))
            assertEquals(RecitationWordResultKind.DISMISSED, rust.getWordResults(2u, 5u).single().result)

            sink.dismissRecitationFlag(RecitationShownFlag("skippedAyah:2:6:0", "skippedAyah", 2u, 6u, 0u, null))
            assertEquals(listOf("skippedAyah:2:6:0"), sink.listDismissedRecitationFlags())
        }
    }

    @Test
    fun theDownloadCountsAllFilesAndEndsWithTheLastOrTheFirstFailure() {
        fun task(state: DownloadState, done: Long, total: Long?) = DownloadTaskProjection(
            taskId = "t",
            kind = DownloadKind.TILAWA_MODEL,
            state = state,
            bytesDone = done,
            bytesTotal = total,
            attempt = 0,
            retryAfterMs = null,
            errorCode = null,
            errorMessage = null,
            finalPath = "",
            updatedAtMs = 0L,
        )
        val complete = task(DownloadState.COMPLETED, 30L, 30L)
        assertEquals(
            RecitationDownloadState.Downloading(0.5f),
            downloadStateOf(listOf(complete, task(DownloadState.DOWNLOADING, 20L, 70L))),
        )
        assertEquals(RecitationDownloadState.Ready, downloadStateOf(listOf(complete, complete)))
        assertEquals(
            RecitationDownloadState.Failed(), // @ai
            downloadStateOf(listOf(complete, task(DownloadState.FAILED, 20L, 70L))),
        )
    }
    // @ai-end

    @Test
    fun liveHostJniIdentifyAndPracticePackedLeRoundTrip() {
        UniFfiHifzEngineAdapter().use { adapter ->
            assertTrue(adapter.loadReferenceBytes(refMiniJson.toByteArray(Charsets.UTF_8)))

            // 1. Whole-Quran "Which Ayah?" Identify via packed-LE PCM + CTC logits
            adapter.startIdentifySession(IdentifyConfig(timeoutMs = 20_000L))
            adapter.identifyFeedPcmChunkLe(silencePcmLe(400))
            val idPcm = adapter.identifyFeedPcmChunkLe(speechPcmLe(1_200))
            assertTrue("Expected >= 1 Identify fbank window after VAD calibration", idPcm.windowCount >= 1)
            assertEquals(idPcm.windowCount * TilawaTensorSpec.TILAWA_WINDOW_BYTES, idPcm.fbankWindowsF32Le.size)
            val idTail = adapter.identifyDrainTailWindows()
            assertEquals(idTail.windowCount * TilawaTensorSpec.TILAWA_WINDOW_BYTES, idTail.fbankWindowsF32Le.size)

            val ikhlasTokens = ArrayList<Int>()
            for (p in listOf("قuل", "هuوa", "لAهu", "ءaحaد", "ءaلAهu", "صaمaد")) {
                for (tok in compactTokenIds(p)) ikhlasTokens.add(tok)
            }
            val (idLogits, idFrames) = tilawaLogitsLeFor(ikhlasTokens)
            val idUpdate = adapter.identifyFeedCtcLogitsLe(idLogits, idFrames, TilawaTensorSpec.TILAWA_VOCAB_SIZE)
            assertTrue(
                "Identify update must report Listening or Found",
                idUpdate.status == IdentifyStatus.FOUND || idUpdate.status == IdentifyStatus.LISTENING,
            )
            val idSummary = adapter.finishIdentifySession()
            assertEquals(TilawaEngineVersion.V1, idSummary.engineVersion)

            // 2. Targeted Practice + retry attempt counter via packed-LE PCM + CTC logits
            val initialPractice = adapter.startPracticeSession(
                target = PracticeTarget(
                    fromSurah = 1,
                    fromAyah = 1,
                    toSurah = 1,
                    toAyah = 1,
                    mode = PracticeMode.CORRECTION,
                ),
                passageWords = fatiha1And2Words.take(4),
            )
            assertEquals(4, initialPractice.size)
            assertEquals(1, adapter.practiceAttempt())

            adapter.practiceFeedPcmChunkLe(silencePcmLe(400))
            val pPcm = adapter.practiceFeedPcmChunkLe(speechPcmLe(1_200))
            assertTrue("Expected >= 1 Practice fbank window after VAD calibration", pPcm.windowCount >= 1)
            assertEquals(pPcm.windowCount * TilawaTensorSpec.TILAWA_WINDOW_BYTES, pPcm.fbankWindowsF32Le.size)
            val pTail = adapter.practiceDrainTailWindows()
            assertEquals(pTail.windowCount * TilawaTensorSpec.TILAWA_WINDOW_BYTES, pTail.fbankWindowsF32Le.size)

            val fatiha1Tokens = ArrayList<Int>()
            for (w in 0 until 4) {
                for (tok in compactTokenIds(fatihaPrimaryPhonemes[w])) fatiha1Tokens.add(tok)
            }
            val (pLogits, pFrames) = tilawaLogitsLeFor(fatiha1Tokens)
            val pUpdate = adapter.practiceFeedCtcLogitsLe(pLogits, pFrames, TilawaTensorSpec.TILAWA_VOCAB_SIZE)
            assertEquals(1, pUpdate.attempt)

            val retryWords = adapter.practiceRetryAttempt()
            assertEquals(4, retryWords.size)
            assertEquals(2, adapter.practiceAttempt())

            val pSummary = adapter.finishPracticeSession()
            assertEquals(2, pSummary.attempt)
            assertEquals(TilawaEngineVersion.V1, pSummary.engineVersion)
        }
    }

    // @ai-start
    @Test
    fun aSilentPracticeTakeIsToldToStopWithTheAudio() {
        UniFfiHifzEngineAdapter().use { adapter ->
            assertTrue(adapter.loadReferenceBytes(refMiniJson.toByteArray(Charsets.UTF_8)))
            adapter.startPracticeSession(
                target = PracticeTarget(fromSurah = 1, fromAyah = 1, toSurah = 1, toAyah = 1, timeoutMs = 2_000L),
                passageWords = fatiha1And2Words.take(4),
            )
            assertNull(adapter.practiceFeedPcmChunkLe(silencePcmLe(1_000)).shouldStopReason)
            adapter.practiceFeedPcmChunkLe(silencePcmLe(1_000))
            val late = adapter.practiceFeedPcmChunkLe(silencePcmLe(1_000))
            assertEquals(PracticeStopReason.NOT_FOUND, late.shouldStopReason)
        }
    }
    // @ai-end

    @Test
    fun rustTilawaAssetManifestProjectsCleanlyIntoTilawaAssetPathsWithoutHardcodedUrls() {
        val tempRoot = tempFolder.newFolder("manifest_proj")
        val assetsDir = File(tempRoot, "assets").apply { mkdirs() }
        val docsDir = File(tempRoot, "docs").apply { mkdirs() }
        val userDb = File(docsDir, "bayaan_user.db")

        val engine = BayaanEngine.openFast(
            assetsDir = assetsDir.absolutePath,
            userDbPath = userDb.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        try {
            val manifest = engine.tilawaAssetManifest(docsDir.absolutePath)
            assertTrue(manifest.v1Model.url.startsWith("https://"))
            assertTrue(manifest.v1Reference.url.startsWith("https://"))
            assertTrue(manifest.secondLookModel.url.startsWith("https://"))
            assertEquals("data/secondLook/alternatives.json", manifest.bundledAlternativesRelpath)
            assertEquals("data/v1/constants.json", manifest.bundledV1ConstantsRelpath)
            assertEquals("data/followerConstants.npl.json", manifest.bundledFollowerConstantsRelpath)

            val paths = TilawaAssetPaths.fromManifest(manifest, bundledAssetsDir = assetsDir)
            assertEquals(manifest.v1Reference.finalPath, paths.referencePath)
            assertEquals(manifest.v1Model.finalPath, paths.tilawaModelPath)
            assertEquals(manifest.secondLookModel.finalPath, paths.secondLookModelPath)
            assertFalse(paths.isCoreReady())
            assertFalse(paths.isJudgeReady())
        } finally {
            engine.close()
        }
    }

    @Test
    fun zeroReflectionDualLockAndIdleUnloadTimerBehaviorVerified() {
        // 1. Budget-phone ONNX config invariants
        val over = OnnxInferenceConfig(tilawaThreads = 8, judgeThreads = 4)
        assertEquals(2, over.safeTilawaThreads)
        assertEquals(1, over.safeJudgeThreads)
        assertFalse(over.enableCpuMemArena)
        assertFalse(over.enableMemPattern)
        assertEquals(TilawaTensorSpec.DEFAULT_IDLE_UNLOAD_MS, over.idleUnloadMs)

        val under = OnnxInferenceConfig(tilawaThreads = 0, judgeThreads = -1)
        assertEquals(1, under.safeTilawaThreads)
        assertEquals(1, under.safeJudgeThreads)

        // 2. Zero ReflectiveOnnx* classes exist on the classpath
        val reflectiveClassPresent = runCatching {
            javaClass.classLoader?.loadClass("com.bayaan.nativeapp.hifz.ReflectiveOnnxInferenceBackend")
        }.getOrNull() != null
        assertFalse("Zero reflection backend must exist on classpath", reflectiveClassPresent)

        // 3. Generation-guarded idle unload timer: rescheduling cancels prior generation; firing triggers unload once.
        val unloadCount = AtomicInteger(0)
        val firedLatch = CountDownLatch(1)
        val timer = RecitationIdleUnloadTimer(
            onUnload = {
                unloadCount.incrementAndGet()
                firedLatch.countDown()
            },
        )
        try {
            timer.schedule(25L)
            assertTrue(timer.hasScheduled())
            // Reschedule immediately to supersede generation 1 before it fires
            timer.schedule(45L)
            assertTrue(timer.hasScheduled())
            assertTrue("Idle unload timer must fire", firedLatch.await(2L, TimeUnit.SECONDS))
            Thread.sleep(60L)
            assertEquals("Superseded generation must never double-fire", 1, unloadCount.get())
            assertFalse(timer.hasScheduled())

            // Cancel before fire prevents second unload
            timer.schedule(50L)
            assertTrue(timer.hasScheduled())
            timer.cancel()
            assertFalse(timer.hasScheduled())
            Thread.sleep(80L)
            assertEquals(1, unloadCount.get())
        } finally {
            timer.close()
        }

        // 4. PlatformRecitationInferenceFactory backend handles scheduleIdleUnload / handleMemoryPressure / close cleanly.
        val backend = PlatformRecitationInferenceFactory.create(idleUnloadMs = 30L)
        try {
            assertEquals(BuildConfig.ENABLE_ANDROID_RECITATION, PlatformRecitationInferenceFactory.IS_OPT_IN_COMPILED)
            assertFalse(backend.loadTilawa("/nonexistent/tilawa.onnx"))
            assertFalse(backend.loadJudge("/nonexistent/judge.onnx"))
            backend.scheduleIdleUnload(25L)
            backend.handleMemoryPressure()
            assertFalse(backend.isTilawaLoaded)
            assertFalse(backend.isJudgeLoaded)
        } finally {
            backend.close()
        }

        // 5. RecitationIdleUnloadTimer invokes onUnload strictly OUTSIDE its internal lock:
        //    re-scheduling & cancelling the timer from inside onUnload must never deadlock.
        val reentrantScheduled = AtomicBoolean(false)
        val reentrantCompleted = CountDownLatch(1)
        lateinit var reentrantTimer: RecitationIdleUnloadTimer
        reentrantTimer = RecitationIdleUnloadTimer(
            onUnload = {
                reentrantTimer.schedule(5_000L)
                reentrantScheduled.set(reentrantTimer.hasScheduled())
                reentrantTimer.cancel()
                reentrantCompleted.countDown()
            },
        )
        try {
            reentrantTimer.schedule(20L)
            assertTrue(
                "RecitationIdleUnloadTimer must invoke onUnload strictly outside its lock without deadlocking",
                reentrantCompleted.await(2L, TimeUnit.SECONDS),
            )
            assertTrue("Re-entrant schedule inside onUnload must succeed", reentrantScheduled.get())
            assertFalse("Re-entrant cancel inside onUnload must leave timer disarmed", reentrantTimer.hasScheduled())
        } finally {
            reentrantTimer.close()
        }
    }
}
