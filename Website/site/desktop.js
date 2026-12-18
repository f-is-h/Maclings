/*
 * 画面与输入：把 DeskSim 的数据同步到 DOM（窗口、图标、Dock、菜单栏），宠物和特效画在一张全屏 canvas 上。
 * 玩家就是光标（手机上是手指）。语言、链接、菜单、右键、彩蛋、结局都在这里。
 */
(function () {
  'use strict';

  // 所有外链集中在这里
  var LINKS = {
    download: 'https://github.com/f-is-h/Maclings/releases/latest',
    source: 'https://github.com/f-is-h/Maclings',
    site: 'https://maclings.fi5h.xyz/'
  };
  var PETS_INDEX = 'pets/pets.json';
  var MENU_H = DeskSim.MENU_H;
  var UI = MacI18n.UI, LOG = MacI18n.LOG, SAY = MacI18n.SAY;
  var A = MacAudio;

  var $ = function (s) { return document.querySelector(s); };
  var $$ = function (s) { return Array.prototype.slice.call(document.querySelectorAll(s)); };
  function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }

  var world = null;
  var types = [];
  var W = 0, H = 0, DPR = 1;
  var petCanvas = $('#pets'), petCtx = petCanvas.getContext('2d');
  var inkCanvas = $('#ink'), inkCtx = inkCanvas.getContext('2d');
  var wallCanvas = $('#wallpaper'), wallCtx = wallCanvas.getContext('2d');
  var winEls = {};     // 窗口 id → 元素
  var iconEls = {};    // 图标 id → 元素
  var zTop = 10;
  var drag = null;     // 当前拖拽：petPending / pet / win / icon / marquee
  var samples = [];    // 指针采样，用来算甩出去的速度
  var lastTap = null;
  var lastTs = 0;
  var lang = 'en';
  var subs = true;     // 宠物翻译器字幕
  var wallIdx = 0;
  var lowFx = false;
  var particles = [];
  var notesShown = {};
  var folderN = 0;
  var reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var TERM = MacI18n.TERM, GOSSIP = MacI18n.GOSSIP;
  // 偷光标
  var hasMouse = false;   // 用过鼠标（触屏没有光标可偷）
  var idleT = 0;          // 鼠标多久没动了（按帧累计，页面隐藏时不涨）
  var stealCool = 25;     // 开局先别偷
  var stolen = false, tug = 0, flyCur = null;
  // 宠物自己开窗口
  var job = null;         // 正在进行的终端 / 备忘录小剧场
  var termCool = 16, memoCool = 50;
  var gossipDeck = {};    // 每种语言一副洗好的"坏话"牌，抽完再洗（新一副的第一句不和上一句重复）
  // 成绩：最佳纪录记在 localStorage；这一局开始时的纪录用来判断破没破
  var bestAtStart = null, beatNoted = false;
  var lastSpeak = 0;
  // 稀有访客
  var visitorDue = 0, visitorKind = null, visitorShown = false;


  /* ---------- 标签页图标：和 App 的菜单栏图标一样“轮流值班”，跟着宠物在干什么变（帧见 menuicon-frames.js） ----------
   * 规则照搬 MenuBarIcon.swift：动静排序 生气 > 开心 > 干活 > 平常 > 睡觉，一样大不换班，安静压过一切。
   * 网页停留时间比 App 短，防抖放快一些：新状态持续 2 秒才算，两次变化至少隔 6 秒，换班至少隔 20 秒。 */
  var FAV = { settle: 2, minGap: 6, swapGap: 20 };
  var FAV_RANK = { angry: 5, happy: 4, work: 3, normal: 2, sleep: 1, quiet: 0 };
  var FAV_G = {
    angry: /angry|punch|hurt|sulk|coverEars|scared/, happy: /dance|guitar|hula|breakdance|confetti|cheer|excited|laugh|eat|drink|bathe/,
    work: /laptop|desktop/, sleep: /meditate/
  };
  var fav = { shown: null, pending: {}, settled: {}, lastChange: -99, lastSwap: -99, check: 0, timer: null, link: null, cv: null, color: {} };
  function favClassify(p) {
    if (p.state === 'sleep' || p.state === 'nap' || p.state === 'float') return 'sleep';
    var t = p.task, k = t && t.kind;
    if (k === 'scene' && t.scene && /fight|sulk/.test(t.scene.phase)) return 'angry';
    if (p.state === 'dizzy' || (p.state === 'dragged' && world.wriggleIn(p) < 0.8)) return 'angry';
    var g = p.anim && p.anim.name || '';
    if (/^gesture\./.test(g)) {
      g = g.slice(8);
      for (var st in FAV_G) if (FAV_G[st].test(g)) return st;
    }
    if (job && job.pet === p) return 'work';
    if (k === 'doodle') return 'work';
    if (world.partyT > 0) return 'happy';
    if (/kick|stomp|push|scoot|prank|stash|steal|cursor/.test(k || '')) return 'happy';
    return 'normal';
  }
  function favTick(now) {
    if ((fav.check -= 1 / 60) > 0 && fav.shown) return;
    fav.check = 0.5;
    if (!window.MacMenuIcon) return;
    var quiet = document.hidden, raw = {};
    world.pets.forEach(function (p) {
      if (p.hidden || p.state === 'gone' || p.state === 'trash') return;
      var who = /codex/i.test(p.type.id) ? 'x' : 'k';
      if (!fav.color[who]) fav.color[who] = p.type.color;
      var s = quiet ? 'quiet' : favClassify(p);
      if (raw[who] && FAV_RANK[raw[who]] >= FAV_RANK[s]) return;
      raw[who] = s;
    });
    if (!raw.k && !raw.x) return;
    for (var w in raw) {
      if (!fav.pending[w] || fav.pending[w].s !== raw[w]) fav.pending[w] = { s: raw[w], since: now };
      if (raw[w] === 'quiet' || now - fav.pending[w].since >= FAV.settle || !fav.shown) fav.settled[w] = raw[w];
    }
    for (var w2 in fav.settled) if (!raw[w2]) delete fav.settled[w2];
    if (!fav.shown) { var first = fav.settled.k ? 'k' : 'x'; favApply(first, fav.settled[first], false, now); return; }
    var cur = fav.shown, pet = cur.pet;
    if (!fav.settled[pet]) pet = Object.keys(fav.settled).sort()[0];
    var other = pet === 'k' ? 'x' : 'k';
    if (fav.settled[other] && FAV_RANK[fav.settled[other]] > FAV_RANK[fav.settled[pet]]) pet = other;
    var state = fav.settled[pet];
    if (!state || (pet === cur.pet && state === cur.state)) return;
    var forced = state === 'quiet' || !fav.settled[cur.pet];
    if (!forced) {
      if (now - fav.lastChange < FAV.minGap) return;
      if (pet !== cur.pet && now - fav.lastSwap < FAV.swapGap) {
        pet = cur.pet; state = fav.settled[pet];
        if (!state || state === cur.state) return;
      }
    }
    favApply(pet, state, !quiet && !reduceMotion, now);
  }
  function favApply(pet, state, animate, now) {
    var cur = fav.shown, target = pet + '-' + state, seq;
    if (!animate || !cur) seq = [[target, 0]];
    else if (pet !== cur.pet) {
      var out = cur.pet + '-' + cur.state;
      seq = [[out + '-dn3', 0.09], [out + '-dn6', 0.09], [out + '-dn9', 0.09], ['empty', 0.26],
        [target + '-dn9', 0.09], [target + '-dn6', 0.09], [target + '-dn3', 0.09], [target + '-up1', 0.11], [target, 0]];
    } else seq = MacMenuIcon.anims[target] || [[target, 0]];
    if (cur && pet !== cur.pet) fav.lastSwap = now;
    fav.lastChange = now;
    fav.shown = { pet: pet, state: state };
    clearTimeout(fav.timer);
    var i = 0;
    (function step() {
      favDraw(seq[i][0]);
      var hold = seq[i][1];
      if (++i < seq.length) fav.timer = setTimeout(step, hold * 1000);
    })();
  }
  // 24×18 格画到 48×48：每格 2px，上下居中；颜色用宠物自己的代表色，外面描一圈深色，深色标签栏上也看得清
  function favDraw(name) {
    var M = MacMenuIcon, fr = M.frames[name];
    if (!fr) return;
    if (!fav.cv) {
      fav.cv = document.createElement('canvas'); fav.cv.width = fav.cv.height = 48;
      fav.link = document.querySelector('link[rel="icon"]');
      if (!fav.link) { fav.link = document.createElement('link'); fav.link.rel = 'icon'; document.head.appendChild(fav.link); }
    }
    var g = fav.cv.getContext('2d'), z = 2, ox = 0, oy = (48 - M.h * z) / 2;
    g.clearRect(0, 0, 48, 48);
    var col = fav.color[name.charAt(0)] || (name.charAt(0) === 'x' ? '#7aa2ff' : '#e07a5f');
    for (var pass = 0; pass < 2; pass++) {
      for (var y = 0; y < M.h; y++) for (var x = 0; x < M.w; x++) {
        var a = +fr.charAt(y * M.w + x);
        if (!a) continue;
        if (pass === 0) { g.globalAlpha = a / 9 * 0.9; g.fillStyle = '#1d1530'; g.fillRect(ox + x * z - 1, oy + y * z - 1, z + 2, z + 2); }
        else { g.globalAlpha = a / 9; g.fillStyle = col; g.fillRect(ox + x * z, oy + y * z, z, z); }
      }
    }
    g.globalAlpha = 1;
    fav.link.type = 'image/png';
    fav.link.href = fav.cv.toDataURL('image/png');
  }

  /* ---------- 语言 ---------- */
  function detectLang() {
    try {
      var saved = localStorage.getItem('maclings.lang');
      if (saved && MacI18n.match(saved) === saved) return saved;
    } catch (e) { /* 隐私模式 */ }
    var navs = navigator.languages && navigator.languages.length ? navigator.languages : [navigator.language || 'en'];
    for (var i = 0; i < navs.length; i++) { var m = MacI18n.match(navs[i]); if (m) return m; }
    return 'en';
  }
  function L() { return MacI18n.lang(lang); }
  // 语言包按需加载：i18n/<code>.js 自己调 MacI18n.add 注册
  var langLoading = {};
  function loadLang(code, done) {
    var info = MacI18n.lang(code);
    if (info.loaded) { done(true); return; }
    if (langLoading[code]) { langLoading[code].push(done); return; }
    langLoading[code] = [done];
    var sc = document.createElement('script');
    sc.src = 'i18n/' + code + '.js';
    sc.onload = sc.onerror = function (ev) {
      var cbs = langLoading[code]; langLoading[code] = null;
      cbs.forEach(function (cb) { cb(ev.type === 'load' && MacI18n.lang(code).loaded); });
    };
    document.head.appendChild(sc);
  }
  function langMenu() {
    return MacI18n.LANGS.map(function (Lg) {
      return { label: Lg.name, check: Lg.code === lang, act: function () { setLang(Lg.code); } };
    });
  }

  function fmt(s, vars) {
    return String(s).replace(/\{(\w+)\}/g, function (m, k) { return vars && vars[k] !== undefined && vars[k] !== null ? vars[k] : ''; });
  }
  function t(key, vars) {
    var v = UI[lang] && UI[lang][key];
    if (v === undefined) v = UI.en[key];
    if (v === undefined) return key;
    return Array.isArray(v) ? v : fmt(v, vars);
  }

  function applyLang() {
    document.documentElement.lang = L().html;
    document.documentElement.setAttribute('data-dir', L().dir);
    document.documentElement.style.setProperty('--hand', L().hand);
    document.documentElement.style.setProperty('--display', L().displayFont);
    document.title = t('title');
    $$('[data-i18n]').forEach(function (el) { el.textContent = t(el.getAttribute('data-i18n')); });
    $$('[data-i18n-title]').forEach(function (el) { el.title = t(el.getAttribute('data-i18n-title')); el.setAttribute('aria-label', el.title); });
    $$('[data-i18n-html]').forEach(function (el) { el.innerHTML = t(el.getAttribute('data-i18n-html')); });
    $('#mbLang').textContent = L().short;
    $('#mbLang').title = t('mb.langTip');
    $('#mbLang').setAttribute('aria-label', t('mb.langTip'));
    updateSoundBtn();
    if (world) {
      buildDock();
      fillAbout();
      clearInk();
      drawGraffiti();
      textCache = {};
      if (endingOn) fillEnding();
      if (overEv && !$('#panic').hidden) fillPanic();
      renderCalc();
      renderMemoEmpty();
      if (photos.length) renderPhotos();
      fitAllText();
      Object.keys(SHARE).forEach(function (m) { if (shareState[m].blob) buildShareTo(m); });
      if (!$('#pillBar').hidden) fillPills();
    }
  }

  function setLang(l) {
    loadLang(l, function (ok) {
      if (!ok) l = 'en';
      lang = l;
      try { localStorage.setItem('maclings.lang', l); } catch (e) { /* 无所谓 */ }
      applyLang();
    });
  }

  function applyLinks() {
    $$('[data-link]').forEach(function (a) { a.href = LINKS[a.getAttribute('data-link')]; });
  }

  function openLink(k) {
    // 不传 'noopener'：带上它时 window.open 按规范总是返回 null，没法判断是否被拦截
    var w = window.open(LINKS[k], '_blank');
    if (w) { try { w.opener = null; } catch (e) { /* 无所谓 */ } }
    else location.href = LINKS[k]; // 真被拦截了才在当前页打开
  }

  /* ---------- 声音按钮 ---------- */
  function updateSoundBtn() {
    var m = A.isMuted();
    var b = $('#mbSound');
    b.innerHTML = '<svg viewBox="0 0 20 20" aria-hidden="true"><path d="M3 8h3l4-4v12l-4-4H3z" fill="currentColor"/>' +
      (m ? '<path d="M13 7l5 6M18 7l-5 6" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>' :
        '<path d="M13 7q2 3 0 6M15.5 5q4 5 0 10" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/>') + '</svg>';
    b.title = m ? t('mb.soundOff') : t('mb.soundOn');
    b.setAttribute('aria-label', b.title);
    b.classList.toggle('off', m);
  }

  function sfx(name) { A.sfx(name); }

  /* ---------- 启动 ---------- */
  function boot() {
    window.__macBooted = true; // 给 index.html 里的启动保险：脚本已经跑起来了
    lang = detectLang();
    applyLinks();
    if (!L().loaded) { var want = lang; lang = 'en'; setLang(want); }
    applyLang();
    W = window.innerWidth; H = window.innerHeight;
    drawWallpaper(); // 宠物还在加载时先有壁纸
    $('#mbLang').addEventListener('click', function (ev) {
      ev.stopPropagation();
      if (menuAnchor === $('#mbLang')) { closeMenu(); return; }
      openMenu($('#mbLang'), langMenu()); sfx('click');
    });
    $('#mbSound').addEventListener('click', function () {
      A.setMuted(!A.isMuted());
      updateSoundBtn();
      sfx('click');
    });
    PetKit.loadAll(PETS_INDEX).then(function (list) {
      if (!list.length) throw new Error('pets.json loaded, but no pet could move in');
      types = list;
      start();
    }).catch(function (e) {
      var box = $('#bootError');
      box.hidden = false;
      box.innerHTML = '<b></b><span class="h"></span><br><br><a class="btn" target="_blank" rel="noopener"></a><br><br><span style="opacity:.6" class="m"></span>';
      box.querySelector('b').textContent = t('boot.error');
      box.querySelector('.h').textContent = t('boot.hint');
      var a = box.querySelector('a');
      a.href = LINKS.download;
      a.textContent = t('menu.download');
      box.querySelector('.m').textContent = String(e && e.message || e);
      console.warn(e);
    });
  }

  function start() {
    var small = Math.min(window.innerWidth, window.innerHeight) < 600 || (navigator.deviceMemory && navigator.deviceMemory <= 4);
    PetKit.PetType.gestureBudget = small ? 8 : 16;
    measure();
    $$('[data-win]').forEach(function (el) { winEls[el.getAttribute('data-win')] = el; });
    var iconSpecs = $$('.icon').map(function (el) {
      var id = el.getAttribute('data-icon');
      iconEls[id] = el;
      return { id: id, fx: parseFloat(el.getAttribute('data-fx')) || 0.5, dy: parseFloat(el.getAttribute('data-dy')) || 0, w: 76, h: 86 };
    });
    // 手机、小内存设备最多 16 只（每只都要画、要算），桌面 30 只；跑起来掉帧还会再降（见 watchPerf）
    world = new DeskSim.World(types, { W: W, H: H, icons: iconSpecs, dockSlots: types.length + 6, maxPets: small ? 16 : DeskSim.MAX_PETS });
    // 本地调试用的钩子（只在 localhost 上有）：冒烟测试、截图时直接摆出后面回合的场面
    if (/^(localhost|127\.0\.0\.1|\[::1\])$/.test(location.hostname)) {
      window.__maclings = { world: world, banner: banner, party: party, note: note, audio: A, best: loadBest };
    }
    buildDock();
    afterReset();
    bindInput();
    bindMenus();
    fillAbout();
    buildCalc();
    bindShare();
    $('#selfieBtn').addEventListener('click', function () { takeSelfie(); });
    // 深夜（当地时间 0–5 点）打开：稀有访客过一会儿出现
    var hr = new Date().getHours();
    if (hr >= 0 && hr < 5) { visitorKind = 'night'; visitorDue = 9; }
    window.addEventListener('resize', onResize);
    document.addEventListener('visibilitychange', onVisibility);
    var common = ['gesture.kick', 'gesture.laugh', 'gesture.talk', 'gesture.yawn', 'gesture.angry', 'gesture.punch', 'gesture.wave', 'gesture.sulk'];
    types.forEach(function (tp) { tp.prefetchGestures(common); });
    tick0();
    if (!document.hidden) resume(); // 在后台标签里打开的：等切回来再跑
    console.log('%c.... .. / 01101000 01101001', 'font:700 14px monospace;color:#ff7a59', '\n(the pets say hi. there are cheat codes. old ones.)');
  }

  // 新开一局（首次和重启后）
  function afterReset() {
    Object.keys(winEls).forEach(function (id) { sizeWin(id); });
    clearInk();
    drawGraffiti();
    drawWallpaper();
    $('#termLines').innerHTML = '';
    endJob(true);
    restoreCursor();
    termCool = 16; memoCool = 50; stealCool = 25; idleT = 0;
    $('#memoList').innerHTML = '';
    renderMemoEmpty();
    calcPress('C', true);
    if (visitorKind === 'night') visitorDue = 9; // 重启后深夜访客还会再来
    termLine('sys', 'maclingsd: ' + types.length + ' species found in pets.json: ' + types.map(function (tp) { return tp.name; }).join(', '));
    termLine('sys', t('term.warn'));
    termLine('sys', t('term.tip'));
    $$('.icon[data-folder]').forEach(function (el) { el.parentNode.removeChild(el); });
    Object.keys(iconEls).forEach(function (id) { if (!document.body.contains(iconEls[id])) delete iconEls[id]; });
    folderN = 0;
    var radio = $('#levels input[value="' + world.mischief + '"]');
    if (radio) radio.checked = true;
    bestAtStart = loadBest();
    beatNoted = false;
    A.music(false);
    document.body.classList.remove('party');
    fitTerm();
  }

  function sizeWin(id) {
    var w = world.win(id);
    var el = winEls[id];
    if (!w || !el) return;
    if (w.baseH === undefined) w.baseH = w.h;
    el.style.width = w.w + 'px';
    el.style.height = w.h + 'px';
    if (id === 'terminal') fitTerm();
    if (FIT_WINS.indexOf(id) >= 0) fitWinText(id);
  }

  // 文字窗口按语言自适应：德语、俄语这类长的放不下就把窗口往下拉高（不超过 Dock 上沿），
  // 还放不下再把字缩小一两档。换语言、新开一局、窗口尺寸变了时都重算一次。
  var FIT_WINS = ['readme', 'sticky'];
  function fitWinText(id) {
    var w = world.win(id), el = winEls[id];
    if (!w || !el || el.hidden) return;
    var body = el.querySelector('.body');
    if (!body) return;
    el.classList.remove('tight', 'tighter');
    var dock = world.win('dock'); var maxH = Math.max(w.baseH, (dock ? dock.y : H) - 16 - w.y);
    w.h = w.baseH;
    el.style.height = w.h + 'px';
    var need = body.scrollHeight - body.clientHeight;
    if (need > 0) w.h = Math.min(maxH, w.baseH + need + 4);
    el.style.height = w.h + 'px';
    if (body.scrollHeight - body.clientHeight > 0) el.classList.add('tight');
    if (body.scrollHeight - body.clientHeight > 0) { el.classList.remove('tight'); el.classList.add('tighter'); }
    world.buildSurfaces();
  }
  function fitAllText() { if (world) FIT_WINS.forEach(fitWinText); }

  function measure() {
    W = window.innerWidth;
    H = window.innerHeight;
    DPR = lowFx ? 1 : Math.min(window.devicePixelRatio || 1, 2);
    petCanvas.width = Math.round(W * DPR);
    petCanvas.height = Math.round(H * DPR);
    // 涂鸦层换尺寸时把旧的画过去
    var old = null;
    if (inkCanvas.width > 0 && inkCanvas.height > 0) {
      old = document.createElement('canvas');
      old.width = inkCanvas.width; old.height = inkCanvas.height;
      old.getContext('2d').drawImage(inkCanvas, 0, 0);
    }
    inkCanvas.width = Math.round(W * DPR);
    inkCanvas.height = Math.round(H * DPR);
    if (old) inkCtx.drawImage(old, 0, 0, inkCanvas.width, inkCanvas.height);
  }

  var resizeTimer = 0;
  function onResize() {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(function () {
      measure();
      world.resize(W, H);
      Object.keys(winEls).forEach(sizeWin);
      drawWallpaper();
      trashRectAt = 0;
    }, 80);
  }

  /* ---------- 壁纸：低分辨率像素风，四套 ---------- */
  var WALLS = [
    { key: 'wall.sunset', bands: ['#24184a', '#33205e', '#4a2a73', '#6b3586', '#93408d', '#c24f86', '#e8667a', '#ff8a6b', '#ffb06b', '#ffd27a'],
      sun: ['#ffe9a8', '#ffc36b'], hills: ['#5a2f7a', '#3a2263', '#22153f'], stars: true },
    { key: 'wall.night', bands: ['#070816', '#0b0f26', '#101736', '#162046', '#1c2a58', '#22356a', '#2a417c', '#33508f', '#3d5fa0', '#4a6fb0'],
      sun: ['#fff6d8', '#e9e2c0'], hills: ['#1b2550', '#121a3c', '#0a0f26'], stars: true, moon: true },
    { key: 'wall.day', bands: ['#6ec6ff', '#7ccdff', '#8dd4ff', '#9edbff', '#afe2ff', '#c0e9ff', '#d1efff', '#e2f6ff', '#eefaff', '#f8fdff'],
      sun: ['#fff3a0', '#ffd84a'], hills: ['#7bd88f', '#55c070', '#3aa35a'], stars: false },
    { key: 'wall.disco', bands: ['#1a0033', '#33005c', '#5c0099', '#8a00c2', '#b300d9', '#d400b0', '#ff0080', '#ff4d6d', '#ff8a3d', '#ffd23f'],
      sun: ['#ffffff', '#ff7af5'], hills: ['#00e5ff', '#00b3cc', '#007a8c'], stars: true }
  ];

  function drawWallpaper() {
    var th = WALLS[wallIdx];
    var px = W > 900 ? 6 : 4;
    var w = Math.ceil(W / px), h = Math.ceil(H / px);
    wallCanvas.width = w; wallCanvas.height = h;
    var g = wallCtx;
    var horizon = h * 0.72;
    for (var y = 0; y < h; y++) {
      var k = Math.min(th.bands.length - 1, Math.floor(Math.pow(y / horizon, 1.4) * th.bands.length));
      g.fillStyle = th.bands[Math.max(0, k)];
      g.fillRect(0, y, w, 1);
    }
    var seed = 7;
    function rnd() { seed = (seed * 16807) % 2147483647; return seed / 2147483647; }
    if (th.stars) {
      g.fillStyle = '#fff3c4';
      for (var i = 0; i < w * h / 600; i++) g.fillRect(Math.floor(rnd() * w), Math.floor(rnd() * horizon * 0.6), 1, 1);
    }
    // 条纹太阳 / 月亮
    var cx = Math.floor(w * 0.7), cy = Math.floor(horizon * (th.moon ? 0.35 : 0.86)), r = Math.floor(Math.min(w, h) * (th.moon ? 0.09 : 0.16));
    for (var yy = -r; yy <= r; yy++) {
      if (!th.moon && yy > r * 0.15 && ((yy >> 1) % 3 === 0)) continue;
      var half = Math.floor(Math.sqrt(r * r - yy * yy));
      g.fillStyle = yy < 0 ? th.sun[0] : th.sun[1];
      g.fillRect(cx - half, cy + yy, half * 2, 1);
    }
    if (th.moon) { // 月牙
      g.fillStyle = th.bands[2];
      for (var my = -r; my <= r; my++) {
        var mh = Math.floor(Math.sqrt(r * r - my * my));
        g.fillRect(cx - mh + Math.floor(r * 0.45), cy + my - Math.floor(r * 0.2), mh * 2, 1);
      }
    }
    var layers = [
      { base: 0.70, amp: 0.08, f: 0.013, ph: 1 },
      { base: 0.78, amp: 0.07, f: 0.021, ph: 4 },
      { base: 0.87, amp: 0.05, f: 0.034, ph: 9 }
    ];
    layers.forEach(function (L, li) {
      g.fillStyle = th.hills[li];
      for (var x = 0; x < w; x++) {
        var top = h * L.base - h * L.amp * (Math.sin(x * L.f + L.ph) * 0.6 + Math.sin(x * L.f * 2.7 + L.ph * 2) * 0.4);
        top = Math.floor(top / 2) * 2; // 阶梯感
        g.fillRect(x, top, 1, h - top);
      }
    });
    document.body.classList.toggle('disco', th.key === 'wall.disco');
  }

  function nextWallpaper() {
    wallIdx = (wallIdx + 1) % WALLS.length;
    drawWallpaper();
    var n = t('note.wall');
    note(n[0], fmt(n[1], { a: t(WALLS[wallIdx].key) }));
  }

  /* ---------- 涂鸦层 ---------- */
  function clearInk() {
    inkCtx.setTransform(1, 0, 0, 1, 0, 0);
    inkCtx.clearRect(0, 0, inkCanvas.width, inkCanvas.height);
  }

  // 开局就有的"占领宣言"，颜色取自各宠物自己的代表色
  function drawGraffiti() {
    var g = inkCtx;
    g.setTransform(DPR, 0, 0, DPR, 0, 0);
    var text = t('ink.text');
    // 按字数定字号：长的语言（德语、俄语……）自动缩小，别冲出屏幕
    var size = clamp(Math.min(W / (L().display === 'cjk' ? 14 : 16), W * 1.05 / Math.max(8, text.length * (L().display === 'cjk' ? 1 : 0.58))), 26, 92);
    g.save();
    g.globalAlpha = 0.72; // 背景涂鸦淡一点，别和横幅、窗口里的字抢
    g.translate(W * 0.47, H * (W < 760 ? 0.82 : 0.44));
    g.rotate(-0.12);
    g.font = '700 ' + size + 'px ' + L().displayFont;
    g.textAlign = 'center';
    g.lineJoin = 'round';
    g.lineWidth = size / 9;
    g.strokeStyle = 'rgba(29,21,48,.85)';
    g.strokeText(text, 0, 0);
    g.fillStyle = types[0] ? types[0].color : '#ff7a59';
    g.fillText(text, 0, 0);
    g.font = '400 ' + (size * 0.36) + 'px "Chalkboard SE", "Marker Felt", "Comic Sans MS", cursive';
    var sig = '— ' + types.map(function (tp) { return tp.name.toLowerCase(); }).join(', ') + ' & friends';
    g.lineWidth = 4;
    g.strokeText(sig, size * 2.2, size * 0.75);
    g.fillStyle = types[1] ? types[1].color : '#6c8cff';
    g.fillText(sig, size * 2.2, size * 0.75);
    g.restore();
  }

  function inkLine(e) {
    var g = inkCtx;
    g.setTransform(DPR, 0, 0, DPR, 0, 0);
    g.strokeStyle = e.color;
    g.lineWidth = e.w;
    g.lineCap = 'round';
    g.globalAlpha = 0.92;
    g.beginPath();
    g.moveTo(e.x1, e.y1);
    g.lineTo(e.x2, e.y2);
    g.stroke();
    g.globalAlpha = 1;
  }

  /* ---------- Dock：按 pets.json 生成 ---------- */
  var dockSig = '';
  var trashClicks = 0;
  function buildDock() {
    var box = $('#dockItems');
    box.innerHTML = '';
    types.forEach(function (tp) {
      var item = dockItem(t('dock.open', { a: tp.name }));
      var c = document.createElement('canvas');
      c.width = 92; c.height = 92;
      item.insertBefore(c, item.firstChild);
      var dot = document.createElement('span');
      dot.className = 'dot';
      item.appendChild(dot);
      tp.drawThumb(c);
      item.addEventListener('click', function () {
        if (!world || world.phase !== 'play') return;
        var p = world.spawnPet(tp, 80 + Math.random() * (W - 160), 0);
        pop(item);
        if (p && extraPetNote()) return;
        var n = p ? t('note.spawn') : t('note.full');
        note(fmt(n[0], { a: tp.name }), n[1]);
      });
      box.appendChild(item);
    });
    box.appendChild(sep());
    var tr = dockItem(t('dock.translator'), '<svg viewBox="0 0 32 32"><path d="M4 7q0-3 3-3h18q3 0 3 3v12q0 3-3 3H13l-6 5v-5H7q-3 0-3-3z" fill="#ffe66d" stroke="#1d1530" stroke-width="2.5" stroke-linejoin="round"/><path d="M9 13h2M14 13h6M22 13h1" stroke="#1d1530" stroke-width="2.6" stroke-linecap="round"/></svg>');
    tr.classList.add('translator');
    tr.classList.toggle('on', subs);
    tr.addEventListener('click', function () {
      subs = !subs;
      tr.classList.toggle('on', subs);
      pop(tr);
      var n = t(subs ? 'note.subsOn' : 'note.subsOff');
      note(n[0], n[1]);
    });
    box.appendChild(tr);
    var term = dockItem(t('dock.terminal'), '<svg viewBox="0 0 32 32"><rect x="3" y="5" width="26" height="22" rx="4" fill="#15111f" stroke="#1d1530" stroke-width="2.5"/><path d="M8 12l4 3-4 3M15 19h7" fill="none" stroke="#9dffb0" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>');
    // 打开终端：宠物马上凑过来乱敲命令
    term.addEventListener('click', function () { openWin('terminal'); pop(term); if (!job) termCool = Math.min(termCool, 0.6); });
    box.appendChild(term);
    var calc = dockItem(t('dock.calc'), '<svg viewBox="0 0 32 32"><rect x="6" y="3" width="20" height="26" rx="4" fill="#2a2140" stroke="#1d1530" stroke-width="2.5"/><rect x="9" y="6" width="14" height="6" rx="1.5" fill="#cfe8c8"/><g fill="#fff8ec"><circle cx="11" cy="17" r="1.7"/><circle cx="16" cy="17" r="1.7"/><circle cx="11" cy="23" r="1.7"/><circle cx="16" cy="23" r="1.7"/></g><rect x="19.5" y="15.3" width="3.4" height="9.4" rx="1.7" fill="#ff7a59"/></svg>');
    calc.addEventListener('click', function () { openWin('calc'); pop(calc); });
    box.appendChild(calc);
    var ph = dockItem(t('dock.photos'), '<svg viewBox="0 0 32 32"><rect x="3" y="3" width="26" height="26" rx="7" fill="#fff8ec" stroke="#1d1530" stroke-width="2.5"/><g stroke="#1d1530" stroke-width="1.6"><ellipse cx="16" cy="9.5" rx="3" ry="4.5" fill="#ff9eb5"/><ellipse cx="16" cy="22.5" rx="3" ry="4.5" fill="#6c8cff"/><ellipse cx="9.5" cy="16" rx="4.5" ry="3" fill="#ffe66d"/><ellipse cx="22.5" cy="16" rx="4.5" ry="3" fill="#5ee08a"/></g><circle cx="16" cy="16" r="2.4" fill="#ff7a59" stroke="#1d1530" stroke-width="1.6"/></svg>');
    ph.addEventListener('click', function () { openPhotos(); pop(ph); });
    box.appendChild(ph);
    // 最小化的窗口
    world.windows.forEach(function (w) {
      if (!w.minimized || w.open) return;
      var el = winEls[w.id];
      var title = el ? el.querySelector('.title').textContent : w.id;
      var m = dockItem(title, '<svg viewBox="0 0 32 32"><rect x="4" y="6" width="24" height="20" rx="3" fill="#fff8ec" stroke="#1d1530" stroke-width="2.5"/><path d="M4 11h24" stroke="#1d1530" stroke-width="2.5"/><circle cx="8" cy="8.6" r="1.3" fill="#ff6b6b"/></svg>');
      m.classList.add('mini');
      m.addEventListener('click', function () { openWin(w.id); });
      box.appendChild(m);
    });
    box.appendChild(sep());
    var trash = dockItem(t('dock.trash'), '<svg viewBox="0 0 32 32"><path d="M7 10h18l-2 18H9z" fill="#fff8ec" stroke="#1d1530" stroke-width="2.5" stroke-linejoin="round"/><path class="lid" d="M5 10h22M12 10V6h8v4" fill="none" stroke="#1d1530" stroke-width="2.5" stroke-linecap="round"/></svg>');
    trash.classList.add('trash');
    trash.id = 'dockTrash';
    trash.addEventListener('click', function () {
      // 每次点开都翻出点别的
      var keys = ['note.trashDock', 'note.trashDock2', 'note.trashDock3'];
      var n = t(keys[trashClicks++ % keys.length]);
      note(n[0], n[1]);
      pop(trash);
      trash.classList.remove('rattle'); void trash.offsetWidth; trash.classList.add('rattle');
    });
    box.appendChild(trash);
    dockSig = minimizedSig();
    trashRectAt = 0;
  }

  function dockItem(tip, html) {
    var item = document.createElement('div');
    item.className = 'dock-item';
    item.setAttribute('role', 'button');
    item.setAttribute('aria-label', tip);
    item.innerHTML = (html || '') + '<span class="tip"></span>';
    item.querySelector('.tip').textContent = tip;
    return item;
  }
  function sep() { var s = document.createElement('div'); s.className = 'dock-sep'; return s; }
  function pop(el) { el.classList.remove('pop'); void el.offsetWidth; el.classList.add('pop'); sfx('click'); }
  function minimizedSig() {
    return world.windows.filter(function (w) { return w.minimized && !w.open; }).map(function (w) { return w.id; }).join(',');
  }

  // 垃圾桶的位置交给模拟层（宠物掉进去会抗议）
  var trashRectAt = 0;
  function updateTrashRect(now) {
    if (now - trashRectAt < 1000) return;
    trashRectAt = now;
    var el = $('#dockTrash');
    if (!el) { world.trash = null; return; }
    var r = el.getBoundingClientRect();
    world.trash = { x: r.left + 4, y: world.dock.y, w: r.width - 8, h: world.dock.h };
  }

  /* ---------- 输入 ---------- */
  function bindInput() {
    window.addEventListener('pointerdown', onDown, { capture: true, passive: false });
    window.addEventListener('pointermove', onMove, { passive: false });
    window.addEventListener('pointerup', onUp);
    window.addEventListener('pointercancel', onUp);
    document.addEventListener('pointerleave', function () { world.cursor.on = false; });
    window.addEventListener('blur', function () {
      world.cursor.on = false;
      // 切走了：光标先还回去，别让人回来时找不到鼠标
      if (world.cursorThief) world.returnCursor('drop');
      restoreCursor();
    });
    document.addEventListener('dragstart', function (e) { e.preventDefault(); });
    document.addEventListener('contextmenu', onContext);
    document.addEventListener('keydown', onKey);

    $$('.titlebar .lights button').forEach(function (b) {
      b.addEventListener('click', function (e) {
        e.stopPropagation();
        var el = b.closest('[data-win]');
        var w = world.win(el.getAttribute('data-win'));
        if (!w) return;
        sfx('click');
        if (b.classList.contains('l-close')) {
          if (!world.closeWindow(w)) { var n = t('note.cantClose'); note(n[0], n[1]); sfx('error'); }
        } else if (b.classList.contains('l-min')) {
          if (world.minimizeWindow(w)) buildDock();
          else { var n2 = t('note.cantClose'); note(n2[0], n2[1]); sfx('error'); }
        } else {
          world.launchWindow(w);
          if (w.kind === 'normal') w.rot = clamp(w.rot + (Math.random() - 0.5) * 8, -10, 10);
        }
      });
    });

    $('#endingClose').addEventListener('click', function () { minimizeCard(); sfx('click'); });
    $('#panicClose').addEventListener('click', function () { minimizeCard(); sfx('click'); });
    $('#reopenCard').addEventListener('click', function () { reopenCard(); sfx('click'); });
    $('#pillGo').addEventListener('click', function () {
      var which = $('#pillBar').dataset.which;
      hidePill();
      if (which === 'ending') hideEnding(); else $('#restart').click();
    });
    $('#restart').addEventListener('click', function () {
      hidePill();
      $('#panic').hidden = true;
      world.reset();
      buildDock();
      afterReset();
    });
    $('#wakeBtn').addEventListener('click', hideEnding);
    $('#dlgCancel').addEventListener('click', closeDialog);
    var ok = $('#dlgOk');
    ok.addEventListener('pointerenter', function (e) { if (e.pointerType === 'mouse') dodge(); });
    ok.addEventListener('click', function () {
      // 真点到了（触屏上很容易）：电源键被拔了
      var n = t('dialog.caught');
      note(t('menu.shutdown').replace('…', ''), n);
      sfx('error');
      world.refuse();
      closeDialog();
    });
    $$('#levels input').forEach(function (r) {
      r.addEventListener('change', function () {
        world.mischief = parseInt(r.value, 10) || 0;
        sfx('click');
        world.pets.forEach(function (p) { if (p.state === 'ground') world.react(p, world.mischief >= 2 ? ['gesture.laugh', 'gesture.excited'] : ['gesture.sulk', 'gesture.sad', 'gesture.facepalm']); });
      });
    });
    $('#mbClock').addEventListener('click', onClock);
  }

  function pt(e) { return { x: e.clientX, y: e.clientY, t: performance.now() }; }

  // 长按 = 右键菜单（只给触屏用；鼠标有真正的右键）
  var pressTimer = 0;
  var pressType = 'mouse';
  function startPress(x, y, fn) {
    clearTimeout(pressTimer);
    if (pressType === 'mouse') return;
    pressTimer = setTimeout(function () {
      if (!drag) return;
      var p = samples[samples.length - 1] || { x: x, y: y };
      if (Math.abs(p.x - x) + Math.abs(p.y - y) > 10) return;
      fn();
    }, 520);
  }

  function onDown(e) {
    if (!world) return;
    A.unlock();
    if (e.button !== undefined && e.button > 0) return;
    var target = e.target;
    // 菜单开着：点菜单外面先关菜单
    if (!$('#menu').hidden && !target.closest('#menu')) {
      var mbItem = target.closest('#menubar [data-menu]');
      closeMenu();
      if (!mbItem) { e.preventDefault(); e.stopPropagation(); return; }
    }
    // 光标被偷时点一下也算抢回来
    if (stolen && world.cursorThief) world.returnCursor('wiggle');
    if (target.closest('#menu') || target.closest('#menubar') || target.closest('#dialog') || target.closest('#ending') || target.closest('#bootError')) return;
    // 定格（创造亚当）期间桌面不接受操作
    if (world.pauseT > 0) { e.preventDefault(); e.stopPropagation(); return; }
    pressType = e.pointerType || 'mouse';
    var p = pt(e);
    samples = [p];

    // 先看是不是点中了宠物（宠物画在最上层的 canvas 上）
    if (!target.closest('.panic-box')) {
      var pet = world.petAt(p.x, p.y);
      if (pet) {
        e.preventDefault();
        e.stopPropagation();
        drag = { kind: 'petPending', pet: pet, x0: p.x, y0: p.y, t0: p.t };
        startPress(p.x, p.y, function () {
          if (drag && drag.kind === 'petPending') { drag = null; openContextFor(p.x, p.y, pet); }
        });
        capture(e);
        return;
      }
    }
    if (!$('#panic').hidden) return;
    if (target.closest('.lights') || target.closest('a') || target.closest('.dock-item') || target.closest('input') || target.closest('label')) return;

    var tb = target.closest('.titlebar');
    if (tb) {
      var id = tb.parentElement.getAttribute('data-win');
      var w = world.win(id);
      if (w) {
        e.preventDefault();
        focusWin(id);
        w.held = true; // 床被主人拖着时不自己挪
        drag = { kind: 'win', w: w, offX: p.x - w.x, offY: p.y - w.y };
        capture(e);
      }
      return;
    }
    var winEl = target.closest('[data-win]');
    if (winEl) { focusWin(winEl.getAttribute('data-win')); return; }

    var iconEl = target.closest('.icon');
    if (iconEl) {
      var ic = iconById(iconEl.getAttribute('data-icon'));
      if (ic) {
        e.preventDefault();
        $$('.icon.selected').forEach(function (el) { el.classList.remove('selected'); });
        iconEl.classList.add('selected');
        world.grabIcon(ic);
        drag = { kind: 'icon', ic: ic, el: iconEl, offX: ic.x - p.x, offY: ic.y - p.y, sx: p.x, sy: p.y, moved: false };
        startPress(p.x, p.y, function () {
          if (drag && drag.kind === 'icon' && !drag.moved) {
            world.releaseIcon(drag.ic, 0, 0);
            var el = drag.el;
            drag = null;
            openContext(p.x, p.y, iconMenu(ic, el));
          }
        });
        capture(e);
      }
      return;
    }

    // 空白桌面：框选，松手变成临时平台；长按是右键菜单
    if (target === document.body || target.closest('#desktop') || target.tagName === 'CANVAS' || target.id === 'night') {
      e.preventDefault();
      $$('.icon.selected').forEach(function (el) { el.classList.remove('selected'); });
      drag = { kind: 'marquee', x0: p.x, y0: p.y, x1: p.x, y1: p.y };
      var m = $('#marquee');
      m.hidden = false;
      setMarquee(drag);
      startPress(p.x, p.y, function () {
        if (drag && drag.kind === 'marquee') { $('#marquee').hidden = true; drag = null; openContext(p.x, p.y, desktopMenu(p.x, p.y)); }
      });
      capture(e);
    }
  }

  function capture(e) {
    try { document.documentElement.setPointerCapture(e.pointerId); } catch (err) { /* 有的浏览器不让，无所谓 */ }
  }

  var lastCur = null;
  function onMove(e) {
    if (!world) return;
    var p = pt(e);
    // 光标位置给模拟层（只认鼠标；拖东西时不算）
    var c = world.cursor;
    if (e.pointerType === 'mouse') {
      hasMouse = true;
      // 光标被偷了：晃鼠标攒"拉扯值"，够了就抢回来
      if (stolen && lastCur) {
        tug += Math.abs(p.x - lastCur.x) + Math.abs(p.y - lastCur.y);
        if (tug > 900 && world.cursorThief) world.returnCursor('wiggle');
      }
      if (idleT > 2) world.cancelSteal(); // 主人回来了：还没得手的放弃
      idleT = 0;
    }
    if (e.pointerType === 'mouse' && !drag && !stolen) {
      if (lastCur && p.t > lastCur.t) {
        var dt = (p.t - lastCur.t) / 1000;
        c.vx = c.vx * 0.5 + 0.5 * (p.x - lastCur.x) / Math.max(dt, 0.008);
        c.vy = c.vy * 0.5 + 0.5 * (p.y - lastCur.y) / Math.max(dt, 0.008);
      }
      c.x = p.x; c.y = p.y; c.on = p.y > MENU_H + 4 && $('#menu').hidden;
      lastCur = p;
    } else {
      if (e.pointerType === 'mouse') lastCur = p;
      c.on = false;
    }
    if (!drag) {
      var over = !!world.petAt(p.x, p.y);
      document.body.classList.toggle('over-pet', over);
      return;
    }
    e.preventDefault();
    samples.push(p);
    if (samples.length > 8) samples.shift();
    var v = velocity();
    if (drag.kind === 'petPending') {
      // 结局里大家在睡觉：只能摸，不能拎出来
      // 手指点床上翻身的那只是想哄它：手指一抖就变成拖拽会把它拽出床，触屏上点睡着的宠物放宽一点
      var slop = pressType !== 'mouse' && drag.pet.state === 'sleep' ? 18 : 7;
      if (world.phase !== 'ending' && Math.abs(p.x - drag.x0) + Math.abs(p.y - drag.y0) > slop) {
        world.grab(drag.pet, drag.x0, drag.y0);
        drag = { kind: 'pet', pet: drag.pet };
        document.body.classList.add('dragging-pet');
        world.dragPet(drag.pet, p.x, p.y, v.x);
      }
    } else if (drag.kind === 'pet') {
      world.dragPet(drag.pet, p.x, p.y, v.x);
    } else if (drag.kind === 'win') {
      world.moveWindow(drag.w, p.x - drag.offX, p.y - drag.offY);
    } else if (drag.kind === 'icon') {
      if (Math.abs(p.x - drag.sx) + Math.abs(p.y - drag.sy) > 5) drag.moved = true;
      world.moveIcon(drag.ic, p.x + drag.offX, p.y + drag.offY);
    } else if (drag.kind === 'marquee') {
      drag.x1 = p.x; drag.y1 = p.y;
      setMarquee(drag);
    }
  }

  function onUp() {
    clearTimeout(pressTimer);
    A.unlock(); // 触屏上 pointerup 才算用户激活
    if (!drag) return;
    var v = velocity();
    if (drag.kind === 'petPending') {
      world.pat(drag.pet); // 轻点 = 摸摸
    } else if (drag.kind === 'pet') {
      world.release(drag.pet, v.x, v.y);
      document.body.classList.remove('dragging-pet');
    } else if (drag.kind === 'win') {
      drag.w.held = false;
    } else if (drag.kind === 'icon') {
      if (!drag.moved) {
        var now = performance.now();
        if (lastTap && lastTap.id === drag.ic.id && now - lastTap.t < 450) { openIcon(drag.ic, drag.el); lastTap = null; }
        else lastTap = { id: drag.ic.id, t: now };
        world.releaseIcon(drag.ic, 0, 0);
      } else {
        world.releaseIcon(drag.ic, v.x, v.y);
      }
    } else if (drag.kind === 'marquee') {
      $('#marquee').hidden = true;
      var x = Math.min(drag.x0, drag.x1), y = Math.min(drag.y0, drag.y1);
      var w = Math.abs(drag.x1 - drag.x0), h = Math.abs(drag.y1 - drag.y0);
      if (w >= 30 && y > MENU_H + 4) {
        world.addLedge(x, y, w, h);
        sfx('ledge');
      }
    }
    drag = null;
    samples = [];
  }

  // 最近约 90ms 的位移算速度
  function velocity() {
    if (samples.length < 2) return { x: 0, y: 0 };
    var last = samples[samples.length - 1];
    var first = samples[0];
    for (var i = samples.length - 2; i >= 0; i--) {
      first = samples[i];
      if (last.t - samples[i].t > 90) break;
    }
    var dt = (last.t - first.t) / 1000;
    if (dt <= 0.001) return { x: 0, y: 0 };
    return { x: (last.x - first.x) / dt, y: (last.y - first.y) / dt };
  }

  function setMarquee(d) {
    var m = $('#marquee');
    m.style.left = Math.min(d.x0, d.x1) + 'px';
    m.style.top = Math.min(d.y0, d.y1) + 'px';
    m.style.width = Math.abs(d.x1 - d.x0) + 'px';
    m.style.height = Math.abs(d.y1 - d.y0) + 'px';
  }

  function focusWin(id) {
    var el = winEls[id];
    if (!el || id === 'dock') return;
    el.style.zIndex = ++zTop;
  }

  function openWin(id) {
    var w = world.win(id);
    if (!w) return;
    var wasMin = w.minimized;
    if (id === 'about') fillAbout();
    world.openWindow(w);
    sizeWin(id);
    focusWin(id);
    if (wasMin) buildDock();
  }

  function iconById(id) {
    for (var i = 0; i < world.icons.length; i++) if (world.icons[i].id === id) return world.icons[i];
    return null;
  }

  function openIcon(ic, el) {
    sfx('click');
    var open = el.getAttribute('data-open');
    if (open) { openWin(open); return; }
    var link = el.getAttribute('data-link-open');
    if (link) { openLink(link); return; }
    var n = t('note.info');
    note(el.querySelector('span').textContent, n[1]);
  }

  /* ---------- 键盘彩蛋 ---------- */
  var KONAMI = ['arrowup', 'arrowup', 'arrowdown', 'arrowdown', 'arrowleft', 'arrowright', 'arrowleft', 'arrowright', 'b', 'a'];
  var keyBuf = [];
  var typed = '';
  function onKey(e) {
    if (!world) return;
    if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) return;
    A.unlock();
    var k = (e.key || '').toLowerCase();
    if (k === 'escape') { if (minimizeCard()) return; closeMenu(); closeDialog(); return; }
    // 结局卡片上回车 = 叫醒它们（冲成绩时不用每回合去点按钮）
    if (k === 'enter' && endingOn) { e.preventDefault(); hideEnding(); return; }
    keyBuf.push(k);
    if (keyBuf.length > KONAMI.length) keyBuf.shift();
    if (keyBuf.join() === KONAMI.join()) { keyBuf = []; party(); return; }
    if (k.length === 1) {
      typed = (typed + k).slice(-12);
      if (/(^|[^a-z])(hi|hello|hey)$/.test(typed)) { typed = ''; world.greet(); var n = t('note.hi'); note(n[0], n[1]); }
    }
  }

  function party() {
    A.unlock();
    world.party(10);
    var gp = world.partyGuitar ? petById(world.partyGuitar) : null;
    if (gp) note2('note.partyGuitar', { a: gp.name });
    else { var n = t('note.party'); note(n[0], n[1]); }
    // 派对音乐跟着 world.partyT 走（见 syncParty）；放不了音乐（静音、还没解锁）时才响原来那段小号
    if (!A.music(true)) sfx('party');
    document.body.classList.add('party');
    for (var i = 0; i < (lowFx ? 40 : 120); i++) addParticle('confetti', Math.random() * W, MENU_H - Math.random() * 200);
  }

  // 每帧对一下派对状态：派对结束就淡出音乐、去掉彩色滤镜；中途取消静音、切回页面时把音乐接上
  function syncParty() {
    var on = world.partyT > 0 && !world.over;
    if (on && !A.musicOn()) A.music(true);
    else if (!on && A.musicOn()) A.music(false);
    if (!on && document.body.classList.contains('party')) document.body.classList.remove('party');
  }

  var clockClicks = [];
  function onClock() {
    var now = performance.now();
    clockClicks = clockClicks.filter(function (x) { return now - x < 2500; });
    clockClicks.push(now);
    sfx('click');
    if (clockClicks.length >= 5) {
      clockClicks = [];
      napClock = 6;
      var n = t('note.clock');
      note(n[0], n[1]);
      world.pets.forEach(function (p) { world.react(p, ['gesture.yawn', 'gesture.stretch']); });
    }
  }

  /* ---------- 菜单栏的假菜单 ---------- */
  function bindMenus() {
    $$('#menubar [data-menu]').forEach(function (el) {
      el.addEventListener('click', function (e) {
        e.stopPropagation();
        var id = el.getAttribute('data-menu');
        if (!$('#menu').hidden && menuAnchor === el) { closeMenu(); return; }
        sfx('click');
        openMenu(el, menuItems(id));
      });
      el.addEventListener('pointerenter', function (e) {
        if (e.pointerType === 'mouse' && !$('#menu').hidden && menuAnchor && menuAnchor !== el && menuAnchor.closest('#menubar')) {
          openMenu(el, menuItems(el.getAttribute('data-menu')));
        }
      });
    });
  }

  // 菜单栏放不下（手机上打到后期，回合、只数、得分都变长）时按顺序让步：
  // 先藏“帮助”菜单，再把回合那格字号缩小，最后藏应用名。放得下就全部还原。
  function fitMenubar() {
    var mb = $('#menubar'), help = $('[data-menu="help"]'), app = $('.mb-app'), mr = $('#mbRound');
    if (!mb) return;
    help.style.display = ''; app.style.display = ''; mr.style.fontSize = '';
    var over = function () { return mb.scrollWidth > mb.clientWidth + 1; };
    if (!over()) return;
    help.style.display = 'none';
    var fs = parseFloat(getComputedStyle(mr).fontSize) || 12;
    while (over() && fs > 9) { fs -= 0.5; mr.style.fontSize = fs + 'px'; }
    if (over()) app.style.display = 'none';
  }

  // 第一次自己多开宠物时说明一下：回合不变，但更难哄，基础分也更高（一局只说一次）
  function extraPetNote() {
    if (notesShown.extraPet || world.pets.length <= world.round + 1) return false;
    notesShown.extraPet = true;
    note2('note.extraPet');
    return true;
  }
  function note2(key, vars) { var n = t(key); note(fmt(n[0], vars), fmt(n[1], vars)); }

  function menuItems(id) {
    switch (id) {
      case 'apple': return [
        { label: t('menu.about'), act: function () { openWin('about'); } },
        { sep: true },
        { label: t('menu.settings'), act: function () { openWin('settings'); } },
        { sep: true },
        { label: t('menu.sleep'), act: function () { world.refuse(); note2('note.sleep'); } },
        { label: t('menu.restart'), act: restartMac },
        { label: t('menu.shutdown'), act: openDialog }
      ];
      case 'app': return [
        { label: t('menu.aboutApp'), act: function () { openWin('readme'); } },
        { label: t('menu.download'), act: function () { openLink('download'); } },
        { label: t('menu.source'), act: function () { openLink('source'); } },
        { sep: true },
        { label: t('menu.quit'), key: '⌘Q', act: function () { note2('note.quit'); world.pets.forEach(function (p) { world.say(p, 'giggle', 1); world.react(p, ['gesture.laugh']); }); } }
      ];
      case 'file': return [
        { label: t('menu.newFolder'), key: '⇧⌘N', act: function () { newFolder(W * (0.15 + Math.random() * 0.7), MENU_H + 60); } },
        { label: t('menu.openReadme'), act: function () { openWin('readme'); } },
        { label: t('menu.openTerminal'), act: function () { openWin('terminal'); } },
        { label: t('menu.openMemo'), act: function () { openWin('memo'); } },
        { sep: true },
        { label: t('menu.download'), act: function () { openLink('download'); } }
      ];
      case 'edit': return [
        { label: t('menu.undo'), key: '⌘Z', disabled: true },
        { sep: true },
        { label: t('menu.cut'), key: '⌘X', act: function () { note2('note.cut'); } },
        { label: t('menu.copy'), key: '⌘C', disabled: true },
        { label: t('menu.paste'), key: '⌘V', act: function () {
          var tp = types[Math.floor(Math.random() * types.length)];
          if (world.phase === 'play' && world.spawnPet(tp, 80 + Math.random() * (W - 160), 0)) { if (!extraPetNote()) note2('note.paste'); }
          else note2('note.full');
        } },
        { label: t('menu.selectAll'), key: '⌘A', act: function () {
          $$('.icon').forEach(function (el) { el.classList.add('selected'); });
          world.pets.forEach(function (p) { if (p.state === 'ground') world.say(p, 'refuse', 0.8); });
          note2('note.selectAll');
        } }
      ];
      case 'view': return [
        { label: t('menu.subs'), check: subs, act: function () { var tr = $('.dock-item.translator'); if (tr) tr.click(); } },
        { label: t('menu.lang'), act: function () { setTimeout(function () { openMenu($('#mbLang'), langMenu()); }, 0); } },
        { sep: true },
        { label: t('menu.wallpaper'), act: nextWallpaper },
        { label: t('menu.cleanUp'), act: function () { world.cleanUp(); } }
      ];
      case 'help': return [
        { label: t('menu.howto'), act: function () { openWin('sticky'); } },
        { label: t('menu.secret'), act: function () { note2('note.secret'); } },
        { sep: true },
        { label: t('menu.source'), act: function () { openLink('source'); } }
      ];
    }
    return [];
  }

  function desktopMenu(x, y) {
    return [
      { label: t('ctx.newFolder'), act: function () { newFolder(x, y); } },
      { label: t('ctx.wallpaper'), act: nextWallpaper },
      { label: t('ctx.cleanUp'), act: function () { world.cleanUp(); } },
      { sep: true },
      { label: t('ctx.info'), act: function () { note2('note.info'); } }
    ];
  }

  function petMenu(p) {
    return [
      { label: t('ctx.pet', { a: p.name }), act: function () { world.pat(p); } },
      { sep: true },
      { label: t('ctx.feed'), act: function () { world.care(p, 'feed'); } },
      { label: t('ctx.water'), act: function () { world.care(p, 'water'); } },
      { label: t('ctx.bath'), act: function () { world.care(p, 'bath'); } },
      { sep: true },
      { label: t('ctx.profile'), act: function () { showProfile(p); } },
      { label: t('ctx.throwAway'), act: function () { trashPet(p); } }
    ];
  }

  function iconMenu(ic, el) {
    return [
      { label: el.querySelector('span').textContent, act: function () { openIcon(ic, el); } },
      { sep: true },
      { label: t('ctx.info'), act: function () { note2('note.info'); } }
    ];
  }

  function onContext(e) {
    e.preventDefault();
    if (!world || drag) return;
    A.unlock();
    var target = e.target;
    if (target.closest('#menubar') || target.closest('#menu') || target.closest('#dialog') || target.closest('#ending')) return;
    var pet = world.petAt(e.clientX, e.clientY);
    if (pet) { openContextFor(e.clientX, e.clientY, pet); return; }
    var iconEl = target.closest('.icon');
    if (iconEl) {
      var ic = iconById(iconEl.getAttribute('data-icon'));
      if (ic) { openContext(e.clientX, e.clientY, iconMenu(ic, iconEl)); return; }
    }
    if (target.closest('[data-win]')) return;
    openContext(e.clientX, e.clientY, desktopMenu(e.clientX, e.clientY));
  }

  function openContextFor(x, y, pet) {
    if (world.phase === 'ending') { world.pat(pet); return; }
    openContext(x, y, petMenu(pet));
  }

  var menuAnchor = null;
  function renderMenu(items) {
    var m = $('#menu');
    m.innerHTML = '';
    items.forEach(function (it) {
      if (it.sep) { var s = document.createElement('div'); s.className = 'menu-sep'; m.appendChild(s); return; }
      var b = document.createElement('button');
      b.className = 'menu-item' + (it.check ? ' checked' : '');
      b.disabled = !!it.disabled;
      b.setAttribute('role', 'menuitem');
      var l = document.createElement('span');
      l.textContent = it.label;
      b.appendChild(l);
      if (it.key) { var k = document.createElement('kbd'); k.textContent = it.key; b.appendChild(k); }
      b.addEventListener('click', function (e) {
        e.stopPropagation();
        closeMenu();
        sfx('click');
        if (it.act) it.act();
      });
      m.appendChild(b);
    });
    m.hidden = false;
    return m;
  }

  function openMenu(anchor, items) {
    $$('#menubar .open').forEach(function (el) { el.classList.remove('open'); });
    menuAnchor = anchor;
    anchor.classList.add('open');
    var m = renderMenu(items);
    var r = anchor.getBoundingClientRect();
    m.style.left = Math.max(4, Math.min(r.left, W - m.offsetWidth - 4)) + 'px';
    m.style.top = (MENU_H + 1) + 'px';
  }

  function openContext(x, y, items) {
    $$('#menubar .open').forEach(function (el) { el.classList.remove('open'); });
    menuAnchor = null;
    var m = renderMenu(items);
    m.style.left = Math.max(4, Math.min(x, W - m.offsetWidth - 4)) + 'px';
    m.style.top = Math.max(MENU_H + 2, Math.min(y, H - m.offsetHeight - 4)) + 'px';
    sfx('click');
  }

  function closeMenu() {
    $('#menu').hidden = true;
    $$('#menubar .open').forEach(function (el) { el.classList.remove('open'); });
    menuAnchor = null;
  }

  /* ---------- 菜单里的动作 ---------- */
  var FOLDER_SVG = '<svg viewBox="0 0 52 52" aria-hidden="true"><path d="M4 14 q0-5 5-5 h11 l5 5 h18 q5 0 5 5 v22 q0 5-5 5 h-34 q-5 0-5-5z" fill="#8fd3ff" stroke="#1d1530" stroke-width="3" stroke-linejoin="round"/></svg>';
  function newFolder(x, y) {
    if (folderN >= 5) { note2('note.folderFull'); return; }
    folderN++;
    var id = 'folder' + folderN;
    var el = document.createElement('div');
    el.className = 'icon';
    el.setAttribute('data-icon', id);
    el.setAttribute('data-folder', '1');
    el.innerHTML = FOLDER_SVG + '<span data-i18n="icon.folder"></span>';
    el.querySelector('span').textContent = t('icon.folder') + (folderN > 1 ? ' ' + folderN : '');
    $('#desktop').insertBefore(el, $('#desktop .win'));
    iconEls[id] = el;
    world.addIcon({ id: id, fx: clamp(x, 40, W - 40) / W, y: clamp(y, MENU_H + 90, H - 120), w: 76, h: 86 });
    note2('note.folder');
    sfx('spawn');
  }

  function showProfile(p) {
    var P = p.type.personality;
    var dots = function (v) { var n = clamp(Math.round(v / 1.6 * 5), 1, 5); return '●●●●●'.slice(0, n) + '○○○○○'.slice(0, 5 - n); };
    var n = t('note.profile');
    note(fmt(n[0], { a: p.name }), fmt(n[1], { s: Math.round(P.walkSpeed), c: dots(P.curiosity), p: dots(P.playfulness), z: dots(P.sleepiness), o: dots(P.sociability) }), 6500);
  }

  function trashPet(p) {
    if (!world.trash) return;
    world.cancelScene(p);
    world.toAir(p, 0, 200);
    p.x = world.trash.x + world.trash.w / 2;
    p.y = world.trash.y - 50;
    p.bedImmune = 1; // 床可能正好在垃圾桶上方，别半路掉进床里
    p.thrown = false;
    p.chute = false;
  }

  function restartMac() {
    note2('note.restart');
    document.body.classList.add('rebooting');
    setTimeout(function () {
      closeDialog();
      hideEnding(true);
      hidePill();
      $('#panic').hidden = true;
      world.reset();
      buildDock();
      afterReset();
    }, 700);
    setTimeout(function () { document.body.classList.remove('rebooting'); }, 1500);
  }

  function openDialog() {
    var d = $('#dialog');
    d.hidden = false;
    var ok = $('#dlgOk');
    ok.style.transform = '';
    world.refuse();
  }
  function closeDialog() { $('#dialog').hidden = true; }
  function dodge() {
    var ok = $('#dlgOk');
    var dx = (Math.random() < 0.5 ? -1 : 1) * (60 + Math.random() * 120);
    var dy = (Math.random() - 0.5) * 120;
    ok.style.transform = 'translate(' + dx.toFixed(0) + 'px,' + dy.toFixed(0) + 'px) rotate(' + ((Math.random() - 0.5) * 20).toFixed(0) + 'deg)';
    sfx('shake');
  }

  /* 彩蛋：序列号可以点。每点一次乱码一阵，"解密"出下一句；最后一句出来就开派对 */
  var serialBase = '', serialStep = 0, serialTimer = 0;
  var SERIAL_EGGS = ['N0T-Y0UR-MAC-ANYM0RE', 'ST0P-P0K1NG-TH4T', 'F33D-M3-SN4CKS', 'Z2Z-Z2Z-Z2Z-Z2Z', '4D0PT-US-PL3AS3'];
  function serialEgg() {
    var se = $('#aboutSerial');
    var target = serialStep < SERIAL_EGGS.length ? SERIAL_EGGS[serialStep] : serialBase;
    var last = serialStep === SERIAL_EGGS.length - 1;
    serialStep = (serialStep + 1) % (SERIAL_EGGS.length + 1);
    var chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ0123456789', n = 0;
    clearInterval(serialTimer);
    sfx('shake');
    serialTimer = setInterval(function () {
      n++;
      var out = '';
      for (var i = 0; i < target.length; i++) {
        out += (i < n || target[i] === '-') ? target[i] : chars[Math.floor(Math.random() * chars.length)];
      }
      se.textContent = out;
      if (n >= target.length) {
        clearInterval(serialTimer);
        if (last) party();
      }
    }, 35);
  }

  function fillAbout() {
    if (!world) return;
    $('#aboutCpu').textContent = t('about.cpuV', { n: world.pets.length });
    serialBase = 'C02-' + types.map(function (tp) { return tp.name.slice(0, 3).toUpperCase(); }).join('-') + '-NAP';
    serialStep = 0;
    var se = $('#aboutSerial');
    se.textContent = serialBase;
    if (!se.dataset.egg) {
      se.dataset.egg = '1';
      se.style.cursor = 'pointer';
      se.addEventListener('click', serialEgg);
    }
    var c = $('#aboutPic');
    var g = c.getContext('2d');
    g.clearRect(0, 0, c.width, c.height);
    var n = Math.min(types.length, 4);
    for (var i = 0; i < n; i++) {
      var tp = types[i];
      var S = Math.min(70 / tp.body.h, 60 / tp.body.w);
      g.imageSmoothingEnabled = !tp.pixelated;
      tp.draw(g, tp.resolve('idle'), 0, c.width * (i + 0.5) / n, c.height - 6, i % 2 ? -1 : 1, S, 0);
    }
  }

  /* ---------- 主循环（页面隐藏时整个停掉） ---------- */
  var running = false, rafId = 0, lastRaf = 0, timers = [];
  // 先把布局同步一次再显示桌面（宠物图加载完之前，窗口和图标都还堆在左上角）
  function tick0() {
    syncDom(performance.now());
    document.body.classList.add('ready');
  }
  function resume() {
    if (running || !world) return;
    running = true;
    lastTs = 0;
    lastRaf = performance.now();
    rafId = requestAnimationFrame(frame);
    timers.push(setInterval(tickClock, 1000));
    timers.push(setInterval(glitchMenu, 900));
    // 有的嵌入环境不给 rAF：用定时器兜底补帧
    timers.push(setInterval(function () { if (performance.now() - lastRaf > 300) tick(performance.now()); }, 100));
    tickClock();
    A.pause(false);
  }
  function suspend() {
    running = false;
    cancelAnimationFrame(rafId);
    timers.forEach(clearInterval);
    timers = [];
    A.pause(true);
  }
  function onVisibility() {
    if (document.hidden) {
      if (world.cursorThief) world.returnCursor('drop');
      restoreCursor();
      suspend();
      document.title = t('hidden.title');
      favTick(world.time); // 切走了：标签页图标直接换成“安静”（闭眼、变淡）
    }
    else { document.title = t('title'); resume(); fav.check = 0; }
  }

  function frame() {
    if (!running) return;
    rafId = requestAnimationFrame(frame);
    lastRaf = performance.now();
    tick(lastRaf, true);
  }

  var perfAcc = 0, perfN = 0, perfSlow = 0;
  function tick(ts, fromRaf) {
    if (!running) return;
    var dt = lastTs ? (ts - lastTs) / 1000 : 1 / 60;
    lastTs = ts;
    if (fromRaf) watchPerf(dt); // 定时器兜底补的帧不算（那是环境不给 rAF，不是设备慢）
    dt = clamp(dt, 0, 1 / 30);
    world.step(dt);
    handleEvents();
    syncParty();
    favTick(world.time);
    director(dt);
    syncDom(ts);
    stepParticles(dt);
    drawPets(dt);
  }

  // 低端设备：连续几秒掉帧就降分辨率、关掉贵的特效
  function watchPerf(dt) {
    if (lowFx || dt > 0.25) return;
    perfAcc += dt; perfN++;
    if (perfAcc < 2) return;
    var avg = perfAcc / perfN;
    perfAcc = 0; perfN = 0;
    if (avg > 1 / 38) perfSlow++; else perfSlow = 0;
    if (perfSlow >= 3) {
      lowFx = true;
      // 跑不动：不再加新宠物（已经在的不赶走）
      world.maxPets = Math.min(world.maxPets, Math.max(18, world.pets.length));
      PetKit.variant.plain = true; // 稀有访客只戴帽子不换色
      document.body.classList.add('lowfx');
      measure();
      clearInk();
      drawGraffiti();
    }
  }

  function handleEvents() {
    var evs = world.events;
    for (var i = 0; i < evs.length; i++) {
      var e = evs[i];
      switch (e.type) {
        case 'ink': inkLine(e); break;
        case 'log': logLine(e); break;
        case 'sfx': sfx(e.name); break;
        case 'speak': {
          // 只数多时大家一起说话会吵成一片：同一时间只响一只
          var now = performance.now();
          if (now - lastSpeak < 220) break;
          lastSpeak = now;
          var p = petById(e.id);
          if (p) A.speak(bubbleCode(p, e.kind, e.r), p.type.speech, 1 + (types.indexOf(p.type) % 3) * 0.18);
          break;
        }
        case 'stir':
          sfx('stir');
          once('stir', function () { note2('note.stir'); });
          break;
        case 'wriggle': {
          var wp = petById(e.id);
          if (drag && drag.pet === wp) { drag = null; samples = []; document.body.classList.remove('dragging-pet'); }
          once('wriggle', function () { note2('note.wriggle', { a: wp ? wp.name : '' }); });
          break;
        }
        case 'dodged': {
          var dp = petById(e.id);
          once('dodge', function () { note2('note.dodge', { a: dp ? dp.name : '' }); });
          break;
        }
        case 'rescued': {
          var rq = petById(e.id), rp = petById(e.by);
          once('rescue', function () { note2('note.rescue', { a: rp ? rp.name : '', b: rq ? rq.name : '' }); });
          break;
        }
        case 'bedSize': sizeWin('bed'); break;
        case 'fx': for (var k = 0; k < e.n; k++) addParticle(e.kind, e.x, e.y); break;
        case 'screenShake':
          if (reduceMotion) break;
          document.body.classList.remove('shake'); void document.body.offsetWidth;
          document.body.classList.add('shake');
          break;
        case 'iconKicked': {
          var el = iconEls[e.id];
          if (el) el.classList.add('kicked');
          once('kick', function () { note2('note.kick', { a: el ? el.querySelector('span').textContent : e.id }); });
          break;
        }
        case 'tucked': once('sleep', function () { note2('note.firstSleep'); }); addParticle('zzz', 0, 0, e.id); break;
        case 'yeet': {
          var yp = petById(e.id);
          for (var y = 0; y < 8; y++) addParticle('whoosh', e.side < 0 ? 0 : W, e.y - 30);
          if (!reduceMotion) { document.body.classList.remove('shake'); void document.body.offsetWidth; document.body.classList.add('shake'); }
          once('yeet', function () { note2('note.yeet', { a: yp ? yp.name : '' }); });
          break;
        }
        case 'trashed': {
          var tp = petById(e.id);
          var tr = $('#dockTrash');
          if (tr) { tr.classList.remove('rattle'); void tr.offsetWidth; tr.classList.add('rattle'); }
          note2('note.trashed', { a: tp ? tp.name : '' });
          break;
        }
        case 'clear': {
          var b = t('banner.clear');
          banner(b[0], fmt(b[1], { a: e.round }));
          winEls.bed.classList.remove('happy'); void winEls.bed.offsetWidth;
          winEls.bed.classList.add('happy');
          break;
        }
        // 金色访客按"连续几局都哄睡成功"算：一局只在第一次通关时记一次
        case 'ending': showEnding(e); if (e.first) countEnding(); restoreCursor(); endJob(true); break;
        case 'round':
          if (e.name) note2('note.round', { a: e.name, b: e.round });
          // 这一回合新加的花样，各提示一次
          (e.news || []).forEach(function (k) {
            var key = { restless: 'note.restless', dodge: 'note.dodgeNew', bedMove: 'note.bedMove', wriggle: 'note.wriggleNew',
              rescue: 'note.rescueNew', bedShrink: 'note.bedShrink', drain: 'note.drain' }[k];
            if (key) once('new.' + k, function () { note2(key); });
          });
          fillAbout();
          if (visitorKind === 'gold' && !visitorShown) visitorDue = 2.5; // 连续第三次哄睡之后，下一回合来访
          break;
        case 'creation':
          // 拎着的那只被"定格"接管了，松手不再算扔
          if (drag && (drag.kind === 'pet' || drag.kind === 'petPending')) { drag = null; samples = []; document.body.classList.remove('dragging-pet'); }
          closeMenu();
          var cl = petById(e.l), cu = petById(e.u);
          var cb = t('banner.creation');
          banner(cb[0], fmt(cb[1], { a: cu ? cu.name : '', b: cl ? cl.name : '' }));
          break;
        case 'stolen': {
          var sp = petById(e.id);
          stolen = true; tug = 0; flyCur = null;
          document.body.classList.add('cursor-stolen');
          note2('note.stolen', { a: sp ? sp.name : '' });
          break;
        }
        case 'cursorBack': {
          if (!stolen) break;
          // 假光标从宠物手里飞回真光标的位置，然后再把真光标显示出来
          flyCur = { x0: e.x, y0: e.y, t: 0 };
          var bp = petById(e.id);
          if (e.why === 'wiggle') note2('note.cursorBack', { a: bp ? bp.name : '' });
          break;
        }
        case 'panic':
          streak(0);
          restoreCursor();
          endJob(true);
          showPanic(e);
          break;
        case 'reset':
          notesShown = {};
          $$('.icon.kicked').forEach(function (el2) { el2.classList.remove('kicked'); });
          break;
      }
    }
    evs.length = 0;
  }

  function once(key, fn) { if (notesShown[key]) return; notesShown[key] = true; fn(); }
  function petById(id) {
    for (var i = 0; i < world.pets.length; i++) if (world.pets[i].id === id) return world.pets[i];
    return null;
  }

  var napClock = 0;
  function syncDom(now) {
    for (var i = 0; i < world.windows.length; i++) {
      var w = world.windows[i];
      var el = winEls[w.id];
      if (!el) continue;
      if (el._open !== w.open) { el._open = w.open; el.classList.toggle('closed', !w.open); if (w.open && w.id === 'terminal') fitTerm(); }
      if (!w.open) continue;
      var sx = 0, sy = 0;
      if (w.shake > 0 && !reduceMotion) { sx = (Math.random() - 0.5) * 10 * w.shake; sy = (Math.random() - 0.5) * 6 * w.shake; }
      var tf = 'translate3d(' + (w.x + sx).toFixed(1) + 'px,' + (w.y + sy).toFixed(1) + 'px,0) rotate(' + w.rot.toFixed(2) + 'deg)';
      if (el._tf !== tf) { el._tf = tf; el.style.transform = tf; }
      if (w.kind === 'dock' && el._w !== w.w) { el._w = w.w; el.style.width = w.w + 'px'; el.style.height = w.h + 'px'; el.style.zIndex = 9999; }
    }
    for (var j = 0; j < world.icons.length; j++) {
      var ic = world.icons[j];
      var iel = iconEls[ic.id];
      if (!iel) continue;
      var itf = 'translate3d(' + (ic.x - ic.w / 2).toFixed(1) + 'px,' + (ic.y - ic.h).toFixed(1) + 'px,0) rotate(' + ic.rot.toFixed(1) + 'deg)';
      if (iel._tf !== itf) { iel._tf = itf; iel.style.transform = itf; }
    }
    if (minimizedSig() !== dockSig) buildDock();
    updateTrashRect(now);
    // 菜单栏
    var asleep = world.asleepCount();
    setText('#mbZzz', t('mb.zzz', { a: asleep, b: world.pets.length }));
    // 回合（规则难度）和只数（工作量）都摆出来：自己多开宠物更难，但基础分也更高
    var nPets = world.pets.length;
    var rs = t('mb.round', { a: world.round, s: world.score, n: nPets });
    if (textCache.round !== rs) {
      textCache.round = rs;
      var mr = $('#mbRound'); mr.textContent = rs;
      mr.title = t('mb.roundTip', { a: world.round, s: world.score }) + '\n' + t('mb.petsTip', { n: nPets });
    }
    if (textCache.mbW !== W || textCache.mbRs !== rs) { textCache.mbW = W; textCache.mbRs = rs; fitMenubar(); }
    setText('#bedCount', t('bed.count', { a: asleep, b: world.pets.length }));
    var st = world.stability;
    var bw = st.toFixed(0) + '%';
    if (textCache.stab !== bw) {
      textCache.stab = bw;
      $('#mbStab').style.width = bw;
      var stab = $('.stab');
      stab.classList.toggle('warn', st < 60 && st >= 30);
      stab.classList.toggle('bad', st < 30);
      document.body.classList.toggle('glitch-1', st < 60);
      document.body.classList.toggle('glitch-2', st < 30);
    }
    if (endingOn) {
      var bed = world.bed;
      var night = $('#night');
      night.style.setProperty('--bx', (bed.x + bed.w / 2).toFixed(0) + 'px');
      night.style.setProperty('--by', (bed.y + bed.h / 2).toFixed(0) + 'px');
      night.style.setProperty('--br', Math.max(bed.w, bed.h).toFixed(0) + 'px');
    }
  }

  var textCache = {};
  function setText(sel, s) {
    if (textCache[sel] === s) return;
    textCache[sel] = s;
    $(sel).textContent = s;
  }

  /* ---------- 画宠物、气泡、特效 ---------- */
  function drawPets(dt) {
    var g = petCtx;
    g.setTransform(DPR, 0, 0, DPR, 0, 0);
    g.clearRect(0, 0, W, H);
    var S = world.S;

    // 选区平台（行军蚁虚线）
    world.ledges.forEach(function (l) {
      g.globalAlpha = l.life < 2 ? (Math.sin(l.life * 20) > 0 ? 0.35 : 0.9) : 0.9;
      g.fillStyle = 'rgba(120,160,255,.22)';
      g.fillRect(l.x, l.y, l.w, l.h);
      g.setLineDash([6, 4]);
      g.lineDashOffset = -world.time * 30;
      g.strokeStyle = '#d6e3ff';
      g.lineWidth = 2;
      g.strokeRect(l.x + 1, l.y + 1, l.w - 2, l.h - 2);
      g.setLineDash([]);
      g.fillStyle = '#d6e3ff';
      g.font = '700 10px ui-monospace, Menlo, monospace';
      if (l.h > 18) g.fillText(t('ledge'), l.x + 6, l.y + 14);
      g.globalAlpha = 1;
    });

    var cre = world.creation;
    if (cre) drawCreationBack(g, cre);
    var thief = world.cursorThief;
    var stash = thief && thief.task && thief.task.kind === 'stash' && thief.task.there;
    if (thief && stash && !thief.hidden) drawStolenCursor(g, thief, true);

    // 睡着的先画（在床里，后排先画、前排压在上面），拎着的最后画
    var order = world.pets.slice().sort(function (a, b) {
      return rank(a) - rank(b) || (a.state === 'sleep' && b.state === 'sleep' ? (b.bedRow || 0) - (a.bedRow || 0) : 0);
    });
    var stirs = [];
    for (var i = 0; i < order.length; i++) {
      var p = order[i];
      if (p.hidden) continue;
      if (p.type.rare && !lowFx && Math.random() < dt * 1.5) addParticle('sparkle', p.x + (Math.random() - 0.5) * world.hw(p) * 2.4, p.y - Math.random() * world.bh(p) * 1.3);
      g.imageSmoothingEnabled = !p.type.pixelated;
      if (p.state === 'float') drawFloatBubble(g, p, true);
      // 被窝里翻身：左右扭；拎着快挣脱了：抖起来
      var jx = 0;
      var stirring = p.state === 'sleep' && p.stir && !p.waking;
      if (stirring && !reduceMotion) jx = Math.sin(world.time * 34 + p.id) * 2.2 * S;
      if (p.state === 'dragged' && world.wriggleIn(p) < 0.8 && !reduceMotion) jx = (Math.random() - 0.5) * 6 * S;
      p.type.draw(g, p.anim.name, p.anim.t, p.x + jx, p.y, p.facing, S, p.rot);
      if (p.state === 'float') drawFloatBubble(g, p, false);
      if (p.injury > 0.02) drawBandages(g, p, jx);
      if (p.state === 'sleep' && !p.waking) {
        drawBlanket(g, p, jx);
        if (stirring) stirs.push(p); // 提醒标记最后统一画，别被床上别的宠物盖住
        else if (Math.random() < dt * (endingOn ? 0.9 : 0.4)) addParticle('zzz', p.x + world.hw(p) * 0.6, p.y - world.bh(p));
      }
      if (p.state === 'nap' && Math.random() < dt * 0.5) addParticle('zzz', p.x + world.hw(p) * 0.6, p.y - world.bh(p));
      if (p.state === 'dizzy' && Math.random() < dt * 3) addParticle('stars', p.x, p.y - world.bh(p) * 1.05);
    }
    // 打架的烟团
    world.scenes.forEach(function (sc) { if (sc.cloud) drawCloud(g, sc); });
    if (thief && !stash && !thief.hidden) drawStolenCursor(g, thief, false);
    if (flyCur) drawFlyCursor(g, dt);
    if (cre) drawCreationLight(g, cre);
    // 派对上弹吉他的冒音符
    var gp = world.guitarist();
    if (gp && Math.random() < dt * (lowFx ? 2 : 5)) addParticle('note', gp.x + gp.facing * world.hw(gp) * 0.8, gp.y - world.bh(gp) * 0.9);
    drawParticles(g);
    for (var k = 0; k < order.length; k++) if (order[k].bubble && !order[k].hidden) drawBubble(g, order[k]);
    for (var si = 0; si < stirs.length; si++) drawStirMark(g, stirs[si]);
  }

  /* ---------- 创造亚当：定格时的光 ---------- */
  // 指尖位置：左下那只往右上伸，右上那只往左下伸
  function fingers(c) {
    var L = c.l, U = c.u;
    return {
      lx: L.x + world.hw(L) * 1.0, ly: L.y - world.bh(L) * 0.62,
      ux: U.x - world.hw(U) * 1.0, uy: U.y - world.bh(U) * 0.52
    };
  }

  function drawCreationBack(g, c) {
    var k = Math.min(1, c.t / 0.5) * Math.min(1, (c.dur - c.t) / 0.5);
    // 压暗四周，像天顶画的底色
    g.fillStyle = 'rgba(28,16,40,' + (0.5 * k).toFixed(3) + ')';
    g.fillRect(0, 0, W, H);
    // 上帝那只身后托着一团红斗篷似的云
    var U = c.u, S = world.S;
    var cx = U.x + world.hw(U) * 0.9, cy = U.y - world.bh(U) * 0.15;
    g.save();
    g.globalAlpha = k;
    var puffs = [[0, 0, 22], [22, -8, 18], [38, 6, 16], [-12, 10, 15], [16, 14, 18], [46, -12, 12]];
    puffs.forEach(function (pf, i) {
      g.beginPath();
      g.arc(cx + pf[0] * S, cy + pf[1] * S, pf[2] * S, 0, Math.PI * 2);
      g.fillStyle = i % 2 ? '#c8545a' : '#e0736d';
      g.fill();
      g.lineWidth = 2.5; g.strokeStyle = '#1d1530'; g.stroke();
    });
    g.restore();
  }

  function drawCreationLight(g, c) {
    var f = fingers(c);
    var k = Math.min(1, c.t / 0.5) * Math.min(1, (c.dur - c.t) / 0.5);
    var mx = (f.lx + f.ux) / 2, my = (f.ly + f.uy) / 2;
    var pulse = reduceMotion ? 1 : 1 + 0.15 * Math.sin(c.t * 9);
    g.save();
    g.globalAlpha = k;
    // 光芒
    if (!lowFx) {
      var R = 120 * world.S * pulse;
      var gr = g.createRadialGradient(mx, my, 0, mx, my, R);
      gr.addColorStop(0, 'rgba(255,246,200,.8)');
      gr.addColorStop(0.18, 'rgba(255,214,120,.35)');
      gr.addColorStop(1, 'rgba(255,214,120,0)');
      g.fillStyle = gr;
      g.fillRect(mx - R, my - R, R * 2, R * 2);
      g.strokeStyle = 'rgba(255,236,170,.5)';
      g.lineWidth = 2;
      var rot = reduceMotion ? 0 : c.t * 0.6;
      for (var i = 0; i < 12; i++) {
        var a = rot + i / 12 * Math.PI * 2;
        g.beginPath();
        g.moveTo(mx + Math.cos(a) * 16 * world.S, my + Math.sin(a) * 16 * world.S);
        g.lineTo(mx + Math.cos(a) * R * 0.9, my + Math.sin(a) * R * 0.9);
        g.stroke();
      }
    }
    // 两根指尖之间的一道电光
    g.strokeStyle = '#fff6c8';
    g.lineWidth = 3;
    g.lineCap = 'round';
    g.beginPath();
    g.moveTo(f.lx, f.ly);
    var n = 5;
    for (var j = 1; j < n; j++) {
      var tt = j / n;
      var jit = reduceMotion ? 0 : (Math.random() - 0.5) * 6;
      g.lineTo(f.lx + (f.ux - f.lx) * tt + jit, f.ly + (f.uy - f.ly) * tt - jit);
    }
    g.lineTo(f.ux, f.uy);
    g.stroke();
    star(g, mx, my, 9 * pulse, c.t * 2, '#fff8ec');
    g.restore();
    // 开头一闪
    if (c.t < 0.35 && !reduceMotion) {
      g.fillStyle = 'rgba(255,250,230,' + ((0.35 - c.t) / 0.35 * 0.85).toFixed(3) + ')';
      g.fillRect(0, 0, W, H);
    }
  }

  /* ---------- 被偷走的光标（假的，画在宠物手里） ---------- */
  function cursorShape(g, x, y, rot, s) {
    g.save();
    g.translate(x, y);
    g.rotate(rot);
    g.scale(s, s);
    g.translate(-4, -3); // 热点和 CSS 光标一致
    g.beginPath();
    g.moveTo(4, 3); g.lineTo(4, 27); g.lineTo(10, 21); g.lineTo(14.5, 31); g.lineTo(20, 28.5); g.lineTo(15.5, 19); g.lineTo(24, 19);
    g.closePath();
    g.fillStyle = '#fff8ec'; g.fill();
    g.lineJoin = 'round'; g.lineWidth = 3; g.strokeStyle = '#1d1530'; g.stroke();
    g.restore();
  }

  function drawStolenCursor(g, p, behind) {
    var hw = world.hw(p), bh = world.bh(p);
    var jit = Math.min(10, tug / 90);
    var jx = jit ? (Math.random() - 0.5) * jit : 0, jy = jit ? (Math.random() - 0.5) * jit : 0;
    if (behind) {
      // 藏在背后，只露出一截
      cursorShape(g, p.x - p.facing * hw * 1.2 + jx, p.y - bh * 0.8 + jy, -p.facing * 0.6, 0.9);
    } else {
      // 举在身前一侧（头顶会被说话气泡挡住）
      cursorShape(g, p.x + p.facing * hw * 1.05 + jx, p.y - bh * 1.05 + jy, p.facing * 0.35 + Math.sin(world.time * 8) * 0.15, 1);
    }
  }

  function drawFlyCursor(g, dt) {
    flyCur.t += dt / 0.35;
    var tx = lastCur ? lastCur.x : W / 2, ty = lastCur ? lastCur.y : H / 2;
    var k = Math.min(1, flyCur.t);
    var e = 1 - Math.pow(1 - k, 3);
    var x = flyCur.x0 + (tx - flyCur.x0) * e;
    var y = flyCur.y0 + (ty - flyCur.y0) * e - Math.sin(k * Math.PI) * 80;
    cursorShape(g, x, y, (1 - k) * 6, 1);
    if (k >= 1) restoreCursor();
  }

  function restoreCursor() {
    stolen = false;
    tug = 0;
    flyCur = null;
    document.body.classList.remove('cursor-stolen');
  }

  function rank(p) {
    if (p.state === 'sleep') return 0;
    if (p.state === 'dragged') return 3;
    if (p.state === 'air' || p.state === 'cursor') return 2;
    return 1;
  }

  // 翻身的那只头上冒个"?!"，提醒主人点它一下（快醒时变红）
  function drawStirMark(g, p) {
    var bh = world.bh(p);
    var x = p.x + world.hw(p) * 0.7, y = p.y - bh * 1.05;
    var urgent = p.sleepT < 1;
    var r = 10 + (urgent && !reduceMotion ? Math.sin(world.time * 18) * 1.5 : 0);
    g.beginPath();
    g.arc(x, y, r, 0, Math.PI * 2);
    g.fillStyle = urgent ? '#ff6b6b' : '#ffe66d';
    g.fill();
    g.lineWidth = 2.5;
    g.strokeStyle = '#1d1530';
    g.stroke();
    g.fillStyle = '#1d1530';
    g.font = '900 13px ui-rounded, system-ui, sans-serif';
    g.textAlign = 'center';
    g.textBaseline = 'middle';
    g.fillText('?!', x, y + 1);
    g.textAlign = 'left';
    g.textBaseline = 'alphabetic';
  }

  // 打完架贴的创可贴（照 App 的 Props.bandages）：头上一个交叉的，伤得重的身上再贴一条
  function drawBandages(g, p, jx) {
    var S = world.S, w = world.hw(p) * 2, h = world.bh(p), dir = p.facing;
    var px = !!p.type.pixelated, sleep = p.state === 'sleep';
    g.save();
    g.translate(p.x + (jx || 0), p.y);
    if (p.rot) g.rotate(p.rot);
    g.globalAlpha = Math.min(1, p.injury * 6);
    bandage(g, dir * w * 0.2, -h * 0.74, px ? 0 : Math.PI / 4, true, px, S);
    if (p.injury > 0.5 && !sleep) bandage(g, -dir * w * 0.22, -h * 0.22, px ? 0 : dir * 0.35, false, px, S);
    g.restore();
  }
  function bandage(g, x, y, ang, cross, px, S) {
    var L = (px ? 5 : 6) * S * 2, Wd = (px ? 2 : 2.2) * S * 2;
    g.save();
    g.translate(x, y);
    g.rotate(ang);
    var strips = cross ? [0, Math.PI / 2] : [0];
    for (var i = 0; i < strips.length; i++) {
      g.save();
      g.rotate(strips[i]);
      g.beginPath();
      if (px || !g.roundRect) g.rect(-L / 2, -Wd / 2, L, Wd);
      else g.roundRect(-L / 2, -Wd / 2, L, Wd, Wd / 2);
      g.fillStyle = '#f4c792';
      g.fill();
      g.lineWidth = Math.max(1, S);
      g.strokeStyle = px ? '#9a6436' : '#1d1530';
      g.stroke();
      g.restore();
    }
    var pad = (px ? 1 : 1.5) * S * 2;
    g.fillStyle = '#d99a5e';
    g.fillRect(-pad / 2, -pad / 2, pad, pad);
    g.restore();
  }

  // 盖到胸口的小被子
  function drawBlanket(g, p, jx) {
    var hw = world.hw(p), bh = world.bh(p);
    var x = p.x + (jx || 0) * 0.6 - hw * 1.15, w = hw * 2.3, y = p.y - bh * 0.3, h = bh * 0.3 + 4;
    g.save();
    roundRect(g, x, y, w, h, 7);
    g.fillStyle = '#ffd6e0';
    g.fill();
    g.clip();
    g.fillStyle = '#ff9eb5';
    for (var sx = x - h; sx < x + w; sx += 12) {
      g.beginPath();
      g.moveTo(sx, y + h); g.lineTo(sx + 6, y + h); g.lineTo(sx + 6 + h, y); g.lineTo(sx + h, y);
      g.fill();
    }
    g.restore();
    roundRect(g, x, y, w, h, 7);
    g.lineWidth = 2.5;
    g.strokeStyle = '#1d1530';
    g.stroke();
  }

  // 飘起来的大鼻涕泡：先画后半个泡（在宠物后面），再画高光（在前面）
  function drawFloatBubble(g, p, back) {
    var bh = world.bh(p);
    var r = Math.max(world.hw(p) * 1.5, bh * 0.85) * (1 + Math.sin(world.time * 5) * 0.03);
    var cx = p.x, cy = p.y - bh * 0.5;
    g.save();
    if (back) {
      g.beginPath(); g.arc(cx, cy, r, 0, Math.PI * 2);
      g.fillStyle = 'rgba(160,215,255,.28)';
      g.fill();
    } else {
      g.beginPath(); g.arc(cx, cy, r, 0, Math.PI * 2);
      g.lineWidth = 2.5;
      g.strokeStyle = 'rgba(120,190,255,.9)';
      g.stroke();
      g.beginPath(); g.arc(cx - r * 0.35, cy - r * 0.4, r * 0.18, 0, Math.PI * 2);
      g.fillStyle = 'rgba(255,255,255,.75)';
      g.fill();
    }
    g.restore();
  }

  // 卡通打架：一团翻滚的烟，偶尔伸出手脚、冒出星星和符号
  function drawCloud(g, sc) {
    var c = sc.cloud, S = world.S;
    var tm = world.time;
    var cx = c.x, cy = c.y - 30 * S;
    g.save();
    for (var i = 0; i < 9; i++) {
      var a = i / 9 * Math.PI * 2 + tm * 3;
      var rr = (18 + 6 * Math.sin(tm * 9 + i * 1.7)) * S;
      g.beginPath();
      g.arc(cx + Math.cos(a) * 26 * S, cy + Math.sin(a) * 15 * S, rr, 0, Math.PI * 2);
      g.fillStyle = i % 2 ? '#f3ead8' : '#e6dcc8';
      g.fill();
      g.lineWidth = 2.5;
      g.strokeStyle = '#1d1530';
      g.stroke();
    }
    g.beginPath(); g.arc(cx, cy, 28 * S, 0, Math.PI * 2); g.fillStyle = '#fff8ec'; g.fill();
    // 伸出来的手脚
    g.strokeStyle = '#1d1530';
    g.lineWidth = 4;
    g.lineCap = 'round';
    for (var j = 0; j < 3; j++) {
      var la = tm * 7 + j * 2.1;
      if (Math.sin(la * 1.3) > 0.2) {
        g.beginPath();
        g.moveTo(cx + Math.cos(la) * 30 * S, cy + Math.sin(la) * 18 * S);
        g.lineTo(cx + Math.cos(la) * 46 * S, cy + Math.sin(la) * 28 * S);
        g.stroke();
      }
    }
    g.fillStyle = '#1d1530';
    g.font = '900 ' + Math.round(16 * S) + 'px "Chalkboard SE", "Comic Sans MS", cursive';
    g.textAlign = 'center';
    var sym = ['@#!', '%&*', '!?!', '#$%'][Math.floor(tm * 4) % 4];
    g.fillText(sym, cx, cy + 6 * S);
    g.textAlign = 'left';
    g.restore();
    if (Math.random() < 0.25) addParticle('stars', cx + (Math.random() - 0.5) * 60 * S, cy - 20 * S);
  }

  // 气泡文字：说话类用宠物自己的语言编码，开着翻译器时下面带字幕
  function phrase(kind, r) {
    var list = SAY[kind] || [['…', '…']];
    var i = Math.floor(r * list.length) % list.length;
    return [list[i][0], MacI18n.sayIn(lang, kind, i)];
  }
  function bubbleCode(p, kind, r) { return MacI18n.encode(p.type.speech, phrase(kind, r)[0]); }

  function drawBubble(g, p) {
    var b = p.bubble;
    var pair = phrase(b.kind, b.r);
    var plain = pair[1];
    var main = plain, sub = null;
    if (b.speech) { main = MacI18n.encode(p.type.speech, pair[0]); sub = subs ? plain : null; }
    var bh = world.bh(p);
    g.font = b.speech ? '700 12px ui-monospace, Menlo, monospace' : '700 13px ' + L().hand.replace(', cursive', '') + ', system-ui, sans-serif';
    var tw = g.measureText(main).width;
    var subFont = '700 11px ' + L().hand.replace(', cursive', '') + ', system-ui, sans-serif';
    if (sub) { g.font = subFont; tw = Math.max(tw, g.measureText(sub).width); }
    var w = tw + 16, h = sub ? 38 : 24;
    var x = clamp(p.x - w / 2, 4, W - w - 4);
    var below = p.state === 'hang' || p.state === 'cursor';
    var y = below ? p.y + 10 : p.y - bh - h - 16;
    if (y < MENU_H + 4) y = MENU_H + 4;
    g.globalAlpha = Math.min(1, b.t * 3);
    roundRect(g, x, y, w, h, 9);
    g.fillStyle = b.speech ? '#fffbe0' : '#fff8ec';
    g.fill();
    g.lineWidth = 2.5;
    g.strokeStyle = '#1d1530';
    g.stroke();
    var tx = clamp(p.x, x + 10, x + w - 10);
    g.beginPath();
    if (below) { g.moveTo(tx - 5, y + 1); g.lineTo(tx, y - 7); g.lineTo(tx + 5, y + 1); }
    else { g.moveTo(tx - 5, y + h - 1); g.lineTo(tx, y + h + 7); g.lineTo(tx + 5, y + h - 1); }
    g.fillStyle = b.speech ? '#fffbe0' : '#fff8ec';
    g.fill();
    g.stroke();
    g.fillStyle = '#1d1530';
    g.textBaseline = 'middle';
    g.font = b.speech ? '700 12px ui-monospace, Menlo, monospace' : '700 13px ' + L().hand.replace(', cursive', '') + ', system-ui, sans-serif';
    g.fillText(main, x + 8, y + (sub ? 12 : h / 2 + 1));
    if (sub) {
      g.font = subFont;
      g.fillStyle = '#7a5a2a';
      g.fillText(sub, x + 8, y + 28);
    }
    g.textBaseline = 'alphabetic';
    g.globalAlpha = 1;
  }

  function roundRect(g, x, y, w, h, r) {
    g.beginPath();
    g.moveTo(x + r, y);
    g.arcTo(x + w, y, x + w, y + h, r);
    g.arcTo(x + w, y + h, x, y + h, r);
    g.arcTo(x, y + h, x, y, r);
    g.arcTo(x, y, x + w, y, r);
    g.closePath();
  }

  /* ---------- 粒子：爱心、星星、Zzz、彩纸、泡泡破、嗖 ---------- */
  var CONFETTI = ['#ff7a59', '#6c8cff', '#ffe66d', '#5ee08a', '#ff9eb5', '#b388ff'];
  function addParticle(kind, x, y, petId) {
    if (particles.length > (lowFx ? 60 : 180)) return;
    if (kind === 'zzz' && petId) {
      var p = petById(petId);
      if (!p) return;
      x = p.x + world.hw(p) * 0.6; y = p.y - world.bh(p);
    }
    var r = Math.random;
    var q = { kind: kind, x: x, y: y, vx: 0, vy: 0, life: 1, max: 1, rot: 0, vr: 0, c: '#fff' };
    switch (kind) {
      case 'hearts': q.vx = (r() - 0.5) * 80; q.vy = -60 - r() * 60; q.max = q.life = 1.2; q.s = 7 + r() * 5; break;
      case 'stars': q.vx = (r() - 0.5) * 160; q.vy = -80 - r() * 120; q.max = q.life = 0.8; q.s = 5 + r() * 4; q.vr = (r() - 0.5) * 10; q.c = r() < 0.5 ? '#ffe66d' : '#fff8ec'; break;
      case 'zzz': q.vx = 12 + r() * 10; q.vy = -28; q.max = q.life = 2.2; q.s = 11 + r() * 5; break;
      case 'confetti': q.vx = (r() - 0.5) * 200; q.vy = 60 + r() * 200; q.max = q.life = 4 + r() * 2; q.s = 5 + r() * 4; q.vr = (r() - 0.5) * 12; q.c = CONFETTI[Math.floor(r() * CONFETTI.length)]; break;
      case 'pop': q.max = q.life = 0.35; q.s = 30; break;
      case 'whoosh': q.vx = (x <= 0 ? 1 : -1) * (300 + r() * 500); q.vy = (r() - 0.5) * 120; q.y += (r() - 0.5) * 60; q.max = q.life = 0.5; q.s = 20 + r() * 40; break;
      case 'note': q.vx = (r() - 0.5) * 50; q.vy = -50 - r() * 40; q.max = q.life = 1.6; q.s = 14 + r() * 8; q.vr = (r() - 0.5) * 2; q.c = CONFETTI[Math.floor(r() * CONFETTI.length)]; q.ch = r() < 0.5 ? '♪' : '♫'; break;
      case 'sparkle': q.vy = -14; q.max = q.life = 0.9; q.s = 3 + r() * 3; q.vr = 2; q.c = r() < 0.5 ? '#ffe66d' : '#fff8ec'; break;
    }
    particles.push(q);
  }

  function stepParticles(dt) {
    for (var i = particles.length - 1; i >= 0; i--) {
      var q = particles[i];
      q.life -= dt;
      if (q.life <= 0) { particles.splice(i, 1); continue; }
      q.x += q.vx * dt; q.y += q.vy * dt; q.rot += q.vr * dt;
      if (q.kind === 'stars') q.vy += 300 * dt;
      if (q.kind === 'confetti') { q.vx *= Math.pow(0.6, dt); q.x += Math.sin(q.life * 4 + q.s) * 30 * dt; }
    }
    if (endingOn && Math.random() < dt * 0.3) sfx('snore');
  }

  function drawParticles(g) {
    for (var i = 0; i < particles.length; i++) {
      var q = particles[i];
      var a = Math.min(1, q.life / q.max * 2);
      g.globalAlpha = a;
      switch (q.kind) {
        case 'hearts':
          heart(g, q.x, q.y, q.s, '#ff6b8b');
          break;
        case 'stars':
          star(g, q.x, q.y, q.s, q.rot, q.c);
          break;
        case 'zzz':
          g.font = '700 ' + q.s.toFixed(0) + 'px "Chalkboard SE", "Comic Sans MS", cursive';
          g.lineWidth = 3;
          g.strokeStyle = '#1d1530';
          g.strokeText('z', q.x, q.y);
          g.fillStyle = '#fff8ec';
          g.fillText('z', q.x, q.y);
          break;
        case 'confetti':
          g.save(); g.translate(q.x, q.y); g.rotate(q.rot);
          g.fillStyle = q.c; g.fillRect(-q.s / 2, -q.s / 4, q.s, q.s / 2);
          g.restore();
          break;
        case 'pop': {
          var k = 1 - q.life / q.max;
          g.strokeStyle = 'rgba(140,200,255,1)';
          g.lineWidth = 3;
          for (var j = 0; j < 8; j++) {
            var an = j / 8 * Math.PI * 2;
            g.beginPath();
            g.moveTo(q.x + Math.cos(an) * q.s * (0.4 + k), q.y + Math.sin(an) * q.s * (0.4 + k));
            g.lineTo(q.x + Math.cos(an) * q.s * (0.7 + k * 1.2), q.y + Math.sin(an) * q.s * (0.7 + k * 1.2));
            g.stroke();
          }
          break;
        }
        case 'whoosh':
          g.strokeStyle = '#fff8ec';
          g.lineWidth = 3;
          g.beginPath(); g.moveTo(q.x, q.y); g.lineTo(q.x - Math.sign(q.vx) * q.s, q.y); g.stroke();
          break;
        case 'note':
          g.save(); g.translate(q.x, q.y); g.rotate(q.rot);
          g.font = '900 ' + q.s.toFixed(0) + 'px system-ui, sans-serif';
          g.lineWidth = 3; g.strokeStyle = '#1d1530'; g.strokeText(q.ch, 0, 0);
          g.fillStyle = q.c; g.fillText(q.ch, 0, 0);
          g.restore();
          break;
        case 'sparkle':
          star(g, q.x, q.y, q.s * (0.6 + 0.4 * Math.sin(q.life * 12)), q.rot, q.c);
          break;
      }
    }
    g.globalAlpha = 1;
  }

  function heart(g, x, y, s, c) {
    g.beginPath();
    g.moveTo(x, y + s * 0.7);
    g.bezierCurveTo(x - s * 1.2, y - s * 0.1, x - s * 0.6, y - s * 0.9, x, y - s * 0.3);
    g.bezierCurveTo(x + s * 0.6, y - s * 0.9, x + s * 1.2, y - s * 0.1, x, y + s * 0.7);
    g.fillStyle = c; g.fill();
    g.lineWidth = 2; g.strokeStyle = '#1d1530'; g.stroke();
  }

  function star(g, x, y, s, rot, c) {
    g.save(); g.translate(x, y); g.rotate(rot);
    g.beginPath();
    for (var i = 0; i < 10; i++) {
      var r = i % 2 ? s * 0.45 : s;
      var a = i / 10 * Math.PI * 2 - Math.PI / 2;
      g.lineTo(Math.cos(a) * r, Math.sin(a) * r);
    }
    g.closePath();
    g.fillStyle = c; g.fill();
    g.lineWidth = 1.5; g.strokeStyle = '#1d1530'; g.stroke();
    g.restore();
  }

  /* ---------- 结局 ---------- */
  var endingOn = false, endingEv = null, overEv = null;

  function fmtTime(sec) {
    var s = Math.round(sec || 0);
    return Math.floor(s / 60) + ':' + ('0' + s % 60).slice(-2);
  }

  // 最佳纪录：{ s 得分, r 回合, t 用时秒 }，按得分比
  function loadBest() {
    try { var v = JSON.parse(localStorage.getItem('maclings.best') || 'null'); return v && isFinite(v.s) ? v : null; }
    catch (e) { return null; }
  }
  // 记一笔成绩；返回这一局是否超过了开局时的纪录
  function recordScore(score, round, secs, runM) {
    if (runM === 0) return false; // 乖巧等级永远不会关机，不进纪录
    var b = loadBest();
    if (score > 0 && (!b || score > b.s)) {
      try { localStorage.setItem('maclings.best', JSON.stringify({ s: score, r: round, t: Math.round(secs) })); } catch (e) { /* 隐私模式 */ }
    }
    return !!(bestAtStart && score > bestAtStart.s);
  }
  // 这一局刚超过开局时的纪录：提示一次
  function checkBeat() {
    if (beatNoted || !bestAtStart || world.score <= bestAtStart.s) return;
    beatNoted = true;
    note2('note.newBest', { b: bestAtStart.s });
    sfx('clear');
  }

  // 结局卡片上随语言变的字（切换语言时重填）
  function fillEnding() {
    var e = endingEv;
    if (!e) return;
    $('#endingBody').textContent = !e.first ? t('ending.nextHint') : e.n >= 4 ? t('ending.big', { n: e.n }) : t('ending.body');
    var mk = e.mischief < 3 ? ' ' + t('ending.mk', { k: DeskSim.SCORE_K[e.mischief] }) : '';
    $('#endingStats').textContent = t('ending.stats', { r: e.round, t: e.tm, s: e.score }) + mk;
    $('#endingGain').textContent = t('ending.gain', { g: e.gain, y: e.yeets, k: e.kicks });
    fillBest($('#endingBest'), e, 'ending');
    var names = [];
    world.pets.forEach(function (p) { if (names.indexOf(p.type.name) < 0) names.push(p.type.name); });
    $('#endingSub').textContent = t('ending.sub', { names: names.join(L().sep) });
    // 分享图跟着语言重画（预先生成好，点"分享"时不用等，系统分享也不会丢掉用户手势）
    if (!$('#ending').hidden) makeShare('ending');
  }

  // 纪录那一行：破纪录时醒目一点；第一次玩时说"第一条纪录"
  function fillBest(el, e, mode) {
    var b = loadBest();
    el.classList.toggle('new', !!e.isNew);
    if (e.runM === 0) el.textContent = t('ending.noRecord');
    else if (e.isNew) el.textContent = mode === 'over' ? t('panic.newBest', { s: e.score }) : t('ending.newBest') + ' ' + t('ending.best', { s: b.s, r: b.r, t: fmtTime(b.t) });
    else if (!bestAtStart && b && b.s === e.score) el.textContent = t('ending.firstBest');
    else if (b) el.textContent = mode === 'over' ? t('panic.best', { s: b.s, r: b.r }) : t('ending.best', { s: b.s, r: b.r, t: fmtTime(b.t) });
    else el.textContent = '';
  }

  // 关机（失败）：这一局的总结、纪录、分享
  function showPanic(e) {
    e.tm = fmtTime(e.runTime);
    e.isNew = recordScore(e.score, e.cleared, e.runTime, e.runM);
    overEv = e;
    fillPanic();
    shareState.over.blob = null;
    setTimeout(function () {
      if (!world.over) return;
      hidePill();
      $('#panic').hidden = false;
      makeShare('over');
    }, 500);
  }
  function fillPanic() {
    var e = overEv;
    if (!e) return;
    $('#panicScore').textContent = t('panic.score', { a: e.cleared, t: e.tm, s: e.score });
    fillBest($('#panicBest'), e, 'over');
    if (!$('#panic').hidden) makeShare('over');
  }

  function showEnding(e) {
    endingOn = true;
    closeMenu();
    document.body.classList.add('night', 'dim-ink');
    e.tm = fmtTime(e.runTime);
    e.isNew = recordScore(e.score, e.round, e.runTime, e.runM);
    if (e.isNew) checkBeat();
    endingEv = e;
    fillEnding();
    var card = $('#ending');
    // 卡片带着分享图，放不进床旁边：一律居中（高度不超过屏幕，放不下卡片内部滚动），床在后面变暗着
    card.style.left = '50%'; card.style.top = 'calc(50% + ' + (MENU_H / 2) + 'px)';
    shareState.ending.blob = null;
    // 第一次慢慢熄灯；之后的回合快一点，冲成绩时不拖节奏
    setTimeout(function () {
      if (!endingOn) return;
      hidePill();
      card.hidden = false;
      makeShare('ending');
      var wb = $('#wakeBtn');
      if (wb && !('ontouchstart' in window)) wb.focus({ preventScroll: true });
    }, e.first ? 1800 : 900);
  }

  /* 结局卡片、关机画面都能用 × 收起（想看看桌面、截个图），宠物照睡；底部留个小按钮再打开。
   * 收起的时候回车照样叫醒（结局）。 */
  function minimizeCard() {
    var which = endingOn && !$('#ending').hidden ? 'ending' : (!$('#panic').hidden ? 'panic' : null);
    if (!which) return false;
    $('#' + which).hidden = true;
    document.body.classList.remove('dim-ink');
    $('#pillBar').dataset.which = which;
    fillPills();
    $('#pillBar').hidden = false;
    return true;
  }
  // 收起后底部两个按钮：回到成绩 / 直接叫醒（关机画面：回到报告 / 重新启动）
  function fillPills() {
    var ending = $('#pillBar').dataset.which === 'ending';
    $('#reopenCard').textContent = t(ending ? 'card.reopen' : 'card.reopenOver');
    $('#pillGo').textContent = (ending ? '☀️ ' : '↻ ') + t(ending ? 'ending.wake' : 'panic.restart');
  }
  function reopenCard() {
    var which = $('#pillBar').dataset.which;
    hidePill();
    if (which === 'ending' && endingOn) { $('#ending').hidden = false; document.body.classList.add('dim-ink'); }
    else if (which === 'panic' && world.over) $('#panic').hidden = false;
  }
  function hidePill() { $('#pillBar').hidden = true; }

  function hideEnding(silent) {
    if (!endingOn) return;
    endingOn = false;
    hidePill();
    $('#ending').hidden = true;
    document.body.classList.remove('night', 'dim-ink');
    if (silent !== true) world.wakeUp();
  }

  /* ---------- 导演：按帧推进的小事件（全部用 dt，页面隐藏时跟着停） ---------- */
  function director(dt) {
    if (!world) return;
    var playing = world.phase === 'play' && !world.over && world.pauseT <= 0;
    // 偷光标：鼠标放着不动十几秒
    idleT += dt;
    if (stealCool > 0) stealCool -= dt;
    if (stolen && !world.cursorThief && !flyCur) restoreCursor(); // 保底
    if (playing && hasMouse && !stolen && stealCool <= 0 && idleT > 12 && world.cursor.on && !drag &&
      $('#menu').hidden && $('#dialog').hidden && (!document.hasFocus || document.hasFocus())) {
      // 没有空闲的宠物就过几秒再看
      stealCool = world.stealCursor() ? 40 : 3;
    }
    // 稀有访客
    if (visitorDue > 0 && playing) {
      visitorDue -= dt;
      if (visitorDue <= 0) spawnVisitor();
    }
    // 终端、备忘录
    if (job) { stepJob(dt); return; }
    if (!playing || world.mischief < 1 || endingOn) return;
    if (termCool > 0) termCool -= dt;
    if (memoCool > 0) memoCool -= dt;
    if (termCool <= 0) { termCool = 26 + Math.random() * 22; startTermJob(); }
    else if (memoCool <= 0) { memoCool = 55 + Math.random() * 35; startMemoJob(); }
  }

  /* --- 终端小剧场：宠物自己打开终端乱敲命令 --- */
  // 步骤：type 打字 / wait 等 / enter 回车 / out 输出（TERM 里的 key）/ erase 删掉 / ctrlc 被打断 /
  //       stop 同伴冲过来拦 / react 打字的那只做个反应 / pw 输入看不见的密码
  var SCRIPTS = [
    { id: 'rmStop', need: 2, steps: [['type', 'sudo rm -rf /'], ['wait', 0.35], ['stop'], ['ctrlc'], ['react', ['gesture.facepalm', 'gesture.sad'], 'oops']] },
    { id: 'rmScared', steps: [['type', 'sudo rm -rf /'], ['wait', 1.1], ['react', ['gesture.scared', 'gesture.coverEars'], 'scared'], ['wait', 0.8], ['erase'], ['wait', 0.4], ['type', 'ls'], ['enter'], ['out', 'ls']] },
    { id: 'rmDenied', steps: [['type', 'sudo rm -rf /'], ['wait', 0.4], ['enter'], ['out', 'rm.password'], ['wait', 0.5], ['pw', 6], ['enter'], ['out', 'rm.denied', 'err'], ['react', ['gesture.confused', 'gesture.sulk'], 'huh']] },
    { id: 'brew', mild: true, steps: [['type', 'brew install snacks'], ['enter'], ['out', 'brew.1'], ['wait', 1], ['out', 'brew.2', 'err'], ['react', ['gesture.eat', 'gesture.laugh'], 'feed']] },
    { id: 'killall', steps: [['type', 'killall human'], ['enter'], ['wait', 0.5], ['out', 'killall'], ['react', ['gesture.sulk', 'gesture.facepalm']]] },
    { id: 'push', need: 2, steps: [['type', 'git push --force'], ['stop'], ['ctrlc'], ['wait', 0.6], ['type', 'git push'], ['enter'], ['out', 'push']] },
    { id: 'ping', mild: true, steps: [['type', 'ping human'], ['enter'], ['out', 'ping']] },
    { id: 'top', mild: true, steps: [['type', 'top -o nap'], ['enter'], ['out', 'top']] },
    { id: 'caffeinate', mild: true, steps: [['type', 'caffeinate -d'], ['enter'], ['out', 'caffeinate']] },
    { id: 'bed', mild: true, steps: [['type', 'open -a Bedtime'], ['enter'], ['out', 'bed']] },
    { id: 'whoami', mild: true, steps: [['type', 'whoami'], ['enter'], ['out', 'whoami'], ['react', ['gesture.peace', 'gesture.laugh', 'gesture.cheer']]] },
    { id: 'sudoSnack', steps: [['type', 'sudo make me a snack'], ['enter'], ['out', 'sudo.snack', 'err'], ['react', ['gesture.sulk', 'gesture.sad']]] }
  ];
  var lastScript = '';

  function startTermJob(forceId) {
    var p = world.idlePet();
    if (!p) return false;
    var partner = world.idlePet(p);
    var list = SCRIPTS.filter(function (s) {
      if (forceId) return s.id === forceId;
      return s.id !== lastScript && (!s.need || partner) && (world.mischief >= 2 || s.mild);
    });
    if (!list.length) return false;
    var sc = list[Math.floor(Math.random() * list.length)];
    lastScript = sc.id;
    var w = world.win('terminal');
    if (w && !w.open) { openWin('terminal'); note2('note.termOpen', { a: p.name }); }
    world.busy(p, DeskSim.TYPING, 40);
    world.say(p, 'typing', 0.6);
    job = { kind: 'term', pet: p, partner: sc.need ? partner : null, steps: sc.steps, i: 0, t: 0, acc: 0, buf: '' };
    $('#termWho').textContent = p.name.toLowerCase();
    return true;
  }

  function startMemoJob() {
    var p = world.idlePet();
    if (!p) return false;
    var line = nextGossip();
    var w = world.win('memo');
    if (w && !w.open) { openWin('memo'); note2('note.memoOpen', { a: p.name }); }
    world.busy(p, DeskSim.TYPING, 40);
    world.say(p, 'gossip', 1);
    var box = $('#memoList');
    var empty = box.querySelector('.memo-empty');
    if (empty) box.removeChild(empty);
    var item = document.createElement('div');
    item.className = 'memo-item typing';
    item.innerHTML = '<span class="txt"></span><span class="sig"></span>';
    box.insertBefore(item, box.firstChild);
    while (box.children.length > 5) box.removeChild(box.lastChild);
    job = { kind: 'memo', pet: p, steps: [['memo', line], ['sign']], i: 0, t: 0, acc: 0, buf: '', el: item };
    return true;
  }

  // 抽一句"坏话"：先洗牌再依次发，发完重洗；新一副的第一句不和上一句一样
  function nextGossip() {
    var list = GOSSIP[lang] || GOSSIP.en;
    var d = gossipDeck[lang];
    if (!d || !d.left.length) {
      var idx = list.map(function (x, k) { return k; });
      for (var i = idx.length - 1; i > 0; i--) { var j = Math.floor(Math.random() * (i + 1)); var tmp = idx[i]; idx[i] = idx[j]; idx[j] = tmp; }
      var last = d ? d.last : -1;
      if (idx.length > 1 && idx[0] === last) { idx[0] = idx[idx.length - 1]; idx[idx.length - 1] = last; }
      d = gossipDeck[lang] = { left: idx, last: last };
    }
    d.last = d.left.shift();
    return list[d.last];
  }

  function stepJob(dt) {
    var st = job.steps[job.i];
    if (!st) { endJob(false); return; }
    job.t += dt;
    var p = job.pet;
    switch (st[0]) {
      case 'type': case 'memo': case 'pw': {
        // 第一次敲字时如果它闲着，就让它捧着电脑
        if (job.t === dt && p.state === 'ground' && !(p.task && p.task.kind === 'busy')) world.busy(p, DeskSim.TYPING, 30);
        var text = st[0] === 'pw' ? new Array(st[1] + 1).join('•') : st[1];
        job.acc += dt;
        var gap = st[0] === 'memo' ? 0.045 : 0.085;
        while (job.acc >= gap && job.buf.length < text.length) {
          job.acc -= gap * (0.6 + Math.random() * 0.8);
          job.buf += text[job.buf.length];
        }
        if (st[0] === 'memo') job.el.querySelector('.txt').textContent = job.buf;
        else $('#termInput').textContent = job.cmd = (job.base || '') + job.buf;
        if (job.buf.length >= text.length) { if (st[0] !== 'memo') job.base = job.cmd; nextStep(); }
        break;
      }
      case 'wait': if (job.t >= st[1]) nextStep(); break;
      case 'enter': {
        var cmd = job.base || '';
        // 输密码那一下不回显新的提示符
        if (!/^•+$/.test(cmd)) termLine('cmd', p.name.toLowerCase() + ' ~ % ' + cmd, p.name.toLowerCase());
        job.base = ''; $('#termInput').textContent = '';
        sfx('click');
        nextStep();
        break;
      }
      case 'out': {
        var lines = (TERM[lang] && TERM[lang][st[1]]) || TERM.en[st[1]] || [];
        lines.forEach(function (l) { termLine(st[2] || 'out', l); });
        if (st[2] === 'err') sfx('error');
        nextStep();
        break;
      }
      case 'erase': {
        job.acc += dt;
        while (job.acc >= 0.04 && job.base) { job.acc -= 0.04; job.base = job.base.slice(0, -1); }
        $('#termInput').textContent = job.base;
        if (!job.base) nextStep();
        break;
      }
      case 'ctrlc':
        termLine('cmd', p.name.toLowerCase() + ' ~ % ' + (job.base || '') + '^C', p.name.toLowerCase());
        job.base = ''; $('#termInput').textContent = '';
        nextStep();
        break;
      case 'stop': {
        var q = job.partner;
        if (q && q.state === 'ground') {
          world.say(q, 'stopIt', 1);
          world.react(q, ['gesture.angry', 'gesture.punch', 'gesture.point', 'gesture.scared']);
          world.fx('stars', p.x, p.y - world.bh(p), 4);
        }
        sfx('bonk');
        nextStep();
        break;
      }
      case 'react':
        if (p.state === 'ground' && p.task && p.task.kind === 'busy') p.task = null;
        world.react(p, st[1]);
        if (st[2]) world.say(p, st[2], 1);
        nextStep();
        break;
      case 'sign':
        job.el.querySelector('.sig').textContent = '— ' + p.name;
        job.el.classList.remove('typing');
        nextStep();
        break;
      default: nextStep();
    }
  }

  function nextStep() { job.i++; job.t = 0; job.acc = 0; job.buf = ''; }

  // 小剧场结束：打字的那只放下电脑；abort=true 是被重启、结局之类打断
  function endJob(abort) {
    if (!job) return;
    var p = job.pet;
    if (p && p.task && p.task.kind === 'busy' && p.task.names === DeskSim.TYPING) p.task = null;
    if (job.kind === 'term') { $('#termInput').textContent = ''; $('#termWho').textContent = '~'; }
    if (job.kind === 'memo' && abort && job.el) job.el.classList.remove('typing');
    job = null;
  }

  function renderMemoEmpty() {
    var box = $('#memoList');
    if (!box) return;
    var e = box.querySelector('.memo-empty');
    if (!box.children.length || e) {
      if (!e) { e = document.createElement('p'); e.className = 'memo-empty'; box.appendChild(e); }
      e.textContent = t('memo.empty');
    }
  }

  /* --- 稀有访客：已有宠物换个颜色、戴顶帽子 --- */
  var VISITORS = {
    night: { key: 'night', tint: '#6d5cff', color: '#8f7dff', hat: 'nightcap', speech: 'hex', personality: { sleepiness: 1.6, walkSpeed: 38 } },
    gold: { key: 'gold', tint: '#ffbf1f', color: '#ffcf3f', hat: 'crown', speech: 'beep', personality: { playfulness: 1.5, sociability: 1.5 } }
  };
  var visitorTypes = {};
  function spawnVisitor() {
    if (visitorShown || !visitorKind || !types.length) return;
    var v = VISITORS[visitorKind];
    var tp = visitorTypes[visitorKind];
    if (!tp) {
      var base = types[Math.floor(Math.random() * types.length)];
      var spec = {};
      for (var k in v) spec[k] = v[k];
      spec.name = (visitorKind === 'night' ? 'Midnight ' : 'Golden ') + base.name;
      // 颜色很淡的宠物用 hue 换不出颜色，改成正片叠底
      spec.blend = lowSat(base.color) ? 'multiply' : 'hue';
      tp = visitorTypes[visitorKind] = PetKit.variant(base, spec);
    }
    var p = world.spawnPet(tp, 80 + Math.random() * (W - 160), 0);
    if (!p) return;
    visitorShown = true;
    world.say(p, 'visitor', 1);
    world.log('visitor', p.name);
    note2(visitorKind === 'night' ? 'note.visitorNight' : 'note.visitorGold', { a: p.name });
    for (var i = 0; i < (lowFx ? 6 : 16); i++) addParticle('sparkle', p.x + (Math.random() - 0.5) * 80, p.y - Math.random() * 120);
  }
  function lowSat(c) {
    var m = /rgb\((\d+),(\d+),(\d+)\)/.exec(c || '');
    if (!m) return false;
    var r = +m[1], g = +m[2], b = +m[3];
    return Math.max(r, g, b) - Math.min(r, g, b) < 40;
  }

  // "连续三局"：连着三次哄睡成功（中间没崩溃），下一回合来一只金色访客。记在 localStorage，跨访问累计
  function streak(v) {
    try {
      if (v === undefined) return parseInt(localStorage.getItem('maclings.streak'), 10) || 0;
      localStorage.setItem('maclings.streak', String(v));
    } catch (e) { /* 隐私模式 */ }
    return v || 0;
  }
  function countEnding() {
    var n = streak() + 1;
    streak(n);
    if (n % 3 === 0 && !visitorShown) visitorKind = visitorKind || 'gold';
  }

  /* --- 计算器：按什么结果都是 Zzz 或零食数 --- */
  var CALC_KEYS = ['C', '±', '%', '÷', '7', '8', '9', '×', '4', '5', '6', '−', '1', '2', '3', '+', '0', '.', '='];
  var calc = { s: '0', res: -1, n: 0, fresh: true, presses: 0 };
  function buildCalc() {
    var box = $('#calcKeys');
    CALC_KEYS.forEach(function (k) {
      var b = document.createElement('button');
      b.textContent = k;
      if ('÷×−+='.indexOf(k) >= 0) b.className = 'op';
      else if ('C±%'.indexOf(k) >= 0) b.className = 'fn';
      if (k === '0') b.className = 'zero';
      b.addEventListener('click', function (e) { e.stopPropagation(); calcPress(k); });
      box.appendChild(b);
    });
    renderCalc();
  }
  function calcPress(k, silent) {
    if (!silent) sfx('click');
    if (k === 'C') { calc.s = '0'; calc.res = -1; calc.fresh = true; }
    else if (k === '=' || k === '%') {
      var digits = (calc.s.match(/\d/g) || []).reduce(function (a, d) { return a + (+d); }, 0);
      calc.n = (world ? world.snacks : 0) + digits;
      calc.presses++;
      // 单数次是 Zzz 系，双数次是零食系
      calc.res = calc.presses % 2 ? [0, 2, 4][Math.floor(Math.random() * 3)] : [1, 3, 5][Math.floor(Math.random() * 3)];
      calc.fresh = true;
      if (world && calc.presses === 1) note2('note.calc');
      if (world && calc.res % 2 === 0) world.pets.forEach(function (p) { if (Math.random() < 0.35) world.react(p, ['gesture.yawn', 'gesture.stretch']); });
    } else if (k === '±') {
      if (calc.res < 0) calc.s = calc.s.charAt(0) === '-' ? calc.s.slice(1) : '-' + calc.s;
    } else if ('÷×−+'.indexOf(k) >= 0) {
      if (calc.res >= 0) { calc.s = '0'; calc.res = -1; }
      if (!/[÷×−+] $/.test(calc.s)) calc.s += ' ' + k + ' ';
      calc.fresh = false;
    } else {
      if (calc.res >= 0 || (calc.fresh && calc.s === '0')) { calc.s = ''; calc.res = -1; }
      calc.fresh = false;
      // 偶尔按出来的不是数字是 z
      calc.s += Math.random() < 0.12 ? t('calc.z') : k;
      if (calc.s.length > 24) calc.s = calc.s.slice(-24);
    }
    renderCalc();
  }
  function renderCalc() {
    var d = $('#calcDisp');
    if (!d) return;
    var txt = calc.res >= 0 ? fmt(t('calc.res')[calc.res], { n: calc.n }) : calc.s;
    d.innerHTML = '<span></span>';
    d.firstChild.textContent = txt;
    // 结果比较长时缩小字号，别被截掉
    d.style.fontSize = calc.res >= 0 && txt.length > 10 ? Math.max(12, Math.floor(240 / txt.length)) + 'px' : '';
  }

  /* --- 照片：宠物自拍（用宠物自己的动画帧画） --- */
  var photos = [], photoN = 0;
  var SELFIE = [['gesture.peace', 'gesture.wave'], ['gesture.laugh', 'gesture.cheer'], ['gesture.excited', 'gesture.cheer'], ['sleep'],
    ['gesture.think', 'gesture.idea'], ['gesture.eat', 'gesture.drink'], ['gesture.angry', 'gesture.sulk'], ['idle'], ['gesture.wave', 'idle']];
  var PHOTO_BG = [['#ffd27a', '#ff8a6b'], ['#9edbff', '#6c8cff'], ['#c3f5c8', '#5ee08a'], ['#ffd6e0', '#ff9eb5'], ['#e3d4ff', '#b388ff'], ['#33205e', '#93408d']];
  function photoPool() {
    var pool = types.slice();
    world.pets.forEach(function (p) { if (p.type.rare && pool.indexOf(p.type) < 0) pool.push(p.type); });
    return pool;
  }
  function makePhoto() {
    var pool = photoPool();
    var a = pool[Math.floor(Math.random() * pool.length)];
    var duo = pool.length > 1 && Math.random() < 0.3;
    var b = duo ? pool.filter(function (x) { return x !== a; })[Math.floor(Math.random() * (pool.length - 1))] : null;
    var pick = function (tp) {
      var names = SELFIE[Math.floor(Math.random() * SELFIE.length)];
      return tp.firstOf(names) || tp.resolve('idle');
    };
    var an = pick(a);
    var caps = t('photos.cap');
    photoN++;
    var ci = duo ? [4, 7][Math.floor(Math.random() * 2)] : (an === 'sleep' ? 3 : [0, 1, 2, 5, 6, 8, 9][Math.floor(Math.random() * 7)]);
    return {
      a: a, an: an, at: Math.random() * 2, b: b, bn: b ? pick(b) : null, bt: Math.random() * 2,
      bg: PHOTO_BG[Math.floor(Math.random() * PHOTO_BG.length)], r: (Math.random() - 0.5) * 6, n: photoN, ci: ci, caps: caps
    };
  }
  function openPhotos() {
    if (!photos.length) for (var i = 0; i < 6; i++) photos.push(makePhoto());
    openWin('photos');
    renderPhotos();
  }
  function takeSelfie() {
    photos.unshift(makePhoto());
    if (photos.length > 6) photos.length = 6;
    renderPhotos();
    var f = $('.photos .flash');
    if (!reduceMotion) { f.classList.remove('on'); void f.offsetWidth; f.classList.add('on'); }
    sfx('pop');
    note2('note.selfie');
    var p = world.idlePet();
    if (p) world.react(p, ['gesture.peace', 'gesture.wave', 'gesture.cheer']);
  }
  function renderPhotos() {
    var grid = $('#photoGrid');
    grid.innerHTML = '';
    photos.forEach(function (ph) {
      var fig = document.createElement('figure');
      fig.className = 'photo';
      fig.style.setProperty('--r', ph.r.toFixed(1) + 'deg');
      var c = document.createElement('canvas');
      c.width = 150; c.height = 150;
      var cap = document.createElement('figcaption');
      var capList = t('photos.cap');
      cap.textContent = fmt(capList[ph.ci % capList.length], { n: ph.n, b: ph.b ? ph.b.name : '' });
      fig.appendChild(c);
      fig.appendChild(cap);
      fig.addEventListener('click', function () { note2('note.photo', { a: cap.textContent }); sfx('click'); });
      grid.appendChild(fig);
      drawPhoto(c, ph);
      // 动作图还没加载的：加载完再画一遍
      [[ph.a, ph.an], [ph.b, ph.bn]].forEach(function (x) {
        if (x[0] && x[1] && !x[0].isReady(x[1])) x[0].load(x[1]).then(function () { drawPhoto(c, ph); });
      });
    });
  }
  function drawPhoto(c, ph) {
    var g = c.getContext('2d');
    var gr = g.createLinearGradient(0, 0, 0, c.height);
    gr.addColorStop(0, ph.bg[0]); gr.addColorStop(1, ph.bg[1]);
    g.fillStyle = gr;
    g.fillRect(0, 0, c.width, c.height);
    // 地面上的一点影子和光斑，像真的随手拍
    g.fillStyle = 'rgba(255,255,255,.25)';
    g.beginPath(); g.arc(c.width * 0.78, c.height * 0.2, c.width * 0.12, 0, Math.PI * 2); g.fill();
    var one = function (tp, an, at, x, facing, size) {
      g.imageSmoothingEnabled = !tp.pixelated;
      var S = size / Math.max(tp.body.h, tp.body.w);
      tp.draw(g, an, at, x, c.height * 0.97, facing, S, 0);
    };
    if (ph.b) {
      one(ph.a, ph.an, ph.at, c.width * 0.3, 1, c.height * 0.42);
      one(ph.b, ph.bn, ph.bt, c.width * 0.72, -1, c.height * 0.42);
    } else {
      // 自拍：凑得很近，脸都出框了
      one(ph.a, ph.an, ph.at, c.width * 0.5, Math.random() < 0.5 ? 1 : -1, c.height * 0.72);
    }
  }

  /* --- 结局分享图：canvas 画一张，能存 PNG，支持的话走系统分享 --- */
  // 两处能分享：结局卡片（这一回合通关）和关机画面（这一局结束）
  var SHARE = {
    ending: { prev: '#sharePrev', img: '#shareImg', save: '#shareSave', nat: '#shareNative', to: '#shareTo', file: 'maclings-bedtime.png' },
    over: { prev: '#pSharePrev', img: '#pShareImg', save: '#pShareSave', nat: '#pShareNative', to: '#pShareTo', file: 'maclings-shutdown.png' }
  };
  var shareState = { ending: { blob: null, url: '' }, over: { blob: null, url: '' } };
  function bindShare() {
    Object.keys(SHARE).forEach(function (mode) {
      var k = SHARE[mode];
      $(k.nat).addEventListener('click', function () {
        var blob = shareState[mode].blob;
        if (!blob || !navigator.share) return;
        var file = new File([blob], k.file, { type: 'image/png' });
        var e = (mode === 'over' ? overEv : endingEv) || {};
        navigator.share({ files: [file], title: 'Maclings', text: shareMsg(mode) + ' ' + LINKS.site })
          .catch(function () { /* 用户取消（AbortError）之类，不用管 */ });
      });
    });
  }

  /* --- 分享到社交平台：只用各家公开的“分享链接”，不加载任何 SDK、不带追踪参数。
   * 链接只能带文字和网址，图片带不过去：手机上用系统分享（会带图），电脑上提示“复制图片再贴进去”。
   * 按当前语言把当地常用的几家排前面，其余收在“更多”里。微信、KakaoTalk、Instagram 没有网页分享链接，靠系统分享。 */
  var SNS = {
    x: { name: 'X', bg: '#000', fg: '#fff', mark: '𝕏', url: function (m, u) { return 'https://x.com/intent/post?text=' + enc(m) + '&url=' + enc(u); } },
    facebook: { name: 'Facebook', bg: '#1877f2', fg: '#fff', mark: 'f', url: function (m, u) { return 'https://www.facebook.com/sharer/sharer.php?u=' + enc(u); } },
    line: { name: 'LINE', bg: '#06c755', fg: '#fff', mark: 'LINE', url: function (m, u) { return 'https://line.me/R/share?text=' + enc(m + ' ' + u); } },
    whatsapp: { name: 'WhatsApp', bg: '#25d366', fg: '#fff', mark: 'WA', url: function (m, u) { return 'https://wa.me/?text=' + enc(m + ' ' + u); } },
    telegram: { name: 'Telegram', bg: '#29a9eb', fg: '#fff', mark: 'TG', url: function (m, u) { return 'https://t.me/share/url?url=' + enc(u) + '&text=' + enc(m); } },
    weibo: { name: '微博', bg: '#e6162d', fg: '#fff', mark: '微博', url: function (m, u) { return 'https://service.weibo.com/share/share.php?url=' + enc(u) + '&title=' + enc(m); } },
    vk: { name: 'VK', bg: '#0077ff', fg: '#fff', mark: 'VK', url: function (m, u) { return 'https://vk.com/share.php?url=' + enc(u) + '&title=' + enc(m); } },
    reddit: { name: 'Reddit', bg: '#ff4500', fg: '#fff', mark: 'r/', url: function (m, u) { return 'https://www.reddit.com/submit?url=' + enc(u) + '&title=' + enc(m); } },
    bluesky: { name: 'Bluesky', bg: '#1185fe', fg: '#fff', mark: '🦋', url: function (m, u) { return 'https://bsky.app/intent/compose?text=' + enc(m + ' ' + u); } },
    threads: { name: 'Threads', bg: '#101010', fg: '#fff', mark: '@', url: function (m, u) { return 'https://www.threads.net/intent/post?text=' + enc(m + ' ' + u); } },
    linkedin: { name: 'LinkedIn', bg: '#0a66c2', fg: '#fff', mark: 'in', url: function (m, u) { return 'https://www.linkedin.com/sharing/share-offsite/?url=' + enc(u); } }
  };
  var SNS_ALL = ['x', 'facebook', 'whatsapp', 'line', 'telegram', 'threads', 'bluesky', 'reddit', 'weibo', 'vk', 'linkedin'];
  // 各语言排前面的几家（大致按当地使用率）
  var SNS_BY_LANG = {
    en: ['x', 'reddit', 'bluesky', 'threads', 'facebook'], zh: ['weibo', 'x', 'telegram'], 'zh-TW': ['line', 'facebook', 'threads', 'x'],
    ja: ['x', 'line', 'bluesky'], ko: ['x', 'facebook', 'threads'], es: ['whatsapp', 'x', 'facebook', 'threads'], pt: ['whatsapp', 'x', 'facebook', 'threads'],
    fr: ['x', 'whatsapp', 'facebook', 'bluesky'], de: ['whatsapp', 'x', 'bluesky', 'reddit'], it: ['whatsapp', 'facebook', 'x', 'telegram'],
    nl: ['whatsapp', 'x', 'facebook', 'reddit'], pl: ['facebook', 'x', 'whatsapp', 'reddit'], tr: ['x', 'whatsapp', 'telegram', 'facebook'],
    ru: ['telegram', 'vk', 'x'], uk: ['telegram', 'x', 'facebook', 'threads'], ar: ['whatsapp', 'x', 'facebook', 'telegram'],
    hi: ['whatsapp', 'x', 'facebook', 'telegram'], id: ['whatsapp', 'x', 'facebook', 'threads'], vi: ['facebook', 'x', 'threads', 'telegram'],
    th: ['line', 'facebook', 'x']
  };
  function enc(s) { return encodeURIComponent(s); }
  function shareMsg(mode) {
    var e = (mode === 'over' ? overEv : endingEv) || {};
    return t('share.text', { r: mode === 'over' ? e.cleared : e.round, s: e.score, t: e.tm }) + ' #Maclings';
  }
  function buildShareTo(mode) {
    var k = SHARE[mode], box = $(k.to);
    if (!box) return;
    var top = SNS_BY_LANG[lang] || SNS_BY_LANG.en;
    var rest = SNS_ALL.filter(function (id) { return top.indexOf(id) < 0; });
    box.innerHTML = '';
    var row = document.createElement('div');
    row.className = 'sns-row';
    var add = function (id, more) {
      var p = SNS[id], a = document.createElement('a');
      a.className = 'sns' + (more ? ' sns-more' : '');
      a.href = p.url(shareMsg(mode), LINKS.site);
      a.target = '_blank'; a.rel = 'noopener noreferrer';
      a.title = a.ariaLabel = p.name;
      a.setAttribute('aria-label', p.name);
      a.style.background = p.bg; a.style.color = p.fg;
      a.textContent = p.mark;
      if (p.mark.length > 2) a.classList.add('wide');
      a.addEventListener('click', function () { sfx('click'); });
      row.appendChild(a);
    };
    top.forEach(function (id) { add(id, false); });
    rest.forEach(function (id) { add(id, true); });
    var more = document.createElement('button');
    more.className = 'sns sns-toggle';
    more.textContent = '…';
    more.title = t('share.more2');
    more.setAttribute('aria-label', t('share.more2'));
    more.addEventListener('click', function () { box.classList.add('all'); more.remove(); sfx('click'); });
    row.appendChild(more);
    box.appendChild(row);
    // 复制图片 / 复制链接：电脑上发帖时贴进去
    var tools = document.createElement('div');
    tools.className = 'sns-tools';
    var blob = shareState[mode].blob;
    if (blob && window.ClipboardItem && navigator.clipboard && navigator.clipboard.write) {
      tools.appendChild(copyBtn(t('share.copyImg'), function () { return navigator.clipboard.write([new ClipboardItem({ 'image/png': blob })]); }));
    }
    if (navigator.clipboard && navigator.clipboard.writeText) {
      tools.appendChild(copyBtn(t('share.copyLink'), function () { return navigator.clipboard.writeText(shareMsg(mode) + ' ' + LINKS.site); }));
    }
    box.appendChild(tools);
    var hint = document.createElement('p');
    hint.className = 'sns-hint';
    hint.textContent = t('share.hint');
    box.appendChild(hint);
  }
  function copyBtn(label, fn) {
    var b = document.createElement('button');
    b.className = 'btn alt sns-copy';
    b.textContent = label;
    b.addEventListener('click', function () {
      sfx('click');
      // 直接在点击里调用：Safari 只认点击当下发起的剪贴板写入，晚一拍就拒绝
      var p;
      try { p = fn(); } catch (err) { p = Promise.reject(err); }
      Promise.resolve(p).then(function () {
        b.textContent = t('share.copied');
        setTimeout(function () { b.textContent = label; }, 1600);
      }, function () {
        // 浏览器不让写（权限、不支持图片）：告诉用户可以右键 / 长按预览图自己复制
        b.textContent = t('share.copyFail');
        setTimeout(function () { b.textContent = label; }, 3200);
      });
    });
    return b;
  }

  function makeShare(mode) {
    var e = mode === 'over' ? overEv : endingEv;
    if (!e) return;
    var k = SHARE[mode], st = shareState[mode];
    var c = document.createElement('canvas');
    c.width = 1080; c.height = 1080;
    drawShare(c.getContext('2d'), c.width, c.height, e, mode);
    var done = function (blob) {
      if (!blob) return;
      st.blob = blob;
      if (st.url) URL.revokeObjectURL(st.url);
      st.url = URL.createObjectURL(blob);
      $(k.img).src = st.url;
      $(k.save).href = st.url;
      var nat = $(k.nat);
      var ok = false;
      try { ok = !!(navigator.canShare && navigator.canShare({ files: [new File([blob], k.file, { type: 'image/png' })] })); } catch (err) { ok = false; }
      nat.hidden = !ok;
      buildShareTo(mode);
    };
    if (c.toBlob) c.toBlob(done, 'image/png');
  }

  function drawShare(g, w, h, e, mode) {
    var over = mode === 'over';
    var hand = L().hand;
    var ui = 'ui-rounded, "SF Pro Rounded", system-ui, -apple-system, ' + L().fallback + ', sans-serif';
    // 大标题：英文用粗手写体，中文用最粗的黑体（手写体没有中文，落到细楷体就发虚）
    var display = L().displayFont;
    var mono = 'ui-monospace, "SF Mono", Menlo, monospace';
    var bg = g.createLinearGradient(0, 0, 0, h);
    bg.addColorStop(0, '#120c2e'); bg.addColorStop(0.6, '#2a1f5c'); bg.addColorStop(1, '#4a2a73');
    g.fillStyle = bg;
    g.fillRect(0, 0, w, h);
    var seed = 11;
    var rnd = function () { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
    g.fillStyle = '#fff3c4';
    for (var i = 0; i < 140; i++) { var s = rnd() < 0.15 ? 6 : 3; g.fillRect(Math.floor(rnd() * w / 3) * 3, Math.floor(rnd() * h * 0.55 / 3) * 3, s, s); }
    // 月亮
    g.fillStyle = '#ffe9a8';
    g.beginPath(); g.arc(w * 0.82, h * 0.15, 60, 0, Math.PI * 2); g.fill();
    g.fillStyle = '#1a1340';
    g.beginPath(); g.arc(w * 0.82 + 26, h * 0.15 - 14, 52, 0, Math.PI * 2); g.fill();
    // 标题
    g.textAlign = 'left';
    g.fillStyle = '#ff7a59';
    g.font = '800 30px ' + mono;
    g.fillText(t(over ? 'share.overKicker' : 'share.kicker'), 80, 110);
    // 大标题：粗字 + 实色描边（描边先画、填色压在上面，笔画不会被吃细）
    var title = t(over ? 'share.overTitle' : 'ending.title');
    g.font = '900 ' + (L().display === 'cjk' ? 120 : 132) + 'px ' + display;
    g.lineJoin = 'round';
    g.lineWidth = 18; g.strokeStyle = '#1d1530';
    g.strokeText(title, 72, 250);
    g.fillStyle = '#1d1530';
    g.fillText(title, 80, 258);
    g.fillStyle = '#ffe66d';
    g.fillText(title, 72, 250);
    g.fillStyle = '#fff8ec';
    g.font = '800 44px ' + ui;
    g.fillText(over ? t('share.overHead', { n: e.n, r: e.cleared }) : t('share.head', { n: e.n }), 80, 330);
    // 破纪录：右上角盖个章
    if (e.isNew) {
      g.save();
      g.translate(w - 210, 300);
      g.rotate(-0.18);
      g.font = '900 40px ' + display;
      var nb = t('share.newBest');
      var nw = g.measureText(nb).width + 44;
      roundRect(g, -nw / 2, -38, nw, 66, 16);
      g.fillStyle = '#ff6b6b'; g.fill();
      g.lineWidth = 6; g.strokeStyle = '#1d1530'; g.stroke();
      g.fillStyle = '#fff8ec';
      g.textAlign = 'center';
      g.fillText(nb, 0, 10);
      g.restore();
      g.textAlign = 'left';
    }
    // 床：床头、床垫，宠物盖着被子睡在上面
    var bx = 120, bw = w - 240, by = 640;
    g.fillStyle = '#b77b4f'; g.strokeStyle = '#1d1530'; g.lineWidth = 7;
    roundRect(g, bx - 10, by - 150, 44, 230, 14); g.fill(); g.stroke();
    roundRect(g, bx + bw - 34, by - 100, 44, 180, 14); g.fill(); g.stroke();
    // 只数多时床上画 7 只，剩下的写"+N"
    var all = world.pets.filter(function (p) { return !p.hidden; });
    var sleepers = all.slice(0, 7);
    var slot = (bw - 80) / Math.max(1, sleepers.length);
    sleepers.forEach(function (p, k) {
      var tp = p.type;
      var S = Math.min(3, (slot * 0.85) / (tp.body.w * 1.5), 190 / tp.body.h);
      var x = bx + 40 + slot * (k + 0.5);
      g.imageSmoothingEnabled = !tp.pixelated;
      // 关机报告里它们是醒着开派对的
      tp.draw(g, over ? tp.resolve('idle') : (tp.resolve('sleep') || tp.resolve('idle')), k * 0.7, x, by + 8, k % 2 ? -1 : 1, S, 0);
      if (over) return;
      // 被子
      var hw = tp.body.w * S / 2, bh = tp.body.h * S;
      g.fillStyle = '#ffd6e0';
      roundRect(g, x - hw * 1.2, by + 8 - bh * 0.35, hw * 2.4, bh * 0.35 + 6, 12); g.fill();
      g.lineWidth = 5; g.stroke();
    });
    if (all.length > sleepers.length) {
      g.save();
      g.font = '900 56px ' + display;
      g.textAlign = 'right';
      g.lineWidth = 10; g.strokeStyle = '#1d1530'; g.lineJoin = 'round';
      var more = t('share.more', { n: all.length - sleepers.length });
      g.strokeText(more, bx + bw - 10, by - 150);
      g.fillStyle = '#ffe66d';
      g.fillText(more, bx + bw - 10, by - 150);
      g.restore();
    }
    g.fillStyle = '#fff8ec';
    roundRect(g, bx, by + 14, bw, 56, 16); g.fill();
    g.lineWidth = 7; g.stroke();
    g.fillStyle = '#ffd6e0';
    for (var sx = bx + 20; sx < bx + bw - 30; sx += 48) g.fillRect(sx, by + 20, 24, 44);
    roundRect(g, bx, by + 14, bw, 56, 16); g.stroke();
    // Zzz
    g.font = '700 54px ' + hand;
    g.lineWidth = 8;
    if (!over) [[0.3, 430], [0.55, 470], [0.75, 410]].forEach(function (z) {
      g.strokeText('z', w * z[0], z[1]);
      g.fillStyle = '#fff8ec';
      g.fillText('z', w * z[0], z[1]);
    });
    // 数据
    // 能互相比的三项（得分、回合、用时）放前面，得分最大
    var stats = [[t('share.score'), String(e.score)], [t('share.round'), String(over ? e.cleared : e.round)], [t('share.time'), e.tm],
      [t('share.throws'), String(world.throws)], [t('share.kicks'), String(world.kicks)]];
    var sy0 = 800, colW = (w - 160) / stats.length;
    stats.forEach(function (st, k) {
      var x = 80 + colW * (k + 0.5);
      g.textAlign = 'center';
      g.fillStyle = k === 0 ? '#ff9e7a' : k < 3 ? '#ffe66d' : '#c9bfe0';
      var fs = k === 0 ? 72 : k < 3 ? 62 : 48;
      g.font = '800 ' + fs + 'px ' + mono;
      while (fs > 30 && g.measureText(st[1]).width > colW - 12) { fs -= 4; g.font = '800 ' + fs + 'px ' + mono; }
      g.fillText(st[1], x, sy0 + 60);
      g.fillStyle = '#e6dcc8';
      g.font = '700 24px ' + ui;
      g.fillText(st[0], x, sy0 + 100);
    });
    // 不是"大闹"等级打的：写明等级，比分时一目了然
    if (e.runM !== undefined && e.runM < 3) {
      g.textAlign = 'center';
      g.fillStyle = '#ff9eb5';
      g.font = '800 26px ' + ui;
      g.fillText(t('share.level', { a: t('settings.m' + e.runM), k: DeskSim.SCORE_K[e.runM] }), w / 2, sy0 + 148);
    }
    g.textAlign = 'left';
    g.fillStyle = 'rgba(255,248,236,.7)';
    g.font = '700 26px ' + ui;
    g.fillText(t('share.foot'), 80, h - 70);
    g.textAlign = 'right';
    g.font = '700 24px ' + mono;
    g.fillText(LINKS.source.replace(/^https?:\/\//, ''), w - 80, h - 70);
    g.textAlign = 'left';
  }

  /* ---------- 终端日志、通知、横幅 ---------- */
  function nameOf(b) {
    if (b === undefined || b === null) return '';
    if (iconEls[b]) return iconEls[b].querySelector('span').textContent;
    return b;
  }

  function logLine(e) {
    var tpl = (LOG[lang] && LOG[lang][e.k]) || LOG.en[e.k];
    if (!tpl) return;
    termLine('pet', fmt(tpl, { a: e.a, b: nameOf(e.b) }), e.a);
  }

  function termLine(kind, text, who) {
    var box = $('#termLines');
    if (!box) return;
    var d = document.createElement('div');
    var now = new Date();
    var ts = String(now.getHours()).padStart(2, '0') + ':' + String(now.getMinutes()).padStart(2, '0') + ':' + String(now.getSeconds()).padStart(2, '0');
    var tsEl = document.createElement('span');
    tsEl.className = 'ts';
    tsEl.textContent = ts + ' ';
    d.appendChild(tsEl);
    // 日志里的宠物名字用它自己的代表色
    if (kind === 'out' || kind === 'err') d.className = kind;
    // 稀有访客不在 types 里，也按名字找它自己的颜色
    var tp = null;
    var all = types.concat(world ? world.pets.map(function (q) { return q.type; }).filter(function (x) { return x.rare; }) : []);
    if (who) for (var i = 0; i < all.length; i++) if (who.toLowerCase().indexOf(all[i].name.toLowerCase()) === 0 && (!tp || all[i].name.length > tp.name.length)) tp = all[i];
    var at = tp ? text.indexOf(who) : -1;
    if (tp && at >= 0) {
      d.appendChild(document.createTextNode(text.slice(0, at)));
      var w = document.createElement('span');
      w.className = 'who';
      w.style.color = tp.color;
      w.textContent = who;
      d.appendChild(w);
      d.appendChild(document.createTextNode(text.slice(at + who.length)));
    } else {
      d.appendChild(document.createTextNode((kind === 'sys' ? '[sys] ' : '') + text));
    }
    box.appendChild(d);
    while (box.children.length > 30) box.removeChild(box.firstChild);
    fitTerm();
  }

  // 终端里只留放得下的整行：最新的贴着提示符，最上面不会露半行
  function fitTerm() {
    var box = $('#termLines');
    if (!box) return;
    var room = box.clientHeight;
    if (!room) return; // 窗口关着：等打开时再裁
    var used = 0;
    for (var i = box.children.length - 1; i >= 0; i--) {
      used += box.children[i].offsetHeight;
      if (used > room) { while (i-- >= 0) box.removeChild(box.firstChild); break; }
    }
  }

  function note(title, body, ms) {
    var box = $('#notes');
    var n = document.createElement('div');
    n.className = 'note';
    var b = document.createElement('b');
    b.textContent = title;
    n.appendChild(b);
    n.appendChild(document.createTextNode(body));
    box.appendChild(n);
    while (box.children.length > 3) box.removeChild(box.firstChild);
    setTimeout(function () { n.classList.add('out'); }, ms || 3800);
    setTimeout(function () { if (n.parentNode) n.parentNode.removeChild(n); }, (ms || 3800) + 500);
  }

  function banner(big, small) {
    var b = $('#banner');
    b.innerHTML = '';
    b.appendChild(document.createTextNode(big));
    var s = document.createElement('small');
    s.textContent = small;
    b.appendChild(s);
    b.classList.remove('show'); void b.offsetWidth;
    b.classList.add('show');
    // 横幅亮着的时候把后面的涂鸦大字压淡
    document.body.classList.add('dim-ink');
    clearTimeout(bannerTimer);
    bannerTimer = setTimeout(function () { if (!endingOn) document.body.classList.remove('dim-ink'); }, 2400);
  }
  var bannerTimer = 0;

  /* ---------- 菜单栏小毛病 ---------- */
  function tickClock() {
    var d = new Date();
    var s = String(d.getHours()).padStart(2, '0') + (d.getSeconds() % 2 ? ' ' : ':') + String(d.getMinutes()).padStart(2, '0');
    if (napClock > 0) { napClock--; s = t('nap.clock'); }
    else if (endingOn) s = 'zzz';
    else if (world && world.stability < 30 && Math.random() < 0.5) s = ['25:61', '??:??', 'nap:00', '00:00'][Math.floor(Math.random() * 4)];
    setText('#mbClock', s);
  }

  function glitchMenu() {
    if (!world) return;
    var chance = world.stability < 30 ? 0.7 : world.stability < 60 ? 0.35 : 0.08;
    if (Math.random() > chance) return;
    var items = $$('#menubar .mb-left [data-menu]:not(.logo)');
    var el = items[Math.floor(Math.random() * items.length)];
    if (!el || el.getAttribute('data-glitching')) return;
    var orig = el.textContent;
    var chars = orig.split('');
    var i = Math.floor(Math.random() * chars.length);
    chars[i] = '#@%*?!zZ'[Math.floor(Math.random() * 8)];
    el.setAttribute('data-glitching', '1');
    el.textContent = chars.join('');
    setTimeout(function () { el.textContent = t(el.getAttribute('data-i18n')); el.removeAttribute('data-glitching'); }, 160 + Math.random() * 300);
  }

  boot();
})();
