package com.bayaan.nativeapp.hifz

/**
 * Compile-time factory compiled into default Android builds (`bayaanEnableAndroidRecitation=false`).
 *
 * Keeps default production Release & Debug APKs/AABs 100% free of `ai.onnxruntime` imports,
 * `libonnxruntime.so` native bloat, and Java reflection.
 */
object PlatformRecitationInferenceFactory {
    /** `false` in default builds where `onnxruntime-android` is excluded from the classpath. */
    const val IS_OPT_IN_COMPILED: Boolean = false

    fun create(
        config: OnnxInferenceConfig = OnnxInferenceConfig(),
    ): RecitationInferenceBackend = DisabledRecitationInferenceBackend

    fun create(
        idleUnloadMs: Long,
    ): RecitationInferenceBackend = DisabledRecitationInferenceBackend
}
