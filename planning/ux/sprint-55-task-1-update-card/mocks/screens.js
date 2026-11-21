/* eslint-env browser */
// Shared by A.html and B.html: builds one cell from the URL query.
// ?theme=light|dark &w=a10s|iphone &dir=rtl &screen=notification
(function () {
  const q = new URLSearchParams(location.search);
  const theme = q.get('theme') || 'light';
  const w = q.get('w') || 'a10s';
  const rtl = q.get('dir') === 'rtl';
  const screen = q.get('screen') || 'listen';
  const opt = window.OPTION;
  const html = document.documentElement;
  html.dataset.theme = theme;
  // The page box stays LTR so the 360 px cell sits at the left of the wider headless canvas;
  // the body carries the direction.
  html.dir = 'ltr';
  html.lang = rtl ? 'ar' : 'en';
  html.style.setProperty('--statusH', w === 'iphone' ? '59px' : '24px');
  // Headless Chrome lays out at 500 px or more: fix the page to the device width.
  html.style.width = w === 'iphone' ? '393px' : '360px';
  html.style.setProperty('--tabBottom', w === 'iphone' ? '0px' : '12px');

  // New strings: rows 632-638 of planning/pass-c/arabic-review/ui-strings.csv.
  const S = rtl
    ? {
        title: 'تحديث متاح',
        body: 'إصدار جديد من تطبيق قارئة جاهز.',
        action: 'تحديث',
        actionA11y: 'تحديث تطبيق قارئة من المتجر',
        dismiss: 'إخفاء لمدة أسبوع',
        eyebrow: 'ابدأ الاستماع',
        browse: 'تصفّح حسب',
        t1: 'القارئات',
        t2: 'السور',
        t3: 'تشغيل عشوائي',
        cont: 'متابعة الاستماع',
        clear: 'مسح',
        cards: [
          ['مريم أمير', 'يس'],
          ['زينة الشواف', 'الكافرون'],
          ['آسية جالو', 'يس'],
        ],
        tabs: ['استماع', 'المصحف', 'بحث', 'المجموعة', 'الإعدادات'],
        nTitle: 'تحديث متاح',
        nBody: 'إصدار جديد من تطبيق قارئة جاهز. اضغط للتحديث.',
        nApp: 'قارئة',
      }
    : {
        title: 'Update available',
        body: 'A new version of Qariah is ready.',
        action: 'Update',
        actionA11y: 'Update Qariah in the store',
        dismiss: 'Hide for a week',
        eyebrow: 'START LISTENING',
        browse: 'Browse by',
        t1: 'Qariahs',
        t2: 'Surahs',
        t3: 'Shuffle',
        cont: 'Continue Listening',
        clear: 'Clear',
        cards: [
          ['Maryam Amir', 'Ya-Sin'],
          ['Zeina Chewaf', 'Al-Kafirun'],
          ['Assiatou Jallow', 'Ya-Sin'],
        ],
        tabs: ['Listen', 'Mushaf', 'Search', 'Collection', 'Settings'],
        nTitle: 'Update available',
        nBody: 'A new version of Qariah is ready. Tap to update.',
        nApp: 'Qariah',
      };

  // Feather icons (stroke 2).
  const svg = (d, size, color) =>
    `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="${color || 'currentColor'}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${d}</svg>`;
  const I = {
    upd: '<circle cx="12" cy="12" r="10"/><polyline points="16 12 12 8 8 12"/><line x1="12" y1="16" x2="12" y2="8"/>',
    x: '<line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/>',
    user: '<path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>',
    book: '<path d="M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2z"/><path d="M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z"/>',
    shuffle:
      '<polyline points="16 3 21 3 21 8"/><line x1="4" y1="20" x2="21" y2="3"/><polyline points="21 16 21 21 16 21"/><line x1="15" y1="15" x2="21" y2="21"/><line x1="4" y1="4" x2="9" y2="9"/>',
  };

  const xBtn = `<button class="x" aria-label="${S.dismiss}">${svg(I.x, 18)}</button>`;
  const cardA = `<section class="upd" accessible-false="true">
      <div class="ic">${svg(I.upd, 18)}</div>
      <div><h2>${S.title}</h2><p>${S.body}</p></div>
      ${xBtn}
      <button class="primary" aria-label="${S.actionA11y}">${S.action}</button></section>`;
  const cardB = `<section class="ban" accessible-false="true">
      <span class="ic">${svg(I.upd, 20)}</span>
      <span class="t">${S.title}</span>
      <button class="chipbtn" aria-label="${S.actionA11y}">${S.action}</button>
      ${xBtn}</section>`;

  let body;
  if (screen === 'notification') {
    body = `<div class="shade"><div class="notif"><span class="app"></span>
      <span class="h">${S.nApp}</span><span class="ti">${S.nTitle}</span>
      <span class="bo">${S.nBody}</span></div>
      <p class="cap">${rtl ? 'إشعار واحد لكل إصدار. الضغط يفتح صفحة المتجر.' : 'One notification for each new version. A tap opens the store page.'}</p></div>`;
  } else {
    const cards = S.cards
      .map(
        ([n, s]) =>
          `<div class="cl"><div class="img"></div><b>${n}</b><i>${s}</i></div>`,
      )
      .join('');
    const tabs = S.tabs
      .map((t, i) => `<span class="${i === 0 ? 'on' : ''}">${t}</span>`)
      .join('');
    body = `<div class="screen ${w === 'iphone' ? 'ios' : ''}">
      <div class="status"></div>
      ${opt === 'A' ? cardA : cardB}
      <div class="browse"><div class="eyebrow">${S.eyebrow}</div><h1>${S.browse}</h1>
        <div class="tiles">
          <div class="tile">${svg(I.user, 26, '#2f5059')}${S.t1}</div>
          <div class="tile">${svg(I.book, 26, '#5645a1')}${S.t2}</div>
          <div class="tile">${svg(I.shuffle, 26, '#c97a3b')}${S.t3}</div>
        </div></div>
      <div class="sec"><h3>${S.cont}</h3><span>${S.clear}</span></div>
      <div class="row">${cards}</div>
      <nav class="tabs">${tabs}</nav>
      ${w === 'iphone' ? '<div class="home"></div>' : ''}
    </div>`;
  }
  document.body.dir = rtl ? 'rtl' : 'ltr';
  document.body.style.width = html.style.width;
  document.body.style.position = 'absolute';
  document.body.style.left = '0';
  document.body.innerHTML = body;
})();
