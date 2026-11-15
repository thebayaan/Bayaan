/* eslint-env browser */
// The #920 mock set: one renderer for the three files (current.html, A.html, B.html).
// Query: theme=light|dark, w=a10s|iphone, dir=rtl, screen=paradise (default)|recent.
// window.OPTION picks the name rule: 'current' (the shipped cut), 'A', 'B'.
(function () {
  const q = new URLSearchParams(location.search);
  const theme = q.get('theme') === 'dark' ? 'dark' : 'light';
  const w = q.get('w') === 'iphone' ? 'iphone' : 'a10s';
  const rtl = q.get('dir') === 'rtl';
  const screen = q.get('screen') === 'recent' ? 'recent' : 'paradise';
  const OPT = window.OPTION || 'current';
  const ios = w === 'iphone';
  const lang = rtl ? 'ar' : 'en';

  // moderateScale(n): n + (width / 350 * n - n) * 0.5 (utils/scale.ts).
  const vw = ios ? 393 : 360;
  const vh = ios ? 852 : 760;
  const f = 1 + (vw / 350 - 1) / 2;
  const px = n => `${(n * f).toFixed(2)}px`;

  const html = document.documentElement;
  html.lang = lang;
  html.dir = rtl ? 'rtl' : 'ltr';
  html.className = `theme-${theme}`;

  // ---- Strings (i18n/locales/{en,ar}, i18n/overrides) ----
  const S = {
    en: {
      continueListening: 'Continue Listening',
      clear: 'Clear',
      newlyAdded: 'Newly Added Recitations',
      fullQuran: 'Full Quran',
      honored: 'Honored Qariahs',
      paradise: 'Paradise Qariahs',
      eyebrow: 'START LISTENING',
      browseBy: 'Browse by',
      qariahs: 'Qariahs',
      surahs: 'Surahs',
      shuffle: 'Shuffle',
      tabs: ['Listen', 'Mushaf', 'Search', 'Collection', 'Settings'],
      play: 'Play',
    },
    ar: {
      continueListening: 'متابعة الاستماع',
      clear: 'مسح',
      newlyAdded: 'التلاوات المضافة حديثًا',
      fullQuran: 'القرآن كاملًا',
      honored: 'قارئات مكرَّمات',
      paradise: 'قارئات راحلات رحمهنّ الله',
      eyebrow: 'ابدأ الاستماع',
      browseBy: 'تصفّح حسب',
      qariahs: 'القارئات',
      surahs: 'السور',
      shuffle: 'تشغيل عشوائي',
      tabs: ['الاستماع', 'المصحف', 'بحث', 'مكتبتي', 'الإعدادات'],
      play: 'تشغيل',
    },
  }[lang];

  // ---- Catalog content (assets/data/catalog.json: name, name_arabic) ----
  const HAFS = {en: 'Hafs', ar: 'حفص'};
  const R = {
    wadouda: {
      en: 'Wadouda AlManialawia رحمها الله (~1920s)',
      ar: 'ودودة المنيلاوية رحمها الله (عشرينيات القرن العشرين)',
      cap: HAFS,
    },
    anwar: {
      en: 'Anwar Mansour رحمها الله (~2010s)',
      ar: 'أنوار منصور رحمها الله (العقد الثاني من القرن الحادي والعشرين)',
      cap: HAFS,
    },
    zahiyya: {
      en: 'Zahiyya Sharkas رحمها الله (~2010s)',
      ar: 'زاهية شركس رحمها الله (العقد الثاني من القرن الحادي والعشرين)',
      cap: {en: '4 rewayat available', ar: '٤ روايات متاحة'},
    },
    wadoudaBadr: {
      en: 'Wadouda Badr رحمها الله (~1920s)',
      ar: 'ودودة بدر رحمها الله (عشرينيات القرن العشرين)',
      cap: HAFS,
    },
    ruwaida: {en: 'Ruwaida Shabaan Khamis', ar: 'رويدة شعبان خميس', cap: HAFS},
    baraa: {en: "Bara'a Mahfouz", ar: 'براءة محفوظ', cap: HAFS},
    sondos: {en: 'Sondos Abu Jaish', ar: 'سندس أبو جيش', cap: HAFS},
    zaynab: {en: 'Zaynab Talha', ar: 'زينب طلحة', cap: HAFS},
    maria: {en: 'Hajjah Maria Ulfah', ar: 'الحاجّة ماريا أولفا', cap: HAFS},
    maryam: {
      en: 'Maryam from Elgo Academy',
      ar: 'مريم من أكاديمية <bdi>Elgo</bdi>',
      cap: {en: 'Spanish Translation', ar: 'ترجمة معاني القرآن بالإسبانية'},
    },
  };

  // ---- The helper the issue asks for (utils/qariahNameParts.ts), in JS ----
  // A display name = the name, then an optional honorific, then an optional "(…)" era note.
  const HONORIFIC = /^(.*?)\s+(رحمها الله)\s*(\([^)]*\))?\s*$/u;
  function nameParts(name) {
    const plain = name.replace(/<[^>]+>/g, '');
    const m = plain.match(HONORIFIC);
    if (!m) return {base: name, honorific: '', era: ''};
    return {
      base: m[1].trim(),
      honorific: m[2],
      era: m[3] ? m[3].slice(1, -1).trim() : '',
    };
  }
  const strip = s => s.replace(/<[^>]+>/g, '');

  // The name line of a card, by option.
  // ownElement: true only where the name sits outside every control (RecentReciterCard).
  function nameLine(r, cls, ownElement = false) {
    const full = r[lang];
    const p = nameParts(full);
    if (OPT === 'current' || !p.honorific) {
      return `<div class="nm ${cls}">${full}</div>`;
    }
    // A and B: the name cuts; the honorific stays whole. One accessibility element, full name.
    const a11y = ownElement ? ` role="text" aria-label="${strip(full)}"` : '';
    return (
      `<div class="nm split ${cls}"${a11y}>` +
      `<span class="base">${p.base}</span><span class="hon" lang="ar">${p.honorific}</span></div>`
    );
  }
  // The caption of a BrowseReciterCard. B adds the era note after the rewayah.
  function caption(r) {
    const cap = r.cap[lang];
    const p = nameParts(r[lang]);
    if (OPT === 'B' && p.era)
      return `<span data-short="${cap}">${cap} · ${p.era}</span>`;
    return cap;
  }

  // ---- Icons (Feather paths; the tab bar draws custom icons in the app) ----
  const svg = (d, extra = '') =>
    `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" ${extra}>${d}</svg>`;
  const I = {
    user: '<path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>',
    book: '<path d="M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2z"/><path d="M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z"/>',
    shuffle:
      '<polyline points="16 3 21 3 21 8"/><line x1="4" y1="20" x2="21" y2="3"/><polyline points="21 16 21 21 16 21"/><line x1="15" y1="15" x2="21" y2="21"/><line x1="4" y1="4" x2="9" y2="9"/>',
    headphones:
      '<path d="M3 18v-6a9 9 0 0 1 18 0v6"/><path d="M21 19a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3zM3 19a2 2 0 0 0 2 2h1a2 2 0 0 0 2-2v-3a2 2 0 0 0-2-2H3z"/>',
    search:
      '<circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/>',
    archive:
      '<polyline points="21 8 21 21 3 21 3 8"/><rect x="1" y="3" width="22" height="5"/><line x1="10" y1="12" x2="14" y2="12"/>',
    settings:
      '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>',
  };
  const playFilled =
    '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M7 4.5v15l12.5-7.5z" fill="currentColor"/></svg>';
  const profile = size =>
    svg(I.user, `style="width:${px(size)};height:${px(size)}"`);

  // ---- Cards ----
  function browseCard(r) {
    return (
      `<a class="bcard" href="#" role="button" aria-label="${strip(r[lang])}, ${
        r.cap[lang]
      }">` +
      `<div class="bimg">${profile(40)}</div>` +
      `<div class="bcontent">${nameLine(r, 'bname')}<div class="bcap">${caption(
        r,
      )}</div></div></a>`
    );
  }
  function recentCard(r, surah, left, progress) {
    const full = strip(r[lang]);
    return (
      `<div class="rcard">` +
      `<a class="rimg" href="#" aria-label="${full}">${profile(40)}</a>` +
      nameLine(r, 'rname', true) +
      `<button class="rzone" aria-label="${surah} · ${full}">` +
      `<div class="rsurah">${surah}</div>` +
      `<div class="rprog">${playFilled}<div class="rtrack"><div class="rfill" style="width:${progress}%"></div></div>` +
      `<span class="rtime">${left}</span></div></button></div>`
    );
  }
  // RecitationCard (Newly Added Recitations), 120 x 164: the surah, then the qariah name.
  function newCard(surah, r, range) {
    return (
      `<a class="bcard ncard" href="#" role="button" aria-label="${surah} · ${strip(
        r[lang],
      )}">` +
      `<div class="bimg">${profile(40)}</div><div class="bcontent ncontent">` +
      `<div class="bname">${surah}</div>${nameLine(
        r,
        'nname',
      )}<div class="bcap nrange">${range}</div></div></a>`
    );
  }
  const section = (title, body, action = '') =>
    `<section class="sec"><div class="sec-h"><h2 class="sec-t">${title}</h2>${action}</div><div class="row">${body}</div></section>`;

  // ---- Screens ----
  function paradise() {
    return (
      section(
        S.fullQuran,
        [R.zaynab, R.maria, R.maryam].map(browseCard).join(''),
      ) +
      section(
        S.honored,
        [R.ruwaida, R.baraa, R.sondos].map(browseCard).join(''),
      ) +
      section(
        S.paradise,
        [R.wadouda, R.wadoudaBadr, R.zahiyya].map(browseCard).join(''),
      )
    );
  }
  function recent() {
    const tile = (icon, color, label) =>
      `<a class="tile" href="#" role="button" aria-label="${label}">${svg(
        icon,
        `style="color:${color}"`,
      )}<span>${label}</span></a>`;
    const surah = rtl
      ? ['يوسف', 'يوسف', 'الفتح']
      : ['Yusuf', 'Yusuf', 'Al-Fath'];
    const left = rtl ? ['١٨ د', '٤١ ث', '١٢ د'] : ['18m', '41s', '12m'];
    return (
      `<section class="btop"><div class="eyebrow">${S.eyebrow}</div><h1 class="btitle">${S.browseBy}</h1>` +
      `<div class="tiles">${tile(I.user, '#2f5059', S.qariahs)}${tile(
        I.book,
        '#5645a1',
        S.surahs,
      )}${tile(I.shuffle, '#c97a3b', S.shuffle)}</div></section>` +
      section(
        S.continueListening,
        recentCard(R.anwar, surah[0], left[0], 22) +
          recentCard(R.wadouda, surah[1], left[1], 70) +
          recentCard(R.ruwaida, surah[2], left[2], 40),
        `<button class="sec-a">${S.clear}</button>`,
      ) +
      section(
        S.newlyAdded,
        newCard(
          rtl ? 'البقرة' : 'Al-Baqarah',
          {en: 'Sabaha Salik', ar: 'صباحة سالك'},
          rtl ? 'الآيات ١–١٤١' : 'ayahs 1–141',
        ) +
          newCard(
            rtl ? 'البقرة' : 'Al-Baqarah',
            {en: 'Samia Mubarak', ar: 'سامية مبارك'},
            rtl ? 'الآيات ١–٥٩' : 'ayahs 1–59',
          ) +
          newCard(
            rtl ? 'فاطر' : 'Fatir',
            {en: 'Somaya Ait Iguize', ar: 'سمية آيت إكيز'},
            '',
          ),
      )
    );
  }

  // ---- Chrome ----
  const sb = ios ? 59 : 24;
  let chrome = '';
  let bottomInset;
  const player =
    `<div class="fp-art">${profile(
      20,
    )}</div><div class="fp-text"><div class="fp-t">${
      rtl ? 'يس' : 'Ya-Sin'
    }</div>` +
    `<div class="fp-s">${strip(
      R.zaynab[lang],
    )}</div></div><button class="fp-play" aria-label="${
      S.play
    }">${playFilled}</button>`;
  const tabIcons = [I.headphones, I.book, I.search, I.archive, I.settings];
  if (ios) {
    // NativeTabs: four tabs and the search button; the mini player is the bottom accessory.
    const tabs = [0, 1, 3, 4]
      .map(
        i =>
          `<a class="tab${i === 0 ? ' on' : ''}" href="#" aria-label="${
            S.tabs[i]
          }">${svg(tabIcons[i])}<span>${S.tabs[i]}</span></a>`,
      )
      .join('');
    const side = rtl ? 'right' : 'left';
    const other = rtl ? 'left' : 'right';
    chrome =
      `<div class="fplayer" style="${side}:20px;${other}:20px;bottom:91px;height:48px;border-radius:24px">${player}</div>` +
      `<nav class="tabbar" style="${side}:20px;${other}:92px;bottom:21px;height:62px;border-radius:31px;padding:0 4px">${tabs}</nav>` +
      `<a class="search-btn" href="#" aria-label="${
        S.tabs[2]
      }" style="${other}:20px;bottom:21px;width:62px;height:62px">${svg(
        I.search,
      )}</a>` +
      `<div class="home-ind"></div>`;
    bottomInset = 91 + 48 + 8;
  } else {
    // BottomTabBar (55) with the FloatingPlayer (50) 8 above it, 10 from each side.
    const tabs = tabIcons
      .map(
        (d, i) =>
          `<a class="tab${i === 0 ? ' on' : ''}" href="#" aria-label="${
            S.tabs[i]
          }">${svg(d)}<span>${S.tabs[i]}</span></a>`,
      )
      .join('');
    const tabH = 55 * f;
    chrome =
      `<div class="fplayer" style="left:${px(10)};right:${px(10)};bottom:${(
        tabH +
        8 +
        4
      ).toFixed(1)}px;height:${px(50)};border-radius:${px(
        25,
      )}">${player}</div>` +
      `<nav class="tabbar" style="left:${px(10)};right:${px(
        10,
      )};bottom:4px;height:${tabH.toFixed(
        1,
      )}px;border-radius:100px;padding:0 ${px(8)}">${tabs}</nav>`;
    bottomInset = tabH + 8 + 4 + 50 * f + 8;
  }

  const dev = document.getElementById('device');
  dev.classList.add(ios ? 'ios' : 'android');
  dev.style.setProperty('--f', f.toFixed(5));
  dev.style.setProperty('--sb', `${sb}px`);
  // Fixed device size: headless Chrome can open a window wider than the phone.
  dev.style.width = `${vw}px`;
  dev.style.height = `${vh}px`;
  // The paradise screen is scrolled to the end: the last row sits on the bottom inset.
  const pos =
    screen === 'paradise'
      ? `bottom:${bottomInset.toFixed(1)}px`
      : `top:${sb}px`;
  dev.innerHTML =
    `<div class="status" aria-hidden="true"></div>` +
    `<main class="content" style="${pos}">${
      screen === 'paradise' ? paradise() : recent()
    }</main>` +
    chrome;
  // B: a caption whose era note does not fit falls back to the rewayah alone (no cut era note).
  document.fonts.ready.then(() => {
    dev.querySelectorAll('.bcap').forEach(el => {
      const span = el.querySelector('[data-short]');
      if (span && el.scrollWidth > el.clientWidth + 0.5)
        span.textContent = span.dataset.short;
    });
  });
})();
