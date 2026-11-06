/* eslint-env browser */
// Shared renderer for the #531 mock set. Reads the URL query and draws one
// screen of one option. Strings: existing keys from i18n/locales/{en,ar}/qariah.json,
// collection.json and common.json; `new string` entries are marked in brief.md.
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

  // Arabic-Indic digits (design-rules R5: through i18n/format.ts in the app).
  function nd(n) {
    var s = String(n);
    return rtl
      ? s.replace(/[0-9]/g, function (d) {
          return '٠١٢٣٤٥٦٧٨٩'[+d];
        })
      : s;
  }
  // qariah:counts.surahs_* (ar): one, few (3–10), many (11–99), other.
  function surahCount(n) {
    if (!rtl) return n + (n === 1 ? ' surah' : ' surahs');
    if (n === 1) return 'سورة واحدة';
    var m = n % 100;
    return nd(n) + ' ' + (m >= 3 && m <= 10 ? 'سور' : 'سورة');
  }

  var S = rtl
    ? {
        memorize: 'احفظ معي',
        listen: 'استمع معي',
        rewayat: 'تصفّح حسب الرواية',
        country: 'تصفّح حسب البلد',
        followAlong: 'المتابعة مع التلاوة',
        memorizeA11y: 'احفظ معي: قارئة للتعلّم منها',
        tabListen: 'الاستماع',
        tabMushaf: 'المصحف',
        tabCollection: 'مكتبتي',
        tabSettings: 'الإعدادات',
        tabSearch: 'بحث',
        browseAll: 'تصفّح الكل',
        browseFor: 'تصفّح القارئات - الكهف',
        searchPh: 'ابحث عن قارئات…',
        all: 'الكل',
        rewayahOne: 'رواية واحدة',
        playAll: 'تشغيل الكل',
        shuffle: 'تشغيل عشوائي',
        favorited: 'مفضّلة',
        download: 'تنزيل',
        yasin: 'يس',
        hafs: 'حفص',
        warsh: 'ورش',
        qalon: 'قالون',
        murattal: 'مرتل',
        algeria: 'الجزائر',
        egypt: 'مصر',
        morocco: 'المغرب',
        indonesia: 'إندونيسيا',
        juz: 'الجزء ١',
        fatihah: '١. الفاتحة',
        opener: 'الفاتحة',
        makkah: 'مكة',
        baqarah: '٢. البقرة',
        cow: 'البقرة',
        madinah: 'المدينة',
        // bio_ar of the catalog, word for word
        bioZaynab: 'حافظة، شيخة، حاصلة على إجازات، معلّمة قرآن، دكتوراه',
        bioWadouda: 'رحمها الله',
        play: 'تشغيل',
        back: 'رجوع',
        share: 'مشاركة',
        search: 'بحث',
        filter: 'تصفية',
        options: 'خيارات',
      }
    : {
        memorize: 'Memorize with me',
        listen: 'Listen with me',
        rewayat: 'Browse by Rewaya',
        country: 'Browse by Country',
        followAlong: 'Follow Along',
        memorizeA11y: 'Memorize with me: a qariah to learn from',
        tabListen: 'Listen',
        tabMushaf: 'Mushaf',
        tabCollection: 'Collection',
        tabSettings: 'Settings',
        tabSearch: 'Search',
        browseAll: 'Browse All',
        browseFor: 'Browse Qariahs - Al-Kahf',
        searchPh: 'Search qariahs...',
        all: 'All',
        rewayahOne: '1 rewayah',
        playAll: 'Play all',
        shuffle: 'Shuffle',
        favorited: 'Favorited',
        download: 'Download',
        yasin: 'Ya-Sin',
        hafs: 'Hafs',
        warsh: 'Warsh',
        qalon: 'Qalon',
        murattal: 'Murattal',
        algeria: 'Algeria',
        egypt: 'Egypt',
        morocco: 'Morocco',
        indonesia: 'Indonesia',
        juz: 'JUZ 1',
        fatihah: '1. Al-Fatihah',
        opener: 'The Opener',
        makkah: 'Makkah',
        baqarah: '2. Al-Baqarah',
        cow: 'The Cow',
        madinah: 'Madinah',
        bioZaynab: 'Hafitha, Shaykha, Ijazaat, Quran Teacher, Ph.D',
        bioWadouda: 'رحمها الله',
        play: 'Play',
        back: 'Back',
        share: 'Share',
        search: 'Search',
        filter: 'Filter',
        options: 'Options',
      };

  // Real reciters (assets/data/catalog.json: name, name_arabic, recitationsCount, rewayat, country).
  // The tags are examples for the mocks (brief.md, Content).
  var R = {
    zaynab: {
      en: 'Zaynab Talha',
      ar: 'زينب طلحة',
      n: 114,
      rew: 'hafs',
      country: 'algeria',
      bio: 'bioZaynab',
      fa: true,
      mem: true,
    },
    maria: {
      en: 'Hajjah Maria Ulfah',
      ar: 'الحاجّة ماريا أولفا',
      n: 114,
      rew: 'hafs',
      mem: true,
    },
    wadouda: {
      en: 'Wadouda Badr رحمها الله (~1920s)',
      ar: 'ودودة بدر رحمها الله (عشرينيات القرن العشرين)',
      n: 1,
      rew: 'hafs',
      country: 'egypt',
      bio: 'bioWadouda',
      mem: true,
    },
    assiatou: {
      en: 'Assiatou Jallow',
      ar: 'آسية جالو',
      n: 24,
      rew: 'hafs',
      mem: true,
    },
    ramla: {en: 'Ramla Hasan', ar: 'رملة حسن', n: 85, rew: 'hafs'},
    somaya: {en: 'Somaya Ait Iguize', ar: 'سمية آيت إكيز', n: 80, rew: 'warsh'},
    muna: {
      en: 'Muna Abdifatar Abdifarah',
      ar: 'منى عبدي فاتار عبدي فرح',
      n: 63,
      rew: 'hafs',
    },
    atii: {en: "A'tii Qah Suhaimi", ar: 'عتيقة سهيمي', n: 27, rew: 'hafs'},
    bouchra: {en: 'Bouchra Ferhat', ar: 'بشرى فرحات', n: 42, rew: 'warsh'},
    khadija: {en: 'Khadija Azdad', ar: 'خديجة أزداد', n: 53, rew: 'warsh'},
  };
  function name(r) {
    return rtl ? r.ar : r.en;
  }
  // The card label (checklist A1): one interpolated key, qariah:a11y.reciterCard
  // "{{name}}, {{count}}, {{rewayah}}, {{tags}}", tags joined by formatList in the app.
  function cardLabel(r, withTags) {
    var sep = rtl ? '، ' : ', ';
    var parts = [name(r), surahCount(r.n), S[r.rew]];
    if (withTags) {
      if (r.fa) parts.push(S.followAlong);
      if (r.mem) parts.push(S.memorizeA11y);
    }
    return parts.join(sep);
  }

  // Icons: Feather (the app's family), inline stroke SVG. "Recite aloud" is the
  // owner's icon A: a person with two sound waves.
  var I = {
    user: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/></svg>',
    reciteAloud:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="9" cy="7" r="4"/><path d="M2 21v-2a4 4 0 0 1 4-4h6a4 4 0 0 1 4 4v2"/><path d="M17 8a3 3 0 0 1 0 5"/><path d="M19.5 5.5a7 7 0 0 1 0 10"/></svg>',
    locate:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="7"/><circle cx="12" cy="12" r="2"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3"/></svg>',
    play: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M7 5v14l11-7z"/></svg>',
    headphones:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 18v-6a9 9 0 0 1 18 0v6"/><path d="M21 19a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3zM3 19a2 2 0 0 0 2 2h1a2 2 0 0 0 2-2v-3a2 2 0 0 0-2-2H3z"/></svg>',
    book: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2z"/><path d="M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z"/></svg>',
    archive:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 8v13H3V8"/><path d="M1 3h22v5H1z"/><path d="M10 12h4"/></svg>',
    settings:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>',
    search:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="11" cy="11" r="8"/><path d="M21 21l-4.35-4.35"/></svg>',
    back: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M15 18l-6-6 6-6"/></svg>',
    share:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8"/><path d="M16 6l-4-4-4 4"/><path d="M12 2v13"/></svg>',
    sliders:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6"/></svg>',
    shuffle:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M16 3h5v5M4 20L21 3M21 16v5h-5M15 15l6 6M4 4l5 5"/></svg>',
    star: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01z"/></svg>',
    download:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="10"/><path d="M12 8v8M8 12l4 4 4-4"/></svg>',
    heart:
      '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z"/></svg>',
    more: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><circle cx="5" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="19" cy="12" r="2"/></svg>',
  };
  // The back arrow mirrors under RTL (design-rules R2); the play triangle does not.
  var backIcon = rtl
    ? I.back.replace('M15 18l-6-6 6-6', 'M9 18l6-6-6-6')
    : I.back;

  // FollowAlongBadge shapes (design-rules §4): default = icon 9 + label 8 Medium; small = 18 pt circle, icon only.
  function badge(kind, small) {
    var label = kind === 'fa' ? S.followAlong : S.memorizeA11y;
    var text = kind === 'fa' ? S.followAlong : S.memorize;
    var ic = kind === 'fa' ? I.locate : I.reciteAloud;
    return (
      '<span class="badge' +
      (small ? ' small' : '') +
      '" role="img" aria-label="' +
      label +
      '">' +
      ic +
      (small ? '' : '<span>' + text + '</span>') +
      '</span>'
    );
  }
  function badgesOf(r, small) {
    if (!r.fa && !r.mem) return '';
    return (
      '<span class="badges">' +
      (r.fa ? badge('fa', small) : '') +
      (r.mem ? badge('mem', small) : '') +
      '</span>'
    );
  }
  function photo(cls) {
    return (
      '<div class="photo' +
      (cls ? ' ' + cls : '') +
      '" aria-hidden="true">' +
      I.user +
      '</div>'
    );
  }

  // A Listen row card (featured, 140). The badges sit on the subtitle line, small (C2, C3):
  // 140 pt holds no two labels.
  function rowCard(r, opt) {
    return (
      '<button class="rcard" aria-label="' +
      cardLabel(r, opt.chip) +
      '">' +
      photo() +
      '<div class="name">' +
      name(r) +
      '</div>' +
      '<div class="sub"><span class="subtext">' +
      surahCount(r.n) +
      ' · ' +
      S[r.rew] +
      '</span>' +
      (opt.chip ? badgesOf(r, true) : '') +
      '</div></button>'
    );
  }
  function section(title, cards) {
    return (
      '<div class="section-title"><span>' +
      title +
      '</span></div><div class="row">' +
      cards.join('') +
      '</div>'
    );
  }
  function plainRow(title, keys) {
    return section(
      title,
      keys.map(function (k) {
        return (
          '<div class="rcard rew">' +
          photo('rewphoto') +
          '<div class="name">' +
          S[k] +
          '</div></div>'
        );
      }),
    );
  }
  function bottom(active) {
    var mini =
      '<div class="mini"><div class="art" aria-hidden="true">' +
      I.user +
      '</div><div class="t"><b>' +
      S.yasin +
      '</b><span>' +
      name(R.zaynab) +
      '</span></div>' +
      '<button class="play" aria-label="' +
      S.play +
      '">' +
      I.play +
      '</button></div>';
    var tab = function (ic, label, on) {
      return (
        '<button class="tab' +
        (on ? ' on' : '') +
        '">' +
        ic +
        '<span>' +
        label +
        '</span></button>'
      );
    };
    var tabs =
      tab(I.headphones, S.tabListen, active === 'listen') +
      tab(I.book, S.tabMushaf) +
      tab(I.archive, S.tabCollection) +
      tab(I.settings, S.tabSettings);
    if (ios) {
      return (
        mini +
        '<div class="tabbar ios"><div class="tabs">' +
        tabs +
        '</div><button class="search" aria-label="' +
        S.tabSearch +
        '">' +
        I.search +
        '</button></div><div class="home"><i></i></div>'
      );
    }
    return (
      mini +
      '<div class="tabbar android">' +
      tabs +
      tab(I.search, S.tabSearch) +
      '</div>'
    );
  }
  function header(title, right) {
    return (
      '<div class="header"><button class="back" aria-label="' +
      S.back +
      '">' +
      backIcon +
      '</button>' +
      (title ? '<span class="title">' + title + '</span>' : '') +
      (right || '<span style="width:44px"></span>') +
      '</div>'
    );
  }

  // The Listen tab, scrolled so that the new row is the first title (homeRowConfig order:
  // ... newly-added-recitations, memorize-with-me, [listen-with-me], rewayat, country ...).
  function listenScreen(opt) {
    var h = '<div class="status"></div><div class="content">';
    h += section(
      S.memorize,
      [R.zaynab, R.maria, R.wadouda].map(function (r) {
        return rowCard(r, opt);
      }),
    );
    if (opt.twoRows) {
      h += section(
        S.listen,
        [R.ramla, R.somaya, R.muna].map(function (r) {
          return rowCard(r, opt);
        }),
      );
      h += plainRow(S.rewayat, ['hafs', 'warsh', 'qalon']);
    } else {
      h += plainRow(S.rewayat, ['hafs', 'warsh', 'qalon']);
      h += plainRow(S.country, ['algeria', 'morocco', 'indonesia']);
    }
    h += '</div>' + bottom('listen');
    return h;
  }

  // Browse All (components/browse/BrowseGrid.tsx + BrowseReciterCard.tsx: name 11 SemiBold,
  // info 9 at textSecondary 50 %, the badge on the secondary row).
  function gridScreen(opt) {
    var h =
      '<div class="status"></div>' +
      header(S.browseAll) +
      '<div class="content">';
    h +=
      '<div class="searchrow"><div class="search" role="search">' +
      I.search +
      '<span>' +
      S.searchPh +
      '</span></div><button class="filter" aria-label="' +
      S.filter +
      '">' +
      I.sliders +
      '</button></div>';
    // Chips: 32 pt tall with hitSlop 8 in RN (A5); the mock draws the visible chip.
    h +=
      '<div class="chips"><button class="chip">' +
      S.all +
      '</button><button class="chip outlined">Nafi\'</button><button class="chip outlined">Ibn Kathir</button><button class="chip outlined">Abu Amr</button></div>';
    var cards = [
      R.zaynab,
      R.assiatou,
      R.bouchra,
      R.maria,
      R.wadouda,
      R.ramla,
      R.somaya,
      R.atii,
      R.khadija,
    ];
    h +=
      '<div class="grid">' +
      cards
        .map(function (r) {
          return (
            '<button class="gcard" aria-label="' +
            cardLabel(r, opt.chip) +
            '">' +
            photo() +
            '<div class="meta"><div class="name">' +
            name(r) +
            '</div><div class="sub"><span class="subtext">' +
            S[r.rew] +
            '</span></div>' +
            (opt.chip
              ? '<div class="gbadges">' + badgesOf(r, false) + '</div>'
              : '') +
            '</div></button>'
          );
        })
        .join('') +
      '</div>';
    h += '</div>' + bottom('listen');
    return h;
  }

  // The reciter list of a surah (components/ReciterItem.tsx: image 50, name 14, the badge on the secondary row).
  function listScreen(opt) {
    var h =
      '<div class="status"></div>' +
      header(S.browseFor) +
      '<div class="content">';
    var rows = [
      R.zaynab,
      R.maria,
      R.wadouda,
      R.ramla,
      R.somaya,
      R.muna,
      R.assiatou,
      R.bouchra,
    ];
    h +=
      '<div class="list">' +
      rows
        .map(function (r) {
          return (
            '<div class="ritem"><button class="rmain" aria-label="' +
            cardLabel(r, opt.chip) +
            '">' +
            photo('rphoto') +
            '<span class="rtext"><span class="name">' +
            name(r) +
            '</span><span class="sub"><span class="subtext">' +
            S[r.rew] +
            ' · ' +
            surahCount(r.n) +
            '</span>' +
            (opt.chip ? badgesOf(r, false) : '') +
            '</span></span></button>' +
            '<button class="more" aria-label="' +
            S.options +
            '">' +
            I.more +
            '</button></div>'
          );
        })
        .join('') +
      '</div>';
    h += '</div>' + bottom('listen');
    return h;
  }

  // The reciter profile header as shipped (design-rules §11), with the tag line of option C.
  // The RTL cell shows the long Arabic name (S4).
  function profileScreen(opt) {
    var r = rtl ? R.wadouda : R.zaynab;
    var right =
      '<span class="right"><button class="ic" aria-label="' +
      S.share +
      '">' +
      I.share +
      '</button><button class="ic" aria-label="' +
      S.search +
      '">' +
      I.search +
      '</button></span>';
    var h =
      '<div class="status"></div>' +
      header('', right) +
      '<div class="content">';
    h +=
      '<div class="ph">' +
      photo('pphoto') +
      '<span class="counts">' +
      surahCount(r.n) +
      ' · ' +
      S.rewayahOne +
      '</span></div>';
    h += '<h1 class="pname">' + name(r) + '</h1>';
    h +=
      '<div class="prow"><span class="chip">' + S[r.country] + '</span></div>';
    if (opt.profileLine) {
      h +=
        '<div class="tagline"><span role="img" aria-label="' +
        S.memorizeA11y +
        '">' +
        I.reciteAloud +
        '<span>' +
        S.memorize +
        '</span></span>' +
        (r.fa
          ? '<span aria-hidden="true">·</span><span role="img" aria-label="' +
            S.followAlong +
            '">' +
            I.locate +
            '<span>' +
            S.followAlong +
            '</span></span>'
          : '') +
        '</div>';
    }
    h += '<div class="bio">' + S[r.bio] + '</div>';
    h +=
      '<button class="playall">' +
      I.play +
      '<span>' +
      S.playAll +
      '</span></button>';
    h +=
      '<div class="actions"><button class="chip outlined">' +
      I.shuffle +
      '<span>' +
      S.shuffle +
      '</span></button><button class="chip outlined">' +
      I.star +
      '<span>' +
      S.favorited +
      '</span></button><button class="chip outlined">' +
      I.download +
      '<span>' +
      S.download +
      '</span></button></div>';
    h +=
      '<div class="rewtab"><span>' +
      S.hafs +
      ' · ' +
      S.murattal +
      '</span></div>';
    h += '<div class="juz">' + S.juz + '</div>';
    var surah = function (n, t, place) {
      return (
        '<div class="srow"><span class="glyph" aria-hidden="true"></span><button class="smain" aria-label="' +
        n +
        ', ' +
        t +
        '"><span class="name">' +
        n +
        ' ' +
        I.heart +
        '</span><span class="sub">' +
        t +
        '</span><span class="place">' +
        place +
        '</span></button>' +
        '<button class="more" aria-label="' +
        S.options +
        '">' +
        I.more +
        '</button></div>'
      );
    };
    h +=
      surah(S.fatihah, S.opener, S.makkah) + surah(S.baqarah, S.cow, S.madinah);
    h += '</div>' + bottom('listen');
    return h;
  }

  window.renderMock = function (opt) {
    var screen = q.get('screen') || opt.main || 'listen';
    var root = document.getElementById('screen');
    if (screen === 'grid') root.innerHTML = gridScreen(opt);
    else if (screen === 'list') root.innerHTML = listScreen(opt);
    else if (screen === 'profile') root.innerHTML = profileScreen(opt);
    else root.innerHTML = listenScreen(opt);
  };
})();
