# Keep JNA & UniFFI generated native interfaces intact under R8 full mode
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.** { *; }
-keep class com.bayaan.core.ffi.** { *; }
-keep class com.bayaan.core.models.** { *; }
-keep class com.bayaan.core.** { *; }
-keep class * implements com.bayaan.core.ffi.BayaanEngineObserver { *; }

# Keep Media3 service & session classes referenced from AndroidManifest.xml
-keep class com.bayaan.nativeapp.media.** { *; }

# Keep AppCompat per-app locale persistence metadata service (API 24-32)
-keep class androidx.appcompat.app.AppLocalesMetadataHolderService { *; }

# Keep Application entrypoint, MainActivity, and WorkManager foreground service explicitly (1:1 with R8 survival audit)
-keep class com.bayaan.nativeapp.core.BayaanApplication { public <init>(); }
-keep class com.bayaan.nativeapp.MainActivity { public <init>(); }
-keep class androidx.work.impl.foreground.SystemForegroundService { *; }

# =============================================================================
# Production release rules (isMinifyEnabled + isShrinkResources, R8 full mode)
# Base file: proguard-android-optimize.txt (see app/build.gradle.kts).
# =============================================================================

# ---- Global attributes (R8-safe; no -optimizationpasses/-repackageclasses/-allowaccessmodification)
-keepattributes Signature,InnerClasses,EnclosingMethod,*Annotation*,RuntimeVisibleAnnotations,AnnotationDefault
# Readable crash reports: upload mapping.txt, stack traces keep file/line.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# ---- Release logging: strip verbose/debug Log calls -------------------------
# (needs the optimising base file above; warnings/errors are kept on purpose)
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
}

# ---- JNA / UniFFI (Rust core) -----------------------------------------------
# JNA reflects over Library/Structure/Callback types and looks up its JNI entry
# points by name; the broad keeps above cover the classes, these cover the rest.
-dontwarn java.awt.*
-dontwarn java.awt.**
-dontwarn java.lang.invoke.**
-dontwarn com.sun.jna.**
-keepclassmembers class * extends com.sun.jna.Structure {
    public <init>();
    public <init>(com.sun.jna.Pointer);
    <fields>;
}
-keepclassmembers class * implements com.sun.jna.Callback { *; }

# ---- WorkManager workers (reflection-constructed by WorkManager) ------------
-keep class com.bayaan.nativeapp.data.download.AssetDownloadWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class com.bayaan.nativeapp.widget.OverrideExpiryWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class com.bayaan.nativeapp.widget.bayaannow.BayaanNowTrackEndWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep public class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep public class * extends androidx.work.WorkerParameters

# ---- Native (JNI) methods: never rename or strip -----------------------------
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}

# ---- Kotlinx Serialization --------------------------------------------------
-dontnote kotlinx.serialization.**
-dontwarn kotlinx.serialization.internal.ClassValueParametrizedCache

# Keep `Companion` object fields of serializable classes.
-if @kotlinx.serialization.Serializable class **
-keepclassmembers class <1> {
    static <1>$Companion Companion;
}

# Keep `serializer()` on companion objects (default and named) of serializable classes.
-if @kotlinx.serialization.Serializable class ** {
    static **$* *;
}
-keepclassmembers class <2>$<3> {
    kotlinx.serialization.KSerializer serializer(...);
}

# Keep `INSTANCE.serializer()` of serializable objects.
-if @kotlinx.serialization.Serializable class ** {
    public static ** INSTANCE;
}
-keepclassmembers class <1> {
    public static <1> INSTANCE;
    kotlinx.serialization.KSerializer serializer(...);
}

# Generated `$$serializer` classes and `@Serializable` enums are looked up by name / reflection.
-keep,includedescriptorclasses class com.bayaan.nativeapp.**$$serializer { *; }
-keep @kotlinx.serialization.Serializable enum com.bayaan.nativeapp.** { *; }
-keepclassmembers class com.bayaan.nativeapp.** {
    *** Companion;
}
-keepclasseswithmembers class com.bayaan.nativeapp.** {
    kotlinx.serialization.KSerializer serializer(...);
}

# ---- Media3 & Android Auto (MediaLibraryService / session / CarArtworkProvider)
-keep class * extends androidx.media3.session.MediaSessionService { *; }
-keep class * extends androidx.media3.session.MediaLibraryService { *; }
-keep class androidx.media3.session.MediaLibraryService$MediaLibrarySession$Callback { *; }
-keep class * extends androidx.media3.session.MediaLibraryService$MediaLibrarySession$Callback { *; }
-keep class androidx.media3.session.legacy.MediaBrowserServiceCompat { *; }
-keep class * extends androidx.media3.session.legacy.MediaBrowserServiceCompat { *; }
-keep class com.bayaan.nativeapp.media.car.CarArtworkProvider { public <init>(); }
-keep public class * extends android.content.ContentProvider { public <init>(); }
-dontwarn androidx.media3.**

# ---- ONNX Runtime (opt-in Android recitation builds only) -------------------
-keep class ai.onnxruntime.** { *; }
-keepclassmembers class ai.onnxruntime.** { native <methods>; }
-dontwarn ai.onnxruntime.**

# ---- Jetpack Glance 1.1.1 (12 AppWidgets, 5 Config Activities, ActionCallbacks)
# Under R8 full mode, Glance's consumer rule keeps ActionCallback class names without `<init>()`,
# which would break ActionCallbackBroadcastReceiver reflective instantiation on widget taps.
-keep class * implements androidx.glance.appwidget.action.ActionCallback {
    public <init>();
}
-keep class com.bayaan.nativeapp.widget.tasbeeh.IncrementTasbeehAction { public <init>(); }
-keep class com.bayaan.nativeapp.widget.tasbeeh.ResetTasbeehAction { public <init>(); }
-keep class com.bayaan.nativeapp.widget.adhkar.AdhkarNextAction { public <init>(); }
-keep class com.bayaan.nativeapp.widget.adhkar.AdhkarPrevAction { public <init>(); }
-keep class com.bayaan.nativeapp.widget.adhkar.AdhkarCountAction { public <init>(); }
-keep class com.bayaan.nativeapp.widget.adhkar.AdhkarRestartAction { public <init>(); }

-keep public class * extends androidx.glance.appwidget.GlanceAppWidgetReceiver {
    public <init>();
}
-keep public class * extends androidx.glance.appwidget.GlanceAppWidget {
    public <init>();
}
-keep public class * extends android.appwidget.AppWidgetProvider {
    public <init>();
}
-keep class com.bayaan.nativeapp.widget.continuelistening.ContinueListeningReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.continuereading.ContinueReadingReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.quicksurah.QuickSurahReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.pinnedreciter.PinnedReciterReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.ayahoftheday.AyahOfTheDayReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.tasbeeh.TasbeehReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.recentlyplayed.RecentlyPlayedReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.libraryshelf.LibraryShelfReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.bedtime.BedtimeReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.spotlight.ReciterSpotlightReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.adhkar.AdhkarReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.bayaannow.BayaanNowReceiver { public <init>(); }

-keep class com.bayaan.nativeapp.widget.quicksurah.QuickSurahConfigActivity { public <init>(); }
-keep class com.bayaan.nativeapp.widget.pinnedreciter.PinnedReciterConfigActivity { public <init>(); }
-keep class com.bayaan.nativeapp.widget.tasbeeh.TasbeehConfigActivity { public <init>(); }
-keep class com.bayaan.nativeapp.widget.libraryshelf.LibraryShelfConfigActivity { public <init>(); }
-keep class com.bayaan.nativeapp.widget.bedtime.BedtimeConfigActivity { public <init>(); }
-keep class com.bayaan.nativeapp.widget.WidgetCommandActivity { public <init>(); }
-keep class com.bayaan.nativeapp.widget.MidnightReceiver { public <init>(); }
-keep class com.bayaan.nativeapp.widget.ContextClockReceiver { public <init>(); }
-keep public class * extends android.content.BroadcastReceiver { public <init>(); }
-dontwarn androidx.glance.**

# ---- FileProvider (share cards) ---------------------------------------------
-keep class androidx.core.content.FileProvider { *; }
-keep class * extends androidx.core.content.FileProvider { *; }

# ---- Enums (values/valueOf/entries are used reflectively by many libraries) --
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
    public static ** getEntries();
    <fields>;
}

# ---- Compose-safe defaults ---------------------------------------------------
# Compose ships its own consumer rules; these only guard annotations/generics
# the runtime and navigation rely on.
-keep class kotlin.Metadata { *; }
-dontwarn androidx.compose.**

# ---- Missing-class warnings from transitive annotation/TLS dependencies -----
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
-dontwarn javax.annotation.**
-dontwarn org.checkerframework.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn com.google.j2objc.annotations.**
-dontwarn org.codehaus.mojo.animal_sniffer.**
