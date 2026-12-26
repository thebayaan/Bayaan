import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.test")
    id("org.jetbrains.kotlin.android")
}

fun resolveBenchmarkProp(vararg keys: String): String? =
    keys.firstNotNullOfOrNull { key ->
        (project.findProperty(key) as? String)?.trim()?.takeIf { it.isNotEmpty() }
            ?: System.getenv(key)?.trim()?.takeIf { it.isNotEmpty() }
    }

val targetPackageOverride: String? =
    resolveBenchmarkProp("bayaanBenchmarkTargetPackage", "BAYAAN_BENCHMARK_TARGET_PACKAGE")
val iterationsOverride: String? =
    resolveBenchmarkProp("bayaanBenchmarkIterations", "BAYAAN_BENCHMARK_ITERATIONS")
val suppressErrorsOverride: String? =
    resolveBenchmarkProp("bayaanBenchmarkSuppressErrors", "BAYAAN_BENCHMARK_SUPPRESS_ERRORS")

android {
    namespace = "com.bayaan.nativeapp.benchmark"
    compileSdk = 36

    defaultConfig {
        // Matches :app minSdk=24 / targetSdk=36 (StartupTimingMetric + FrameTimingMetric require API 24+).
        minSdk = 24
        targetSdk = 36
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        testInstrumentationRunnerArguments["bayaan.benchmark.targetPackage"] =
            targetPackageOverride ?: "com.bayaan.app"

        if (iterationsOverride != null) {
            testInstrumentationRunnerArguments["bayaan.benchmark.iterations"] = iterationsOverride
        }
        // Only suppress Macrobenchmark environment checks when explicitly requested by the QA engineer
        // (e.g. emulator or unlocked developer device dry-runs); physical-device sign-off runs strict.
        if (suppressErrorsOverride != null) {
            testInstrumentationRunnerArguments["androidx.benchmark.suppressErrors"] = suppressErrorsOverride
        }
    }

    targetProjectPath = ":app"
    experimentalProperties["android.experimental.self-instrumenting"] = true

    buildTypes {
        // Matches `:app`'s `benchmark` buildType when defined (profileable release + debug signing),
        // and cleanly falls back to `:app`'s R8-minified `release` buildType so standard `:app`
        // builds never break and require zero mandatory edits to `:app`.
        create("benchmark") {
            isDebuggable = true
            signingConfig = getByName("debug").signingConfig
            matchingFallbacks += listOf("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

androidComponents {
    // Enable strictly the `benchmark` variant so Macrobenchmark never accidentally measures a debuggable `:app`.
    beforeVariants(selector().all()) { variantBuilder ->
        variantBuilder.enable = variantBuilder.buildType == "benchmark"
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_17)
    }
}

dependencies {
    implementation("androidx.test.ext:junit:1.2.1")
    implementation("androidx.test.espresso:espresso-core:3.6.1")
    implementation("androidx.test.uiautomator:uiautomator:2.3.0")
    implementation("androidx.benchmark:benchmark-macro-junit4:1.3.4")
    implementation("androidx.profileinstaller:profileinstaller:1.4.1")
}
