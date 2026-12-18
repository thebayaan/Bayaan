package com.bayaan.nativeapp.hifz

import android.app.ActivityManager
import android.content.Context
import dev.tilawa.SessionPolicy
import dev.tilawa.Tilawa
import dev.tilawa.TilawaEvent
import dev.tilawa.TilawaOptions
import dev.tilawa.TilawaSession

/**
 * Opt-in Tilawa v5 (`dev.tilawa:tilawa-android:2.5.1`) host engine compiled ONLY when
 * `-PbayaanEnableAndroidRecitation=true`.
 *
 * Matches `tilawa.dev`, React Native, and Native iOS:
 * - Device RAM-aware tiering (`>= 5.5 GB` RAM -> `"full"` 79 MB, else `"lite"` 36 MB).
 * - `telemetry = false` always enforced (zero unexpected network telemetry).
 * - Opt-in Tashkeel (Beta) & Tajweed (Alpha) error classes passed via `SessionPolicy.Pronunciation.Only`.
 * - Direct confirmation on `next-word` (`SessionPolicy.Confirm.AfterNextWord`) with no legacy second-look delay.
 */
class TilawaV5AndroidEngine(private val context: Context) {
    private var tilawa: Tilawa? = null
    private var session: TilawaSession? = null

    val isAvailable: Boolean = true

    fun resolveTier(): TilawaV5Tier {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val info = ActivityManager.MemoryInfo()
        am?.getMemoryInfo(info)
        return TilawaV5Tier.resolve(info.totalMem)
    }

    suspend fun load(
        onProgress: ((loaded: Long, total: Long) -> Unit)? = null,
    ) {
        if (tilawa != null) return
        val tier = resolveTier()
        tilawa = Tilawa.create(
            context = context.applicationContext,
            options = TilawaOptions(
                tier = tier.wireValue,
                models = "v3",
                threads = 2,
                telemetry = false,
                onProgress = onProgress?.let { cb -> { p -> cb(p.loaded, p.total) } },
            ),
        )
    }

    suspend fun startFreeRecitation(
        checkTashkeel: Boolean,
        checkTajweed: Boolean,
    ): TilawaSession {
        val engine = tilawa ?: error("TilawaV5AndroidEngine.load() must be called before startFreeRecitation()")
        session?.dispose()
        val classes = TilawaV5Pronunciation.enabledClasses(
            tashkeel = checkTashkeel,
            tajweed = checkTajweed,
        )
        val policy = SessionPolicy(
            confirm = SessionPolicy.Confirm.AfterNextWord,
            minConfidence = 0.6,
            countSelfCorrections = false,
            pronunciation = classes?.let { SessionPolicy.Pronunciation.Only(it) },
        )
        val created = engine.startFreeRecitation(policy)
        session = created
        return created
    }

    suspend fun pushAudio(samples: FloatArray, sampleRate: Int = 16_000): List<TilawaEvent> =
        session?.pushAudio(samples, sampleRate) ?: emptyList()

    suspend fun endSession(): List<TilawaEvent> =
        session?.end() ?: emptyList()

    suspend fun dispose() {
        session?.dispose()
        session = null
        tilawa?.dispose()
        tilawa = null
    }
}
