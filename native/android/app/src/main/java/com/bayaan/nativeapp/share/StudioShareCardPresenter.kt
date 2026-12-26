package com.bayaan.nativeapp.share

import android.content.Context
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiTranslationParam
import com.bayaan.nativeapp.core.ShareCardPresentationRequest
import com.bayaan.nativeapp.core.ShareCardPresenter
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Production A7B [ShareCardPresenter] fulfilling the A2 (`VerseActionsSheet`) -> A7B decoupling seam.
 *
 * - Formats plain-text verse messages strictly through Rust `shareFormatAsTextMessage` &
 *   `shareFormatCitation` (zero Kotlin citation/URL duplication).
 * - When an interactive Compose host is attached (via [onOpenStudio] or [pendingRequest]),
 *   opens the interactive `ShareCardSheet` Studio.
 * - When invoked without an interactive UI host, renders a `1080px` PNG off the main thread via
 *   [ShareCardRenderer] + real bundled fonts and hands it to [ShareCardExporter.shareStudioImage]
 *   (falling back cleanly to [ShareCardExporter.shareText] if rendering fails).
 */
class StudioShareCardPresenter(
    context: Context,
    private val planner: ShareCardPlanning = RustShareCardBridge,
    private val renderer: ShareCardRenderer = ShareCardRenderer(planner),
    private val exporter: ShareCardExporter = ShareCardExporter(context),
    private val engineProvider: () -> BayaanEngine? = { null },
    private val isDarkModeProvider: (ShareCardPresentationRequest) -> Boolean = { req ->
        isDarkReadingTheme(req.readingThemeId, planner)
    },
    private val watermarkTextProvider: (() -> String)? = null,
    private val onOpenStudio: ((ShareCardPresentationRequest) -> Unit)? = null,
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate),
    private val renderDispatcher: CoroutineDispatcher = Dispatchers.Default,
) : ShareCardPresenter {

    private val appContext: Context = context.applicationContext ?: context

    private val _pendingRequest = MutableStateFlow<ShareCardPresentationRequest?>(null)
    val pendingRequest: StateFlow<ShareCardPresentationRequest?> = _pendingRequest.asStateFlow()

    @Volatile
    private var attachedHostCallback: ((ShareCardPresentationRequest) -> Unit)? = null

    internal fun resolveEngine(): BayaanEngine? = runCatching { engineProvider() }.getOrNull()

    internal fun resolveActiveScript(): MushafScript? = runCatching {
        resolveEngine()?.getAppSettings()?.mushafScript?.toAppScript()
    }.getOrNull()

    internal fun resolveWatermarkText(engine: BayaanEngine? = resolveEngine()): String {
        watermarkTextProvider?.let { provider ->
            val custom = runCatching { provider() }.getOrNull()?.takeIf { it.isNotBlank() }
            if (custom != null) return custom
        }
        val translated = runCatching {
            engine?.translateWith(
                "reader:shareCard.madeWith",
                listOf(FfiTranslationParam(key = "appName", value = "Bayaan")),
            )
        }.getOrNull()?.takeIf { it.isNotBlank() && it != "reader:shareCard.madeWith" && !it.contains("{{") }
        return translated ?: "made with Bayaan"
    }

    /** Attaches an interactive Compose UI host (e.g. `ShareCardStudioHost` or `MainActivity` nav action). */
    fun attachStudioHost(callback: ((ShareCardPresentationRequest) -> Unit)?) {
        attachedHostCallback = callback
    }

    /** Dismisses any currently hosted [pendingRequest]. */
    fun dismissPendingRequest() {
        _pendingRequest.value = null
    }

    override fun formattedShareText(request: ShareCardPresentationRequest): String {
        val engine = resolveEngine()
        val rewayahSlug = if (request.rewayah == RewayahId.HAFS) null else request.rewayah.canonicalSlug
        val rewayahLabel = if (request.rewayah == RewayahId.HAFS) {
            null
        } else {
            val key = "content:rewayah.short.${request.rewayah.canonicalSlug}"
            runCatching { engine?.translate(key) }
                .getOrNull()
                ?.takeIf { it.isNotBlank() && it != key }
                ?: request.rewayah.shortLabel
        }
        val (_, hydratedInput) = StudioShareCardInput.hydrateOffMain(
            content = request.toShareCardContent(),
            rewayah = request.rewayah,
            rewayahShortLabel = rewayahLabel,
            includeBasmallah = false,
            engine = engine,
            planner = planner,
        )
        if (hydratedInput.verses.isEmpty()) return ""
        return planner.formatAsTextMessage(
            verseTexts = listOf(RewayahVerseText.joinVerseTexts(hydratedInput.verses.map { it.text })),
            translation = request.translationText?.trim()?.takeIf { it.isNotEmpty() },
            verseRef = hydratedInput.verseRefText,
            rewayahSlug = rewayahSlug,
            rewayahShortLabel = rewayahLabel,
        )
    }

    override fun presentShare(request: ShareCardPresentationRequest) {
        val interactiveHandler = onOpenStudio ?: attachedHostCallback
        if (interactiveHandler != null) {
            _pendingRequest.value = request
            interactiveHandler(request)
            return
        }

        // Headless fallback when no Compose studio sheet is hosted: render crisp 1080px PNG off-main.
        scope.launch {
            val (studioInput, bitmap) = withContext(renderDispatcher) {
                val engine = resolveEngine()
                val script = runCatching { engine?.getAppSettings()?.mushafScript?.toAppScript() }.getOrNull()
                val isDark = runCatching { isDarkModeProvider(request) }.getOrDefault(false)
                val watermark = resolveWatermarkText(engine)
                val rewayahLabel = if (request.rewayah == RewayahId.HAFS) {
                    null
                } else {
                    val key = "content:rewayah.short.${request.rewayah.canonicalSlug}"
                    runCatching { engine?.translate(key) }
                        .getOrNull()
                        ?.takeIf { it.isNotBlank() && it != key }
                        ?: request.rewayah.shortLabel
                }
                val (_, hydratedInput) = StudioShareCardInput.hydrateOffMain(
                    content = request.toShareCardContent(),
                    rewayah = request.rewayah,
                    rewayahShortLabel = rewayahLabel,
                    includeBasmallah = false,
                    engine = engine,
                    planner = planner,
                )
                val typefaces = ShareCardTypefaces.load(
                    context = appContext,
                    rewayah = request.rewayah,
                    script = script,
                    engine = engine,
                    planner = planner,
                )
                val bmp = renderer.renderStudio(
                    input = hydratedInput,
                    options = StudioShareCardOptions(
                        canvasWidthPx = ShareCardMetrics.STUDIO_EXPORT_WIDTH_PX,
                        isDarkMode = isDark,
                        showBasmallah = false,
                        showWatermark = true,
                        watermarkText = watermark,
                        typefaces = typefaces,
                        engine = engine,
                        script = script,
                    ),
                )
                hydratedInput to bmp
            }

            // Nothing to share: the rewayah has no numbered verse here.
            if (studioInput.verses.isEmpty()) return@launch
            if (bitmap != null) {
                try {
                    val result = exporter.shareStudioImage(
                        bitmap = bitmap,
                        chooserTitle = studioInput.verseRefText,
                    )
                    if (result is ShareLaunchResult.Failed) {
                        exporter.shareText(
                            message = formattedShareText(request),
                            subject = studioInput.verseRefText,
                            chooserTitle = studioInput.verseRefText,
                        )
                    }
                } finally {
                    bitmap.recycle()
                }
            } else {
                exporter.shareText(
                    message = formattedShareText(request),
                    subject = studioInput.verseRefText,
                    chooserTitle = studioInput.verseRefText,
                )
            }
        }
    }

    companion object {
        private fun isDarkReadingTheme(
            readingThemeId: String,
            planner: ShareCardPlanning,
        ): Boolean = runCatching {
            planner.resolveTheme(ShareCardTheme.Reading(readingThemeId)).palette.mode == ShareThemeMode.DARK
        }.getOrElse {
            readingThemeId.startsWith("dark", ignoreCase = true) ||
                readingThemeId.equals("oled", ignoreCase = true) ||
                readingThemeId.equals("midnight", ignoreCase = true)
        }
    }
}

/** Converts an A2 [ShareCardPresentationRequest] into a [ShareCardContent]. */
fun ShareCardPresentationRequest.toShareCardContent(): ShareCardContent = ShareCardContent(
    surahNumber = surahNumber,
    surahName = surahName,
    ayahStart = ayahStart,
    ayahEnd = effectiveAyahEnd,
    arabicText = arabicText,
    translations = translationText?.trim()?.takeIf { it.isNotEmpty() }?.let {
        listOf(ShareTranslation(text = it))
    }.orEmpty(),
)

/** Converts an A2 [ShareCardPresentationRequest] into a [StudioShareCardInput] using Rust citation rules. */
fun ShareCardPresentationRequest.toStudioShareCardInput(
    planner: ShareCardPlanning = RustShareCardBridge,
): StudioShareCardInput = StudioShareCardInput.fromContent(
    content = toShareCardContent(),
    rewayah = rewayah,
    rewayahShortLabel = if (rewayah == RewayahId.HAFS) null else rewayah.shortLabel,
    planner = planner,
)
