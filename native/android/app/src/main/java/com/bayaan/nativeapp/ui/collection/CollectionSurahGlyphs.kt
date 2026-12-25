package com.bayaan.nativeapp.ui.collection

/** Exact `surah_names.ttf` PUA codepoint mapping matching `develop-ref/utils/surahGlyphMap.ts`. */
fun collectionSurahGlyph(surahId: Int): String = COLLECTION_SURAH_GLYPH_MAP[surahId].orEmpty()

private val COLLECTION_SURAH_GLYPH_MAP: Map<Int, String> = mapOf(
    1 to "\uE904", 2 to "\uE905", 3 to "\uE906", 4 to "\uE907", 5 to "\uE908",
    6 to "\uE90B", 7 to "\uE90C", 8 to "\uE90D", 9 to "\uE90E", 10 to "\uE90F",
    11 to "\uE910", 12 to "\uE911", 13 to "\uE912", 14 to "\uE913", 15 to "\uE914",
    16 to "\uE915", 17 to "\uE916", 18 to "\uE917", 19 to "\uE918", 20 to "\uE919",
    21 to "\uE91A", 22 to "\uE91B", 23 to "\uE91C", 24 to "\uE91D", 25 to "\uE91E",
    26 to "\uE91F", 27 to "\uE920", 28 to "\uE921", 29 to "\uE922", 30 to "\uE923",
    31 to "\uE924", 32 to "\uE925", 33 to "\uE926", 34 to "\uE92E", 35 to "\uE92F",
    36 to "\uE930", 37 to "\uE931", 38 to "\uE909", 39 to "\uE90A", 40 to "\uE927",
    41 to "\uE928", 42 to "\uE929", 43 to "\uE92A", 44 to "\uE92B", 45 to "\uE92C",
    46 to "\uE92D", 47 to "\uE932", 48 to "\uE902", 49 to "\uE933", 50 to "\uE934",
    51 to "\uE935", 52 to "\uE936", 53 to "\uE937", 54 to "\uE938", 55 to "\uE939",
    56 to "\uE93A", 57 to "\uE93B", 58 to "\uE93C", 59 to "\uE900", 60 to "\uE901",
    61 to "\uE941", 62 to "\uE942", 63 to "\uE943", 64 to "\uE944", 65 to "\uE945",
    66 to "\uE946", 67 to "\uE947", 68 to "\uE948", 69 to "\uE949", 70 to "\uE94A",
    71 to "\uE94B", 72 to "\uE94C", 73 to "\uE94D", 74 to "\uE94E", 75 to "\uE94F",
    76 to "\uE950", 77 to "\uE951", 78 to "\uE952", 79 to "\uE93D", 80 to "\uE93E",
    81 to "\uE93F", 82 to "\uE940", 83 to "\uE953", 84 to "\uE954", 85 to "\uE955",
    86 to "\uE956", 87 to "\uE957", 88 to "\uE958", 89 to "\uE959", 90 to "\uE95A",
    91 to "\uE95B", 92 to "\uE95C", 93 to "\uE95D", 94 to "\uE95E", 95 to "\uE95F",
    96 to "\uE960", 97 to "\uE961", 98 to "\uE962", 99 to "\uE963", 100 to "\uE964",
    101 to "\uE965", 102 to "\uE966", 103 to "\uE967", 104 to "\uE968", 105 to "\uE969",
    106 to "\uE96A", 107 to "\uE96B", 108 to "\uE96C", 109 to "\uE96D", 110 to "\uE96E",
    111 to "\uE96F", 112 to "\uE970", 113 to "\uE971", 114 to "\uE972",
)
