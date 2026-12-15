/*
 * 画面与输入：把 DeskSim 的数据同步到 DOM（窗口、图标、Dock、菜单栏），宠物和特效画在一张全屏 canvas 上。
 * 玩家就是光标（手机上是手指）。语言、链接、菜单、右键、彩蛋、结局都在这里。
 */
(function () {
  'use strict';

  // 所有外链集中在这里
  var LINKS = {
    download: 'https://github.com/f-is-h/Maclings/releases/latest',
    source: 'https://github.com/f-is-h/Maclings'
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
  var startTime = 0;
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
  var gossipUsed = [];
  // 稀有访客
  var visitorDue = 0, visitorKind = null, visitorShown = false;

  /* ---------- 语言 ---------- */
  function detectLang() {
    try {
      var saved = localStorage.getItem('maclings.lang');
      if (saved === 'en' || saved === 'zh') return saved;
    } catch (e) { /* 隐私模式 */ }
    var nav = (navigator.languages && navigator.languages[0]) || navigator.language || 'en';
    return /^zh/i.test(nav) ? 'zh' : 'en';
  }

  function fmt(s, vars) {
    return String(s).replace(/\{(\w+)\}/g, function (m, k) { return vars && vars[k] !== undefined && vars[k] !== null ? vars[k] : ''; });
  }
  function t(key, vars) {
    var v = UI[lang][key];
    if (v === undefined) v = UI.en[key];
    if (v === undefined) return key;
    return Array.isArray(v) ? v : fmt(v, vars);
  }

  function applyLang() {
    document.documentElement.lang = lang === 'zh' ? 'zh-CN' : 'en';
    document.title = t('title');
    $$('[data-i18n]').forEach(function (el) { el.textContent = t(el.getAttribute('data-i18n')); });
    $$('[data-i18n-html]').forEach(function (el) { el.innerHTML = t(el.getAttribute('data-i18n-html')); });
    $('#mbLang').textContent = lang === 'zh' ? '中' : 'EN';
    $('#mbLang').title = lang === 'zh' ? 'Switch to English' : '切换到中文';
    updateSoundBtn();
    if (world) {
      buildDock();
      fillAbout();
      clearInk();
      drawGraffiti();
      textCache = {};
      if (endingOn) fillEnding();
      renderCalc();
      renderMemoEmpty();
      if (photos.length) renderPhotos();
    }
  }

  function setLang(l) {
    lang = l;
    try { localStorage.setItem('maclings.lang', l); } catch (e) { /* 无所谓 */ }
    applyLang();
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
    lang = detectLang();
    applyLinks();
    applyLang();
    W = window.innerWidth; H = window.innerHeight;
    drawWallpaper(); // 宠物还在加载时先有壁纸
    $('#mbLang').addEventListener('click', function () { setLang(lang === 'en' ? 'zh' : 'en'); sfx('click'); });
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
    world = new DeskSim.World(types, { W: W, H: H, icons: iconSpecs, dockSlots: types.length + 6 });
    startTime = performance.now();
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
    termLine('sys', lang === 'zh' ? '警告：这台电脑已被占领' : 'warning: this computer is now occupied');
    termLine('sys', lang === 'zh' ? '提示：把它们拎起来扔进睡觉.app' : 'tip: grab them and throw them into Bedtime.app');
    $$('.icon[data-folder]').forEach(function (el) { el.parentNode.removeChild(el); });
    Object.keys(iconEls).forEach(function (id) { if (!document.body.contains(iconEls[id])) delete iconEls[id]; });
    folderN = 0;
    var radio = $('#levels input[value="' + world.mischief + '"]');
    if (radio) radio.checked = true;
    startTime = performance.now();
  }

  function sizeWin(id) {
    var w = world.win(id);
    var el = winEls[id];
    if (!w || !el) return;
    el.style.width = w.w + 'px';
    el.style.height = w.h + 'px';
  }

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
    var text = lang === 'zh' ? '这台 Mac 归我们了' : 'THIS MAC IS OURS';
    var size = clamp(W / (lang === 'zh' ? 14 : 16), 30, 92);
    g.save();
    g.translate(W * 0.47, H * (W < 760 ? 0.82 : 0.44));
    g.rotate(-0.12);
    g.font = '700 ' + size + 'px "Chalkboard SE", "Marker Felt", "Comic Sans MS", "PingFang SC", cursive';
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

    $('#restart').addEventListener('click', function () {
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
    if (!target.closest('.panic-box button')) {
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
      if (world.phase !== 'ending' && Math.abs(p.x - drag.x0) + Math.abs(p.y - drag.y0) > 7) {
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
    if (k === 'escape') { closeMenu(); closeDialog(); return; }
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
    sfx('party');
    document.body.classList.add('party');
    for (var i = 0; i < (lowFx ? 40 : 120); i++) addParticle('confetti', Math.random() * W, MENU_H - Math.random() * 200);
    setTimeout(function () { document.body.classList.remove('party'); }, 10000);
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
          if (world.phase === 'play' && world.spawnPet(tp, 80 + Math.random() * (W - 160), 0)) note2('note.paste');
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
        { label: t('menu.lang'), act: function () { setLang(lang === 'en' ? 'zh' : 'en'); } },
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
    }
    else { document.title = t('title'); resume(); }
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
          var p = petById(e.id);
          if (p) A.speak(bubbleCode(p, e.kind, e.r), p.type.speech, 1 + (types.indexOf(p.type) % 3) * 0.18);
          break;
        }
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
          if (world.endingSeen) banner(b[0], fmt(b[1], { a: e.round }));
          winEls.bed.classList.remove('happy'); void winEls.bed.offsetWidth;
          winEls.bed.classList.add('happy');
          break;
        }
        case 'ending': showEnding(e); countEnding(); restoreCursor(); endJob(true); break;
        case 'round':
          if (e.name) note2('note.round', { a: e.name, b: e.round });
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
          $('#panicScore').textContent = t('panic.score', { a: e.round - 1, b: world.kicks });
          setTimeout(function () { if (world.over) $('#panic').hidden = false; }, 500);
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
      if (el._open !== w.open) { el._open = w.open; el.classList.toggle('closed', !w.open); }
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

    // 睡着的先画（在床里），拎着的最后画
    var order = world.pets.slice().sort(function (a, b) { return rank(a) - rank(b); });
    for (var i = 0; i < order.length; i++) {
      var p = order[i];
      if (p.hidden) continue;
      if (p.type.rare && !lowFx && Math.random() < dt * 1.5) addParticle('sparkle', p.x + (Math.random() - 0.5) * world.hw(p) * 2.4, p.y - Math.random() * world.bh(p) * 1.3);
      g.imageSmoothingEnabled = !p.type.pixelated;
      if (p.state === 'float') drawFloatBubble(g, p, true);
      p.type.draw(g, p.anim.name, p.anim.t, p.x, p.y, p.facing, S, p.rot);
      if (p.state === 'float') drawFloatBubble(g, p, false);
      if (p.state === 'sleep' && !p.waking) {
        drawBlanket(g, p);
        if (Math.random() < dt * (endingOn ? 0.9 : 0.4)) addParticle('zzz', p.x + world.hw(p) * 0.6, p.y - world.bh(p));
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

  // 盖到胸口的小被子
  function drawBlanket(g, p) {
    var hw = world.hw(p), bh = world.bh(p);
    var x = p.x - hw * 1.15, w = hw * 2.3, y = p.y - bh * 0.3, h = bh * 0.3 + 4;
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
    return list[Math.floor(r * list.length) % list.length];
  }
  function bubbleCode(p, kind, r) { return MacI18n.encode(p.type.speech, phrase(kind, r)[0]); }

  function drawBubble(g, p) {
    var b = p.bubble;
    var pair = phrase(b.kind, b.r);
    var plain = pair[lang === 'zh' ? 1 : 0];
    var main = plain, sub = null;
    if (b.speech) { main = MacI18n.encode(p.type.speech, pair[0]); sub = subs ? plain : null; }
    var bh = world.bh(p);
    g.font = b.speech ? '700 12px ui-monospace, Menlo, monospace' : '700 13px "Chalkboard SE", "Marker Felt", "Comic Sans MS", "PingFang SC", system-ui, sans-serif';
    var tw = g.measureText(main).width;
    var subFont = '700 11px "Chalkboard SE", "Comic Sans MS", "PingFang SC", system-ui, sans-serif';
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
    g.font = b.speech ? '700 12px ui-monospace, Menlo, monospace' : '700 13px "Chalkboard SE", "Marker Felt", "Comic Sans MS", "PingFang SC", system-ui, sans-serif';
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
  var endingOn = false, endingEv = null;
  // 结局卡片上随语言变的字（切换语言时重填）
  function fillEnding() {
    var e = endingEv;
    if (!e) return;
    $('#endingBody').textContent = e.n >= 4 ? t('ending.big', { n: e.n }) : t('ending.body');
    $('#endingStats').textContent = t('ending.stats', { t: e.tm, y: e.yeets, k: e.kicks });
    var names = [];
    world.pets.forEach(function (p) { if (names.indexOf(p.type.name) < 0) names.push(p.type.name); });
    $('#endingSub').textContent = t('ending.sub', { names: names.join(lang === 'zh' ? '、' : ' & ') });
    // 分享图跟着语言重画（预先生成好，点"分享"时不用等，系统分享也不会丢掉用户手势）
    if (!$('#ending').hidden) makeShare();
  }

  function showEnding(e) {
    endingOn = true;
    closeMenu();
    document.body.classList.add('night');
    var secs = Math.round((performance.now() - startTime) / 1000);
    e.tm = Math.floor(secs / 60) + ':' + ('0' + secs % 60).slice(-2);
    endingEv = e;
    fillEnding();
    // 卡片别挡住床：放到床的另一边（窄屏放到上面）
    var card = $('#ending');
    var bed = world.bed;
    if (W < 760) { card.style.left = '50%'; card.style.top = Math.max(MENU_H + 10 + card.offsetHeight / 2, bed.y - 150) + 'px'; }
    else { card.style.left = (bed.x + bed.w / 2 > W / 2 ? W * 0.3 : W * 0.7) + 'px'; card.style.top = '50%'; }
    shareBlob = null;
    $('#sharePrev').hidden = true;
    setTimeout(function () {
      if (!endingOn) return;
      card.hidden = false;
      makeShare();
      if (W < 760) card.style.top = (MENU_H + 12 + card.offsetHeight / 2) + 'px';
    }, 1800);
  }

  function hideEnding(silent) {
    if (!endingOn) return;
    endingOn = false;
    $('#ending').hidden = true;
    document.body.classList.remove('night');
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
    var list = GOSSIP[lang] || GOSSIP.en;
    var pool = [];
    for (var i = 0; i < list.length; i++) if (gossipUsed.indexOf(i) < 0) pool.push(i);
    if (!pool.length) { gossipUsed = []; pool = list.map(function (x, k) { return k; }); }
    var gi = pool[Math.floor(Math.random() * pool.length)];
    gossipUsed.push(gi);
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
    job = { kind: 'memo', pet: p, steps: [['memo', list[gi]], ['sign']], i: 0, t: 0, acc: 0, buf: '', el: item };
    return true;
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
  var shareBlob = null, shareUrl = '';
  function bindShare() {
    $('#shareBtn').addEventListener('click', function () {
      var pv = $('#sharePrev');
      pv.hidden = !pv.hidden;
      sfx('click');
      if (!pv.hidden && !shareBlob) makeShare();
    });
    $('#shareNative').addEventListener('click', function () {
      if (!shareBlob || !navigator.share) return;
      var file = new File([shareBlob], 'maclings-bedtime.png', { type: 'image/png' });
      var e = endingEv || {};
      navigator.share({ files: [file], title: 'Maclings', text: t('share.text', { n: e.n, t: e.tm }) }).catch(function () { /* 用户取消（AbortError）之类，不用管 */ });
    });
  }

  function makeShare() {
    var e = endingEv;
    if (!e) return;
    var c = document.createElement('canvas');
    c.width = 1080; c.height = 1080;
    drawShare(c.getContext('2d'), c.width, c.height, e);
    var done = function (blob) {
      if (!blob) return;
      shareBlob = blob;
      if (shareUrl) URL.revokeObjectURL(shareUrl);
      shareUrl = URL.createObjectURL(blob);
      $('#shareImg').src = shareUrl;
      $('#shareSave').href = shareUrl;
      var nat = $('#shareNative');
      var ok = false;
      try { ok = !!(navigator.canShare && navigator.canShare({ files: [new File([blob], 'maclings-bedtime.png', { type: 'image/png' })] })); } catch (err) { ok = false; }
      nat.hidden = !ok;
    };
    if (c.toBlob) c.toBlob(done, 'image/png');
  }

  function drawShare(g, w, h, e) {
    var hand = '"Chalkboard SE", "Marker Felt", "Comic Sans MS", "PingFang SC", cursive';
    var ui = 'ui-rounded, "SF Pro Rounded", system-ui, -apple-system, "PingFang SC", sans-serif';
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
    g.fillText(t('share.kicker'), 80, 110);
    g.font = '700 132px ' + hand;
    g.lineJoin = 'round';
    g.lineWidth = 14; g.strokeStyle = '#1d1530';
    g.strokeText(t('ending.title'), 72, 250);
    g.fillStyle = '#ffe66d';
    g.fillText(t('ending.title'), 72, 250);
    g.fillStyle = '#fff8ec';
    g.font = '800 44px ' + ui;
    g.fillText(t('share.head', { n: e.n }), 80, 330);
    // 床：床头、床垫，宠物盖着被子睡在上面
    var bx = 120, bw = w - 240, by = 640;
    g.fillStyle = '#b77b4f'; g.strokeStyle = '#1d1530'; g.lineWidth = 7;
    roundRect(g, bx - 10, by - 150, 44, 230, 14); g.fill(); g.stroke();
    roundRect(g, bx + bw - 34, by - 100, 44, 180, 14); g.fill(); g.stroke();
    var sleepers = world.pets.filter(function (p) { return !p.hidden; }).slice(0, 6);
    var slot = (bw - 80) / Math.max(1, sleepers.length);
    sleepers.forEach(function (p, k) {
      var tp = p.type;
      var S = Math.min(3, (slot * 0.85) / (tp.body.w * 1.5), 190 / tp.body.h);
      var x = bx + 40 + slot * (k + 0.5);
      g.imageSmoothingEnabled = !tp.pixelated;
      tp.draw(g, tp.resolve('sleep') || tp.resolve('idle'), k * 0.7, x, by + 8, k % 2 ? -1 : 1, S, 0);
      // 被子
      var hw = tp.body.w * S / 2, bh = tp.body.h * S;
      g.fillStyle = '#ffd6e0';
      roundRect(g, x - hw * 1.2, by + 8 - bh * 0.35, hw * 2.4, bh * 0.35 + 6, 12); g.fill();
      g.lineWidth = 5; g.stroke();
    });
    g.fillStyle = '#fff8ec';
    roundRect(g, bx, by + 14, bw, 56, 16); g.fill();
    g.lineWidth = 7; g.stroke();
    g.fillStyle = '#ffd6e0';
    for (var sx = bx + 20; sx < bx + bw - 30; sx += 48) g.fillRect(sx, by + 20, 24, 44);
    roundRect(g, bx, by + 14, bw, 56, 16); g.stroke();
    // Zzz
    g.font = '700 54px ' + hand;
    g.lineWidth = 8;
    [[0.3, 430], [0.55, 470], [0.75, 410]].forEach(function (z) {
      g.strokeText('z', w * z[0], z[1]);
      g.fillStyle = '#fff8ec';
      g.fillText('z', w * z[0], z[1]);
    });
    // 数据
    var stats = [[t('share.time'), e.tm], [t('share.throws'), String(world.throws)], [t('share.yeets'), String(e.yeets)], [t('share.kicks'), String(e.kicks)], [t('share.round'), String(e.round)]];
    var sy0 = 800, colW = (w - 160) / stats.length;
    stats.forEach(function (st, k) {
      var x = 80 + colW * (k + 0.5);
      g.textAlign = 'center';
      g.fillStyle = '#ffe66d';
      g.font = '800 64px ' + mono;
      g.fillText(st[1], x, sy0 + 60);
      g.fillStyle = '#e6dcc8';
      g.font = '700 24px ' + ui;
      g.fillText(st[0], x, sy0 + 100);
    });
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
  }

  /* ---------- 菜单栏小毛病 ---------- */
  function tickClock() {
    var d = new Date();
    var s = String(d.getHours()).padStart(2, '0') + (d.getSeconds() % 2 ? ' ' : ':') + String(d.getMinutes()).padStart(2, '0');
    if (napClock > 0) { napClock--; s = lang === 'zh' ? '午睡:00' : 'nap:00'; }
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
