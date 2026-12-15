/*
 * 画面与输入：把 DeskSim 的数据同步到 DOM（窗口、图标、Dock、菜单栏），
 * 宠物画在一张全屏 canvas 上；玩家就是鼠标光标。
 * ?debug=1 会画出脚点、身体框、平台线和墙线，方便校锚点。
 */
(function () {
  'use strict';

  var PETS_INDEX = '../../pets/pets.json';
  var DEBUG = /[?&]debug=1/.test(location.search);
  var MENU_H = DeskSim.MENU_H;

  var $ = function (s) { return document.querySelector(s); };
  var $$ = function (s) { return Array.prototype.slice.call(document.querySelectorAll(s)); };

  var world = null;
  var types = [];
  var W = 0, H = 0, DPR = 1;
  var petCanvas = $('#pets'), petCtx = petCanvas.getContext('2d');
  var inkCanvas = $('#ink'), inkCtx = inkCanvas.getContext('2d');
  var wallCanvas = $('#wallpaper'), wallCtx = wallCanvas.getContext('2d');
  var winEls = {};     // 窗口 id → 元素
  var iconEls = {};    // 图标 id → 元素
  var zTop = 10;
  var drag = null;     // 当前拖拽：pet / win / icon / marquee
  var samples = [];    // 指针采样，用来算甩出去的速度
  var lastTap = null;
  var sound = !/[?&]mute=1/.test(location.search); // ?mute=1：开局静音，也不创建 AudioContext
  var audio = null;
  var lastTs = 0;
  var noteCount = 0;
  var firstKickNoted = false;
  var firstSleepNoted = false;

  function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }

  /* ---------- 启动 ---------- */
  function boot() {
    PetKit.loadAll(PETS_INDEX).then(function (list) {
      if (!list.length) throw new Error('pets.json loaded, but no pet could move in');
      types = list;
      start();
    }).catch(function (e) {
      var box = $('#bootError');
      box.hidden = false;
      box.innerHTML = '<b>the pets did not show up.</b>' +
        'Could not load <code>' + PETS_INDEX + '</code>.<br>' +
        'Serve the Website/ folder over http (file:// will not work).<br><br>' +
        '<span style="opacity:.6">' + String(e && e.message || e).replace(/</g, '&lt;') + '</span>';
      console.error(e);
    });
  }

  function start() {
    measure();
    buildDock();
    $$('[data-win]').forEach(function (el) { winEls[el.getAttribute('data-win')] = el; });
    var iconSpecs = $$('.icon').map(function (el) {
      var id = el.getAttribute('data-icon');
      iconEls[id] = el;
      return { id: id, fx: parseFloat(el.getAttribute('data-fx')) || 0.5, dy: parseFloat(el.getAttribute('data-dy')) || 0, w: 76, h: 86 };
    });
    world = new DeskSim.World(types, {
      W: W, H: H, icons: iconSpecs, dockSlots: types.length + 2
    });
    if (DEBUG) window.__world = world; // 调试用：控制台里能直接看世界状态
    afterReset();
    bindInput();
    window.addEventListener('resize', onResize);
    document.addEventListener('visibilitychange', function () { lastTs = 0; });
    types.forEach(function (t) { t.prefetchGestures(); });
    setInterval(tickClock, 1000);
    setInterval(glitchMenu, 900);
    tickClock();
    tick(performance.now()); // 先同步布局一次
    lastRaf = performance.now();
    setInterval(watchdog, 33);
    requestAnimationFrame(frame);
  }

  // 新开一局（首次和崩溃重启后）
  function afterReset() {
    Object.keys(winEls).forEach(function (id) {
      var w = world.win(id);
      var el = winEls[id];
      if (!w) { el.classList.add('closed'); return; }
      el.style.width = w.w + 'px';
      el.style.height = w.h + 'px';
    });
    clearInk();
    drawGraffiti();
    drawWallpaper();
    $('#termLines').innerHTML = '';
    termLine('sys', 'maclingsd: ' + types.length + ' species found in pets.json: ' + types.map(function (t) { return t.name; }).join(', '));
    termLine('sys', 'warning: this computer is now occupied');
    termLine('sys', 'tip: grab them and throw them into Bedtime.app');
  }

  function measure() {
    W = window.innerWidth;
    H = window.innerHeight;
    DPR = Math.min(window.devicePixelRatio || 1, 2);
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
    if (old) inkCtx.drawImage(old, 0, 0);
  }

  function onResize() {
    measure();
    world.resize(W, H);
    Object.keys(winEls).forEach(function (id) {
      var w = world.win(id);
      if (w) { winEls[id].style.width = w.w + 'px'; winEls[id].style.height = w.h + 'px'; }
    });
    drawWallpaper();
  }

  /* ---------- 壁纸：低分辨率像素日落 + 山 ---------- */
  function drawWallpaper() {
    var px = W > 900 ? 6 : 4;
    var w = Math.ceil(W / px), h = Math.ceil(H / px);
    wallCanvas.width = w; wallCanvas.height = h;
    var g = wallCtx;
    var bands = ['#24184a', '#33205e', '#4a2a73', '#6b3586', '#93408d', '#c24f86', '#e8667a', '#ff8a6b', '#ffb06b', '#ffd27a'];
    var horizon = h * 0.72;
    for (var y = 0; y < h; y++) {
      var k = Math.min(bands.length - 1, Math.floor(Math.pow(y / horizon, 1.4) * bands.length));
      g.fillStyle = bands[Math.max(0, k)];
      g.fillRect(0, y, w, 1);
    }
    // 星星
    var seed = 7;
    function rnd() { seed = (seed * 16807) % 2147483647; return seed / 2147483647; }
    g.fillStyle = '#fff3c4';
    for (var i = 0; i < w * h / 700; i++) {
      var sx = Math.floor(rnd() * w), sy = Math.floor(rnd() * horizon * 0.55);
      g.fillRect(sx, sy, 1, 1);
    }
    // 条纹太阳
    var cx = Math.floor(w * 0.7), cy = Math.floor(horizon * 0.86), r = Math.floor(Math.min(w, h) * 0.16);
    for (var yy = -r; yy <= r; yy++) {
      if (yy > r * 0.15 && ((yy >> 1) % 3 === 0)) continue;
      var half = Math.floor(Math.sqrt(r * r - yy * yy));
      g.fillStyle = yy < 0 ? '#ffe9a8' : '#ffc36b';
      g.fillRect(cx - half, cy + yy, half * 2, 1);
    }
    // 三层山
    var layers = [
      { c: '#5a2f7a', base: 0.70, amp: 0.08, f: 0.013, ph: 1 },
      { c: '#3a2263', base: 0.78, amp: 0.07, f: 0.021, ph: 4 },
      { c: '#22153f', base: 0.87, amp: 0.05, f: 0.034, ph: 9 }
    ];
    layers.forEach(function (L) {
      g.fillStyle = L.c;
      for (var x = 0; x < w; x++) {
        var top = h * L.base - h * L.amp * (Math.sin(x * L.f + L.ph) * 0.6 + Math.sin(x * L.f * 2.7 + L.ph * 2) * 0.4);
        top = Math.floor(top / 2) * 2; // 阶梯感
        g.fillRect(x, top, 1, h - top);
      }
    });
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
    var size = clamp(W / 16, 34, 92);
    g.save();
    g.translate(W * 0.47, H * 0.44);
    g.rotate(-0.12);
    g.font = '700 ' + size + 'px "Chalkboard SE", "Marker Felt", "Comic Sans MS", cursive';
    g.textAlign = 'center';
    g.lineJoin = 'round';
    g.lineWidth = size / 9;
    g.strokeStyle = 'rgba(29,21,48,.85)';
    g.strokeText('THIS MAC IS OURS', 0, 0);
    g.fillStyle = types[0] ? types[0].color : '#ff7a59';
    g.fillText('THIS MAC IS OURS', 0, 0);
    g.font = '400 ' + (size * 0.36) + 'px "Chalkboard SE", "Marker Felt", "Comic Sans MS", cursive';
    var sig = '— ' + types.map(function (t) { return t.name.toLowerCase(); }).join(', ') + ' & friends';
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
  function buildDock() {
    var box = $('#dockItems');
    box.innerHTML = '';
    types.forEach(function (t) {
      var item = document.createElement('div');
      item.className = 'dock-item';
      item.setAttribute('role', 'button');
      item.setAttribute('aria-label', 'Open another ' + t.name);
      var c = document.createElement('canvas');
      c.width = 92; c.height = 92;
      item.appendChild(c);
      var tip = document.createElement('span');
      tip.className = 'tip';
      tip.textContent = t.name + ' (open another)';
      item.appendChild(tip);
      var dot = document.createElement('span');
      dot.className = 'dot';
      item.appendChild(dot);
      t.drawThumb(c);
      item.addEventListener('click', function () {
        if (!world || world.over) return;
        var p = world.spawnPet(t, 80 + Math.random() * (W - 160), 0);
        item.classList.remove('pop'); void item.offsetWidth; item.classList.add('pop');
        if (p) note(t.name + ' is already running', 'Opened another one anyway. That one counts too.');
        else note('Too many pets', 'The desktop is full. Impressive.');
      });
      box.appendChild(item);
    });
    var sep = document.createElement('div');
    sep.className = 'dock-sep';
    box.appendChild(sep);
    var trash = document.createElement('div');
    trash.className = 'dock-item trash';
    trash.innerHTML = '<svg viewBox="0 0 32 32"><path d="M7 10h18l-2 18H9z" fill="#fff8ec" stroke="#1d1530" stroke-width="2.5" stroke-linejoin="round"/><path d="M5 10h22M12 10V6h8v4" fill="none" stroke="#1d1530" stroke-width="2.5" stroke-linecap="round"/></svg><span class="tip">Trash (they emptied it)</span>';
    trash.addEventListener('click', function () { note('Trash', 'Empty. Someone already rummaged through it.'); });
    box.appendChild(trash);
  }

  /* ---------- 输入 ---------- */
  function bindInput() {
    window.addEventListener('pointerdown', onDown, { capture: true, passive: false });
    window.addEventListener('pointermove', onMove, { passive: false });
    window.addEventListener('pointerup', onUp);
    window.addEventListener('pointercancel', onUp);
    document.addEventListener('dragstart', function (e) { e.preventDefault(); });
    document.addEventListener('contextmenu', function (e) { if (drag) e.preventDefault(); });

    $$('.titlebar .lights button').forEach(function (b) {
      b.addEventListener('click', function (e) {
        e.stopPropagation();
        var el = b.closest('[data-win]');
        var w = world.win(el.getAttribute('data-win'));
        if (!w) return;
        if (b.classList.contains('l-close')) {
          if (!world.closeWindow(w)) note('Nope', 'Bedtime.app cannot be closed. They live there.');
        } else {
          w.shake = 1;
          if (w.kind === 'normal') w.rot = clamp(w.rot + (Math.random() - 0.5) * 8, -10, 10);
        }
      });
    });

    $$('#menubar .mb-item[data-quip]').forEach(function (el) {
      el.addEventListener('click', function () { note(el.textContent, el.getAttribute('data-quip').replace(/^[^:]+:\s*/, '')); });
    });
    $('#menubar [data-help]').addEventListener('click', function () {
      var w = world.win('sticky') || world.win('readme');
      if (w) { world.openWindow(w); focusWin(w.id); }
    });
    $('#mbSound').textContent = sound ? 'snd on' : 'snd off';
    $('#mbSound').addEventListener('click', function () {
      sound = !sound;
      $('#mbSound').textContent = sound ? 'snd on' : 'snd off';
    });
    $('#restart').addEventListener('click', function () {
      $('#panic').hidden = true;
      world.reset();
      afterReset();
    });
  }

  function pt(e) { return { x: e.clientX, y: e.clientY, t: performance.now() }; }

  function onDown(e) {
    if (!world) return;
    if (e.button !== undefined && e.button > 0) return;
    ensureAudio();
    var p = pt(e);
    samples = [p];
    var target = e.target;

    // 先看是不是点中了宠物（宠物画在最上层的 canvas 上）
    if (!target.closest('#menubar') && !target.closest('.panic-box button')) {
      var pet = world.petAt(p.x, p.y);
      if (pet) {
        e.preventDefault();
        e.stopPropagation();
        world.grab(pet, p.x, p.y);
        drag = { kind: 'pet', pet: pet };
        document.body.classList.add('dragging-pet');
        capture(e);
        return;
      }
    }
    if (!$('#panic').hidden) return;
    if (target.closest('.lights') || target.closest('a') || target.closest('.dock-item') || target.closest('#menubar')) return;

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
        capture(e);
      }
      return;
    }

    // 空白桌面：框选，松手变成临时平台
    if (target === document.body || target.closest('#desktop') || target.tagName === 'CANVAS') {
      e.preventDefault();
      $$('.icon.selected').forEach(function (el) { el.classList.remove('selected'); });
      drag = { kind: 'marquee', x0: p.x, y0: p.y, x1: p.x, y1: p.y };
      var m = $('#marquee');
      m.hidden = false;
      setMarquee(drag);
      capture(e);
    }
  }

  function capture(e) {
    try { document.documentElement.setPointerCapture(e.pointerId); } catch (err) { /* 有的浏览器不让，无所谓 */ }
  }

  function onMove(e) {
    if (!world) return;
    var p = pt(e);
    if (!drag) {
      // 悬停在宠物上换成"抓"的手
      var over = !!world.petAt(p.x, p.y);
      document.body.classList.toggle('over-pet', over);
      return;
    }
    e.preventDefault();
    samples.push(p);
    if (samples.length > 8) samples.shift();
    var v = velocity();
    if (drag.kind === 'pet') {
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

  function onUp(e) {
    if (!drag) return;
    var v = velocity();
    if (drag.kind === 'pet') {
      world.release(drag.pet, v.x, v.y);
      document.body.classList.remove('dragging-pet');
    } else if (drag.kind === 'icon') {
      if (!drag.moved) {
        var now = performance.now();
        if (lastTap && lastTap.id === drag.ic.id && now - lastTap.t < 420) { openIcon(drag.ic, drag.el); lastTap = null; }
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

  function iconById(id) {
    for (var i = 0; i < world.icons.length; i++) if (world.icons[i].id === id) return world.icons[i];
    return null;
  }

  function openIcon(ic, el) {
    var open = el.getAttribute('data-open');
    if (open) {
      var w = world.win(open);
      if (w) { world.openWindow(w); focusWin(open); }
      return;
    }
    var href = el.getAttribute('data-href');
    if (href && href !== '#') { location.href = href; return; }
    note(ic.id, el.getAttribute('data-note') || 'Nothing here yet.');
  }

  /* ---------- 主循环 ---------- */
  // 正常靠 requestAnimationFrame 驱动；有的嵌入环境（被隐藏的面板、某些 WebView）不给 rAF，
  // 这时由 watchdog 用定时器补帧，至少画面不会停在未布局的状态
  var lastRaf = 0;
  function frame(ts) {
    requestAnimationFrame(frame);
    lastRaf = performance.now();
    tick(lastRaf);
  }
  function watchdog() {
    var now = performance.now();
    if (now - lastRaf > 250) tick(now);
  }

  function tick(ts) {
    if (document.hidden) { lastTs = 0; return; }
    var dt = lastTs ? (ts - lastTs) / 1000 : 1 / 60;
    lastTs = ts;
    dt = clamp(dt, 0, 1 / 30);
    world.step(dt);
    handleEvents();
    syncDom();
    drawPets();
  }

  function handleEvents() {
    var evs = world.events;
    for (var i = 0; i < evs.length; i++) {
      var e = evs[i];
      switch (e.type) {
        case 'ink': inkLine(e); break;
        case 'log': termLine('pet', e.text); break;
        case 'sfx': sfx(e.name); break;
        case 'screenShake':
          document.body.classList.remove('shake'); void document.body.offsetWidth;
          document.body.classList.add('shake');
          break;
        case 'iconKicked': {
          var el = iconEls[e.id];
          if (el) el.classList.add('kicked');
          if (!firstKickNoted) {
            firstKickNoted = true;
            note('Finder', e.id + ' was kicked. This will keep happening.');
          }
          break;
        }
        case 'tucked':
          if (!firstSleepNoted) {
            firstSleepNoted = true;
            note('Bedtime.app', 'One down. Now get everyone asleep at the same time.');
          }
          break;
        case 'clear':
          banner('ALL QUIET', 'round ' + e.round + ' cleared. (for now)');
          winEls.bed.classList.remove('happy'); void winEls.bed.offsetWidth;
          winEls.bed.classList.add('happy');
          break;
        case 'round':
          if (e.name) note('New arrival', e.name + ' moved in. Round ' + e.round + '.');
          break;
        case 'panic':
          $('#panicScore').textContent = 'rounds survived: ' + (e.round - 1) + '   ·   icons kicked: ' + world.kicks;
          setTimeout(function () { if (world.over) $('#panic').hidden = false; }, 500);
          break;
        case 'reset':
          firstKickNoted = false;
          firstSleepNoted = false;
          $$('.icon.kicked').forEach(function (el2) { el2.classList.remove('kicked'); });
          break;
      }
    }
    evs.length = 0;
  }

  function syncDom() {
    for (var i = 0; i < world.windows.length; i++) {
      var w = world.windows[i];
      var el = winEls[w.id];
      if (!el) continue;
      el.classList.toggle('closed', !w.open);
      if (!w.open) continue;
      var sx = 0, sy = 0;
      if (w.shake > 0) { sx = (Math.random() - 0.5) * 10 * w.shake; sy = (Math.random() - 0.5) * 6 * w.shake; }
      el.style.transform = 'translate3d(' + (w.x + sx).toFixed(1) + 'px,' + (w.y + sy).toFixed(1) + 'px,0) rotate(' + w.rot.toFixed(2) + 'deg)';
      if (w.kind === 'dock') { el.style.width = w.w + 'px'; el.style.height = w.h + 'px'; el.style.zIndex = 9999; }
    }
    for (var j = 0; j < world.icons.length; j++) {
      var ic = world.icons[j];
      var iel = iconEls[ic.id];
      if (!iel) continue;
      iel.style.transform = 'translate3d(' + (ic.x - ic.w / 2).toFixed(1) + 'px,' + (ic.y - ic.h).toFixed(1) + 'px,0) rotate(' + ic.rot.toFixed(1) + 'deg)';
    }
    // 菜单栏
    var asleep = world.asleepCount();
    setText('#mbZzz', 'zzz ' + asleep + '/' + world.pets.length);
    setText('#mbRound', 'round ' + world.round);
    setText('#bedCount', asleep + ' / ' + world.pets.length + ' asleep');
    var st = world.stability;
    $('#mbStab').style.width = st.toFixed(1) + '%';
    var stab = $('.stab');
    stab.classList.toggle('warn', st < 60 && st >= 30);
    stab.classList.toggle('bad', st < 30);
    document.body.classList.toggle('glitch-1', st < 60);
    document.body.classList.toggle('glitch-2', st < 30);
  }

  var textCache = {};
  function setText(sel, t) {
    if (textCache[sel] === t) return;
    textCache[sel] = t;
    $(sel).textContent = t;
  }

  /* ---------- 画宠物 ---------- */
  function drawPets() {
    var g = petCtx;
    g.setTransform(DPR, 0, 0, DPR, 0, 0);
    g.clearRect(0, 0, W, H);
    var S = world.S;

    // 选区平台（行军蚁虚线）
    world.ledges.forEach(function (l) {
      var a = l.life < 2 ? (Math.sin(l.life * 20) > 0 ? 0.35 : 0.9) : 0.9;
      g.globalAlpha = a;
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
      if (l.h > 18) g.fillText('selection (load-bearing)', l.x + 6, l.y + 14);
      g.globalAlpha = 1;
    });

    // 睡着的先画（在床里），拎着的最后画
    var order = world.pets.slice().sort(function (a, b) { return rank(a) - rank(b); });
    for (var i = 0; i < order.length; i++) {
      var p = order[i];
      g.imageSmoothingEnabled = !p.type.pixelated;
      p.type.draw(g, p.anim.name, p.anim.t, p.x, p.y, p.facing, S, p.rot);
      if (p.state === 'sleep' && !p.waking) drawBlanket(g, p);
    }
    for (var k = 0; k < order.length; k++) if (order[k].bubble) drawBubble(g, order[k]);
    if (DEBUG) drawDebug(g);
  }

  function rank(p) {
    if (p.state === 'sleep') return 0;
    if (p.state === 'dragged') return 3;
    if (p.state === 'air') return 2;
    return 1;
  }

  // 盖到胸口的小被子
  function drawBlanket(g, p) {
    var hw = p.type.body.w * world.S / 2, bh = p.type.body.h * world.S;
    var x = p.x - hw * 1.35, w = hw * 2.7, y = p.y - bh * 0.4, h = bh * 0.4 + 4;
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

  function drawBubble(g, p) {
    var b = p.bubble;
    var bh = p.type.body.h * world.S;
    g.font = '700 13px "Chalkboard SE", "Marker Felt", "Comic Sans MS", system-ui, sans-serif';
    var tw = g.measureText(b.text).width;
    var w = tw + 16, h = 24;
    var x = clamp(p.x - w / 2, 4, W - w - 4);
    var below = p.state === 'hang';
    var y = below ? p.y + 10 : p.y - bh - h - 16;
    if (y < MENU_H + 4) y = MENU_H + 4;
    g.globalAlpha = Math.min(1, b.t * 3);
    roundRect(g, x, y, w, h, 9);
    g.fillStyle = '#fff8ec';
    g.fill();
    g.lineWidth = 2.5;
    g.strokeStyle = '#1d1530';
    g.stroke();
    // 小尾巴
    var tx = clamp(p.x, x + 10, x + w - 10);
    g.beginPath();
    if (below) { g.moveTo(tx - 5, y + 1); g.lineTo(tx, y - 7); g.lineTo(tx + 5, y + 1); }
    else { g.moveTo(tx - 5, y + h - 1); g.lineTo(tx, y + h + 7); g.lineTo(tx + 5, y + h - 1); }
    g.fillStyle = '#fff8ec';
    g.fill();
    g.stroke();
    g.fillStyle = '#1d1530';
    g.textBaseline = 'middle';
    g.fillText(b.text, x + 8, y + h / 2 + 1);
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

  function drawDebug(g) {
    g.lineWidth = 1;
    world.surfs.forEach(function (s) {
      g.strokeStyle = '#00ff88';
      g.beginPath();
      g.moveTo(s.x1, s.y0 + (s.x1 - s.cx) * s.slope);
      g.lineTo(s.x2, s.y0 + (s.x2 - s.cx) * s.slope);
      g.stroke();
    });
    g.strokeStyle = '#00ffff';
    g.beginPath(); g.moveTo(0, MENU_H); g.lineTo(W, MENU_H); g.stroke();
    world.pets.forEach(function (p) {
      var hw = p.type.body.w * world.S / 2, bh = p.type.body.h * world.S;
      g.strokeStyle = '#ff00ff';
      g.strokeRect(p.x - hw, p.y - bh, hw * 2, bh);
      g.fillStyle = '#ffff00';
      g.fillRect(p.x - 2, p.y - 2, 4, 4);
      if (p.wall) {
        g.strokeStyle = '#ff4444';
        g.beginPath(); g.moveTo(p.wall.x, p.y - bh * 1.5); g.lineTo(p.wall.x, p.y + 10); g.stroke();
      }
      g.fillStyle = '#fff';
      g.font = '10px monospace';
      g.fillText(p.state + ' ' + (p.anim.name || '') + (p.task ? ' [' + p.task.kind + ']' : ''), p.x - hw, p.y + 12);
    });
  }

  /* ---------- 终端日志、通知、横幅 ---------- */
  function termLine(kind, text) {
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
    var who = null;
    for (var i = 0; i < types.length; i++) if (text.indexOf(types[i].name) === 0) who = types[i];
    if (who) {
      var name = text.match(/^\S+( #\d+)?/)[0];
      var w = document.createElement('span');
      w.className = 'who';
      w.style.color = who.color;
      w.textContent = name;
      d.appendChild(w);
      d.appendChild(document.createTextNode(text.slice(name.length)));
    } else {
      d.appendChild(document.createTextNode((kind === 'sys' ? '[sys] ' : '') + text));
    }
    box.appendChild(d);
    while (box.children.length > 30) box.removeChild(box.firstChild);
  }

  function note(title, body) {
    var box = $('#notes');
    var n = document.createElement('div');
    n.className = 'note';
    var b = document.createElement('b');
    b.textContent = title;
    n.appendChild(b);
    n.appendChild(document.createTextNode(body));
    box.appendChild(n);
    noteCount++;
    while (box.children.length > 3) box.removeChild(box.firstChild);
    setTimeout(function () { n.classList.add('out'); }, 3800);
    setTimeout(function () { if (n.parentNode) n.parentNode.removeChild(n); }, 4300);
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
    var t = String(d.getHours()).padStart(2, '0') + (d.getSeconds() % 2 ? ' ' : ':') + String(d.getMinutes()).padStart(2, '0');
    if (world && world.stability < 30 && Math.random() < 0.5) t = ['25:61', '??:??', 'nap:00', '00:00'][Math.floor(Math.random() * 4)];
    setText('#mbClock', t);
  }

  function glitchMenu() {
    if (!world) return;
    var chance = world.stability < 30 ? 0.7 : world.stability < 60 ? 0.35 : 0.08;
    if (Math.random() > chance) return;
    var items = $$('#menubar .mb-left .mb-item, #menubar .mb-app');
    var el = items[Math.floor(Math.random() * items.length)];
    if (!el || el.getAttribute('data-glitching')) return;
    var orig = el.textContent;
    var chars = orig.split('');
    var i = Math.floor(Math.random() * chars.length);
    chars[i] = '#@%*?!zZ'[Math.floor(Math.random() * 8)];
    el.setAttribute('data-glitching', '1');
    el.textContent = chars.join('');
    setTimeout(function () { el.textContent = orig; el.removeAttribute('data-glitching'); }, 160 + Math.random() * 300);
  }

  /* ---------- 小音效（WebAudio 合成，不加载任何文件） ---------- */
  function ensureAudio() {
    if (audio || !sound) return;
    var AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return;
    try { audio = new AC(); } catch (e) { audio = null; }
  }

  function tone(f0, f1, dur, type, vol, delay) {
    if (!audio || !sound) return;
    var t0 = audio.currentTime + (delay || 0);
    var o = audio.createOscillator();
    var g = audio.createGain();
    o.type = type || 'square';
    o.frequency.setValueAtTime(f0, t0);
    o.frequency.exponentialRampToValueAtTime(Math.max(20, f1), t0 + dur);
    g.gain.setValueAtTime(vol || 0.06, t0);
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
    o.connect(g); g.connect(audio.destination);
    o.start(t0); o.stop(t0 + dur + 0.02);
  }

  var lastSfx = {};
  function sfx(name) {
    if (!audio || !sound) return;
    var now = performance.now();
    if (lastSfx[name] && now - lastSfx[name] < 70) return;
    lastSfx[name] = now;
    switch (name) {
      case 'grab': tone(520, 900, 0.08, 'triangle', 0.05); break;
      case 'bonk': tone(320, 70, 0.18, 'square', 0.06); break;
      case 'thud': tone(140, 45, 0.2, 'sine', 0.12); break;
      case 'kick': tone(180, 700, 0.09, 'square', 0.04); tone(700, 300, 0.12, 'triangle', 0.04, 0.08); break;
      case 'plop': tone(600, 180, 0.22, 'sine', 0.1); break;
      case 'stomp': tone(110, 60, 0.12, 'square', 0.05); break;
      case 'spawn': tone(700, 1300, 0.14, 'triangle', 0.04); break;
      case 'ledge': tone(900, 1200, 0.06, 'sine', 0.05); break;
      case 'clear': [523, 659, 784, 1046].forEach(function (f, i) { tone(f, f, 0.16, 'triangle', 0.06, i * 0.1); }); break;
      case 'panic': tone(400, 40, 1.2, 'sawtooth', 0.06); break;
    }
  }

  boot();
})();
