//! Search normalization, navigation parsing, surah names and labels.

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

use bayaan_models::{MushafScript, RewayahId, VerseKey};
use bayaan_quran::{
    NavigationCommand, fold_digits, normalize_arabic, normalize_quran_query, normalize_search_text,
    parse_navigation_command, parse_navigation_command_for_script, parse_rewayah, parse_verse_key,
    resolve_surah_by_name, rewayah_meta, strip_arabic_diacritics, to_search_key,
};

#[test]
fn multi_script_normalization_arabic_urdu_bengali_devanagari_turkish() {
    // Arabic tashkeel, tatweel, dagger alif, alef, taa marbuta, yaa
    assert_eq!(
        strip_arabic_diacritics("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"),
        "بسم ٱلله ٱلرحمن ٱلرحيم"
    );
    assert_eq!(
        normalize_arabic("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ"),
        "بسم الله الرحمن الرحيم"
    );
    assert_eq!(normalize_arabic("أ إ آ ٱ ة ى ی"), "ا ا ا ا ه ي ي");

    // Urdu / Persian / Pashto keyboard letter folding
    assert_eq!(
        normalize_arabic("ک پ ٹ چ ڈ ڑ ژ گ ں ہ ھ ے"),
        "ك ب ت ج د ر ز ك ن ه ه ي"
    );
    assert_eq!(normalize_arabic("سورۃ البقرہ"), "سوره البقره");
    assert_eq!(normalize_arabic("صفحہ ۵۰"), "صفحه 50");

    // Multi-script digit folding: Eastern Arabic, Extended Arabic/Urdu, Bengali, Devanagari
    assert_eq!(fold_digits("٠١٢٣٤٥٦٧٨٩"), "0123456789");
    assert_eq!(fold_digits("۰۱۲۳۴۵۶۷۸۹"), "0123456789");
    assert_eq!(fold_digits("০১২৩৪৫৬৭৮৯"), "0123456789");
    assert_eq!(fold_digits("०१२३४५६७८९"), "0123456789");

    // Turkish dotless ı / dotted İ + Latin diacritic folding
    assert_eq!(
        normalize_search_text("IŞIK İSTANBUL CÜZ"),
        "isik istanbul cuz"
    );
    assert_eq!(normalize_search_text("Al-Mā'idah Café"), "al-ma'idah cafe");
    assert_eq!(to_search_key("Al-Ma'idah!"), "al maidah");
    assert_eq!(to_search_key("جزء عمّ"), "جز عم");
    assert_eq!(to_search_key("المؤمنون الملائكة"), "المومنون الملايكه");

    // Bengali vowel matras preserved inside search keys
    assert_eq!(normalize_search_text("পারা ৩০"), "পারা 30");
    assert_eq!(to_search_key("সূরা ৩৬"), "সূরা 36");

    // Quran text query normalization (pasted verse numbers & decorations stripped)
    assert_eq!(
        normalize_quran_query("۞ بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ ۝١"),
        "بسم الله الرحمن الرحيم"
    );
    assert_eq!(
        normalize_quran_query("ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ ﴿٢﴾"),
        "الحمد لله رب العلمين"
    );
}

#[test]
fn multi_language_navigation_command_parser() {
    // Verse coordinates in ASCII and localized numerals
    assert_eq!(
        parse_navigation_command("2:255"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("٢:٢٥٥"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("۲:۲۵۵"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("২:২৫৫"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("२:२५५"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(parse_navigation_command("2:287"), None);
    assert_eq!(parse_navigation_command("115:1"), None);

    // Juz commands across languages
    for input in [
        "juz 30",
        "para 30",
        "پارہ ۳۰",
        "cüz 30",
        "cuz 30",
        "পারা ৩০",
        "জুজ ৩০",
        "جزء ٣٠",
        "الجزء 30",
        "juzuk 30",
        "джуз 30",
        "पारा ३०",
        "जुज़ ३०",
        "juz amma",
        "cüz amme",
        "جزء عم",
        "পারা আম্মা",
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Juz(30)),
            "failed for input {input:?}"
        );
    }
    assert_eq!(
        parse_navigation_command("juz tabarak"),
        Some(NavigationCommand::Juz(29))
    );
    assert_eq!(parse_navigation_command("juz 31"), None);
    assert_eq!(parse_navigation_command("juz 0"), None);

    // Page commands across languages
    for (input, expected) in [
        ("page 50", 50),
        ("pg 50", 50),
        ("صفحة 50", 50),
        ("صفحہ ۵۰", 50),
        ("برگ ۵۰", 50),
        ("ص ٥٠", 50),
        ("halaman 10", 10),
        ("muka surat 10", 10),
        ("sayfa 42", 42),
        ("পৃষ্ঠা ৫০", 50),
        ("страница 12", 12),
        ("पृष्ठ १०", 10),
        ("seite 604", 604),
        ("página 1", 1),
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Page(expected)),
            "failed for input {input:?}"
        );
    }

    // Script-aware page limit (strictly 604 across all Mushaf scripts)
    assert_eq!(
        parse_navigation_command_for_script("page 605", MushafScript::Madani1421),
        None
    );
    assert_eq!(
        parse_navigation_command_for_script("page 605", MushafScript::IndoPak),
        None
    );
    assert_eq!(
        parse_navigation_command_for_script("page 604", MushafScript::IndoPak),
        Some(NavigationCommand::Page(604))
    );
    assert_eq!(parse_navigation_command("page 605"), None);
    assert_eq!(parse_navigation_command("page 0"), None);

    // Surah commands across languages (by number and by name)
    assert_eq!(
        parse_navigation_command("سورة البقرة"),
        Some(NavigationCommand::Surah(2))
    );
    assert_eq!(
        parse_navigation_command("سورۃ البقرہ"),
        Some(NavigationCommand::Surah(2))
    );
    assert_eq!(
        parse_navigation_command("sourate 18"),
        Some(NavigationCommand::Surah(18))
    );
    assert_eq!(
        parse_navigation_command("sure 36"),
        Some(NavigationCommand::Surah(36))
    );
    assert_eq!(
        parse_navigation_command("সূরা ৩৬"),
        Some(NavigationCommand::Surah(36))
    );
    assert_eq!(
        parse_navigation_command("сура 112"),
        Some(NavigationCommand::Surah(112))
    );
    assert_eq!(
        parse_navigation_command("सूरह 1"),
        Some(NavigationCommand::Surah(1))
    );
    assert_eq!(
        parse_navigation_command("surah e yaseen"),
        Some(NavigationCommand::Surah(36))
    );
    assert_eq!(
        parse_navigation_command("sourate al-kahf"),
        Some(NavigationCommand::Surah(18))
    );
    assert_eq!(
        parse_navigation_command("bakara suresi"),
        Some(NavigationCommand::Surah(2))
    );
    assert_eq!(
        parse_navigation_command("yasin surah"),
        Some(NavigationCommand::Surah(36))
    );
    assert_eq!(
        parse_navigation_command("سورة البقرة ٢٥٥"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("سورة البقرة آية 255"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(
        parse_navigation_command("آية الكرسي"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255
        }))
    );
    assert_eq!(parse_navigation_command("surah 115"), None);

    // Ayah & Hizb commands
    assert_eq!(
        parse_navigation_command("ayah 255"),
        Some(NavigationCommand::AyahInCurrentSurah(255))
    );
    assert_eq!(
        parse_navigation_command("آية ٧"),
        Some(NavigationCommand::AyahInCurrentSurah(7))
    );
    assert_eq!(
        parse_navigation_command("verset 18"),
        Some(NavigationCommand::AyahInCurrentSurah(18))
    );
    assert_eq!(
        parse_navigation_command("আয়াত ৫"),
        Some(NavigationCommand::AyahInCurrentSurah(5))
    );
    assert_eq!(
        parse_navigation_command("আ\u{09AF}\u{09BC}াত ৫"),
        Some(NavigationCommand::AyahInCurrentSurah(5))
    );
    assert_eq!(
        parse_navigation_command("hizb 60"),
        Some(NavigationCommand::Hizb(60))
    );
    assert_eq!(
        parse_navigation_command("حزب ١"),
        Some(NavigationCommand::Hizb(1))
    );
    assert_eq!(parse_navigation_command("hizb 61"), None);

    // Bare surah name lookup + non-command rejection
    assert_eq!(resolve_surah_by_name("Al-Fatihah"), Some(1));
    assert_eq!(resolve_surah_by_name("الفاتحة"), Some(1));
    assert_eq!(resolve_surah_by_name("yaseen"), Some(36));
    assert_eq!(parse_navigation_command(""), None);
    assert_eq!(parse_navigation_command("mercy and guidance"), None);
    assert_eq!(
        parse_verse_key("2:255"),
        Ok(VerseKey {
            surah: 2,
            ayah: 255
        })
    );
}

// @ai-start
#[test]
fn navigation_accepts_any_article_spelling() {
    for (input, id) in [
        ("surah al-rahman", 55),
        ("alrahman", 55),
        ("alwaqia", 56),
        ("adduha", 93),
        ("surah assajda", 32),
        ("alnisa", 4),
        ("al-nisa", 4),
        ("surah al-nur", 24),
        ("surah al-waqia", 56),
        ("surah ad-duha", 93),
        ("surah as-sajda", 32),
        ("surah at-tawba", 9),
        ("surah dhariyat", 51),
        ("al-ala", 87),
        ("al imran", 3),
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Surah(id)),
            "{input}"
        );
    }
    assert_eq!(
        parse_navigation_command("al-rahman 13"),
        Some(NavigationCommand::Verse(VerseKey {
            surah: 55,
            ayah: 13
        }))
    );
    for input in ["al", "anas", "arabic", "alnashr"] {
        assert_eq!(parse_navigation_command(input), None, "{input}");
    }
    assert_eq!(parse_navigation_command("surah al-unknown"), None);
}

#[test]
fn every_catalogue_surah_name_resolves_to_itself() {
    for entry in bayaan_quran::all_surahs() {
        assert_eq!(resolve_surah_by_name(&entry.name), Some(entry.id));
        assert_eq!(resolve_surah_by_name(&entry.name_arabic), Some(entry.id));
    }
}

#[test]
fn navigation_accepts_alternate_surah_names() {
    for (input, id) in [
        ("سورة الحمد", 1),
        ("سورة بني إسرائيل", 17),
        ("سورة المؤمن", 40),
        ("سورة المؤمنون", 23),
        ("surah qital", 47),
        ("سورة القتال", 47),
        ("surah az-zariyat", 51),
        ("سورة تبارك", 67),
        ("surah al-mudassir", 74),
        ("surah ad-dahr", 76),
        ("سورة الدهر", 76),
        ("سورة عم", 78),
        ("سورة الانشراح", 94),
        ("سورة انشراح", 94),
        ("surah iqra", 96),
        ("سورة اقرأ", 96),
        ("surah at-takasur", 102),
        ("surah kausar", 108),
        ("surah al-kausar", 108),
        ("surah tabbat", 111),
        ("سورة اللهب", 111),
        ("سورة التوحيد", 112),
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Surah(id)),
            "{input}"
        );
    }
    // Without the surah word these stay juz shortcuts.
    for (input, juz) in [("تبارك", 29), ("tabarak", 29), ("عم", 30), ("amma", 30)] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Juz(juz)),
            "{input}"
        );
    }
}

#[test]
fn navigation_accepts_a_surah_name_joined_by_a_colon() {
    for input in [
        "البقرة:255",
        "البقرة ٢:٢٥٥",
        "baqarah: 255",
        "baqarah : 255",
        "Al-Baqarah 2:255",
        "surah al-baqarah 2:255",
        "سورة البقرة:255",
    ] {
        assert_eq!(
            parse_navigation_command(input),
            Some(NavigationCommand::Verse(VerseKey {
                surah: 2,
                ayah: 255
            })),
            "{input}"
        );
    }
    for input in ["Al-Baqarah 3:5", "البقرة:287", "unknown:5"] {
        assert_eq!(parse_navigation_command(input), None, "{input}");
    }
}

#[test]
fn duri_short_label_names_abu_amr() {
    let meta = rewayah_meta(RewayahId::Duri);
    assert_eq!(meta.short_name_en, "Al-Duri (Abu Amr)");
    assert_eq!(meta.short_name_arabic, "الدوري (أبو عمرو)");
    assert_eq!(parse_rewayah(meta.short_name_en), Ok(RewayahId::Duri));
}

#[test]
fn arabic_juz_label_uses_arabic_indic_digits() {
    use bayaan_quran::juz_display_name;
    assert_eq!(juz_display_name(1, true), "الجزء ١");
    assert_eq!(juz_display_name(29, true), "الجزء ٢٩");
    assert_eq!(juz_display_name(29, false), "Juz 29");
}
// @ai-end
