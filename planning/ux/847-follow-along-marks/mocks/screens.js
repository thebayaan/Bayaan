/* eslint-env browser */
// Shared renderer for the #847 mock set. Reads the URL query and draws one screen
// of one option: the reciter profile (scrolled to the surah list) or the Listen tab
// (scrolled to the "Follow Along" row).
// Strings: existing keys only (collection:followAlongBadge, home:followAlong,
// qariah:homeRows, home:sort, home:surahItem, common:counts, player:reciterProfile).
// Reciters and surahs: assets/data/catalog.json and data/surahData.json. Photos:
// cropped from device screenshots (Galaxy A10s, 3.2.5 build 4508) and the store set.
(function () {
  var q = new URLSearchParams(location.search);
  var theme = q.get('theme') === 'dark' ? 'dark' : 'light';
  var w = q.get('w') === 'iphone' ? 'iphone' : 'a10s';
  var rtl = q.get('dir') === 'rtl';
  var ios = w === 'iphone';
  var html = document.documentElement;
  html.setAttribute('data-theme', theme);
  html.setAttribute('data-w', w);
  html.setAttribute('dir', rtl ? 'rtl' : 'ltr');
  html.setAttribute('lang', rtl ? 'ar' : 'en');
  html.style.setProperty('--vw', (ios ? 393 : 360) + 'px');
  html.style.setProperty('--vh', (ios ? 852 : 760) + 'px');
  html.style.setProperty('--status-h', (ios ? 59 : 24) + 'px');
  var STATUS = ios ? 59 : 24;

  // Arabic-Indic digits (design-rules R5: through i18n/format.ts in the app).
  function nd(n) {
    var s = String(n);
    return rtl
      ? s.replace(/[0-9]/g, function (d) {
          return '٠١٢٣٤٥٦٧٨٩'[+d];
        })
      : s;
  }
  // home:surahItem.verses_* (ar): one, two, few (3-10), many (11-99), other.
  function verses(n) {
    if (!rtl) return n + (n === 1 ? ' verse' : ' verses');
    var m = n % 100;
    if (n === 1) return 'آية واحدة';
    if (n === 2) return 'آيتان';
    if (m >= 3 && m <= 10) return nd(n) + ' آيات';
    if (m >= 11) return nd(n) + ' آيةً';
    return nd(n) + ' آية';
  }
  // qariah:ayahRange.range
  function range(a, b) {
    return rtl ? 'الآيات ' + nd(a) + '–' + nd(b) : 'ayahs ' + a + '–' + b;
  }

  var S = rtl
    ? {
        followAlong: 'المتابعة مع التلاوة',
        rowTitle: 'المتابعة مع التلاوة',
        continueListening: 'متابعة الاستماع',
        clear: 'مسح',
        newlyAdded: 'التلاوات المضافة حديثًا',
        rewayat: 'تصفّح حسب الرواية',
        hafs: 'حفص',
        tab: 'حفص · مرتل',
        asc: 'تصاعدي',
        desc: 'تنازلي',
        rev: 'النزول',
        makkah: 'مكية',
        back: 'رجوع',
        share: 'مشاركة',
        search: 'بحث',
        lovedOnly: 'إظهار السور المفضلة فقط',
        viewMode: 'عرض الشبكة',
        more: 'خيارات إضافية',
        play: 'تشغيل',
        tabListen: 'الاستماع',
        tabMushaf: 'المصحف',
        tabCollection: 'مكتبتي',
        tabSettings: 'الإعدادات',
        tabSearch: 'بحث',
        juzAmma: 'جزء عمّ',
        juz: function (n) {
          return 'الجزء ' + nd(n);
        },
        min: function (n) {
          return nd(n) + ' د';
        },
      }
    : {
        followAlong: 'Follow Along',
        rowTitle: 'Follow Along',
        continueListening: 'Continue Listening',
        clear: 'Clear',
        newlyAdded: 'Newly Added Recitations',
        rewayat: 'Browse by Rewaya',
        hafs: 'Hafs',
        tab: 'Hafs · Murattal',
        asc: 'Asc',
        desc: 'Desc',
        rev: 'Rev',
        makkah: 'Makkah',
        back: 'Back',
        share: 'Share',
        search: 'Search',
        lovedOnly: 'Show loved surahs only',
        viewMode: 'Grid view',
        more: 'More options',
        play: 'Play',
        tabListen: 'Listen',
        tabMushaf: 'Mushaf',
        tabCollection: 'Collection',
        tabSettings: 'Settings',
        tabSearch: 'Search',
        juzAmma: "Juz 'Amma",
        juz: function (n) {
          return 'Juz ' + n;
        },
        min: function (n) {
          return n + 'm';
        },
      };

  // Qariahs (catalog: name, name_arabic) and their photos (mocks/img/).
  var R = {
    wardatun: {
      en: "Wardatun Nisa' Hasan",
      ar: 'وردة النساء حسن',
      img: 'wardatun-nisa-hasan',
    },
    zaynab: {en: 'Zaynab Talha', ar: 'زينب طلحة', img: 'zaynab-talha'},
    maria: {
      en: 'Hajjah Maria Ulfah',
      ar: 'الحاجّة ماريا أولفا',
      img: 'hajjah-maria-ulfah',
    },
    muna: {
      en: 'Muna Abdifatar Abdifarah',
      ar: 'منى عبدي فاتار عبدي فرح',
      img: 'muna-abdifatar-abdifarah',
    },
    atii: {en: "A'tii Qah Suhaimi", ar: 'عتيقة سهيمي', img: 'atii-qah-suhaimi'},
    // The longest name that can have follow-along at launch (33; Arabic 62): Hafs,
    // full surahs 1 and 50. The 40-character names have range files only.
    anwar: {
      en: 'Anwar Mansour رحمها الله (~2010s)',
      ar: 'أنوار منصور رحمها الله (العقد الثاني من القرن الحادي والعشرين)',
      img: 'anwar-mansour-2010s',
    },
    sabaha: {en: 'Sabaha Salik', ar: 'صباحة سالك', img: 'sabaha-salik'},
    samia: {en: 'Samia Mubarak', ar: 'سامية مبارك', img: 'samia-mubarak'},
  };
  // Surahs (data/surahData.json: name, name_arabic, translated_name_english, verses_count).
  var SU = {
    1: ['Al-Fatihah', 'الفاتحة', 'The Opener', 7],
    2: ['Al-Baqarah', 'البقرة', 'The Cow', 286],
    18: ['Al-Kahf', 'الكهف', 'The Cave', 110],
    31: ['Luqman', 'لقمان', 'Luqman', 34],
    36: ['Ya-Sin', 'يس', 'Ya Sin', 83],
    46: ['Al-Ahqaf', 'الأحقاف', 'The Wind-Curved Sandhills', 35],
    50: ['Qaf', 'ق', 'The Letter "Qaf"', 45],
    55: ['Ar-Rahman', 'الرحمن', 'The Beneficent', 78],
    67: ['Al-Mulk', 'الملك', 'The Sovereignty', 30],
    70: ["Al-Ma'arij", 'المعارج', 'The Ascending Stairways', 44],
    78: ['An-Naba', 'النبإ', 'The Tidings', 40],
    80: ["'Abasa", 'عبس', 'He Frowned', 42],
  };
  // utils/surahGlyphMap.ts (the SurahNames font)
  var GLYPH = {31: '', 36: '', 50: '', 70: '', 78: '', 80: ''};
  function nm(r) {
    return rtl ? r.ar : r.en;
  }
  function sn(n) {
    return rtl ? SU[n][1] : SU[n][0];
  }

  var I = {
    locate:
      '<svg viewBox="0 0 512 512" fill="none" stroke="currentColor" stroke-width="40" stroke-linecap="round" aria-hidden="true"><path d="M256 96V56M256 456v-40M256 112a144 144 0 1 0 144 144 144 144 0 0 0-144-144zM416 256h40M56 256h40"/></svg>',
    back: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><line x1="19" y1="12" x2="5" y2="12"/><polyline points="12 19 5 12 12 5"/></svg>',
    chevron:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="15 18 9 12 15 6"/></svg>',
    share:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8"/><polyline points="16 6 12 2 8 6"/><line x1="12" y1="2" x2="12" y2="15"/></svg>',
    search:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="8"/><path d="M21 21l-4.35-4.35"/></svg>',
    heart:
      '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z"/></svg>',
    grid: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="3" width="7" height="7"/><rect x="14" y="3" width="7" height="7"/><rect x="14" y="14" width="7" height="7"/><rect x="3" y="14" width="7" height="7"/></svg>',
    more: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><circle cx="5" cy="12" r="1.8"/><circle cx="12" cy="12" r="1.8"/><circle cx="19" cy="12" r="1.8"/></svg>',
    kaaba:
      '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 7l8-3 8 3v11l-8 3-8-3z" fill="currentColor"/><path d="M4 10l8 3 8-3" fill="none" stroke="var(--place-bg)" stroke-width="1.6"/></svg>',
    play: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M7 4.5v15l12.5-7.5z"/></svg>',
    headphones:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 18v-6a9 9 0 0 1 18 0v6"/><path d="M21 19a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3zM3 19a2 2 0 0 0 2 2h1a2 2 0 0 0 2-2v-3a2 2 0 0 0-2-2H3z"/></svg>',
    book: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2z"/><path d="M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z"/></svg>',
    archive:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 8v13H3V8"/><path d="M1 3h22v5H1z"/><path d="M10 12h4"/></svg>',
    settings:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>',
  };
  // The back arrow points to the leading edge (design-rules R2); the play triangle does not mirror.
  function mirror(svg) {
    return rtl
      ? '<span style="display:flex;transform:scaleX(-1)">' + svg + '</span>'
      : svg;
  }
  function img(r) {
    return '<img class="ph" alt="" src="img/' + r.img + '.jpg">';
  }

  // FollowAlongBadge: default (icon + "Follow Along") or small (icon only, 18 pt).
  function badge(small) {
    return (
      '<span class="fab' +
      (small ? ' small' : '') +
      '" aria-hidden="true">' +
      I.locate +
      (small ? '' : '<span>' + S.followAlong + '</span>') +
      '</span>'
    );
  }

  // ---------- the profile ----------
  function surahRow(n, sec, fa, opt) {
    var title = nd(n) + '. ' + sn(n);
    var secText = rtl ? verses(SU[n][3]) : SU[n][2];
    if (sec) secText += ' · ' + range(sec[0], sec[1]);
    // One accessibility element per row: the label gains "Follow Along" (an existing string),
    // in the reading order of the row: after the name for the icon (A), after the place chip
    // for the chip (B, C).
    var parts =
      fa && opt.mark === 'icon'
        ? [title, S.followAlong, secText, S.makkah]
        : [title, secText, S.makkah].concat(fa ? [S.followAlong] : []);
    var label = parts.join(rtl ? '، ' : ', ');
    var mark = fa && opt.mark === 'icon' ? badge(true) : '';
    var chip = fa && opt.mark === 'chip' ? badge(false) : '';
    return (
      '<div class="srow"><button class="splay" aria-label="' +
      label +
      '"><span class="sglyph" aria-hidden="true">' +
      GLYPH[n] +
      '</span><span class="sinfo"><span class="sname">' +
      title +
      mark +
      '</span><span class="ssec" style="display:block">' +
      secText +
      '</span><span class="schips"><span class="place">' +
      I.kaaba +
      S.makkah +
      '</span>' +
      chip +
      '</span></span></button><button class="sopt" aria-label="' +
      S.more +
      '">' +
      I.more +
      '</button></div>'
    );
  }
  function juz(label) {
    return '<div class="juz">' + label + '</div>';
  }
  function profileScreen(opt) {
    var sticky =
      '<div class="sticky"><div class="sh"><button class="ib glass" aria-label="' +
      S.back +
      '">' +
      mirror(ios ? I.chevron : I.back) +
      '</button><span class="ttl">' +
      nm(R.wardatun) +
      '</span><span class="pair"><button class="ib" aria-label="' +
      S.share +
      '">' +
      I.share +
      '</button><button class="ib" aria-label="' +
      S.search +
      '">' +
      I.search +
      '</button></span></div>' +
      '<div class="tabs-rew"><span class="t">' +
      S.tab +
      '</span></div>' +
      '<div class="controls"><span class="sorts"><button class="o on">' +
      S.asc +
      '</button><button class="o">' +
      S.desc +
      '</button><button class="o">' +
      S.rev +
      '</button></span><span class="rctl"><button class="heart" aria-label="' +
      S.lovedOnly +
      '">' +
      I.heart +
      '</button><button class="grid" aria-label="' +
      S.viewMode +
      '">' +
      I.grid +
      '</button></span></div></div>';
    // Wardatun Nisa' Hasan, Hafs: the full surahs (1, 36, 70, 78, 80-83) have follow-along;
    // the range files (3, 4, 17, 18, 30, 31, 50) do not (brief.md, Content).
    var list =
      surahRow(31, [20, 26], false, opt) +
      juz(S.juz(22)) +
      surahRow(36, null, true, opt) +
      juz(S.juz(26)) +
      surahRow(50, [30, 40], false, opt) +
      juz(S.juz(29)) +
      surahRow(70, null, true, opt) +
      juz(S.juzAmma) +
      surahRow(78, null, true, opt) +
      surahRow(80, null, true, opt);
    var top = STATUS + 56 + 40 + 42;
    return (
      sticky +
      '<div class="scroll" style="top:' +
      (top - 44) +
      'px">' +
      list +
      '</div>'
    );
  }

  // ---------- the Listen tab ----------
  function recentCard(r, n, mins, pct) {
    return (
      '<button class="card recent" aria-label="' +
      sn(n) +
      ', ' +
      nm(r) +
      '"><span class="rimg">' +
      img(r) +
      '</span><span class="rn">' +
      nm(r) +
      '</span><span class="box"><span class="s">' +
      sn(n) +
      '</span><span class="p">' +
      I.play +
      '<span class="tr"><i style="width:' +
      pct +
      '%"></i></span><span class="d">' +
      S.min(mins) +
      '</span></span></span></button>'
    );
  }
  function qariahCard(r) {
    // BrowseReciterCard as shipped: the rewayah label and FollowAlongBadge (default) on one line.
    return (
      '<button class="card qariah" aria-label="' +
      nm(r) +
      ', ' +
      S.hafs +
      ', ' +
      S.followAlong +
      '"><span class="img">' +
      img(r) +
      '</span><span class="meta"><span class="nm">' +
      nm(r) +
      '</span><span class="sub2"><span class="rw">' +
      S.hafs +
      '</span>' +
      badge(false) +
      '</span></span></button>'
    );
  }
  function recCard(n, r, rg) {
    // RecitationCard as in "Newly Added Recitations"; the label is qariah:a11y.playRecitation.
    var label = rtl
      ? 'تشغيل ' + sn(n) + ' بصوت ' + nm(r)
      : 'Play ' + sn(n) + ' by ' + nm(r);
    return (
      '<button class="card rec" aria-label="' +
      label +
      '"><span class="img">' +
      img(r) +
      '</span><span class="meta"><span class="nm">' +
      sn(n) +
      '</span><span class="qn">' +
      nm(r) +
      '</span>' +
      (rg ? '<span class="rg">' + range(rg[0], rg[1]) + '</span>' : '') +
      '</span></button>'
    );
  }
  function section(title, cards, extra) {
    return (
      '<div class="sec"><div class="sec-h"><span>' +
      title +
      '</span>' +
      (extra || '') +
      '</div><div class="cards">' +
      cards.join('') +
      '</div></div>'
    );
  }
  function listenScreen(opt) {
    var cl = section(
      S.continueListening,
      [
        recentCard(R.anwar, 50, 4, 10),
        recentCard(R.wardatun, 36, 19, 4),
        recentCard(R.zaynab, 67, 2, 80),
      ],
      '<button class="clear">' + S.clear + '</button>',
    );
    var fa =
      opt.row === 'recitations'
        ? [
            recCard(36, R.wardatun),
            recCard(50, R.anwar),
            recCard(67, R.zaynab),
            recCard(55, R.maria),
            recCard(18, R.atii),
          ]
        : [
            qariahCard(R.wardatun),
            qariahCard(R.anwar),
            qariahCard(R.zaynab),
            qariahCard(R.maria),
            qariahCard(R.muna),
          ];
    var na = [
      recCard(2, R.sabaha, [1, 141]),
      recCard(2, R.samia, [1, 59]),
      recCard(46, R.muna),
    ];
    var body =
      '<div id="cl">' +
      cl +
      '</div>' +
      section(S.rowTitle, fa) +
      section(S.newlyAdded, na) +
      '<div class="sec"><div class="sec-h"><span>' +
      S.rewayat +
      '</span></div></div>';
    // Scrolled: the "Follow Along" title sits under the last lines of "Continue Listening".
    var clH = 24 + 16 + 181 + 24;
    var visible = ios
      ? opt.row === 'recitations'
        ? 150
        : 172
      : opt.row === 'recitations'
        ? 92
        : 116;
    var top = STATUS + visible - clH;
    return '<div class="scroll" style="top:' + top + 'px">' + body + '</div>';
  }

  function bottom() {
    var mini =
      '<div class="mini"><span class="art">' +
      img(R.anwar) +
      '</span><span class="tx"><b>' +
      sn(50) +
      '</b><span>' +
      nm(R.anwar) +
      '</span></span><button class="pl" aria-label="' +
      S.play +
      '">' +
      I.play +
      '</button></div>';
    function tab(ic, label, on) {
      return (
        '<button class="tab' +
        (on ? ' on' : '') +
        '">' +
        ic +
        '<span>' +
        label +
        '</span></button>'
      );
    }
    if (ios) {
      return (
        mini +
        '<div class="tabbar"><div class="tabs">' +
        tab(I.headphones, S.tabListen, true) +
        tab(I.book, S.tabMushaf) +
        tab(I.archive, S.tabCollection) +
        tab(I.settings, S.tabSettings) +
        '</div><button class="srch" aria-label="' +
        S.tabSearch +
        '">' +
        I.search +
        '</button></div><div class="home"><i></i></div>'
      );
    }
    return (
      mini +
      '<div class="tabbar">' +
      tab(I.headphones, S.tabListen, true) +
      tab(I.book, S.tabMushaf) +
      tab(I.search, S.tabSearch) +
      tab(I.archive, S.tabCollection) +
      tab(I.settings, S.tabSettings) +
      '</div><div class="sysbar"></div>'
    );
  }

  window.renderMock = function (opt) {
    var screen = q.get('screen') || opt.main;
    var root = document.getElementById('screen');
    root.innerHTML =
      '<div class="status"></div>' +
      (screen === 'profile' ? profileScreen(opt) : listenScreen(opt)) +
      bottom();
  };
})();
