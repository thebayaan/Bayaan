/* eslint-env browser */
// Shared renderer for the word-highlight mock set. Reads the URL query and draws
// the Mushaf reader (page 440, Ya-Sin) while Zaynab Talha recites 36:10.
// Text: data/mushaf/digitalkhatt/digital-khatt-15-lines.db (page 440 lines) and
// digital-khatt-v2.db (the words), in the app's own fonts (base.css).
// Times: the catalog run of the timing pipeline (recitation-timings,
// runs/catalog/ctc-quran-asr-tiny/f543c610-837d-5fc5-825f-0b51752aa3a4-036.json):
// the `recited` list of 36:10, repeats included.
(function () {
  var q = new URLSearchParams(location.search);
  var theme = q.get('theme') === 'dark' ? 'dark' : 'light';
  var w = q.get('w') === 'iphone' ? 'iphone' : 'a10s';
  var rtl = q.get('dir') === 'rtl';
  var screen = q.get('screen') || 'main';
  var ios = w === 'iphone';
  var html = document.documentElement;
  html.setAttribute('data-theme', theme);
  html.setAttribute('data-w', w);
  html.setAttribute('dir', rtl ? 'rtl' : 'ltr');
  html.setAttribute('lang', rtl ? 'ar' : 'en');

  // Layout in CSS px (= pt at 1x). A10s: measured on the device (3.2.5, build 4508,
  // 2026-11-11): header to 98, page to 661, MushafPlayerBar 59, system bar 40.
  var L = ios
    ? {
        vw: 393,
        vh: 852,
        status: 59,
        hdr: 56,
        top: 120,
        bottom: 748,
        bar: 770,
        margin: 18,
      }
    : {
        vw: 360,
        vh: 760,
        status: 24,
        hdr: 74,
        top: 102,
        bottom: 659,
        bar: 661,
        margin: 18,
      };
  var lineH = (L.bottom - L.top) / 15;
  var css = {
    '--vw': L.vw + 'px',
    '--vh': L.vh + 'px',
    '--status-h': L.status + 'px',
    '--hdr-h': L.hdr + 'px',
    '--page-top': L.top + 'px',
    '--page-h': L.bottom - L.top + 'px',
    '--line-h': lineH + 'px',
    '--margin': L.margin + 'px',
    '--bar-top': L.bar + 'px',
  };
  Object.keys(css).forEach(function (k) {
    html.style.setProperty(k, css[k]);
  });

  function nd(n) {
    var s = String(n);
    return rtl
      ? s.replace(/[0-9]/g, function (d) {
          return '٠١٢٣٤٥٦٧٨٩'[+d];
        })
      : s;
  }

  // Existing strings: reader.json (mushaf.headerMeta, toolbar.stop, playerBar.*),
  // common.json (actions.back, actions.pause, actions.share), surah names from data/surahData.json.
  var S = rtl
    ? {
        surah: 'يس',
        meta: 'صفحة ' + nd(440) + ' · الجزء ' + nd(22) + ' · حفص',
        info: 'يس ' + nd('36:10'),
        back: 'رجوع',
        settings: 'إعدادات المصحف',
        share: 'مشاركة الصفحة',
        stop: 'إيقاف',
        prev: 'الآية السابقة',
        pause: 'إيقاف مؤقت',
        next: 'الآية التالية',
        options: 'خيارات التشغيل',
        optionsIos: 'خيارات',
        jump: 'البحث في السور',
      }
    : {
        surah: 'Ya-Sin',
        meta: 'Page 440 · Juz 22 · Hafs',
        info: 'Ya-Sin 36:10',
        back: 'Back',
        settings: 'Mushaf settings',
        share: 'Share page',
        stop: 'Stop',
        prev: 'Previous ayah',
        pause: 'Pause',
        next: 'Next ayah',
        options: 'Playback options',
        optionsIos: 'Options',
        jump: 'Search surahs',
      };

  // Page 440: each ayah line is its first word location and its words.
  var PAGE = [
    [
      '35:45:1',
      'وَلَوْ يُؤَاخِذُ ٱللَّهُ ٱلنَّاسَ بِمَا كَسَبُوا۟ مَا تَرَكَ عَلَىٰ ظَهْرِهَا',
    ],
    [
      '35:45:11',
      'مِن دَآبَّةࣲ وَلَٰكِن يُؤَخِّرُهُمْ إِلَىٰٓ أَجَلࣲ مُّسَمࣰّىۖ فَإِذَا',
    ],
    [
      '35:45:19',
      'جَآءَ أَجَلُهُمْ فَإِنَّ ٱللَّهَ كَانَ بِعِبَادِهِۦ بَصِيرَۢا ۝٤٥',
    ],
    'surah',
    'basmala',
    [
      '36:1:1',
      'يسٓ ۝١ وَٱلْقُرْءَانِ ٱلْحَكِيمِ ۝٢ إِنَّكَ لَمِنَ ٱلْمُرْسَلِينَ ۝٣ عَلَىٰ',
    ],
    [
      '36:4:2',
      'صِرَٰطࣲ مُّسْتَقِيمࣲ ۝٤ تَنزِيلَ ٱلْعَزِيزِ ٱلرَّحِيمِ ۝٥ لِتُنذِرَ قَوْمࣰا',
    ],
    [
      '36:6:3',
      'مَّآ أُنذِرَ ءَابَآؤُهُمْ فَهُمْ غَٰفِلُونَ ۝٦ لَقَدْ حَقَّ ٱلْقَوْلُ عَلَىٰٓ أَكْثَرِهِمْ',
    ],
    [
      '36:7:6',
      'فَهُمْ لَا يُؤْمِنُونَ ۝٧ إِنَّا جَعَلْنَا فِيٓ أَعْنَٰقِهِمْ أَغْلَٰلࣰا فَهِيَ إِلَى',
    ],
    [
      '36:8:8',
      'ٱلْأَذْقَانِ فَهُم مُّقْمَحُونَ ۝٨ وَجَعَلْنَا مِنۢ بَيْنِ أَيْدِيهِمْ سَدࣰّا',
    ],
    [
      '36:9:6',
      'وَمِنْ خَلْفِهِمْ سَدࣰّا فَأَغْشَيْنَٰهُمْ فَهُمْ لَا يُبْصِرُونَ ۝٩ وَسَوَآءٌ',
    ],
    [
      '36:10:2',
      'عَلَيْهِمْ ءَأَنذَرْتَهُمْ أَمْ لَمْ تُنذِرْهُمْ لَا يُؤْمِنُونَ ۝١٠ إِنَّمَا تُنذِرُ',
    ],
    [
      '36:11:3',
      'مَنِ ٱتَّبَعَ ٱلذِّكْرَ وَخَشِيَ ٱلرَّحْمَٰنَ بِٱلْغَيْبِۖ فَبَشِّرْهُ بِمَغْفِرَةࣲ',
    ],
    [
      '36:11:11',
      'وَأَجْرࣲ كَرِيمٍ ۝١١ إِنَّا نَحْنُ نُحْيِ ٱلْمَوْتَىٰ وَنَكْتُبُ مَا قَدَّمُوا۟',
    ],
    [
      '36:12:8',
      'وَءَاثَٰرَهُمْۚ وَكُلَّ شَيْءٍ أَحْصَيْنَٰهُ فِيٓ إِمَامࣲ مُّبِينࣲ ۝١٢',
    ],
  ];
  var BASMALA = 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ';

  // 36:10 as Zaynab Talha recites it (ms). Word 3 to 6 twice: at 95.16 s she goes
  // back from word 6 to word 3 (repeats[1]: back_to [10, 3], after [10, 6]).
  var RECITED = [
    [1, 82715, 85720, 1],
    [2, 86280, 87440, 1],
    [3, 87680, 90480, 1],
    [4, 90720, 91080, 1],
    [5, 91320, 91680, 1],
    [6, 91920, 94120, 1],
    [3, 95160, 97960, 2],
    [4, 98240, 98600, 2],
    [5, 98880, 99200, 2],
    [6, 99440, 101680, 2],
    [7, 101960, 102200, 1],
    [8, 102560, 105520, 1],
  ];
  var T = screen === 'repeat' ? 96000 : 93000;
  // The lit word: the last recited word that started at or before T (a gap keeps it lit).
  var lit = null;
  RECITED.forEach(function (r) {
    if (r[1] <= T) lit = r;
  });

  var I = {
    back: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><line x1="19" y1="12" x2="5" y2="12"/><polyline points="12 19 5 12 12 5"/></svg>',
    chevronBack:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="15 18 9 12 15 6"/></svg>',
    down: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="6 9 12 15 18 9"/></svg>',
    sliders:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><line x1="3" y1="6" x2="21" y2="6"/><line x1="3" y1="12" x2="21" y2="12"/><line x1="3" y1="18" x2="21" y2="18"/><circle cx="15" cy="6" r="2.2" fill="var(--bg)"/><circle cx="8" cy="12" r="2.2" fill="var(--bg)"/><circle cx="16" cy="18" r="2.2" fill="var(--bg)"/></svg>',
    share:
      '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8"/><polyline points="16 6 12 2 8 6"/><line x1="12" y1="2" x2="12" y2="15"/></svg>',
    stop: '<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="5" y="5" width="14" height="14" rx="2" fill="currentColor"/></svg>',
    prev: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="11 17 6 12 11 7"/><polyline points="18 17 13 12 18 7"/></svg>',
    next: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="13 17 18 12 13 7"/><polyline points="6 17 11 12 6 7"/></svg>',
    pause:
      '<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="5" y="3" width="5" height="18" rx="1.5" fill="currentColor"/><rect x="14" y="3" width="5" height="18" rx="1.5" fill="currentColor"/></svg>',
    more: '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="5" cy="12" r="2.2" fill="currentColor"/><circle cx="12" cy="12" r="2.2" fill="currentColor"/><circle cx="19" cy="12" r="2.2" fill="currentColor"/></svg>',
    // iOS 26 toolbar: SF Symbols stop.fill, backward.end.fill, pause.fill, forward.end.fill,
    // ellipsis.circle (app/mushaf.tsx), drawn to their shape.
    sfStop:
      '<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="6" y="6" width="12" height="12" rx="2.5" fill="currentColor"/></svg>',
    sfBack:
      '<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="5" y="5" width="2.6" height="14" rx="1.2" fill="currentColor"/><path d="M19 5.8v12.4a1 1 0 0 1-1.5.86L8.6 12.86a1 1 0 0 1 0-1.72l8.9-6.2A1 1 0 0 1 19 5.8z" fill="currentColor"/></svg>',
    sfFwd:
      '<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="16.4" y="5" width="2.6" height="14" rx="1.2" fill="currentColor"/><path d="M5 5.8v12.4a1 1 0 0 0 1.5.86l8.9-6.2a1 1 0 0 0 0-1.72l-8.9-6.2A1 1 0 0 0 5 5.8z" fill="currentColor"/></svg>',
    sfMore:
      '<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9.5" fill="none" stroke="currentColor" stroke-width="1.8"/><circle cx="7.8" cy="12" r="1.5" fill="currentColor"/><circle cx="12" cy="12" r="1.5" fill="currentColor"/><circle cx="16.2" cy="12" r="1.5" fill="currentColor"/></svg>',
    // Ionicons options-outline (main.tsx headerRight)
    options:
      '<svg viewBox="0 0 512 512" fill="none" stroke="currentColor" stroke-width="32" stroke-linecap="round" aria-hidden="true"><path d="M368 128h80M64 128h240M368 384h80M64 384h240M208 256h240M64 256h80"/><circle cx="336" cy="128" r="32"/><circle cx="176" cy="256" r="32"/><circle cx="336" cy="384" r="32"/></svg>',
  };
  function btn(cls, label, icon) {
    return (
      '<button class="' +
      cls +
      '" aria-label="' +
      label +
      '">' +
      icon +
      '</button>'
    );
  }

  function header() {
    var title =
      '<button class="title" aria-label="' +
      S.jump +
      '"><b>' +
      S.surah +
      I.down +
      '</b><span>' +
      S.meta +
      '</span></button>';
    // The back arrow points to the leading edge: right in Arabic (design-rules R2).
    var backIcon = ios ? I.chevronBack : I.back;
    var back = btn(
      'btn',
      S.back,
      rtl
        ? '<span style="display:flex;transform:scaleX(-1)">' +
            backIcon +
            '</span>'
        : backIcon,
    );
    // iOS: main.tsx headerRight, one capsule: share (20) and options-outline (22), 20 apart,
    // hitSlop 8 each. Android: the settings icon (options-outline, padding 6).
    var right = ios
      ? '<div class="pair">' +
        btn('ic', S.share, I.share) +
        btn('ic', S.settings, I.options) +
        '</div>'
      : btn('btn set', S.settings, I.options);
    return '<header class="hdr">' + back + title + right + '</header>';
  }

  function bar() {
    if (ios) {
      return (
        '<nav class="bar" aria-label="' +
        S.options +
        '">' +
        // Labels as app/mushaf.tsx sets them: the pause button's title is the verse label;
        // the two skip buttons have none today (an existing defect, notes).
        '<div class="glass">' +
        btn('', S.stop, I.sfStop) +
        '</div>' +
        '<div class="glass center">' +
        btn('', S.prev, I.sfBack) +
        btn('', S.info, I.pause) +
        btn('', S.next, I.sfFwd) +
        '</div>' +
        '<div class="glass">' +
        btn('', S.optionsIos, I.sfMore) +
        '</div>' +
        '</nav>'
      );
    }
    return (
      '<nav class="bar" aria-label="' +
      S.options +
      '"><div class="row">' +
      btn('edge', S.stop, I.stop) +
      '<div class="mid">' +
      btn('', S.prev, I.prev) +
      btn('pp', S.pause, I.pause) +
      btn('', S.next, I.next) +
      '</div>' +
      btn('edge', S.options, I.more) +
      '</div><div class="info">' +
      S.info +
      '</div></nav>'
    );
  }

  function pageHtml() {
    var out = '';
    PAGE.forEach(function (ln) {
      if (ln === 'surah') {
        out +=
          '<div class="line header" aria-label="سورة يس"><span class="div">&#xE000;</span><span class="nm">&#xFB66;</span></div>';
        return;
      }
      if (ln === 'basmala') {
        out += '<div class="line center">' + BASMALA + '</div>';
        return;
      }
      var p = ln[0].split(':').map(Number);
      var s = p[0];
      var a = p[1];
      var wi = p[2];
      var words = ln[1].split(' ').map(function (t) {
        var loc = s + ':' + a + ':' + wi;
        if (t.charAt(0) === '۝') {
          a += 1;
          wi = 1;
        } else {
          wi += 1;
        }
        return '<span class="w" data-loc="' + loc + '">' + t + '</span>';
      });
      out += '<div class="line">' + words.join(' ') + '</div>';
    });
    return (
      '<div class="page" lang="ar"><div class="marks" id="marks"></div>' +
      out +
      '</div>'
    );
  }

  window.renderMock = function (opt) {
    var root = document.getElementById('screen');
    root.innerHTML =
      '<div class="status"></div>' +
      header() +
      pageHtml() +
      (ios
        ? '<div class="pno" style="top:' +
          (L.bottom + 4) +
          'px">' +
          nd(440) +
          '</div>'
        : '') +
      bar() +
      (ios ? '<div class="home"><i></i></div>' : '<div class="nav"></div>');
    var fams = [
      '20px DigitalKhatt',
      '20px QuranCommon',
      '20px SurahNameQCF',
      '14px Manrope',
      '14px "IBM Plex Sans Arabic"',
    ];
    Promise.all(
      fams.map(function (f) {
        return document.fonts.load(f);
      }),
    )
      .then(function () {
        return document.fonts.ready;
      })
      .then(function () {
        layout(opt);
      });
  };

  function layout(opt) {
    var page = document.querySelector('.page');
    var width = page.clientWidth;
    var lines = Array.prototype.slice.call(page.querySelectorAll('.line'));
    // Fit the widest line to the page width at its natural spacing, then justify (the
    // app justifies with kashida; the browser only widens the spaces).
    html.style.setProperty('--q-size', '20px');
    var widest = 0;
    lines.forEach(function (el) {
      if (el.classList.contains('header') || el.classList.contains('center'))
        return;
      el.style.textAlignLast = 'auto';
      el.style.textAlign = 'right';
      var r = document.createRange();
      r.selectNodeContents(el);
      widest = Math.max(widest, r.getBoundingClientRect().width);
      el.style.textAlignLast = '';
      el.style.textAlign = '';
    });
    var size = Math.floor(((20 * width * 0.985) / widest) * 10) / 10;
    html.style.setProperty('--q-size', size + 'px');
    // The surah frame spans the line width (SkiaPage.tsx, surahHeaderFonts).
    var div = page.querySelector('.header .div');
    var nm = page.querySelector('.header .nm');
    div.style.fontSize = '100px';
    var dw = div.getBoundingClientRect().width;
    var ds = (width / dw) * 100;
    div.style.fontSize = ds + 'px';
    div.style.lineHeight = lineH + 'px';
    nm.style.fontSize = ds * 0.4 + 'px';
    nm.style.lineHeight = lineH + 'px';

    var marks = document.getElementById('marks');
    var pr = page.getBoundingClientRect();
    // As SkiaLine.tsx draws a highlight: the x of the glyph run of the range, and the y of
    // the line's glyph band, clamped to the line's slot; no padding. The browser has no
    // SkParagraph rects, so the band is the one the A10s draws today (today-light-a10s.png):
    // about 29.5 of the 37.2 pt slot, centred, so two lit lines keep a 7.5 pt gap.
    function glyphRect(el) {
      var range = document.createRange();
      range.selectNodeContents(el);
      return range.getBoundingClientRect();
    }
    function rectOf(el) {
      var r = glyphRect(el);
      var slot = el.parentNode.getBoundingClientRect();
      var inset = slot.height * 0.1;
      return {
        l: r.left - pr.left,
        r: r.right - pr.left,
        t: slot.top + inset - pr.top,
        b: slot.bottom - inset - pr.top,
      };
    }
    function add(cls, x) {
      var d = document.createElement('div');
      d.className = 'mark ' + cls;
      d.style.left = x.l + 'px';
      d.style.width = x.r - x.l + 'px';
      d.style.top = x.t + 'px';
      d.style.height = x.b - x.t + 'px';
      marks.appendChild(d);
      return d;
    }
    // The ayah band: one rounded rect per line, from its first to its last word (end mark included).
    if (opt.ayah) {
      lines.forEach(function (ln) {
        var ws = Array.prototype.slice
          .call(ln.querySelectorAll('.w'))
          .filter(function (el) {
            return el.getAttribute('data-loc').indexOf('36:10:') === 0;
          });
        if (!ws.length) return;
        var x = null;
        ws.forEach(function (el) {
          var r = rectOf(el);
          x = x
            ? {l: Math.min(x.l, r.l), r: Math.max(x.r, r.r), t: r.t, b: r.b}
            : r;
        });
        add('ayah', x);
      });
    }
    if (lit) {
      var el = page.querySelector('[data-loc="36:10:' + lit[0] + '"]');
      var r = rectOf(el);
      if (opt.word === 'tint') add(opt.ayah ? 'word' : 'word alone', r);
      if (opt.word === 'underline') {
        // 2 pt at the bottom edge of the band, the width of the word.
        var u = add('uline', r);
        u.style.top = r.b - 2 + 'px';
        u.style.height = '2px';
      }
    }
    document.body.setAttribute('data-ready', '1');
  }
})();
