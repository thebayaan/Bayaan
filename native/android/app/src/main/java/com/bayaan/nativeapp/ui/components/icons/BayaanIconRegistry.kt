package com.bayaan.nativeapp.ui.components.icons

import androidx.compose.ui.graphics.vector.ImageVector

/** Resolves the cached builder for [icon]; [filled] falls back to outline when no filled variant exists. */
internal fun resolveBayaanIcon(icon: BayaanIcon, filled: Boolean): ImageVector =
    when (icon) {
        BayaanIcon.Home -> if (filled) HomeFilledVector else HomeOutlineVector
        BayaanIcon.Search -> if (filled) SearchFilledVector else SearchOutlineVector
        BayaanIcon.Collection -> if (filled) CollectionFilledVector else CollectionOutlineVector
        BayaanIcon.Settings -> if (filled) SettingsFilledVector else SettingsOutlineVector
        BayaanIcon.Quran -> if (filled) QuranFilledVector else QuranOutlineVector
        BayaanIcon.Play -> PlayOutlineVector
        BayaanIcon.Pause -> PauseOutlineVector
        BayaanIcon.Previous -> PreviousOutlineVector
        BayaanIcon.Next -> NextOutlineVector
        BayaanIcon.SeekForward15 -> SeekForward15OutlineVector
        BayaanIcon.SeekBackward15 -> SeekBackward15OutlineVector
        BayaanIcon.Timer -> if (filled) TimerFilledVector else TimerOutlineVector
        BayaanIcon.Heart -> if (filled) HeartFilledVector else HeartOutlineVector
        BayaanIcon.Repeat -> RepeatOutlineVector
        BayaanIcon.RepeatAll -> RepeatAllOutlineVector
        BayaanIcon.RepeatOne -> RepeatOneOutlineVector
        BayaanIcon.Queue -> if (filled) QueueFilledVector else QueueOutlineVector
        BayaanIcon.Ambient -> if (filled) AmbientFilledVector else AmbientOutlineVector
        BayaanIcon.Shuffle -> ShuffleOutlineVector
        BayaanIcon.Download -> DownloadOutlineVector
        BayaanIcon.Playlist -> PlaylistOutlineVector
        BayaanIcon.Check -> CheckOutlineVector
        BayaanIcon.Trash -> TrashOutlineVector
        BayaanIcon.Microphone -> MicrophoneOutlineVector
        BayaanIcon.Tafseer -> TafseerOutlineVector
        BayaanIcon.Highlight -> HighlightOutlineVector
        BayaanIcon.Star -> if (filled) StarFilledVector else StarOutlineVector
        BayaanIcon.Makkah -> MakkahOutlineVector
        BayaanIcon.Madinah -> MadinahOutlineVector
        BayaanIcon.Share -> ShareOutlineVector
        BayaanIcon.Copy -> CopyOutlineVector
        BayaanIcon.Sun -> SunOutlineVector
        BayaanIcon.Moon -> MoonOutlineVector
        BayaanIcon.Tasbih -> TasbihOutlineVector
        BayaanIcon.ReaderOptions -> ReaderOptionsOutlineVector
        BayaanIcon.ChevronDown -> ChevronDownOutlineVector
        BayaanIcon.ChevronRight -> ChevronRightOutlineVector
        BayaanIcon.ChevronLeft -> ChevronLeftOutlineVector
        BayaanIcon.Close -> CloseOutlineVector
        BayaanIcon.MoreHorizontal -> MoreHorizontalOutlineVector
        BayaanIcon.Locate -> LocateOutlineVector
        BayaanIcon.Stop -> StopOutlineVector
        BayaanIcon.ArrowBack -> ArrowBackOutlineVector
        BayaanIcon.Hifz -> if (filled) HifzFilledVector else HifzOutlineVector
        BayaanIcon.Plus -> PlusOutlineVector
        BayaanIcon.Menu -> MenuOutlineVector
        BayaanIcon.Sidebar -> SidebarOutlineVector
        BayaanIcon.Logo -> LogoVector
    }

/** Icons that ship a distinct filled variant in production `Icons.tsx`. */
internal val BayaanIconsWithFilledVariant: Set<BayaanIcon> =
    setOf(
        BayaanIcon.Home,
        BayaanIcon.Search,
        BayaanIcon.Collection,
        BayaanIcon.Settings,
        BayaanIcon.Quran,
        BayaanIcon.Timer,
        BayaanIcon.Heart,
        BayaanIcon.Queue,
        BayaanIcon.Ambient,
        BayaanIcon.Star,
        BayaanIcon.Hifz,
    )
