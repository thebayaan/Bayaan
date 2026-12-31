import com.android.build.api.variant.ApplicationAndroidComponentsExtension
import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.file.RegularFileProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.CacheableTask
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.OutputFile
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction
import org.gradle.api.tasks.testing.logging.TestExceptionFormat
import org.gradle.api.tasks.testing.logging.TestLogEvent
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.io.File
import java.util.Locale

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    // Deterministic single-module snapshot testing atop Robolectric 4.16.1 Native Graphics
    // (avoids Paparazzi's ResourcesCompatVisitorFactory / layoutlib collision with Robolectric in :app).
    alias(libs.plugins.roborazzi)
}

fun resolveSetting(vararg keys: String): String? =
    keys.firstNotNullOfOrNull { key ->
        (project.findProperty(key) as? String)?.trim()?.takeIf { it.isNotEmpty() }
            ?: System.getenv(key)?.trim()?.takeIf { it.isNotEmpty() }
    }

val rawVersionCode: String? = resolveSetting("bayaanVersionCode", "BAYAAN_VERSION_CODE")
val resolvedVersionCode: Int = if (rawVersionCode == null) {
    2906
} else {
    rawVersionCode.toIntOrNull()
        ?: throw GradleException(
            "Invalid non-numeric BAYAAN_VERSION_CODE / bayaanVersionCode: '$rawVersionCode' " +
                "(must be an integer >= 2906).",
        )
}

if (resolvedVersionCode < 2906) {
    throw GradleException(
        "versionCode ($resolvedVersionCode) must be >= 2906 to upgrade cleanly over live " +
            "origin/develop Play Store builds (generate-version.js 2905).",
    )
}

val resolvedVersionName: String =
    resolveSetting("bayaanVersionName", "BAYAAN_VERSION_NAME") ?: "2.4.0"

// Android RECITATION_AVAILABLE = false in production Release (origin/develop@e7495f2e parity).
// Enable opt-in recitation builds ONLY via -PbayaanEnableAndroidRecitation=true (Stage 2b / A3).
val enableAndroidRecitation: Boolean =
    (
        project.findProperty("bayaanEnableAndroidRecitation")?.toString()?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: resolveSetting("BAYAAN_ENABLE_ANDROID_RECITATION")
    )?.lowercase(Locale.ROOT)?.toBooleanStrictOrNull() ?: false

// Opt-in Compose compiler stability reports & metrics for A12 profiling (-PbayaanComposeMetrics=true).
val enableComposeMetrics: Boolean =
    resolveSetting("bayaanComposeMetrics", "BAYAAN_COMPOSE_METRICS")
        ?.lowercase(Locale.ROOT)
        ?.toBooleanStrictOrNull()
        ?: false

// Optional telemetry secrets (empty string fallback in local/fork builds; fail-closed in Rust policy).
val postHogApiKey: String =
    resolveSetting(
        "bayaanPostHogApiKey",
        "BAYAAN_POSTHOG_API_KEY",
        "POSTHOG_API_KEY",
    ).orEmpty()
val sentryDsn: String =
    resolveSetting(
        "bayaanSentryDsn",
        "BAYAAN_SENTRY_DSN",
        "SENTRY_DSN",
    ).orEmpty()

// Ties crash reports of a minified build to its R8 mapping. The release pipeline picks a new UUID per build and
// uploads app/build/outputs/mapping/release/mapping.txt with `sentry-cli upload-proguard --uuid <the same UUID>`.
val proguardUuid: String = resolveSetting("bayaanProguardUuid", "BAYAAN_PROGUARD_UUID").orEmpty()
if (proguardUuid.isNotEmpty() && !Regex("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$").matches(proguardUuid)) {
    throw GradleException("Invalid BAYAAN_PROGUARD_UUID (expected a UUID): '$proguardUuid'")
}
if (sentryDsn.isNotEmpty() && proguardUuid.isEmpty()) {
    gradle.taskGraph.whenReady {
        if (hasTask(":app:minifyReleaseWithR8")) {
            logger.warn(
                "WARNING: this release reports crashes (Sentry DSN set) without BAYAAN_PROGUARD_UUID: " +
                    "their stack traces will be unreadable. See native/README.md.",
            )
        }
    }
}

// Optional remote catalog sync & killswitch endpoints (empty string default = strict zero-network no-op).
val bayaanApiUrl: String =
    resolveSetting(
        "bayaanApiUrl",
        "BAYAAN_API_URL",
    ).orEmpty()
val bayaanApiKey: String =
    resolveSetting(
        "bayaanApiKey",
        "BAYAAN_API_KEY",
    ).orEmpty()
val bayaanKillswitchUrl: String =
    resolveSetting(
        "bayaanKillswitchUrl",
        "BAYAAN_KILLSWITCH_URL",
    ).orEmpty()
val bayaanCatalogVersionEndpoint: String =
    resolveSetting(
        "bayaanCatalogVersionEndpoint",
        "BAYAAN_CATALOG_VERSION_ENDPOINT",
    ).orEmpty()

fun String.asJavaStringLiteral(): String =
    buildString(length + 2) {
        append('"')
        for (ch in this@asJavaStringLiteral) {
            when (ch) {
                '\\' -> append("\\\\")
                '"' -> append("\\\"")
                '\n' -> append("\\n")
                '\r' -> append("\\r")
                else -> append(ch)
            }
        }
        append('"')
    }

// Conditional HTTPS App Links domain (omitted when unset so forks never hijack app.thebayaan.com).
val associatedDomain: String? =
    resolveSetting("bayaanAssociatedDomain", "BAYAAN_ASSOCIATED_DOMAIN")
if (associatedDomain != null && !Regex("^[A-Za-z0-9.-]+$").matches(associatedDomain)) {
    throw GradleException("Invalid BAYAAN_ASSOCIATED_DOMAIN host: '$associatedDomain'")
}

// Optional debug applicationIdSuffix (empty by default so debug & Robolectric match com.bayaan.app).
val debugAppIdSuffix: String? =
    resolveSetting("bayaanDebugAppIdSuffix", "BAYAAN_DEBUG_APP_ID_SUFFIX")

// Explicit Release upload keystore configuration (fail-closed when BAYAAN_REQUIRE_RELEASE_SIGNING=true).
val releaseStoreFilePath: String? =
    resolveSetting("BAYAAN_UPLOAD_STORE_FILE", "BAYAAN_RELEASE_KEYSTORE")
val releaseStorePassword: String? =
    resolveSetting("BAYAAN_UPLOAD_STORE_PASSWORD", "BAYAAN_RELEASE_KEYSTORE_PASSWORD")
val releaseKeyAlias: String? =
    resolveSetting("BAYAAN_UPLOAD_KEY_ALIAS", "BAYAAN_RELEASE_KEY_ALIAS") ?: "upload"
val releaseKeyPassword: String? =
    resolveSetting("BAYAAN_UPLOAD_KEY_PASSWORD", "BAYAAN_RELEASE_KEY_PASSWORD")
val requireReleaseSigning: Boolean =
    resolveSetting("BAYAAN_REQUIRE_RELEASE_SIGNING", "bayaanRequireReleaseSigning")
        ?.equals("true", ignoreCase = true)
        ?: false

val releaseKeystoreFile = releaseStoreFilePath?.let { file(it) }
val hasCompleteReleaseSigning: Boolean =
    releaseKeystoreFile != null &&
        releaseKeystoreFile.isFile &&
        !releaseStorePassword.isNullOrBlank() &&
        !releaseKeyAlias.isNullOrBlank() &&
        !releaseKeyPassword.isNullOrBlank()

if (requireReleaseSigning && !hasCompleteReleaseSigning) {
    throw GradleException(
        "BAYAAN_REQUIRE_RELEASE_SIGNING=true but release upload keystore credentials are incomplete " +
            "or store file does not exist (expected BAYAAN_UPLOAD_STORE_FILE, " +
            "BAYAAN_UPLOAD_STORE_PASSWORD, BAYAAN_UPLOAD_KEY_ALIAS, BAYAAN_UPLOAD_KEY_PASSWORD).",
    )
}

@CacheableTask
abstract class GenerateBayaanOverlayManifestTask : DefaultTask() {
    @get:Input
    abstract val associatedDomainHost: Property<String>

    @get:OutputFile
    abstract val outputManifest: RegularFileProperty

    @TaskAction
    fun generate() {
        val domain = associatedDomainHost.get().trim()
        val sb = StringBuilder()
        sb.appendLine("""<?xml version="1.0" encoding="utf-8"?>""")
        sb.appendLine(
            """<manifest xmlns:android="http://schemas.android.com/apk/res/android" xmlns:tools="http://schemas.android.com/tools">""",
        )
        if (domain.isNotEmpty()) {
            sb.appendLine("""    <application>""")
            sb.appendLine(
                """        <activity android:name="com.bayaan.nativeapp.MainActivity" tools:node="merge">""",
            )
            sb.appendLine("""            <intent-filter android:autoVerify="true">""")
            sb.appendLine("""                <action android:name="android.intent.action.VIEW" />""")
            sb.appendLine("""                <category android:name="android.intent.category.DEFAULT" />""")
            sb.appendLine("""                <category android:name="android.intent.category.BROWSABLE" />""")
            sb.appendLine("""                <data android:scheme="https" android:host="$domain" android:pathPrefix="/quran" />""")
            sb.appendLine("""                <data android:scheme="https" android:host="$domain" android:pathPrefix="/reciter" />""")
            sb.appendLine("""                <data android:scheme="https" android:host="$domain" android:pathPrefix="/mushaf" />""")
            sb.appendLine("""                <data android:scheme="https" android:host="$domain" android:pathPrefix="/adhkar" />""")
            sb.appendLine("""            </intent-filter>""")
            sb.appendLine("""        </activity>""")
            sb.appendLine("""    </application>""")
        }
        sb.appendLine("""</manifest>""")
        val outFile = outputManifest.get().asFile
        outFile.parentFile?.mkdirs()
        outFile.writeText(sb.toString())
    }
}

android {
    namespace = "com.bayaan.nativeapp"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.bayaan.app"
        minSdk = 24
        targetSdk = 36
        versionCode = resolvedVersionCode
        versionName = resolvedVersionName

        buildConfigField(
            "boolean",
            "ENABLE_ANDROID_RECITATION",
            enableAndroidRecitation.toString(),
        )
        buildConfigField(
            "String",
            "ASSOCIATED_DOMAIN",
            if (associatedDomain != null) "\"$associatedDomain\"" else "\"\"",
        )
        buildConfigField(
            "String",
            "POSTHOG_API_KEY",
            postHogApiKey.asJavaStringLiteral(),
        )
        buildConfigField(
            "String",
            "SENTRY_DSN",
            sentryDsn.asJavaStringLiteral(),
        )
        buildConfigField(
            "String",
            "PROGUARD_UUID",
            proguardUuid.asJavaStringLiteral(),
        )
        buildConfigField(
            "String",
            "BAYAAN_API_URL",
            bayaanApiUrl.asJavaStringLiteral(),
        )
        buildConfigField(
            "String",
            "BAYAAN_API_KEY",
            bayaanApiKey.asJavaStringLiteral(),
        )
        buildConfigField(
            "String",
            "BAYAAN_KILLSWITCH_URL",
            bayaanKillswitchUrl.asJavaStringLiteral(),
        )
        buildConfigField(
            "String",
            "BAYAAN_CATALOG_VERSION_ENDPOINT",
            bayaanCatalogVersionEndpoint.asJavaStringLiteral(),
        )

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        ndk {
            // The ABIs of the React Native release (`reactNativeArchitectures`), each with a cargo-ndk build of
            // libbayaan_ffi.so. Never leak the MIPS and ARMv5 libraries of the JNA AAR.
            abiFilters += listOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64") // @ai
        }
        vectorDrawables {
            useSupportLibrary = true
        }
    }

    // Strict origin/develop shipped locales (en, ar).
    androidResources {
        localeFilters += listOf("en", "ar")
    }

    // The language is chosen inside the app, so every device needs both languages, not only those of the system.
    bundle {
        language {
            enableSplit = false
        }
    }

    sourceSets {
        getByName("main") {
            jniLibs.srcDirs("src/main/jniLibs")
            // Disjoint compile-time recitation backend sourceSets:
            // - Default (false): src/recitationOff/java -> zero-dependency no-op factory (ZERO ai.onnxruntime imports/reflection).
            // - Opt-in (true):   src/recitationOptIn/java + src/recitationOptIn/AndroidManifest.xml -> direct ORT + RECORD_AUDIO.
            if (enableAndroidRecitation) {
                java.srcDir("src/recitationOptIn/java")
            } else {
                java.srcDir("src/recitationOff/java")
            }
        }
        getByName("test") {
            if (enableAndroidRecitation) {
                java.srcDir("src/recitationOptInTest/java")
            }
        }
    }

    signingConfigs {
        create("release") {
            if (hasCompleteReleaseSigning) {
                storeFile = releaseKeystoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        debug {
            if (!debugAppIdSuffix.isNullOrBlank()) {
                applicationIdSuffix = debugAppIdSuffix
            }
            isDebuggable = true
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            isDebuggable = false
            // Never silently fall back to debug signing on Release builds:
            // use explicit release upload keystore when configured; otherwise emit unsigned artifacts
            // (and fail closed earlier if BAYAAN_REQUIRE_RELEASE_SIGNING=true).
            if (hasCompleteReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
        create("benchmark") {
            initWith(buildTypes.getByName("release"))
            signingConfig = signingConfigs.getByName("debug")
            matchingFallbacks += listOf("release")
            isDebuggable = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
        jniLibs {
            // Mandatory for 16 KB ELF page-aligned mmap directly from APK/AAB on Android 15+.
            useLegacyPackaging = false
        }
    }

    testOptions {
        unitTests {
            isReturnDefaultValues = true
            isIncludeAndroidResources = true
            all { test ->
                val jnaLibDir =
                    System.getProperty("jna.library.path")?.takeIf { it.isNotBlank() }
                        ?: (project.findProperty("jna.library.path") as? String)?.takeIf { it.isNotBlank() }
                if (jnaLibDir != null) {
                    test.systemProperty("jna.library.path", jnaLibDir)
                    val existing = System.getenv("LD_LIBRARY_PATH")
                    test.environment(
                        "LD_LIBRARY_PATH",
                        listOfNotNull(jnaLibDir, existing).joinToString(":"),
                    )
                    // Declare host libbayaan_ffi as a Gradle Test input so Rust FFI rebuilds
                    // automatically invalidate Gradle's build cache for :app:testDebugUnitTest.
                    val hostNativeLibs = listOf("libbayaan_ffi.so", "libbayaan_ffi.dylib", "bayaan_ffi.dll")
                        .map { File(file(jnaLibDir), it) }
                        .filter { it.isFile }
                    if (hostNativeLibs.isNotEmpty()) {
                        test.inputs.files(hostNativeLibs)
                            .withPropertyName("bayaanHostFfiNativeLib")
                            .withPathSensitivity(PathSensitivity.NAME_ONLY)
                    }
                }
                // Keep Rust UniFFI JNA bindings & native callback vtables in the system ClassLoader so
                // Robolectric sandboxes and pure JVM tests share one BayaanEngineObserver handleMap.
                test.systemProperty(
                    "org.robolectric.packagesToNotAcquire",
                    "com.bayaan.core,com.sun.jna",
                )
                System.getenv("BAYAAN_TEST_ASSETS_DIR")?.takeIf { it.isNotBlank() }?.let { assetsDir ->
                    test.environment("BAYAAN_TEST_ASSETS_DIR", assetsDir)
                }
                listOf(
                    "roborazzi.test.record",
                    "roborazzi.test.compare",
                    "roborazzi.test.verify",
                    "robolectric.graphicsMode",
                ).forEach { prop ->
                    System.getProperty(prop)?.takeIf { it.isNotBlank() }?.let { value ->
                        test.systemProperty(prop, value)
                    }
                }
                test.maxHeapSize = "2048m"
                test.testLogging {
                    events(TestLogEvent.FAILED)
                    exceptionFormat = TestExceptionFormat.FULL
                    showExceptions = true
                    showCauses = true
                    showStackTraces = true
                }
            }
        }
    }
}

if (associatedDomain != null || enableAndroidRecitation) {
    val androidComponents = extensions.getByType(ApplicationAndroidComponentsExtension::class.java)
    androidComponents.onVariants { variant ->
        if (enableAndroidRecitation) {
            variant.sources.manifests.addStaticManifestFile("src/recitationOptIn/AndroidManifest.xml")
        }
        if (associatedDomain != null) {
            val capName = variant.name.replaceFirstChar { it.titlecase(Locale.ROOT) }
            val overlayTask = tasks.register(
                "generate${capName}BayaanOverlayManifest",
                GenerateBayaanOverlayManifestTask::class.java,
            ) {
                associatedDomainHost.set(associatedDomain)
                outputManifest.set(
                    project.layout.buildDirectory.file("generated/bayaan_manifest/${variant.name}/AndroidManifest.xml"),
                )
            }
            variant.sources.manifests.addGeneratedManifestFile(
                taskProvider = overlayTask,
                wiredWith = GenerateBayaanOverlayManifestTask::outputManifest,
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
        freeCompilerArgs.addAll(
            "-opt-in=androidx.compose.material3.ExperimentalMaterial3Api",
            "-opt-in=androidx.compose.foundation.ExperimentalFoundationApi",
        )
    }
}

composeCompiler {
    stabilityConfigurationFiles.add(
        layout.projectDirectory.file("compose_compiler_config.conf"),
    )
    if (enableComposeMetrics) {
        val composeMetricsDir = layout.buildDirectory.dir("compose_compiler")
        reportsDestination.set(composeMetricsDir)
        metricsDestination.set(composeMetricsDir)
    }
}

dependencies {
    coreLibraryDesugaring(libs.desugar.jdk.libs)

    // OkHttp >= 4.12.1 security floor (develop-ref parity: refuses compromised eMudhra CAs).
    constraints {
        implementation(libs.okhttp) {
            because("Refuse compromised eMudhra intermediate CAs (origin/develop security floor >= 4.12.1)")
        }
        implementation(libs.okhttp.urlconnection) {
            because("Align okhttp-urlconnection with OkHttp >= 4.12.1 security floor")
        }
    }

    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.appcompat)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.ktx)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.lifecycle.process)

    // Compose UI + Material 3
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.graphics)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.compose.foundation)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.material.icons.extended)
    implementation(libs.androidx.navigation.compose)

    // Jetpack Glance (12 Android Home Screen AppWidgets; transitively exposes datastore-preferences)
    implementation(libs.androidx.glance.appwidget)
    implementation(libs.androidx.glance.material3)

    // Media3 (ExoPlayer, MediaLibraryService, Android Auto, SystemUI)
    implementation(libs.androidx.media3.exoplayer)
    implementation(libs.androidx.media3.session)
    implementation(libs.androidx.media3.ui)
    implementation(libs.androidx.media3.common)

    // Coroutines & ListenableFuture bridge
    implementation(libs.kotlinx.coroutines.android)
    implementation(libs.kotlinx.coroutines.guava)
    implementation(libs.guava)

    // Rust UniFFI JNA runtime:
    // - Android APK/AAB ships 16 KB page-aligned jna-5.17.0.aar (libjnidispatch.so for every ABI of abiFilters)
    // - JVM unit tests also get jna-5.17.0.jar (carries host linux-x86-64/libjnidispatch.so for live Rust FFI tests)
    implementation(libs.jna) {
        artifact {
            type = "aar"
        }
    }
    testImplementation(libs.jna) {
        artifact {
            type = "jar"
        }
    }

    // Image loading
    implementation(libs.coil.compose)

    // Networking, JSON Serialization & Background Offline Downloads
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.okhttp)
    implementation(libs.androidx.work.runtime.ktx)
    // Baseline Profile & Jetpack Macrobenchmark CompilationMode.Partial receiver (A12 Section 2)
    implementation("androidx.profileinstaller:profileinstaller:1.4.1")

    // Opt-in ONNX Runtime Android (16 KB aligned 1.24.3):
    // Excluded by default (RECITATION_AVAILABLE = false on Android production Release) so Release APK/AAB
    // carries ZERO unused ~18 MB libonnxruntime.so bloat.
    if (enableAndroidRecitation) {
        implementation(libs.onnxruntime.android)
    }

    // JVM Unit, Live-JNI, Robolectric 4.16.1 & Roborazzi 1.59.0 Snapshot Testing
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.okhttp.mockwebserver)
    testImplementation(libs.robolectric)
    testImplementation(libs.roborazzi)
    testImplementation(libs.roborazzi.compose)
    testImplementation(libs.roborazzi.junit.rule)
    testImplementation(libs.androidx.test.core.ktx)
    testImplementation(libs.androidx.test.ext.junit)
    testImplementation(libs.androidx.work.testing)
    testImplementation(platform(libs.androidx.compose.bom))
    testImplementation(libs.androidx.compose.ui.test.junit4)

    // Instrumented Compose testing
    androidTestImplementation(libs.androidx.test.ext.junit)
    androidTestImplementation(libs.androidx.espresso.core)
    androidTestImplementation(platform(libs.androidx.compose.bom))
    androidTestImplementation(libs.androidx.compose.ui.test.junit4)

    debugImplementation(libs.androidx.compose.ui.tooling)
    debugImplementation(libs.androidx.compose.ui.test.manifest)
}
