# @ai-generated
"""What a release must hold and must not hold: identifiers, required lists and forbidden patterns."""

from __future__ import annotations

import re

# ---------------------------------------------------------------------------
# Authoritative Production Constants (`ANDROID_SPEC.md` & `ANDROID_MILESTONE_PLANS.md`)
# ---------------------------------------------------------------------------

EXPECTED_APPLICATION_ID = "com.bayaan.app"
EXPECTED_NAMESPACE = "com.bayaan.nativeapp"
EXPECTED_MIN_SDK = 24
EXPECTED_COMPILE_SDK = 36
EXPECTED_TARGET_SDK = 36
MIN_VERSION_CODE = 2906
MIN_OKHTTP_VERSION = (4, 12, 1)
OKHTTP_USER_AGENT_RE = re.compile(r"^okhttp/\d+\.\d+")
PAGE_SIZE_16KB = 16384  # 0x4000

REQUIRED_ABIS = ("armeabi-v7a", "arm64-v8a", "x86", "x86_64")  # @ai
ALLOWED_ABIS = frozenset(REQUIRED_ABIS)
ABI_ELF_MACHINE = {
    "armeabi-v7a": 40,  # EM_ARM  # @ai
    "arm64-v8a": 183,   # EM_AARCH64
    "x86": 3,           # EM_386  # @ai
    "x86_64": 62,       # EM_X86_64
}
ABI_ELF_CLASS = {"armeabi-v7a": 1, "arm64-v8a": 2, "x86": 1, "x86_64": 2}  # EI_CLASS  # @ai

REQUIRED_LOCALES = frozenset({"en", "ar"})

# Exact 5 canonical legal license files + byte sizes + SHA-256 digests
REQUIRED_LEGAL_LICENSES: dict[str, tuple[int, str]] = {
    "NPL-1.2.txt": (
        7041,
        "77526bdbfac94132e5114c3a34492c33f915e4b7f310f00b9995500d3610cab5",
    ),
    "quran-asr-small-MIT.txt": (
        1062,
        "3a9d79091d3c680c22dfa9af3dc8dfa12e62f6f9eb94bad36361393453a5583c",
    ),
    "NoorBayan-Quranic-MIT.txt": (
        1066,
        "67fecc5f5049dedccb8b2a27b5d589eae359e795fbe88b70d438a90bb1e33f9c",
    ),
    "quranic-arabic-corpus-notice.txt": (
        929,
        "1e9ee924029eb8b76e81b7584310b894d847f7caa9c8e27b282a41ba43675c03",
    ),
    "GPL-3.0.txt": (
        35149,
        "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986",
    ),
}

# All 12 canonical Jetpack Glance AppWidget receivers
# Android ties a placed widget to its receiver's class name, so the native receivers may keep the
# names the React Native app registered. Every other class under expo.modules stays forbidden.
WIDGET_RECEIVER_CLASSES: tuple[str, ...] = (
    "continuelistening.ContinueListeningReceiver",
    "continuereading.ContinueReadingReceiver",
    "quicksurah.QuickSurahReceiver",
    "pinnedreciter.PinnedReciterReceiver",
    "ayahoftheday.AyahOfTheDayReceiver",
    "tasbeeh.TasbeehReceiver",
    "recentlyplayed.RecentlyPlayedReceiver",
    "libraryshelf.LibraryShelfReceiver",
    "bedtime.BedtimeReceiver",
    "spotlight.ReciterSpotlightReceiver",
    "adhkar.AdhkarReceiver",
    "bayaannow.BayaanNowReceiver",
)
UPGRADE_WIDGET_PACKAGE = "expo.modules.bayaanwidgets"
WIDGET_RECEIVER_PACKAGE = UPGRADE_WIDGET_PACKAGE
REQUIRED_GLANCE_WIDGET_RECEIVERS: tuple[str, ...] = tuple(
    f"{WIDGET_RECEIVER_PACKAGE}.{name}" for name in WIDGET_RECEIVER_CLASSES
)
_UPGRADE_WIDGET_NAMES = "|".join(
    rf"{package}(?:\.{cls})?" for package, cls in (name.split(".") for name in WIDGET_RECEIVER_CLASSES)
)
FORBIDDEN_EXPO_MODULES = rf"expo\.modules(?!\.bayaanwidgets\.(?:{_UPGRADE_WIDGET_NAMES})(?![\w.]))"
_UPGRADE_WIDGET_TYPES = "|".join(name.replace(".", "/") for name in WIDGET_RECEIVER_CLASSES)
FORBIDDEN_EXPO_DEX_TYPE = rf"Lexpo/modules/(?!bayaanwidgets/(?:{_UPGRADE_WIDGET_TYPES})(?:\$[\w$]*)?;)"

# All 5 canonical APPWIDGET_CONFIGURE activities
REQUIRED_WIDGET_CONFIG_ACTIVITIES: tuple[str, ...] = (
    "com.bayaan.nativeapp.widget.quicksurah.QuickSurahConfigActivity",
    "com.bayaan.nativeapp.widget.pinnedreciter.PinnedReciterConfigActivity",
    "com.bayaan.nativeapp.widget.tasbeeh.TasbeehConfigActivity",
    "com.bayaan.nativeapp.widget.libraryshelf.LibraryShelfConfigActivity",
    "com.bayaan.nativeapp.widget.bedtime.BedtimeConfigActivity",
)

REQUIRED_WIDGET_INFO_XMLS: tuple[str, ...] = (
    "widget_continue_listening_info.xml",
    "widget_continue_reading_info.xml",
    "widget_quick_surah_info.xml",
    "widget_pinned_reciter_info.xml",
    "widget_ayah_of_the_day_info.xml",
    "widget_tasbeeh_info.xml",
    "widget_recently_played_info.xml",
    "widget_library_shelf_info.xml",
    "widget_bedtime_info.xml",
    "widget_reciter_spotlight_info.xml",
    "widget_adhkar_info.xml",
    "widget_bayaan_now_info.xml",
)

REQUIRED_WIDGET_INFRA_RECEIVERS: tuple[str, ...] = (
    "com.bayaan.nativeapp.widget.MidnightReceiver",
    "com.bayaan.nativeapp.widget.ContextClockReceiver",
)

# The reading reminders: posts each one, and sets the alarms again after these broadcasts.
REMINDER_RECEIVER = "com.bayaan.nativeapp.reminders.ReminderReceiver"

REMINDER_RECEIVER_ACTIONS: tuple[str, ...] = (
    "android.intent.action.BOOT_COMPLETED",
    "android.intent.action.MY_PACKAGE_REPLACED",
    "android.intent.action.TIME_SET",
    "android.intent.action.TIMEZONE_CHANGED",
)

REQUIRED_GLANCE_ACTION_CALLBACKS: tuple[str, ...] = (
    "com.bayaan.nativeapp.widget.tasbeeh.IncrementTasbeehAction",
    "com.bayaan.nativeapp.widget.tasbeeh.ResetTasbeehAction",
    "com.bayaan.nativeapp.widget.adhkar.AdhkarNextAction",
    "com.bayaan.nativeapp.widget.adhkar.AdhkarPrevAction",
    "com.bayaan.nativeapp.widget.adhkar.AdhkarCountAction",
    "com.bayaan.nativeapp.widget.adhkar.AdhkarRestartAction",
)

REQUIRED_WORKMANAGER_WORKERS: tuple[str, ...] = (
    "com.bayaan.nativeapp.data.download.AssetDownloadWorker",
    "com.bayaan.nativeapp.widget.OverrideExpiryWorker",
    "com.bayaan.nativeapp.widget.bayaannow.BayaanNowTrackEndWorker",
)

WIDGET_COMMAND_ACTIVITY = "com.bayaan.nativeapp.widget.WidgetCommandActivity"
CAR_ARTWORK_PROVIDER = "com.bayaan.nativeapp.media.car.CarArtworkProvider"
BAYAAN_MEDIA_SERVICE = "com.bayaan.nativeapp.media.BayaanMediaService"
APP_LOCALES_SERVICE = "androidx.appcompat.app.AppLocalesMetadataHolderService"
FILE_PROVIDER = "androidx.core.content.FileProvider"
WORK_FGS_SERVICE = "androidx.work.impl.foreground.SystemForegroundService"
MAIN_ACTIVITY = "com.bayaan.nativeapp.MainActivity"
BAYAAN_APPLICATION = "com.bayaan.nativeapp.core.BayaanApplication"
BAYAAN_ENGINE_CLASS = "com.bayaan.core.ffi.BayaanEngine"

REQUIRED_PERMISSIONS: tuple[str, ...] = (
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK",
    "android.permission.FOREGROUND_SERVICE_DATA_SYNC",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    "android.permission.POST_NOTIFICATIONS",
)

FORBIDDEN_PERMISSIONS_ALWAYS: tuple[str, ...] = (
    "android.permission.SYSTEM_ALERT_WINDOW",
    "android.permission.SCHEDULE_EXACT_ALARM",
    "android.permission.USE_EXACT_ALARM",
)

FORBIDDEN_PERMISSION_RECITATION_OFF = "android.permission.RECORD_AUDIO"

ROOT_FORBIDDEN_NAMES = frozenset(
    {
        "Podfile",
        "Podfile.lock",
        "Pods",
        "node_modules",
        "package.json",
        "package-lock.json",
        "yarn.lock",
        "pnpm-lock.yaml",
        "app.json",
        "index.android.bundle",
    }
)
ROOT_FORBIDDEN_GLOBS = (
    "metro.config.*",
    "babel.config.*",
    "app.config.*",
    "index.android.bundle*",
    "expo-*",
    "Expo*",
    "*.podspec",
    "*.jsbundle",
    "*.jsbundle.map",
    "*.hbc",
    "*.hermes",
    "*.ts",
    "*.tsx",
    "*.jsx",
    "*.js",
)

DELETED_NON_PARITY_PATHS: tuple[str, ...] = (
    "android/app/src/main/res/raw/widget_ayat.json",
    "android/app/src/main/res/xml/widget_daily_verse_info.xml",
    "android/app/src/main/res/xml/widget_quick_adhkar_info.xml",
    "android/app/src/main/res/xml/widget_khatmah_info.xml",
    "android/app/src/main/java/com/bayaan/nativeapp/notifications",
    "android/app/src/main/java/com/bayaan/nativeapp/ui/khatmah",
    "android/app/src/main/java/com/bayaan/nativeapp/ui/onboarding",
    "android/app/src/main/java/com/bayaan/nativeapp/data/network",
)

DELETED_NON_PARITY_FILENAMES = frozenset(
    {
        "PreviewBayaanRepository.kt",
        "QuranCatalog.kt",
        "BayaanAudioArbiter.kt",
        "HifzRecitationScreen.kt",
        "TilawaModelManager.kt",
        "LibraryStore.kt",
        "CollectionLogic.kt",
        "CollectionSections.kt",
        "ListeningHistoryRecorder.kt",
        "UploadStore.kt",
        "ShareCardPlanner.kt",
        "ShareThemes.kt",
        "HomeLogic.kt",
        "HomeStrings.kt",
        "HomeKit.kt",
        "HomeSections.kt",
        "BayaanNowHero.kt",
        "RecentSearchStore.kt",
        "SearchQueryClassifier.kt",
        "AdhkarAudio.kt",
        "AdhkarCatalog.kt",
        "AdhkarProgressStore.kt",
        "TasbihState.kt",
        "SurahBrowse.kt",
        "ReciterFilters.kt",
        "SurahDownloader.kt",
        "DailyVerseWidgetProvider.kt",
        "QuickAdhkarWidgetProvider.kt",
        "BayaanWidgetProvider.kt",
        "AyahCatalog.kt",
        "DayMath.kt",
        "WidgetLogic.kt",
        "WidgetStateStore.kt",
        "WidgetUpdateReceiver.kt",
        "WidgetUpdateScheduler.kt",
        "KhatmahContinueReadingWidgetProvider.kt",
        "AppSettingsStore.kt",
        "LanguageMetadata.kt",
        "BayaanDownloadManager.kt",
        "LocalPersistence.kt",
        "TajweedRules.kt",
        "MushafMetadata.kt",
        "MushafReadingThemes.kt",
        "ReadingThemes.kt",
        "SettingsPages.kt",
    }
)

FORBIDDEN_MANIFEST_DEPS_RE = re.compile(
    r"(react[-._]?native|com\.facebook\.react|com\.facebook\.hermes|"
    r"\bhermes\b|libhermes|libfbjni|\bfbjni\b|\bmetro\b|reanimated|"
    r"worklets|\bskia\b|rnskia|jsc-android|libjsc|processphoenix|"
    r"process-phoenix|exp\+bayaan|expo-|expo_public_|"
    + FORBIDDEN_EXPO_MODULES
    + r"|host\.exp\.exponent|"
    r"node_modules|\byoga\b)",
    re.IGNORECASE,
)

FORBIDDEN_KOTLIN_IMPORT_RE = re.compile(
    r"^\s*import\s+("
    r"com\.facebook\.react|com\.facebook\.hermes|com\.facebook\.jni|"
    r"com\.facebook\.yoga|com\.facebook\.soloader|"
    + FORBIDDEN_EXPO_MODULES
    + r"|host\.exp|"
    r"com\.jakewharton\.processphoenix|"
    r"com\.swmansion\.reanimated|com\.shopify\.reactnative\.skia|"
    r"org\.chromium"
    r")\b"
)

FORBIDDEN_SOURCE_FQCN_RE = re.compile(
    r"(?:com\.facebook\.(?:hermes|jni|yoga|soloader)|"
    + FORBIDDEN_EXPO_MODULES
    + r"|host\.exp\.exponent|"
    r"com\.jakewharton\.processphoenix|"
    r"com\.swmansion\.reanimated|com\.shopify\.reactnative\.skia|"
    r"\b(?:libreactnative|libhermes|libjsi|libfbjni|libskia|libreanimated|libworklets)\b|"
    r"/car-artwork/surah-001)",
    re.IGNORECASE,
)

FORBIDDEN_LEGACY_PREFS_RE = re.compile(
    r'"(?:bayaan_home_recents|bayaan_library|bayaan_uploads|'
    r'bayaan_recent_searches|bayaan_adhkar|bayaan_app_settings|bayaan_khatmah)"'
)

FORBIDDEN_SOURCE_RUNTIME_RE = re.compile(
    r"\b("
    r"EXPO_PUBLIC_[A-Z0-9_]*|"
    r"ProcessPhoenix|"
    r"PreviewBayaanRepository|"
    r"QuranCatalog|"
    r"BayaanAudioArbiter|"
    r"ReminderBootReceiver|BayaanReminderScheduler|"
    r"KhatmahContinueReadingWidgetProvider|"
    r"FallbackHifzEngine|HifzRecitationScreen|TilawaModelManager|"
    r"OnboardingScreen|OnboardingDefaults|"
    r"JsonLocaleStore|AppSettingsStore|BayaanApiClient|BayaanDownloadManager|"
    r"LibraryStore|CollectionLogic|CollectionSections|ListeningHistoryRecorder|"
    r"UploadStore|ShareCardPlanner|ShareThemes|"
    r"HomeLogic|HomeStrings|HomeKit|HomeSections|BayaanNowHero|"
    r"RecentSearchStore|SearchQueryClassifier|"
    r"AdhkarCatalog|AdhkarProgressStore|TasbihState|"
    r"SurahBrowse|ReciterFilters|SurahDownloader|"
    r"DailyVerseWidgetProvider|QuickAdhkarWidgetProvider|BayaanWidgetProvider|"
    r"WidgetStateStore|WidgetUpdateReceiver|WidgetUpdateScheduler|AyahCatalog|"
    r"LocalPersistence|TajweedRules|MushafMetadata|MushafReadingThemes|"
    r"SettingsPages|DefaultMushafStudyDataSource|CanonicalAyahThemesCatalog|"
    r"MutashabihatDiffHelper|DefaultBookmarkFolders|AutoScrollState|BookmarkFolder"
    r")\b"
)

FORBIDDEN_KHATMAH_DECL_OR_ROUTE_RE = re.compile(
    r"(\b(?:class|object|interface|enum\s+class|data\s+class)\s+\w*Khatmah\w*|"
    r"\bBayaanRoutes\.KHATMAH\b|bayaan://khatmah|\bui\.khatmah\b)",
    re.IGNORECASE,
)

FORBIDDEN_SO_RE_BASE = (
    r"^(?:"
    r"libreactnative.*|"
    r"libreact_.*|"
    r"libhermes.*|"
    r"libjsi.*|"
    r"libjscexecutor.*|"
    r"libjsc.*|"
    r"libfbjni.*|"
    r"libskia.*|"
    r"libreanimated.*|"
    r"libworklets.*|"
    r"libyoga.*|"
    r"libfabricjni.*|"
    r"libturbomodule.*|"
    r"libexpo.*|"
    r"libfolly.*|"
    r"libglog.*|"
    r"libmmkv.*"
    r")\.so$"
)

FORBIDDEN_SO_ONNX_RE = r"^libonnxruntime.*\.so$"

FORBIDDEN_ARCHIVE_ENTRY_RE = re.compile(
    r"(?:^|/)(?:index\.android\.bundle(?:\.map)?|main\.jsbundle(?:\.map)?|"
    r"widget_ayat\.json|expo-[^/]+|node_modules(?:/|$)|.*processphoenix.*)|"
    r"\.(?:jsbundle(?:\.map)?|hbc|hermes|jsx?|tsx?)$",
    re.IGNORECASE,
)

FORBIDDEN_MANIFEST_COMPONENT_RE = re.compile(
    r"(?:com\.facebook\.react|"
    + FORBIDDEN_EXPO_MODULES
    + r"|host\.exp|processphoenix|"
    r"Khatmah|ReminderBootReceiver|"
    r"DailyVerseWidgetProvider|QuickAdhkarWidgetProvider|WidgetUpdateReceiver|"
    r"BayaanWidgetProvider|PreviewBayaanRepository|QuranCatalog|BayaanAudioArbiter)",
    re.IGNORECASE,
)

ALLOWED_DEX_STRINGS = frozenset(
    {
        "com.facebook.react.modules.i18nmanager.I18nUtil",
        "com.facebook.react.modules.i18nmanager.I18nUtil.xml",
    }
)


def build_forbidden_so_regex(allow_recitation: bool) -> re.Pattern[str]:
    if allow_recitation:
        return re.compile(FORBIDDEN_SO_RE_BASE, re.IGNORECASE)
    return re.compile(f"(?:{FORBIDDEN_SO_RE_BASE})|(?:{FORBIDDEN_SO_ONNX_RE})", re.IGNORECASE)


def build_forbidden_dex_regex(allow_recitation: bool) -> re.Pattern[str]:
    parts = [
        r"Lcom/facebook/react/",
        r"Lcom/facebook/hermes/",
        r"Lcom/facebook/jni/",
        r"Lcom/facebook/yoga/",
        r"Lcom/facebook/soloader/",
        FORBIDDEN_EXPO_DEX_TYPE,
        r"Lhost/exp/",
        r"Lorg/chromium/",
        r"Lcom/jakewharton/processphoenix/",
        r"Lcom/swmansion/reanimated/",
        r"Lcom/shopify/reactnative/skia/",
        r"Lcom/bayaan/nativeapp/.*Khatmah",
        r"KhatmahContinueReadingWidgetProvider",
        r"ReminderBootReceiver|BayaanReminderScheduler",
        r"PreviewBayaanRepository",
        r"QuranCatalog",
        r"BayaanAudioArbiter",
        r"FallbackHifzEngine|HifzRecitationScreen|TilawaModelManager",
        r"OnboardingScreen|OnboardingDefaults",
        r"JsonLocaleStore|AppSettingsStore|BayaanApiClient|BayaanDownloadManager",
        r"LibraryStore|CollectionLogic|CollectionSections|ListeningHistoryRecorder",
        r"UploadStore|ShareCardPlanner|ShareThemes|HomeLogic|HomeStrings|HomeKit|BayaanNowHero",
        r"Lcom/bayaan/nativeapp/ui/home/HomeSections(?:Kt)?[$;]",
        r"RecentSearchStore|SearchQueryClassifier|AdhkarCatalog|AdhkarProgressStore|TasbihState",
        r"Lcom/bayaan/nativeapp/ui/surahs/SurahBrowse[;$]",
        r"ReciterFilters|SurahDownloader",
        r"DailyVerseWidgetProvider|QuickAdhkarWidgetProvider|BayaanWidgetProvider",
        r"WidgetStateStore|WidgetUpdateReceiver|WidgetUpdateScheduler|AyahCatalog",
        r"LocalPersistence|TajweedRules|MushafMetadata|MushafReadingThemes",
        r"Lcom/bayaan/nativeapp/ui/settings/SettingsPages(?:Kt)?[$;]",
        r"DefaultMushafStudyDataSource|CanonicalAyahThemesCatalog|MutashabihatDiffHelper|DefaultBookmarkFolders",
        r"AutoScrollState|BookmarkFolder",
    ]
    if not allow_recitation:
        parts.append(r"Lai/onnxruntime/")
    return re.compile("|".join(parts), re.IGNORECASE)


def build_forbidden_dex_string_regex(allow_recitation: bool) -> re.Pattern[str]:
    parts = [
        r"EXPO_PUBLIC_",
        r"(?:^|/)index\.android\.bundle\b",
        r"\blibreactnative\b",
        r"\blibhermes\b",
        r"\blibjsi\b",
        r"\blibfbjni\b",
        r"\blibskia\b",
        r"\blibreanimated\b",
        r"\blibworklets\b",
        r"com\.jakewharton\.processphoenix",
        FORBIDDEN_EXPO_MODULES,
        r"com\.facebook\.react\.",
    ]
    if not allow_recitation:
        parts.append(r"\blibonnxruntime\b")
    return re.compile("|".join(parts), re.IGNORECASE)


def build_forbidden_mapping_regex(allow_recitation: bool) -> re.Pattern[str]:
    parts = [
        r"^com\.facebook\.react\.",
        r"^com\.facebook\.hermes\.",
        r"^com\.facebook\.jni\.",
        r"^com\.facebook\.yoga\.",
        r"^com\.facebook\.soloader\.",
        "^" + FORBIDDEN_EXPO_MODULES,
        r"^host\.exp\.",
        r"^org\.chromium\.",
        r"^com\.jakewharton\.processphoenix\.",
        r"^com\.swmansion\.reanimated\.",
        r"^com\.shopify\.reactnative\.skia\.",
        r"^com\.bayaan\.nativeapp\..*Khatmah",
        r"KhatmahContinueReadingWidgetProvider",
        r"ReminderBootReceiver|BayaanReminderScheduler",
        r"PreviewBayaanRepository",
        r"QuranCatalog",
        r"BayaanAudioArbiter",
        r"FallbackHifzEngine|HifzRecitationScreen|TilawaModelManager",
        r"OnboardingScreen|OnboardingDefaults",
        r"JsonLocaleStore|AppSettingsStore|BayaanApiClient|BayaanDownloadManager",
        r"LibraryStore|CollectionLogic|CollectionSections|ListeningHistoryRecorder",
        r"UploadStore|ShareCardPlanner|ShareThemes|HomeLogic|HomeStrings|HomeKit|BayaanNowHero",
        r"^com\.bayaan\.nativeapp\.ui\.home\.HomeSections(?:Kt)?(?:\$|$)",
        r"RecentSearchStore|SearchQueryClassifier|AdhkarCatalog|AdhkarProgressStore|TasbihState",
        r"^com\.bayaan\.nativeapp\.ui\.surahs\.SurahBrowse(?:\$|$)",
        r"ReciterFilters|SurahDownloader",
        r"DailyVerseWidgetProvider|QuickAdhkarWidgetProvider|BayaanWidgetProvider",
        r"WidgetStateStore|WidgetUpdateReceiver|WidgetUpdateScheduler|AyahCatalog",
        r"LocalPersistence|TajweedRules|MushafMetadata|MushafReadingThemes",
        r"^com\.bayaan\.nativeapp\.ui\.settings\.SettingsPages(?:Kt)?(?:\$|$)",
        r"DefaultMushafStudyDataSource|CanonicalAyahThemesCatalog|MutashabihatDiffHelper|DefaultBookmarkFolders",
        r"AutoScrollState|BookmarkFolder",
    ]
    if not allow_recitation:
        parts.append(r"^ai\.onnxruntime\.")
    return re.compile("|".join(parts), re.IGNORECASE)
