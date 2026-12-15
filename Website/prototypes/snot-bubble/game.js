/*
 * 鼻涕泡宇宙（Snot Bubble Cosmos）
 *
 * 宠物在 Dock 上睡着，鼻涕泡越吹越大，把它们吊着带上天。
 * 玩家的光标是尖的：箭头尖碰到泡泡就会"啪"。光标划过带起的风是软的，
 * 点一下是"噗"地吹一口气。用风把泡泡赶去撞羊（数羊 = 泡泡变大），
 * 躲开流星、巨型光标、闹钟，别让泡泡太大撑破，也别被下面升起的晨光追上。
 *
 * 宠物全部来自 ../../pets/pets.json，这里不写死任何物种。
 */
(function () {
  'use strict';

  var PetKit = window.PetKit;
  var canvas = document.getElementById('sky');
  var ctx = canvas.getContext('2d');
  function $(id) { return document.getElementById(id); }
  var ui = {
    title: $('title'), morning: $('morning'), hud: $('hud'), tips: $('tips'),
    alt: $('alt'), band: $('band'), sheep: $('sheep'), result: $('result'), mute: $('mute')
  };

  // ------------------------------------------------------------ 参数
  var PETS_INDEX = '../../pets/pets.json';
  var MAX_FLYERS = 6;          // 宠物再多，一次最多带 6 只上天（每局随机挑）
  var STEP = 1 / 120;          // 物理子步
  var G = 620;                 // 宠物重力
  var LIFT = 800;              // 参考半径时泡泡的浮力
  var R_REF = 60;              // 参考半径
  var R_START = 66, R_MAX = 104, R_POPSMALL = 22;
  var SHEEP_GROW = 9;
  var M_B = 0.5, M_P = 1;      // 泡泡、宠物的"质量"
  var DAMP = 0.992;            // 空气阻力（每子步）
  var PX_PER_M = 10;
  var FONT = 'ui-rounded, "SF Pro Rounded", "Hiragino Maru Gothic ProN", "Arial Rounded MT Bold", system-ui, -apple-system, sans-serif';

  var BANDS = [
    { m: 0, name: 'The Dock', top: [22, 16, 58], bot: [52, 30, 92] },
    { m: 60, name: 'Fluff Clouds', top: [30, 26, 92], bot: [78, 56, 140] },
    { m: 220, name: 'Sheep Meadow', top: [40, 22, 100], bot: [104, 58, 150] },
    { m: 480, name: 'Menu Bar of Heaven', top: [58, 16, 90], bot: [132, 50, 128] },
    { m: 850, name: 'Moonside', top: [8, 28, 70], bot: [24, 74, 116] },
    { m: 1400, name: 'Deep REM', top: [8, 6, 30], bot: [50, 14, 80] },
    { m: 2400, name: 'Beyond Snooze', top: [2, 2, 10], bot: [18, 4, 40] }
  ];

  // ------------------------------------------------------------ 小工具
  function rand(a, b) { return a + Math.random() * (b - a); }
  function pick(arr) { return arr[(Math.random() * arr.length) | 0]; }
  function clamp(v, a, b) { return v < a ? a : (v > b ? b : v); }
  function lerp(a, b, t) { return a + (b - a) * t; }
  function smooth(t) { t = clamp(t, 0, 1); return t * t * (3 - 2 * t); }
  function hash(n) { var x = Math.sin(n * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x); }
  function easeOutBack(t) { var c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * Math.pow(t - 1, 3) + c1 * Math.pow(t - 1, 2); }
  function hashStr(s) { var h = 7; for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0; return Math.abs(h); }
  function mixRGB(a, b, t) { return [lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t)]; }
  function rgb(c, a) { return 'rgba(' + (c[0] | 0) + ',' + (c[1] | 0) + ',' + (c[2] | 0) + ',' + (a == null ? 1 : a) + ')'; }
  function shuffle(a) { for (var i = a.length - 1; i > 0; i--) { var j = (Math.random() * (i + 1)) | 0; var t = a[i]; a[i] = a[j]; a[j] = t; } return a; }
  function dist(ax, ay, bx, by) { var dx = ax - bx, dy = ay - by; return Math.sqrt(dx * dx + dy * dy); }

  function roundRect(c, x, y, w, h, r) {
    r = Math.min(r, w / 2, h / 2);
    c.beginPath();
    c.moveTo(x + r, y);
    c.arcTo(x + w, y, x + w, y + h, r);
    c.arcTo(x + w, y + h, x, y + h, r);
    c.arcTo(x, y + h, x, y, r);
    c.arcTo(x, y, x + w, y, r);
    c.closePath();
  }

  // 宠物的主色相：优先用精灵图采样，没有就按 id 哈希
  function hueOf(pet) {
    if (pet._hue != null) return pet._hue;
    if (pet.tint) {
      var r = pet.tint.r / 255, g = pet.tint.g / 255, b = pet.tint.b / 255;
      var mx = Math.max(r, g, b), mn = Math.min(r, g, b), d = mx - mn, h = 0;
      if (d > 0.0001) {
        if (mx === r) h = ((g - b) / d) % 6;
        else if (mx === g) h = (b - r) / d + 2;
        else h = (r - g) / d + 4;
        h = (h * 60 + 360) % 360;
      }
      pet._hue = h;
      return h;
    }
    return hashStr(pet.id) % 360;
  }

  // ------------------------------------------------------------ 声音（全部现场合成）
  var AC = null, master = null, noiseBuf = null, muted = false;
  function audio() {
    if (AC) return AC;
    try {
      var C = window.AudioContext || window.webkitAudioContext;
      if (!C) return null;
      AC = new C();
      master = AC.createGain();
      master.gain.value = 0.45;
      master.connect(AC.destination);
      noiseBuf = AC.createBuffer(1, AC.sampleRate * 0.6, AC.sampleRate);
      var d = noiseBuf.getChannelData(0);
      for (var i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    } catch (e) { AC = null; }
    return AC;
  }
  function tone(f0, f1, dur, type, vol, delay) {
    if (muted || !AC) return;
    try {
      var t = AC.currentTime + (delay || 0);
      var o = AC.createOscillator(), g = AC.createGain();
      o.type = type || 'sine';
      o.frequency.setValueAtTime(f0, t);
      o.frequency.exponentialRampToValueAtTime(Math.max(20, f1), t + dur);
      g.gain.setValueAtTime(0.0001, t);
      g.gain.exponentialRampToValueAtTime(vol, t + 0.01);
      g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
      o.connect(g); g.connect(master);
      o.start(t); o.stop(t + dur + 0.02);
    } catch (e) { /* 忽略 */ }
  }
  function hiss(dur, vol, freq, q) {
    if (muted || !AC || !noiseBuf) return;
    try {
      var t = AC.currentTime;
      var s = AC.createBufferSource(), f = AC.createBiquadFilter(), g = AC.createGain();
      s.buffer = noiseBuf;
      f.type = 'bandpass'; f.frequency.value = freq; f.Q.value = q || 1;
      g.gain.setValueAtTime(vol, t);
      g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
      s.connect(f); f.connect(g); g.connect(master);
      s.start(t); s.stop(t + dur + 0.02);
    } catch (e) { /* 忽略 */ }
  }
  var sfx = {
    pop: function () { tone(1100, 160, 0.13, 'sine', 0.5); hiss(0.09, 0.35, 2800, 0.8); },
    boing: function () { tone(160, 520, 0.28, 'sine', 0.3); tone(170, 540, 0.28, 'triangle', 0.1, 0.02); },
    baa: function () {
      if (muted || !AC) return;
      try {
        var t = AC.currentTime, o = AC.createOscillator(), l = AC.createOscillator(), lg = AC.createGain();
        var f = AC.createBiquadFilter(), g = AC.createGain();
        o.type = 'sawtooth'; o.frequency.value = rand(380, 470);
        l.frequency.value = 24; lg.gain.value = 22;
        l.connect(lg); lg.connect(o.frequency);
        f.type = 'lowpass'; f.frequency.value = 1500;
        g.gain.setValueAtTime(0.0001, t);
        g.gain.exponentialRampToValueAtTime(0.14, t + 0.04);
        g.gain.exponentialRampToValueAtTime(0.0001, t + 0.42);
        o.connect(f); f.connect(g); g.connect(master);
        o.start(t); l.start(t); o.stop(t + 0.45); l.stop(t + 0.45);
      } catch (e) { /* 忽略 */ }
    },
    puff: function () { hiss(0.32, 0.22, 700, 0.6); },
    ring: function () { for (var i = 0; i < 6; i++) tone(1500, 1450, 0.06, 'square', 0.05, i * 0.09); },
    blow: function () { tone(220, 330, 1.2, 'sine', 0.06); hiss(1.0, 0.05, 500, 0.5); },
    poke: function () { tone(500, 700, 0.08, 'triangle', 0.15); },
    morning: function () { [523, 659, 784, 1046].forEach(function (f, i) { tone(f, f, 0.5, 'sine', 0.08, i * 0.14); }); }
  };

  // ------------------------------------------------------------ 画布
  var W = 0, H = 0, DPR = 1, S = 1;
  function resize() {
    DPR = Math.min(window.devicePixelRatio || 1, 2.5);
    W = Math.max(1, window.innerWidth);
    H = Math.max(1, window.innerHeight);
    canvas.width = Math.round(W * DPR);
    canvas.height = Math.round(H * DPR);
    ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    S = clamp(Math.min(W, H) / 820, 0.6, 1.15);
    for (var i = 0; i < flyers.length; i++) flyers[i].zoom = petZoom(flyers[i].pet);
    if (mode === 'nap' || mode === 'loading' || mode === 'error') {
      camGround = -H * 0.74;
      cam.y = camGround;
      layoutNap(false);
    } else {
      camGround = -H * 0.74;
    }
  }

  // 每个 pet 点对应多少 CSS 像素；让一个源像素落在 0.5 的整数倍个设备像素上，像素图不糊
  function petZoom(pet) {
    var want = clamp(Math.min(W, H) / 600, 0.7, 1.5);
    var q = Math.max(0.5, Math.round(want * DPR / pet.scale * 2) / 2);
    return q * pet.scale / DPR;
  }

  // ------------------------------------------------------------ 世界状态
  var pets = [];
  var flyers = [];
  var hazards = [], sheep = [], parts = [];
  var cam = { y: 0, shake: 0 };
  var camGround = 0;
  var mode = 'loading';         // loading | nap | play | morning | error
  var time = 0, modeT = 0;
  var run = null;
  var banner = { title: '', sub: '', t: 99 };
  var best = 0;
  try { best = Number(localStorage.getItem('maclings.snot.best')) || 0; } catch (e) { best = 0; }

  var pointer = { x: -9999, y: -9999, vx: 0, vy: 0, present: false, type: 'mouse', down: false, lastT: 0, warn: 0 };

  // 静态装饰：星星、云的贴图
  var stars = [];
  for (var si = 0; si < 240; si++) {
    stars.push({ x: Math.random(), y: Math.random(), s: rand(0.5, 1.9), p: rand(0.04, 0.4), tw: rand(0, 6.28), sp: rand(0.8, 2.6) });
  }
  var cloudSprites = [];
  function makeCloudSprite(seed) {
    var c = document.createElement('canvas');
    c.width = 360; c.height = 170;
    var g = c.getContext('2d');
    var n = 6 + (seed % 4);
    for (var i = 0; i < n; i++) {
      var t = i / (n - 1);
      var x = 50 + t * 260 + (hash(seed * 9 + i) - 0.5) * 40;
      var y = 105 - Math.sin(t * Math.PI) * 40 + (hash(seed * 3 + i) - 0.5) * 20;
      var r = 34 + Math.sin(t * Math.PI) * 30 + hash(seed + i * 5) * 16;
      var gr = g.createRadialGradient(x, y, 0, x, y, r);
      gr.addColorStop(0, 'rgba(255,255,255,0.9)');
      gr.addColorStop(0.6, 'rgba(255,255,255,0.55)');
      gr.addColorStop(1, 'rgba(255,255,255,0)');
      g.fillStyle = gr;
      g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill();
    }
    return c;
  }
  for (var ci = 0; ci < 4; ci++) cloudSprites.push(makeCloudSprite(ci + 1));

  // ------------------------------------------------------------ 宠物飞行体
  function makeFlyer(pet) {
    var f = {
      pet: pet,
      sp: new PetKit.Sprite(pet),
      zoom: petZoom(pet),
      x0: W / 2,
      b: { x: 0, y: 0, px: 0, py: 0 },   // 泡泡中心
      p: { x: 0, y: 0, px: 0, py: 0 },   // 鼻子（吊点）
      vx: 0, vy: 0,                       // 掉落时用
      r: 0, rBase: R_START,
      state: 'nap', t: 0,
      face: 1,
      wob: 0, wobV: 0, wobAng: 0,
      phase: rand(0, 6.28),
      zT: rand(0.3, 1.6),
      snapT: 0,
      strainSaid: false,
      busy: false
    };
    var per = pet.personality || {};
    f.leak = 0.95 / Math.max(0.3, per.sleepiness || 1);
    f.windK = 0.8 + 0.22 * (per.playfulness || 1);
    f.sp.play('sleep');
    return f;
  }
  function anchorH(f) { return f.pet.body.h * 1.02 * f.zoom; }  // 吊点在头顶，泡泡不压住脑袋
  function footX(f) { return f.p.x; }
  function footY(f) { return f.p.y + anchorH(f); }

  function dockWidth(n) {
    return clamp(n * 170 * S + 140 * S, 380 * S, W * 0.94);
  }

  // 把宠物排到 Dock 上睡觉；reroll 时宠物多于 MAX_FLYERS 就重新抽签
  function layoutNap(reroll) {
    if (!pets.length) return;
    if (reroll || !flyers.length) {
      var chosen = shuffle(pets.slice()).slice(0, MAX_FLYERS);
      flyers = chosen.map(makeFlyer);
    }
    var n = flyers.length, dw = dockWidth(n);
    var gap = Math.min(170 * S, (dw - 90 * S) / n);
    for (var i = 0; i < n; i++) {
      var f = flyers[i];
      f.zoom = petZoom(f.pet);
      f.x0 = W / 2 + (i - (n - 1) / 2) * gap;
      f.face = f.x0 < W / 2 ? 1 : -1;
      f.state = 'nap'; f.t = 0; f.r = 0;
      f.rBase = (R_START + rand(-3, 3)) * S;
      f.p.x = f.p.px = f.x0;
      f.p.y = f.p.py = -anchorH(f);
      f.b.x = f.b.px = f.x0; f.b.y = f.b.py = f.p.y;
      f.wob = 0; f.wobV = 0; f.snapT = 0; f.busy = false; f.strainSaid = false;
      f.sp.play('sleep', { restart: true });
      f.sp.t = rand(0, 3);
    }
  }

  function newRun() {
    return {
      t: 0, peak: 0, sheepN: 0, boings: 0, bandIdx: 0,
      dawnY: 420, nextHaz: cam.y - 620, nextSheep: cam.y - 160,
      timeHaz: 5, timeSheep: 3.5, endT: 0, tipsT: 0, liftT: 0
    };
  }

  function startRun() {
    audio();
    if (AC && AC.state === 'suspended') { try { AC.resume(); } catch (e) { /* 忽略 */ } }
    hazards = []; sheep = []; parts = [];
    cam.y = camGround;
    run = newRun();
    for (var i = 0; i < flyers.length; i++) {
      var f = flyers[i];
      f.state = 'inflate'; f.t = -i * 0.18; f.r = 0;
      f.sp.play('sleep');
      f.busy = false;
    }
    setMode('play');
    sfx.blow();
  }

  function restart() {
    layoutNap(true);
    startRun();
  }

  function setMode(m) {
    mode = m; modeT = 0;
    ui.title.classList.toggle('show', m === 'nap' || m === 'error' || m === 'loading');
    ui.morning.classList.toggle('show', m === 'morning');
    ui.hud.classList.toggle('show', m === 'play');
    ui.tips.classList.toggle('show', m === 'play');
  }

  // ------------------------------------------------------------ 风与吹气
  function windAt(x, y) {
    var out = { x: 0, y: 0 };
    if (!pointer.present && !pointer.down) return out;
    var dx = x - pointer.x, dy = y - (pointer.y + cam.y);
    var d = Math.sqrt(dx * dx + dy * dy), R = 210 * S;
    if (d > R) return out;
    var k = 1 - d / R; k *= k;
    out.x = pointer.vx * k * 3.6;
    out.y = pointer.vy * k * 3.6;
    if (pointer.down && d > 1) {      // 按住：持续往外吹
      out.x += dx / d * 1300 * k;
      out.y += dy / d * 1300 * k;
    }
    return out;
  }

  function kick(o, vx, vy) { o.px -= vx * STEP; o.py -= vy * STEP; }

  function puff(sx, sy) {
    var wx = sx, wy = sy + cam.y, R = 270 * S, P = 450;
    for (var i = 0; i < flyers.length; i++) {
      var f = flyers[i];
      if (f.state === 'float') {
        var d = dist(f.b.x, f.b.y, wx, wy);
        if (d < R + f.r && d > 1) {
          var k = 1 - Math.max(0, d - f.r) / R;
          kick(f.b, (f.b.x - wx) / d * P * k, (f.b.y - wy) / d * P * k);
          f.wobV += 3 * k; f.wobAng = Math.atan2(f.b.y - wy, f.b.x - wx);
        }
      } else if (f.state === 'fall') {
        var d2 = dist(f.p.x, f.p.y, wx, wy);
        if (d2 < R && d2 > 1) { var k2 = 1 - d2 / R; f.vx += (f.p.x - wx) / d2 * P * k2; f.vy += (f.p.y - wy) / d2 * P * k2; }
      }
    }
    var things = hazards.concat(sheep);
    for (var j = 0; j < things.length; j++) {
      var h = things[j];
      var d3 = dist(h.x, h.y, wx, wy);
      if (d3 < R && d3 > 1) {
        var k3 = 1 - d3 / R;
        h.wx += (h.x - wx) / d3 * 620 * k3;
        h.wy += (h.y - wy) / d3 * 620 * k3;
        h.vr = (h.vr || 0) + rand(-4, 4) * k3;
      }
    }
    parts.push({ kind: 'ring', x: wx, y: wy, life: 0, max: 0.45, size: R * 0.85 });
    for (var w = 0; w < 7; w++) {
      var a = rand(0, Math.PI * 2);
      parts.push({ kind: 'wisp', x: wx + Math.cos(a) * 12, y: wy + Math.sin(a) * 12, vx: Math.cos(a) * rand(160, 300), vy: Math.sin(a) * rand(160, 300), life: 0, max: rand(0.4, 0.7), size: rand(8, 16), a: a });
    }
    sfx.puff();
  }

  // ------------------------------------------------------------ 啪
  var POP_WORDS = ['POP!', 'pop.', 'SPLRT', 'pff!', 'BLIP'];
  function pop(f, why) {
    if (f.state !== 'float' && f.state !== 'inflate') return;
    var vx = (f.p.x - f.p.px) / STEP, vy = (f.p.y - f.p.py) / STEP;
    if (f.state === 'inflate') { vx = 0; vy = 0; }
    f.state = 'fall'; f.t = 0; f.snapT = 0.9;
    f.vx = vx * 0.5 + rand(-50, 50);
    f.vy = Math.min(vy, 0) * 0.4 - 220;
    f.sp.play('fall');
    var n = 26;
    for (var i = 0; i < n; i++) {
      var a = (i / n) * Math.PI * 2 + rand(-0.1, 0.1);
      parts.push({
        kind: 'drop', x: f.b.x + Math.cos(a) * f.r, y: f.b.y + Math.sin(a) * f.r,
        vx: Math.cos(a) * rand(120, 320), vy: Math.sin(a) * rand(120, 320) - 60,
        life: 0, max: rand(0.5, 0.9), size: rand(2, 4.5) * S, g: 700
      });
    }
    parts.push({ kind: 'ring', x: f.b.x, y: f.b.y, life: 0, max: 0.3, size: f.r * 1.5, pop: true });
    parts.push({ kind: 'text', x: f.b.x, y: f.b.y - 6, vx: 0, vy: -50, life: 0, max: 1.1, size: 40 * S, text: pick(POP_WORDS), color: '#ffffff', bold: true });
    if (why) parts.push({ kind: 'text', x: f.b.x, y: f.b.y + 34 * S, vx: 0, vy: -20, life: 0, max: 1.6, size: 15 * S, text: why, color: '#ffd1e0' });
    cam.shake = Math.max(cam.shake, 9);
    sfx.pop();
  }

  // ------------------------------------------------------------ 刺和羊
  function spawnHazard(y, fromSide) {
    if (hazards.length > 16) return;
    var alt = run ? run.peak : 0;
    var kinds = ['star', 'star'];
    if (alt > 25) kinds.push('cursor');
    if (alt > 110) kinds.push('clock');
    if (alt > 300) kinds.push('cursor', 'star');
    if (alt > 700) kinds.push('clock', 'cursor');
    var k = fromSide ? 'star' : pick(kinds);
    var h = { kind: k, x: rand(50, W - 50), y: y, vx: 0, vy: 0, wx: 0, wy: 0, rot: 0, vr: 0, t: rand(0, 3), size: 1, ringing: false };
    if (k === 'star') {
      h.size = rand(13, 22) * S;
      h.vx = rand(-40, 40); h.vy = rand(25, 60); h.vr = rand(-2.5, 2.5);
      if (fromSide) {
        var left = Math.random() < 0.5;
        h.x = left ? -30 : W + 30;
        h.vx = (left ? 1 : -1) * rand(140, 220) * Math.max(S, 0.8);
        h.vy = rand(70, 120); h.size = rand(11, 16) * S; h.shooting = true;
      }
    } else if (k === 'cursor') {
      h.size = rand(2.6, 3.6) * S;
      h.vx = rand(-55, 55); h.vy = rand(-8, 18); h.rot = rand(-0.6, 0.4);
    } else {
      h.size = 22 * S;
      h.vx = rand(-18, 18); h.vy = rand(0, 12);
      h.period = rand(3.8, 4.8);
    }
    hazards.push(h);
  }

  function hazardCircles(h) {
    if (h.kind === 'star') return [{ x: h.x, y: h.y, r: h.size * 0.7 }];
    if (h.kind === 'cursor') {
      var c = Math.cos(h.rot), s = Math.sin(h.rot), bx = 4.5 * h.size, by = 10 * h.size;
      return [
        { x: h.x, y: h.y, r: 4 },
        { x: h.x + bx * c - by * s, y: h.y + bx * s + by * c, r: 4.4 * h.size }
      ];
    }
    return [{ x: h.x, y: h.y, r: h.size * 1.15 }];
  }
  function ringRadius(h) { return h.size * 4.8; }

  function spawnSheep(y) {
    if (sheep.length > 8) return;
    sheep.push({
      x: rand(60, W - 60), y: y, vx: rand(-22, 22), vy: rand(-4, 14), wx: 0, wy: 0,
      size: rand(19, 24) * S, t: rand(0, 6), dir: Math.random() < 0.5 ? -1 : 1, counted: false, ct: 0
    });
  }

  // ------------------------------------------------------------ 输入
  function toCanvas(e) {
    var r = canvas.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }
  canvas.addEventListener('pointermove', function (e) {
    var p = toCanvas(e), now = performance.now();
    var dt = Math.max(0.004, (now - (pointer.lastT || now)) / 1000);
    if (pointer.present && dt < 0.2) {
      var ivx = (p.x - pointer.x) / dt, ivy = (p.y - pointer.y) / dt;
      var sp = Math.sqrt(ivx * ivx + ivy * ivy);
      if (sp > 1800) { ivx *= 1800 / sp; ivy *= 1800 / sp; }
      pointer.vx = lerp(pointer.vx, ivx, 0.5);
      pointer.vy = lerp(pointer.vy, ivy, 0.5);
    }
    pointer.x = p.x; pointer.y = p.y; pointer.lastT = now;
    pointer.present = true; pointer.type = e.pointerType || 'mouse';
  });
  canvas.addEventListener('pointerleave', function (e) {
    if (e.pointerType === 'mouse') pointer.present = false;
  });
  canvas.addEventListener('pointerdown', function (e) {
    var p = toCanvas(e);
    pointer.x = p.x; pointer.y = p.y; pointer.lastT = performance.now();
    pointer.vx = 0; pointer.vy = 0;
    pointer.type = e.pointerType || 'mouse';
    pointer.present = true; pointer.down = true;
    try { canvas.setPointerCapture(e.pointerId); } catch (err) { /* 忽略 */ }
    audio();
    if (AC && AC.state === 'suspended') { try { AC.resume(); } catch (err2) { /* 忽略 */ } }
    if (mode === 'nap') {
      var hit = sleeperAt(p.x, p.y);
      if (hit) pokeSleeper(hit); else startRun();
    } else if (mode === 'play') {
      puff(p.x, p.y);
    } else if (mode === 'morning' && modeT > 0.9) {
      restart();
    }
  });
  function endPress(e) {
    pointer.down = false;
    if (e.pointerType && e.pointerType !== 'mouse') pointer.present = false;
  }
  canvas.addEventListener('pointerup', endPress);
  canvas.addEventListener('pointercancel', endPress);

  window.addEventListener('keydown', function (e) {
    var tag = e.target && e.target.tagName;
    if (tag === 'A' || tag === 'BUTTON') return;
    if (e.key === ' ' || e.key === 'Enter') {
      e.preventDefault();
      audio();
      if (mode === 'nap') startRun();
      else if (mode === 'play') puff(pointer.present ? pointer.x : W / 2, pointer.present ? pointer.y : H * 0.85);
      else if (mode === 'morning' && modeT > 0.9) restart();
    } else if (e.key === 'm' || e.key === 'M') {
      toggleMute();
    }
  });
  function toggleMute() {
    muted = !muted;
    ui.mute.textContent = muted ? 'sound: off' : 'sound: on';
    ui.mute.setAttribute('aria-pressed', muted ? 'true' : 'false');
  }
  ui.mute.addEventListener('click', function () { audio(); toggleMute(); });

  // 标题画面里戳一只睡着的：它会醒一下做个自己会的动作
  function sleeperAt(x, y) {
    for (var i = 0; i < flyers.length; i++) {
      var f = flyers[i];
      var fx = footX(f), fy = footY(f) - cam.y;
      var bw = f.pet.body.w * f.zoom, bh = f.pet.body.h * f.zoom;
      if (x > fx - bw * 0.75 && x < fx + bw * 0.75 && y > fy - bh * 1.25 && y < fy + 8) return f;
    }
    return null;
  }
  function pokeSleeper(f) {
    if (f.busy) return;
    var g = f.pet.gestures();
    var name = g.length ? pick(g) : 'cheer';
    f.busy = true;
    sfx.poke();
    parts.push({ kind: 'text', x: footX(f), y: footY(f) - f.pet.body.h * f.zoom * 1.4, vx: 0, vy: -30, life: 0, max: 1.2, size: 14 * S, text: pick(['?!', 'mm?', 'huh', '...!']), color: '#fff' });
    f.sp.play(name, {
      restart: true,
      onEnd: function () { f.busy = false; if (f.state === 'nap') f.sp.play('sleep', { restart: true }); }
    });
    // 保底：没有整段动作可用、或图片加载失败时，过一会儿自己睡回去
    setTimeout(function () {
      if (f.busy && f.sp.role === name) { f.busy = false; if (f.state === 'nap') f.sp.play('sleep', { restart: true }); }
    }, f.sp.isLoop() ? 1600 : 6000);
  }

  // ------------------------------------------------------------ 更新
  function update(dt) {
    pointer.vx *= Math.exp(-9 * dt);
    pointer.vy *= Math.exp(-9 * dt);
    cam.shake *= Math.exp(-8 * dt);
    if (run) run.t += dt;

    for (var i = 0; i < flyers.length; i++) updateFlyer(flyers[i], dt);

    if (mode === 'play') {
      physics(dt);
      updateThings(dt);
      updateCamera(dt);
      updateDawn(dt);
      spawnStuff(dt);
      progress();
      run.tipsT += dt;
      if (run.tipsT > 8) ui.tips.classList.remove('show');
      var alive = 0;
      for (var j = 0; j < flyers.length; j++) if (flyers[j].state !== 'gone') alive++;
      if (alive === 0) {
        run.endT += dt;
        if (run.endT > 0.7) goMorning();
      }
    } else if (mode === 'morning') {
      run.dawnY = lerp(run.dawnY, cam.y + H * 0.42, 1 - Math.exp(-1.2 * dt));
      updateThings(dt);
    } else {
      // 标题画面：偶尔有一只羊路过
      if (sheep.length < 2 && Math.random() < dt * 0.25) {
        spawnSheep(cam.y + rand(H * 0.2, H * 0.45));
        var s = sheep[sheep.length - 1];
        s.x = s.dir > 0 ? -40 : W + 40; s.vx = s.dir * rand(30, 50); s.vy = 0;
      }
      updateThings(dt);
    }

    updateParticles(dt);
    banner.t += dt;
    updateHUD();
  }

  function updateFlyer(f, dt) {
    f.sp.update(dt);
    f.t += dt;
    f.wobV += (-f.wob * 140 - f.wobV * 5) * dt;
    f.wob += f.wobV * dt;
    f.wob = clamp(f.wob, -0.35, 0.35);
    if (f.snapT > 0) f.snapT -= dt;

    // 冒 z
    if (f.state === 'nap' || f.state === 'float' || f.state === 'inflate') {
      f.zT -= dt;
      if (f.zT <= 0) {
        f.zT = rand(1.0, 1.9) * (f.state === 'nap' ? 1 : 1.4);
        var zx = footX(f) + f.face * f.pet.body.w * f.zoom * 0.35, zy = footY(f) - f.pet.body.h * f.zoom * 0.9;
        parts.push({ kind: 'z', x: zx, y: zy, vx: f.face * rand(12, 28), vy: rand(-36, -24), life: 0, max: 2.2, size: rand(10, 15) * S, hue: hueOf(f.pet) });
      }
    }

    if (f.state === 'inflate') {
      var k = clamp(f.t / 1.4, 0, 1);
      f.r = f.t > 0 ? f.rBase * easeOutBack(k) : 0;
      var strand = 16 * S * k;
      f.p.x = f.p.px = f.x0; f.p.y = f.p.py = -anchorH(f);
      f.b.x = f.b.px = f.x0 + Math.sin(time * 3 + f.phase) * 2;
      f.b.y = f.b.py = f.p.y - f.r - strand;
      if (f.t >= 1.4) { f.state = 'float'; f.t = 0; f.wobV += 2; }
    } else if (f.state === 'float') {
      f.r -= f.leak * S * dt;
      var vx = (f.p.x - f.p.px) / STEP;
      if (vx > 45) f.face = 1; else if (vx < -45) f.face = -1;
      if (f.r > (R_MAX - 9) * S) {
        f.wobV += rand(-1, 1) * 30 * dt * 10;
        if (!f.strainSaid) {
          f.strainSaid = true;
          parts.push({ kind: 'text', x: f.b.x, y: f.b.y - f.r - 10, vx: 0, vy: -24, life: 0, max: 1.4, size: 14 * S, text: 'too much snot!', color: '#ffc2d6' });
        }
      } else if (f.r < (R_MAX - 16) * S) {
        f.strainSaid = false;
      }
      if (f.r > R_MAX * S) pop(f, 'overinflated');
      else if (f.r < R_POPSMALL * S) pop(f, 'ran out of snot');
    } else if (f.state === 'fall') {
      if (footY(f) - cam.y > H + 160) { f.state = 'gone'; }
    }
  }

  function integrate(o, ax, ay, h) {
    var vx = (o.x - o.px) * DAMP, vy = (o.y - o.py) * DAMP;
    o.px = o.x; o.py = o.y;
    o.x += vx + ax * h * h;
    o.y += vy + ay * h * h;
  }

  var physAcc = 0;
  function physics(dt) {
    physAcc += dt;
    var n = 0;
    while (physAcc >= STEP && n < 8) {
      physAcc -= STEP; n++;
      for (var i = 0; i < flyers.length; i++) {
        var f = flyers[i];
        if (f.state !== 'float') continue;
        var lift = LIFT * Math.pow(Math.max(0, f.r) / (R_REF * S), 1.5);
        var w = windAt(f.b.x, f.b.y);
        integrate(f.b, w.x * f.windK, -lift / M_B + w.y * f.windK, STEP);
        var wp = windAt(f.p.x, f.p.y);
        integrate(f.p, wp.x * 0.25, G + wp.y * 0.25, STEP);
        // 鼻涕丝：只拉不推
        var L = f.r + 16 * S;
        var dx = f.p.x - f.b.x, dy = f.p.y - f.b.y, d = Math.sqrt(dx * dx + dy * dy);
        if (d > L && d > 0.0001) {
          var wb = 1 / M_B, wpp = 1 / M_P, diff = (d - L) / d / (wb + wpp);
          f.b.x += dx * diff * wb; f.b.y += dy * diff * wb;
          f.p.x -= dx * diff * wpp; f.p.y -= dy * diff * wpp;
        }
        // 左右边界
        if (f.b.x < f.r) { f.b.x = f.r; f.wobV += 0.4; }
        if (f.b.x > W - f.r) { f.b.x = W - f.r; f.wobV += 0.4; }
        var hw = f.pet.body.w * f.zoom * 0.5;
        if (f.p.x < hw) f.p.x = hw;
        if (f.p.x > W - hw) f.p.x = W - hw;
        // 沉回 Dock 上
        var fy = footY(f);
        if (fy > 0) { f.p.y -= fy; f.p.py = f.p.y; }
      }
      // 泡泡之间软软地弹开
      for (var a = 0; a < flyers.length; a++) {
        var A = flyers[a];
        if (A.state !== 'float') continue;
        for (var b = a + 1; b < flyers.length; b++) {
          var B = flyers[b];
          if (B.state !== 'float') continue;
          var ddx = B.b.x - A.b.x, ddy = B.b.y - A.b.y, dd = Math.sqrt(ddx * ddx + ddy * ddy), min = A.r + B.r;
          if (dd < min && dd > 0.001) {
            var push = (min - dd) / dd * 0.5;
            A.b.x -= ddx * push; A.b.y -= ddy * push;
            B.b.x += ddx * push; B.b.y += ddy * push;
            var hit = Math.min(1, (min - dd) / 10);
            A.wobV += 0.6 * hit; B.wobV += 0.6 * hit;
            A.wobAng = B.wobAng = Math.atan2(ddy, ddx);
          }
          // 两只宠物的身体也别重叠
          var px = B.p.x - A.p.x, py = B.p.y - A.p.y, pd = Math.sqrt(px * px + py * py);
          var pm = (A.pet.body.w * A.zoom + B.pet.body.w * B.zoom) * 0.42;
          if (pd < pm && pd > 0.001) {
            var pp = (pm - pd) / pd * 0.5;
            A.p.x -= px * pp; A.p.y -= py * pp;
            B.p.x += px * pp; B.p.y += py * pp;
          }
        }
      }
    }

    // 掉落中的宠物（显式速度，每帧一次即可）
    for (var j = 0; j < flyers.length; j++) {
      var F = flyers[j];
      if (F.state !== 'fall') continue;
      F.vy += G * 1.25 * dt;
      F.vx *= Math.exp(-0.6 * dt);
      F.p.x += F.vx * dt; F.p.y += F.vy * dt;
      var hw2 = F.pet.body.w * F.zoom * 0.5;
      if (F.p.x < hw2) { F.p.x = hw2; F.vx = Math.abs(F.vx) * 0.6; }
      if (F.p.x > W - hw2) { F.p.x = W - hw2; F.vx = -Math.abs(F.vx) * 0.6; }
      // 砸在同伴的泡泡上：蹦床
      var cy = F.p.y + anchorH(F) * 0.5;
      for (var q = 0; q < flyers.length; q++) {
        var O = flyers[q];
        if (O === F || O.state !== 'float' || F.vy <= 0) continue;
        var bd = dist(F.p.x, cy, O.b.x, O.b.y);
        if (bd < O.r + F.pet.body.h * F.zoom * 0.25 && cy < O.b.y) {
          F.vy = -rand(520, 600);
          F.vx += (F.p.x - O.b.x) * 3;
          kick(O.b, 0, 160);
          O.wobV += 2.5; O.wobAng = Math.PI / 2;
          run.boings++;
          parts.push({ kind: 'text', x: F.p.x, y: cy - 20, vx: 0, vy: -40, life: 0, max: 1, size: 20 * S, text: 'boing!', color: '#c9f6ff', bold: true });
          sfx.boing();
        }
      }
    }
  }

  function updateThings(dt) {
    var floating = [];
    for (var i = 0; i < flyers.length; i++) if (flyers[i].state === 'float') floating.push(flyers[i]);
    var tipOn = mode === 'play' && pointer.present && pointer.type !== 'touch';
    var tipWX = pointer.x, tipWY = pointer.y + cam.y;
    pointer.warn = 0;

    // 光标尖（最危险的东西就是你自己）
    if (tipOn) {
      for (var a = 0; a < floating.length; a++) {
        var f = floating[a];
        var d = dist(tipWX, tipWY, f.b.x, f.b.y);
        if (d < f.r + 40 * S) pointer.warn = Math.max(pointer.warn, 1 - (d - f.r) / (40 * S));
        // 刚起飞的头两秒光标尖还不扎人，免得一开局就戳破
        if (f.t > 1.2 && run.t > 2.5 && d < f.r * 0.97) pop(f, 'poked by your cursor');
      }
    }

    // 刺
    for (var j = hazards.length - 1; j >= 0; j--) {
      var h = hazards[j];
      h.t += dt;
      var w = windAt(h.x, h.y);
      h.wx += w.x * 0.35 * dt; h.wy += w.y * 0.35 * dt;
      h.wx *= Math.exp(-1.4 * dt); h.wy *= Math.exp(-1.4 * dt);
      var wob = h.kind === 'cursor' ? Math.sin(h.t * 1.3) * 18 : 0;
      h.x += (h.vx + h.wx) * dt;
      h.y += (h.vy + h.wy + wob) * dt;
      h.rot += (h.vr || 0) * dt;
      if (h.kind === 'cursor') h.vr = (h.vr || 0) * Math.exp(-2 * dt);
      if (h.kind === 'clock') {
        var ph = h.t % h.period;
        var ring = ph > h.period - 0.85;
        if (ring && !h.ringing && mode === 'play' && h.y - cam.y > -40 && h.y - cam.y < H + 40) sfx.ring();
        h.ringing = ring;
        h.warning = !ring && ph > h.period - 1.6;
      }
      for (var b = 0; b < floating.length; b++) {
        var F = floating[b];
        if (F.state !== 'float') continue;
        var cs = hazardCircles(h);
        for (var c = 0; c < cs.length; c++) {
          if (dist(cs[c].x, cs[c].y, F.b.x, F.b.y) < F.r * 0.96 + cs[c].r) {
            pop(F, h.kind === 'star' ? 'a star was pointy' : (h.kind === 'cursor' ? 'somebody else\'s cursor' : 'clonk'));
            h.wx += (h.x - F.b.x) * 2; h.wy += (h.y - F.b.y) * 2;
            break;
          }
        }
        if (F.state === 'float' && h.kind === 'clock' && h.ringing && dist(h.x, h.y, F.b.x, F.b.y) < ringRadius(h) + F.r * 0.3) {
          pop(F, 'the alarm went off');
        }
      }
      if (h.y - cam.y > H + 420 || h.x < -400 || h.x > W + 400 || h.y - cam.y < -1600) hazards.splice(j, 1);
    }

    // 羊
    for (var k = sheep.length - 1; k >= 0; k--) {
      var s = sheep[k];
      s.t += dt;
      var ws = windAt(s.x, s.y);
      s.wx += ws.x * 0.5 * dt; s.wy += ws.y * 0.5 * dt;
      s.wx *= Math.exp(-1.6 * dt); s.wy *= Math.exp(-1.6 * dt);
      if (s.counted) {
        s.ct += dt;
        s.vy += 500 * dt;
      }
      s.x += (s.vx + s.wx) * dt;
      s.y += (s.vy + s.wy + (s.counted ? 0 : Math.sin(s.t * 1.7) * 10)) * dt;
      if (!s.counted && mode === 'play') {
        for (var m = 0; m < floating.length; m++) {
          var G2 = floating[m];
          if (G2.state !== 'float') continue;
          if (dist(s.x, s.y, G2.b.x, G2.b.y) < G2.r + s.size * 0.9) {
            s.counted = true; s.ct = 0;
            s.vy = -320; s.vx = (s.x > G2.b.x ? 1 : -1) * 130; s.dir = s.vx > 0 ? 1 : -1;
            run.sheepN++;
            G2.r += SHEEP_GROW * S;
            G2.wobV += 2.2; G2.wobAng = Math.atan2(s.y - G2.b.y, s.x - G2.b.x);
            parts.push({ kind: 'text', x: s.x, y: s.y - s.size, vx: 0, vy: -50, life: 0, max: 1.2, size: 18 * S, text: '+1 sheep', color: '#fff7c2', bold: true });
            sfx.baa();
            break;
          }
        }
      }
      if ((s.counted && s.ct > 1.6) || s.y - cam.y > H + 300 || s.x < -200 || s.x > W + 200) sheep.splice(k, 1);
    }
  }

  function updateCamera(dt) {
    var sum = 0, n = 0;
    for (var i = 0; i < flyers.length; i++) {
      var f = flyers[i];
      if (f.state === 'float' || f.state === 'inflate') { sum += (f.b.y + f.p.y) * 0.5; n++; }
    }
    if (!n) return;
    var target = Math.min(camGround, sum / n - H * 0.52);
    cam.y += (target - cam.y) * (1 - Math.exp(-2.4 * dt));
  }

  // 晨光从下面追上来：被照到就醒了
  function updateDawn(dt) {
    var t = run.t;
    if (t < 4) return;
    var v = Math.min(150, 14 + (t - 4) * 0.9) * S;
    run.dawnY -= v * dt;
    run.dawnY = Math.min(run.dawnY, cam.y + H + 360 * S);
    for (var i = 0; i < flyers.length; i++) {
      var f = flyers[i];
      if (f.state === 'float' && footY(f) > run.dawnY) pop(f, 'good morning?!');
    }
  }

  function spawnStuff(dt) {
    var alt = run.peak;
    var top = cam.y - 160;
    while (run.nextHaz > top) {
      spawnHazard(run.nextHaz - rand(0, 80), false);
      run.nextHaz -= Math.max(150, 470 - alt * 0.3) * S * rand(0.7, 1.3);
    }
    while (run.nextSheep > top) {
      spawnSheep(run.nextSheep - rand(0, 60));
      run.nextSheep -= rand(240, 340) * S;
    }
    // 不爬高时也有东西掉下来
    run.timeHaz -= dt;
    if (run.timeHaz <= 0 && run.t > 6) {
      run.timeHaz = Math.max(1.6, 5.5 - alt / 250);
      spawnHazard(cam.y - 40, true);
    }
    run.timeSheep -= dt;
    if (run.timeSheep <= 0) {
      run.timeSheep = rand(3.5, 5.5);
      spawnSheep(cam.y - 50);
    }
  }

  function progress() {
    var top = 0;
    for (var i = 0; i < flyers.length; i++) {
      var f = flyers[i];
      if (f.state === 'float') top = Math.max(top, -footY(f) / PX_PER_M);
    }
    run.peak = Math.max(run.peak, top);
    run.now = top;
    while (run.bandIdx + 1 < BANDS.length && run.peak >= BANDS[run.bandIdx + 1].m) {
      run.bandIdx++;
      banner.title = BANDS[run.bandIdx].name;
      banner.sub = BANDS[run.bandIdx].m + ' m';
      banner.t = 0;
    }
  }

  function goMorning() {
    setMode('morning');
    var peak = Math.round(run.peak);
    var isBest = peak > best;
    if (isBest) {
      best = peak;
      try { localStorage.setItem('maclings.snot.best', String(best)); } catch (e) { /* 忽略 */ }
    }
    var names = flyers.map(function (f) { return f.pet.name; });
    var who = names.length > 1 ? names.slice(0, -1).join(', ') + ' & ' + names[names.length - 1] : (names[0] || 'they');
    ui.result.innerHTML =
      escapeHTML(who) + ' dreamed <b>' + peak + ' m</b> high<br>' +
      'and counted <b>' + run.sheepN + '</b> sheep' + (run.boings ? ' (and bounced ' + run.boings + 'x)' : '') + '<br>' +
      (isBest && peak > 0 ? '<span class="best">new deepest dream!</span>' : '<span class="best">best: ' + best + ' m</span>');
    var n = flyers.length;
    for (var i = 0; i < n; i++) {
      var f = flyers[i];
      f.state = 'dazed'; f.t = 0;
      f.p.x = W / 2 + (i - (n - 1) / 2) * Math.min(150 * S, W / (n + 1));
      f.p.y = cam.y + H - Math.max(70, 96 * S) - anchorH(f);
      f.face = f.p.x < W / 2 ? 1 : -1;
      (function (ff) {
        ff.sp.play('dizzy', { restart: true });
        setTimeout(function () {
          if (ff.state !== 'dazed') return;
          ff.sp.play('yawn', { restart: true, onEnd: function () { if (ff.state === 'dazed') ff.sp.play('idle'); } });
        }, rand(2400, 3800));
      })(f);
    }
    hazards.forEach(function (h) { h.vy += 80; });
    sfx.morning();
  }

  function escapeHTML(s) {
    return String(s).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }

  function updateParticles(dt) {
    for (var i = parts.length - 1; i >= 0; i--) {
      var p = parts[i];
      p.life += dt;
      if (p.life >= p.max) { parts.splice(i, 1); continue; }
      if (p.vx != null) {
        if (p.g) p.vy += p.g * dt;
        if (p.kind === 'wisp') { p.vx *= Math.exp(-4 * dt); p.vy *= Math.exp(-4 * dt); }
        p.x += p.vx * dt; p.y += p.vy * dt;
      }
    }
    if (parts.length > 400) parts.splice(0, parts.length - 400);

    // 快速划过时留下一点风的痕迹
    if (mode === 'play' && pointer.present) {
      var sp = Math.sqrt(pointer.vx * pointer.vx + pointer.vy * pointer.vy);
      if (sp > 500 && Math.random() < dt * 30) {
        parts.push({ kind: 'wisp', x: pointer.x + rand(-10, 10), y: pointer.y + cam.y + rand(-10, 10), vx: pointer.vx * 0.15, vy: pointer.vy * 0.15, life: 0, max: 0.5, size: rand(8, 14), a: Math.atan2(pointer.vy, pointer.vx) });
      }
    }
  }

  var hudCache = { alt: -1, sheep: -1, band: '' };
  function updateHUD() {
    if (mode !== 'play' || !run) return;
    var a = Math.round(run.now || 0);
    if (a !== hudCache.alt) { hudCache.alt = a; ui.alt.textContent = String(a); }
    if (run.sheepN !== hudCache.sheep) { hudCache.sheep = run.sheepN; ui.sheep.textContent = String(run.sheepN); }
    var bn = BANDS[bandAt(a)].name;
    if (bn !== hudCache.band) { hudCache.band = bn; ui.band.textContent = bn; }
  }

  // ------------------------------------------------------------ 绘制
  function Y(y) { return y - cam.y; }
  function camAltM() { return Math.max(0, -(cam.y + H * 0.5) / PX_PER_M); }
  function bandAt(m) {
    for (var i = BANDS.length - 1; i >= 0; i--) if (m >= BANDS[i].m) return i;
    return 0;
  }

  function render() {
    var m = camAltM();
    ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    ctx.globalAlpha = 1;
    ctx.globalCompositeOperation = 'source-over';
    drawSky(m);
    drawStars(m);
    drawMoon();
    drawClouds(m);
    ctx.save();
    if (cam.shake > 0.3) ctx.translate(rand(-1, 1) * cam.shake, rand(-1, 1) * cam.shake);
    drawMenuBar();
    drawBestLine();
    drawDock();
    drawDawn();
    drawSheep();
    drawHazards();
    drawFlyers();
    drawParticles();
    ctx.restore();
    drawBanner();
    drawCursor();
  }

  function drawSky(m) {
    var i = bandAt(m), A = BANDS[i], B = BANDS[Math.min(i + 1, BANDS.length - 1)];
    var t = A === B ? 0 : smooth(((m - A.m) / (B.m - A.m) - 0.45) / 0.55);
    var top = mixRGB(A.top, B.top, t), bot = mixRGB(A.bot, B.bot, t);
    if (mode === 'morning') {
      var k = smooth(modeT / 2.5) * 0.55;
      top = mixRGB(top, [120, 90, 160], k); bot = mixRGB(bot, [255, 170, 130], k);
    }
    var g = ctx.createLinearGradient(0, 0, 0, H);
    g.addColorStop(0, rgb(top));
    g.addColorStop(1, rgb(bot));
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, W, H);

    // 深层梦境：极光一样的彩带
    if (m > 1100) {
      var a = smooth((m - 1100) / 500) * 0.22;
      ctx.save();
      ctx.globalCompositeOperation = 'lighter';
      for (var k2 = 0; k2 < 3; k2++) {
        ctx.beginPath();
        var base = H * (0.25 + k2 * 0.22);
        ctx.moveTo(0, base);
        for (var x = 0; x <= W; x += 24) {
          ctx.lineTo(x, base + Math.sin(x * 0.006 + time * 0.5 + k2 * 2) * 40 + Math.sin(x * 0.013 - time * 0.8) * 18);
        }
        ctx.lineTo(W, base + 140); ctx.lineTo(0, base + 140); ctx.closePath();
        var hue = (time * 12 + k2 * 90 + m * 0.05) % 360;
        var gg = ctx.createLinearGradient(0, base - 40, 0, base + 140);
        gg.addColorStop(0, 'hsla(' + hue + ',90%,65%,' + a + ')');
        gg.addColorStop(1, 'hsla(' + hue + ',90%,65%,0)');
        ctx.fillStyle = gg;
        ctx.fill();
      }
      ctx.restore();
    }
  }

  function drawStars(m) {
    var base = 0.3 + Math.min(0.7, m / 250);
    ctx.save();
    for (var i = 0; i < stars.length; i++) {
      var s = stars[i];
      var y = s.y * H - cam.y * s.p;
      y = ((y % H) + H) % H;
      var x = s.x * W;
      var a = base * (0.55 + 0.45 * Math.sin(time * s.sp + s.tw));
      ctx.fillStyle = 'rgba(255,250,235,' + a.toFixed(3) + ')';
      var r = s.s * (s.p > 0.3 ? 1.3 : 1);
      if (r > 1.6) {
        ctx.beginPath();
        ctx.moveTo(x, y - r * 2.2); ctx.lineTo(x + r * 0.5, y); ctx.lineTo(x, y + r * 2.2); ctx.lineTo(x - r * 0.5, y); ctx.closePath();
        ctx.moveTo(x - r * 2.2, y); ctx.lineTo(x, y + r * 0.5); ctx.lineTo(x + r * 2.2, y); ctx.lineTo(x, y - r * 0.5); ctx.closePath();
        ctx.fill();
      } else {
        ctx.fillRect(x - r / 2, y - r / 2, r, r);
      }
    }
    ctx.restore();
  }

  // 一个也在吹鼻涕泡的月亮
  function drawMoon() {
    var moonY = -(BANDS[4].m * PX_PER_M) - 200;
    var cy = H * 0.3 + (moonY - (cam.y + H * 0.5)) * 0.22;
    if (cy < -400 || cy > H + 400) return;
    var cx = W * 0.74, R = 110 * S;
    ctx.save();
    var glow = ctx.createRadialGradient(cx, cy, R * 0.8, cx, cy, R * 2.6);
    glow.addColorStop(0, 'rgba(255,240,200,0.28)');
    glow.addColorStop(1, 'rgba(255,240,200,0)');
    ctx.fillStyle = glow;
    ctx.fillRect(cx - R * 3, cy - R * 3, R * 6, R * 6);
    var g = ctx.createRadialGradient(cx - R * 0.3, cy - R * 0.3, R * 0.1, cx, cy, R);
    g.addColorStop(0, '#fff8de'); g.addColorStop(1, '#f0d99c');
    ctx.fillStyle = g;
    ctx.beginPath(); ctx.arc(cx, cy, R, 0, Math.PI * 2); ctx.fill();
    ctx.fillStyle = 'rgba(200,170,110,0.25)';
    [[-0.4, 0.35, 0.16], [0.35, -0.45, 0.12], [0.45, 0.4, 0.09], [-0.1, -0.2, 0.07]].forEach(function (c) {
      ctx.beginPath(); ctx.arc(cx + c[0] * R, cy + c[1] * R, c[2] * R, 0, Math.PI * 2); ctx.fill();
    });
    ctx.strokeStyle = '#7a6040'; ctx.lineWidth = 3 * S; ctx.lineCap = 'round';
    ctx.beginPath(); ctx.arc(cx - R * 0.32, cy - R * 0.02, R * 0.12, 0.15 * Math.PI, 0.85 * Math.PI); ctx.stroke();
    ctx.beginPath(); ctx.arc(cx + R * 0.18, cy - R * 0.02, R * 0.12, 0.15 * Math.PI, 0.85 * Math.PI); ctx.stroke();
    // 月亮的鼻涕泡
    var br = R * (0.22 + 0.1 * Math.sin(time * 0.9));
    ctx.strokeStyle = 'rgba(200,240,255,0.8)'; ctx.lineWidth = 2;
    ctx.fillStyle = 'rgba(200,240,255,0.18)';
    ctx.beginPath(); ctx.arc(cx - R * 0.05 + br * 0.7, cy + R * 0.28 + br * 0.4, br, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
    ctx.restore();
  }

  function drawClouds(m) {
    var fade = 1 - smooth((m - 1000) / 600);
    if (fade <= 0.01) return;
    var layers = [0.3, 0.55, 0.8], CS = 300;
    ctx.save();
    for (var L = 0; L < layers.length; L++) {
      var pc = layers[L], ly = cam.y * pc;
      var i0 = Math.floor(ly / CS) - 1, i1 = Math.floor((ly + H) / CS) + 1;
      for (var i = i0; i <= i1; i++) {
        var h1 = hash(i * 7.13 + L * 101.7);
        if (h1 < 0.35) continue;
        var h2 = hash(i * 3.71 + L * 17.3), h3 = hash(i * 1.91 + L * 5.1);
        var ci2 = ((i + L * 3) % cloudSprites.length + cloudSprites.length) % cloudSprites.length;
        var spr = cloudSprites[ci2];
        var w = (220 + h3 * 260) * S * (0.7 + pc * 0.5);
        var hgt = w * spr.height / spr.width;
        var x = (h2 * 1.3 - 0.15) * W + Math.sin(time * 0.05 + i) * 30 - w / 2;
        var y = i * CS + h1 * CS - ly - hgt / 2;
        ctx.globalAlpha = (0.08 + pc * 0.14) * fade;
        ctx.drawImage(spr, x, y, w, hgt);
      }
    }
    ctx.restore();
  }

  // 天上的菜单栏
  function drawMenuBar() {
    var y = Y(-BANDS[3].m * PX_PER_M);
    if (y < -60 || y > H + 60) return;
    var h = 30 * S;
    ctx.save();
    ctx.fillStyle = 'rgba(255,255,255,0.16)';
    ctx.fillRect(0, y, W, h);
    ctx.fillStyle = 'rgba(255,255,255,0.35)';
    ctx.fillRect(0, y + h - 1, W, 1);
    ctx.font = '600 ' + Math.round(14 * S) + 'px ' + FONT;
    ctx.textBaseline = 'middle';
    ctx.fillStyle = 'rgba(255,255,255,0.85)';
    // 苹果的位置放一个泡泡
    ctx.strokeStyle = 'rgba(255,255,255,0.9)'; ctx.lineWidth = 1.5;
    ctx.beginPath(); ctx.arc(22 * S, y + h / 2, 7 * S, 0, Math.PI * 2); ctx.stroke();
    var items = ['Dream', 'File', 'Edit', 'Snore', 'Window', 'Help'], x = 44 * S;
    for (var i = 0; i < items.length; i++) {
      ctx.font = (i === 0 ? '800 ' : '500 ') + Math.round(14 * S) + 'px ' + FONT;
      ctx.fillText(items[i], x, y + h / 2);
      x += ctx.measureText(items[i]).width + 20 * S;
    }
    ctx.textAlign = 'right';
    ctx.fillText('zzz   3:14 AM', W - 16 * S, y + h / 2);
    ctx.restore();
  }

  function drawBestLine() {
    if (best < 15 || mode === 'nap') return;
    var y = Y(-best * PX_PER_M);
    if (y < -20 || y > H + 20) return;
    ctx.save();
    ctx.setLineDash([6, 8]);
    ctx.strokeStyle = 'rgba(255,217,138,0.45)';
    ctx.lineWidth = 1.5;
    ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(W, y); ctx.stroke();
    ctx.setLineDash([]);
    ctx.font = '700 ' + Math.round(12 * S + 2) + 'px ' + FONT;
    ctx.fillStyle = 'rgba(255,217,138,0.75)';
    ctx.textAlign = 'right';
    ctx.fillText('deepest dream so far · ' + best + ' m', W - 14, y - 7);
    ctx.restore();
  }

  // 地面就是一条巨大的 Dock
  function drawDock() {
    var top = Y(0);
    if (top > H + 40 || top < -260) return;
    var dw = dockWidth(Math.max(1, flyers.length)), dx = (W - dw) / 2, dh = 76 * S;
    ctx.save();
    var g = ctx.createLinearGradient(0, top, 0, top + H * 0.6);
    g.addColorStop(0, 'rgba(10,6,30,0)');
    g.addColorStop(0.25, 'rgba(10,6,30,0.55)');
    g.addColorStop(1, 'rgba(6,4,20,0.9)');
    ctx.fillStyle = g;
    ctx.fillRect(0, top, W, H);
    roundRect(ctx, dx, top, dw, dh, 24 * S);
    ctx.fillStyle = 'rgba(255,255,255,0.12)';
    ctx.fill();
    ctx.strokeStyle = 'rgba(255,255,255,0.3)';
    ctx.lineWidth = 1.2;
    ctx.stroke();
    var icon = 50 * S, n = Math.max(4, Math.floor((dw - 24 * S) / (icon + 14 * S)));
    var span = n * icon + (n - 1) * 14 * S, ix = (W - span) / 2;
    var glyphs = ['z', '☾', '☁', '✧', '♪', '○', 'Zz', '✵'];
    for (var i = 0; i < n; i++) {
      var x = ix + i * (icon + 14 * S), y = top + 12 * S;
      var hue = (230 + i * 41) % 360;
      var gi = ctx.createLinearGradient(x, y, x, y + icon);
      gi.addColorStop(0, 'hsla(' + hue + ',70%,78%,0.55)');
      gi.addColorStop(1, 'hsla(' + ((hue + 40) % 360) + ',60%,55%,0.55)');
      roundRect(ctx, x, y, icon, icon, 12 * S);
      ctx.fillStyle = gi; ctx.fill();
      ctx.fillStyle = 'rgba(255,255,255,0.8)';
      ctx.font = '700 ' + Math.round(icon * 0.46) + 'px ' + FONT;
      ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText(glyphs[i % glyphs.length], x + icon / 2, y + icon / 2 + 1);
      if (i % 3 === 1) {
        ctx.beginPath(); ctx.arc(x + icon / 2, y + icon + 6 * S, 2 * S, 0, Math.PI * 2); ctx.fill();
      }
    }
    ctx.restore();
  }

  function drawDawn() {
    if (!run) return;
    var y = Y(run.dawnY);
    if (y > H + 260) return;
    ctx.save();
    var g = ctx.createLinearGradient(0, y - 260 * S, 0, y + 120 * S);
    g.addColorStop(0, 'rgba(255,170,110,0)');
    g.addColorStop(0.7, 'rgba(255,180,120,0.35)');
    g.addColorStop(1, 'rgba(255,214,150,0.85)');
    ctx.fillStyle = g;
    ctx.fillRect(0, y - 260 * S, W, 380 * S);
    ctx.fillStyle = 'rgba(255,214,150,0.85)';
    ctx.fillRect(0, y + 120 * S - 1, W, Math.max(0, H - y));
    // 太阳的光芒：晨光越近越亮
    var rayA = mode === 'morning' ? 0.06 : 0.06 * smooth((H + 120 - y) / (H * 0.8));
    if (rayA < 0.004) { ctx.restore(); return; }
    ctx.globalCompositeOperation = 'lighter';
    var sx = W * 0.5, sy = y + 140 * S;
    for (var i = 0; i < 9; i++) {
      var a = -Math.PI / 2 + (i - 4) * 0.22 + Math.sin(time * 0.4 + i) * 0.03;
      ctx.beginPath();
      ctx.moveTo(sx, sy);
      ctx.lineTo(sx + Math.cos(a - 0.05) * 900, sy + Math.sin(a - 0.05) * 900);
      ctx.lineTo(sx + Math.cos(a + 0.05) * 900, sy + Math.sin(a + 0.05) * 900);
      ctx.closePath();
      ctx.fillStyle = 'rgba(255,200,140,' + rayA.toFixed(3) + ')';
      ctx.fill();
    }
    ctx.globalCompositeOperation = 'source-over';
    if (mode === 'play' && y < H + 40 && y > -40) {
      ctx.font = '800 ' + Math.round(13 * S + 2) + 'px ' + FONT;
      ctx.fillStyle = 'rgba(120,50,20,0.6)';
      ctx.textAlign = 'center';
      ctx.fillText('↑ morning is coming ↑', W / 2, y + 30 * S);
    }
    ctx.restore();
  }

  function drawSheep() {
    for (var i = 0; i < sheep.length; i++) {
      var s = sheep[i], x = s.x, y = Y(s.y), z = s.size;
      if (y < -80 || y > H + 80) continue;
      ctx.save();
      ctx.translate(x, y);
      if (s.counted) {
        ctx.globalAlpha = clamp(1 - s.ct / 1.6, 0, 1);
        ctx.rotate(s.dir * s.ct * 2);
      }
      ctx.scale(s.dir, 1);
      // 腿
      ctx.strokeStyle = '#3a2f4f'; ctx.lineWidth = z * 0.13; ctx.lineCap = 'round';
      var lk = Math.sin(s.t * 6) * z * 0.12;
      [-0.4, -0.15, 0.15, 0.4].forEach(function (lx, j) {
        ctx.beginPath(); ctx.moveTo(lx * z, z * 0.35); ctx.lineTo(lx * z + (j % 2 ? lk : -lk), z * 0.75); ctx.stroke();
      });
      // 毛
      ctx.fillStyle = '#f6f1ff';
      [[-0.45, 0.05, 0.42], [-0.1, -0.22, 0.46], [0.3, -0.1, 0.42], [0.05, 0.15, 0.5], [-0.4, 0.28, 0.32], [0.38, 0.22, 0.34]].forEach(function (c) {
        ctx.beginPath(); ctx.arc(c[0] * z, c[1] * z, c[2] * z, 0, Math.PI * 2); ctx.fill();
      });
      ctx.fillStyle = 'rgba(190,180,230,0.35)';
      ctx.beginPath(); ctx.arc(0.05 * z, 0.3 * z, 0.42 * z, 0, Math.PI); ctx.fill();
      // 头
      ctx.fillStyle = '#3a2f4f';
      ctx.beginPath(); ctx.ellipse(0.72 * z, -0.05 * z, 0.27 * z, 0.32 * z, 0.3, 0, Math.PI * 2); ctx.fill();
      ctx.beginPath(); ctx.ellipse(0.55 * z, -0.3 * z, 0.14 * z, 0.07 * z, -0.6, 0, Math.PI * 2); ctx.fill();
      ctx.strokeStyle = '#fff'; ctx.lineWidth = Math.max(1, z * 0.06);
      ctx.beginPath(); ctx.arc(0.78 * z, -0.1 * z, 0.07 * z, 0.1 * Math.PI, 0.9 * Math.PI); ctx.stroke();
      ctx.restore();
    }
  }

  var CURSOR_PTS = [[0, 0], [0, 16], [3.6, 12.6], [6.2, 18.6], [8.6, 17.6], [6.1, 11.8], [11, 11.8]];
  function cursorPath(c, s) {
    c.beginPath();
    for (var i = 0; i < CURSOR_PTS.length; i++) {
      var p = CURSOR_PTS[i];
      if (i) c.lineTo(p[0] * s, p[1] * s); else c.moveTo(p[0] * s, p[1] * s);
    }
    c.closePath();
  }

  function drawHazards() {
    for (var i = 0; i < hazards.length; i++) {
      var h = hazards[i], x = h.x, y = Y(h.y);
      if (y < -160 || y > H + 160) continue;
      ctx.save();
      ctx.translate(x, y);
      if (h.kind === 'star') {
        if (h.shooting) {
          var ang = Math.atan2(h.vy + h.wy, h.vx + h.wx);
          var tg = ctx.createLinearGradient(0, 0, -Math.cos(ang) * 120, -Math.sin(ang) * 120);
          tg.addColorStop(0, 'rgba(255,230,150,0.6)'); tg.addColorStop(1, 'rgba(255,230,150,0)');
          ctx.strokeStyle = tg; ctx.lineWidth = h.size * 0.6; ctx.lineCap = 'round';
          ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(-Math.cos(ang) * 120, -Math.sin(ang) * 120); ctx.stroke();
        }
        ctx.rotate(h.rot);
        ctx.shadowColor = 'rgba(255,215,120,0.8)'; ctx.shadowBlur = 14;
        ctx.beginPath();
        for (var k = 0; k < 10; k++) {
          var r = k % 2 ? h.size * 0.38 : h.size, a = k * Math.PI / 5 - Math.PI / 2;
          if (k) ctx.lineTo(Math.cos(a) * r, Math.sin(a) * r); else ctx.moveTo(Math.cos(a) * r, Math.sin(a) * r);
        }
        ctx.closePath();
        var sg = ctx.createRadialGradient(0, 0, 0, 0, 0, h.size);
        sg.addColorStop(0, '#fffbe0'); sg.addColorStop(1, '#ffbf3b');
        ctx.fillStyle = sg; ctx.fill();
        ctx.shadowBlur = 0;
        ctx.strokeStyle = 'rgba(255,255,255,0.7)'; ctx.lineWidth = 1; ctx.stroke();
      } else if (h.kind === 'cursor') {
        ctx.rotate(h.rot);
        var tipGlow = 0.4 + 0.4 * Math.sin(time * 6 + h.t);
        ctx.fillStyle = 'rgba(255,90,120,' + (0.35 * tipGlow).toFixed(3) + ')';
        ctx.beginPath(); ctx.arc(0, 0, 9, 0, Math.PI * 2); ctx.fill();
        ctx.shadowColor = 'rgba(0,0,0,0.35)'; ctx.shadowBlur = 10; ctx.shadowOffsetY = 4;
        cursorPath(ctx, h.size);
        ctx.fillStyle = '#ffffff'; ctx.fill();
        ctx.shadowBlur = 0; ctx.shadowOffsetY = 0;
        ctx.lineJoin = 'round'; ctx.strokeStyle = '#111'; ctx.lineWidth = Math.max(1.5, h.size * 0.55);
        ctx.stroke();
        // 小眼睛：它也很坏
        ctx.fillStyle = '#111';
        ctx.beginPath(); ctx.arc(2.6 * h.size, 9.2 * h.size, 0.55 * h.size, 0, Math.PI * 2); ctx.fill();
        ctx.beginPath(); ctx.arc(4.6 * h.size, 9.6 * h.size, 0.55 * h.size, 0, Math.PI * 2); ctx.fill();
        ctx.strokeStyle = '#111'; ctx.lineWidth = 0.4 * h.size;
        ctx.beginPath(); ctx.moveTo(1.8 * h.size, 7.8 * h.size); ctx.lineTo(3.2 * h.size, 8.4 * h.size); ctx.stroke();
        ctx.beginPath(); ctx.moveTo(5.4 * h.size, 8.2 * h.size); ctx.lineTo(4.1 * h.size, 8.6 * h.size); ctx.stroke();
      } else {
        drawClock(h);
      }
      ctx.restore();
    }
  }

  function drawClock(h) {
    var z = h.size;
    if (h.warning || h.ringing) {
      var rr = ringRadius(h);
      ctx.save();
      ctx.setLineDash([5, 7]);
      ctx.strokeStyle = h.ringing ? 'rgba(255,120,140,0.55)' : 'rgba(255,200,140,' + (0.2 + 0.2 * Math.sin(time * 20)).toFixed(3) + ')';
      ctx.lineWidth = 2;
      ctx.beginPath(); ctx.arc(0, 0, rr, 0, Math.PI * 2); ctx.stroke();
      ctx.restore();
    }
    if (h.ringing) {
      for (var w = 0; w < 3; w++) {
        var ph = ((time * 2.2 + w / 3) % 1);
        ctx.strokeStyle = 'rgba(255,240,200,' + (0.5 * (1 - ph)).toFixed(3) + ')';
        ctx.lineWidth = 3;
        ctx.beginPath(); ctx.arc(0, 0, z * 1.3 + ph * (ringRadius(h) - z), -2.6, -0.5); ctx.stroke();
      }
      ctx.font = '900 ' + Math.round(z * 0.7) + 'px ' + FONT;
      ctx.fillStyle = '#fff0f4'; ctx.textAlign = 'center';
      ctx.fillText('RIIING', 0, -z * 2.1);
    }
    var shake = h.ringing ? Math.sin(time * 70) * 0.25 : (h.warning ? Math.sin(time * 40) * 0.08 : Math.sin(h.t * 2) * 0.05);
    ctx.rotate(shake);
    // 腿
    ctx.strokeStyle = '#3a2f4f'; ctx.lineWidth = z * 0.14; ctx.lineCap = 'round';
    ctx.beginPath(); ctx.moveTo(-z * 0.55, z * 0.8); ctx.lineTo(-z * 0.8, z * 1.2); ctx.stroke();
    ctx.beginPath(); ctx.moveTo(z * 0.55, z * 0.8); ctx.lineTo(z * 0.8, z * 1.2); ctx.stroke();
    // 铃铛
    ctx.fillStyle = '#ff8fa8';
    ctx.beginPath(); ctx.arc(-z * 0.62, -z * 0.82, z * 0.42, Math.PI * 0.95, Math.PI * 1.95 + 0.4); ctx.fill();
    ctx.beginPath(); ctx.arc(z * 0.62, -z * 0.82, z * 0.42, Math.PI * 1.05 - 0.4, Math.PI * 2.05); ctx.fill();
    // 表盘
    ctx.fillStyle = '#ff6f8e';
    ctx.beginPath(); ctx.arc(0, 0, z, 0, Math.PI * 2); ctx.fill();
    ctx.fillStyle = '#fff6ea';
    ctx.beginPath(); ctx.arc(0, 0, z * 0.8, 0, Math.PI * 2); ctx.fill();
    ctx.strokeStyle = '#3a2f4f'; ctx.lineWidth = z * 0.1;
    var a1 = time * 0.7 + h.t, a2 = time * 4 + h.t;
    ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(Math.sin(a1) * z * 0.4, -Math.cos(a1) * z * 0.4); ctx.stroke();
    ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(Math.sin(a2) * z * 0.62, -Math.cos(a2) * z * 0.62); ctx.stroke();
    ctx.fillStyle = '#3a2f4f';
    ctx.beginPath(); ctx.arc(0, 0, z * 0.09, 0, Math.PI * 2); ctx.fill();
  }

  function drawFlyers() {
    // 先画鼻涕丝和宠物，再画泡泡（泡泡在上面，半透明盖住一点点）
    for (var i = 0; i < flyers.length; i++) {
      var f = flyers[i];
      if (f.state === 'gone') continue;
      var fx = footX(f), fy = Y(footY(f));
      if (fy < -300 || fy > H + 300) continue;
      f.sp.draw(ctx, fx, fy, f.zoom, f.face < 0);
      // 鼻涕丝画在宠物上面：从脸上牵出来
      if ((f.state === 'float' || f.state === 'inflate') && f.r > 1) drawStrand(f);
      if (f.state === 'fall' && f.snapT > 0) drawSnapped(f);
      if (mode === 'nap') drawNameTag(f, fx, fy, clamp(modeT / 0.6, 0, 1));
    }
    for (var j = 0; j < flyers.length; j++) {
      var g = flyers[j];
      if ((g.state === 'float' || g.state === 'inflate') && g.r > 1) drawBubble(g);
    }
  }

  function drawNameTag(f, fx, fy, a) {
    if (a <= 0) return;
    var hue = hueOf(f.pet);
    ctx.save();
    ctx.globalAlpha = a * 0.85;
    ctx.font = '700 ' + Math.round(12 * S + 2) + 'px ' + FONT;
    ctx.textAlign = 'center';
    ctx.fillStyle = 'hsl(' + hue + ',85%,82%)';
    ctx.fillText(f.pet.name.toLowerCase(), fx, fy - f.pet.body.h * f.zoom * 1.3 - 8);
    ctx.restore();
  }

  // 鼻子大概在身体中间偏脸的一侧（只用 pet.json 里的 body，不分物种）
  function nosePoint(f) {
    return { x: f.p.x + f.face * f.pet.body.w * f.zoom * 0.12, y: footY(f) - f.pet.body.h * f.zoom * 0.5 };
  }

  function attachPoint(f) {
    var dx = f.p.x - f.b.x, dy = f.p.y - f.b.y, d = Math.sqrt(dx * dx + dy * dy) || 1;
    return { x: f.b.x + dx / d * f.r * 0.96, y: f.b.y + dy / d * f.r * 0.96 };
  }

  function drawStrand(f) {
    var a = attachPoint(f);
    var nose = nosePoint(f), nx = nose.x, ny = nose.y;
    var sag = (f.p.x - f.p.px) / STEP * -0.02;
    var mx = f.p.x + f.face * f.pet.body.w * f.zoom * 0.3 + sag, my = f.p.y;
    ctx.save();
    ctx.lineCap = 'round';
    ctx.strokeStyle = 'rgba(190,255,225,0.28)';
    ctx.lineWidth = 6 * S;
    ctx.beginPath(); ctx.moveTo(nx, Y(ny)); ctx.quadraticCurveTo(mx, Y(my), a.x, Y(a.y)); ctx.stroke();
    ctx.strokeStyle = 'rgba(225,255,240,0.75)';
    ctx.lineWidth = 2.2 * S;
    ctx.beginPath(); ctx.moveTo(nx, Y(ny)); ctx.quadraticCurveTo(mx, Y(my), a.x, Y(a.y)); ctx.stroke();
    ctx.fillStyle = 'rgba(215,255,235,0.8)';
    ctx.beginPath(); ctx.arc(nx, Y(ny), 3.2 * S, 0, Math.PI * 2); ctx.fill();
    ctx.restore();
  }

  function drawSnapped(f) {
    var nose = nosePoint(f), k = f.snapT / 0.9, nx = nose.x, ny = Y(nose.y);
    ctx.save();
    ctx.globalAlpha = k;
    ctx.strokeStyle = 'rgba(225,255,240,0.8)';
    ctx.lineWidth = 2.2 * S; ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(nx, ny);
    ctx.quadraticCurveTo(nx + Math.sin(time * 18) * 8, ny - 18 * S, nx + Math.sin(time * 14) * 12, ny - 34 * S * k);
    ctx.stroke();
    ctx.restore();
  }

  var hasConic = typeof ctx.createConicGradient === 'function';
  function drawBubble(f) {
    var x = f.b.x, y = Y(f.b.y);
    var breath = 1 + 0.022 * Math.sin(time * 2.3 + f.phase);
    var r = f.r * breath;
    if (y < -r - 40 || y > H + r + 40) return;
    var strain = clamp((f.r / S - (R_MAX - 12)) / 12, 0, 1);
    var hue = hueOf(f.pet);
    ctx.save();
    // 外形：带果冻抖动
    ctx.beginPath();
    var N = 56;
    for (var i = 0; i <= N; i++) {
      var a = i / N * Math.PI * 2;
      var rr = r * (1 + f.wob * Math.cos(2 * (a - f.wobAng)) + 0.012 * Math.sin(5 * a + time * 4 + f.phase) + strain * 0.02 * Math.sin(9 * a + time * 30));
      var px = x + Math.cos(a) * rr, py = y + Math.sin(a) * rr;
      if (i) ctx.lineTo(px, py); else ctx.moveTo(px, py);
    }
    ctx.closePath();
    var g = ctx.createRadialGradient(x - r * 0.35, y - r * 0.4, r * 0.05, x, y, r * 1.02);
    g.addColorStop(0, 'rgba(255,255,255,0.22)');
    g.addColorStop(0.45, 'rgba(200,236,255,0.05)');
    g.addColorStop(0.86, 'hsla(' + hue + ',90%,78%,' + (0.1 + strain * 0.15).toFixed(3) + ')');
    g.addColorStop(1, strain > 0.3 ? 'rgba(255,190,210,0.5)' : 'rgba(225,255,248,0.4)');
    ctx.fillStyle = g;
    ctx.fill();
    // 彩虹膜
    if (hasConic) {
      var cg = ctx.createConicGradient(time * 0.6 + f.phase, x, y);
      cg.addColorStop(0, 'rgba(255,170,220,0.9)');
      cg.addColorStop(0.25, 'rgba(255,240,170,0.9)');
      cg.addColorStop(0.5, 'rgba(160,240,255,0.9)');
      cg.addColorStop(0.75, 'rgba(200,170,255,0.9)');
      cg.addColorStop(1, 'rgba(255,170,220,0.9)');
      ctx.strokeStyle = cg;
    } else {
      ctx.strokeStyle = 'hsla(' + ((time * 40 + hue) % 360) + ',90%,85%,0.85)';
    }
    ctx.lineWidth = 2.2;
    ctx.stroke();
    // 高光
    ctx.lineCap = 'round';
    ctx.strokeStyle = 'rgba(255,255,255,0.55)';
    ctx.lineWidth = Math.max(2, r * 0.07);
    ctx.beginPath(); ctx.arc(x, y, r * 0.76, Math.PI * 1.1, Math.PI * 1.42); ctx.stroke();
    ctx.fillStyle = 'rgba(255,255,255,0.85)';
    ctx.beginPath(); ctx.ellipse(x - r * 0.12, y - r * 0.62, r * 0.07, r * 0.045, -0.3, 0, Math.PI * 2); ctx.fill();
    // 倒映出一个小小的 macOS 窗口
    var wx = x + r * 0.22, wy = y - r * 0.5, ww = r * 0.34, wh = r * 0.24;
    roundRect(ctx, wx, wy, ww, wh, r * 0.04);
    ctx.fillStyle = 'rgba(255,255,255,0.10)'; ctx.fill();
    ctx.strokeStyle = 'rgba(255,255,255,0.22)'; ctx.lineWidth = 1; ctx.stroke();
    var dots = ['rgba(255,110,100,0.55)', 'rgba(255,200,80,0.55)', 'rgba(90,210,110,0.55)'];
    for (var d = 0; d < 3; d++) {
      ctx.fillStyle = dots[d];
      ctx.beginPath(); ctx.arc(wx + r * 0.05 + d * r * 0.045, wy + r * 0.04, r * 0.014 + 0.5, 0, Math.PI * 2); ctx.fill();
    }
    ctx.restore();
  }

  function drawParticles() {
    ctx.save();
    for (var i = 0; i < parts.length; i++) {
      var p = parts[i], k = p.life / p.max, x = p.x, y = Y(p.y);
      if (y < -100 || y > H + 100) continue;
      if (p.kind === 'drop') {
        ctx.fillStyle = 'rgba(215,255,240,' + (0.9 * (1 - k)).toFixed(3) + ')';
        ctx.beginPath(); ctx.arc(x, y, p.size * (1 - k * 0.5), 0, Math.PI * 2); ctx.fill();
      } else if (p.kind === 'ring') {
        ctx.strokeStyle = p.pop ? 'rgba(255,255,255,' + (0.9 * (1 - k)).toFixed(3) + ')' : 'rgba(200,240,255,' + (0.35 * (1 - k)).toFixed(3) + ')';
        ctx.lineWidth = p.pop ? 3 : 2;
        ctx.beginPath(); ctx.arc(x, y, p.size * (0.2 + 0.8 * Math.sqrt(k)), 0, Math.PI * 2); ctx.stroke();
      } else if (p.kind === 'wisp') {
        ctx.strokeStyle = 'rgba(210,245,255,' + (0.4 * (1 - k)).toFixed(3) + ')';
        ctx.lineWidth = 2; ctx.lineCap = 'round';
        ctx.beginPath(); ctx.arc(x, y, p.size, p.a - 0.9, p.a + 0.9); ctx.stroke();
      } else if (p.kind === 'z') {
        ctx.font = '800 ' + Math.round(p.size * (1 + k * 0.6)) + 'px ' + FONT;
        ctx.fillStyle = 'hsla(' + p.hue + ',80%,88%,' + (0.85 * (1 - k)).toFixed(3) + ')';
        ctx.textAlign = 'center';
        ctx.fillText('z', x + Math.sin(p.life * 3) * 6, y);
      } else if (p.kind === 'text') {
        var sc = p.bold ? (k < 0.15 ? 0.6 + k / 0.15 * 0.6 : 1.2 - (k - 0.15) * 0.3) : 1;
        ctx.font = (p.bold ? '900 ' : '700 ') + Math.round(p.size * sc) + 'px ' + FONT;
        ctx.textAlign = 'center';
        ctx.globalAlpha = clamp(1.3 * (1 - k), 0, 1);
        if (p.bold) {
          ctx.lineWidth = 5; ctx.strokeStyle = 'rgba(40,20,80,0.6)'; ctx.lineJoin = 'round';
          ctx.strokeText(p.text, x, y);
        }
        ctx.fillStyle = p.color || '#fff';
        ctx.fillText(p.text, x, y);
        ctx.globalAlpha = 1;
      }
    }
    ctx.restore();
  }

  function drawBanner() {
    if (banner.t > 3.2 || !banner.title || mode !== 'play') return;
    var k = banner.t, a = k < 0.5 ? k / 0.5 : (k > 2.4 ? 1 - (k - 2.4) / 0.8 : 1);
    ctx.save();
    ctx.globalAlpha = clamp(a, 0, 1) * 0.9;
    ctx.textAlign = 'center';
    ctx.font = '900 ' + Math.round(clamp(W * 0.05, 26, 56)) + 'px ' + FONT;
    ctx.fillStyle = '#fff';
    ctx.shadowColor = 'rgba(190,240,255,0.6)'; ctx.shadowBlur = 20;
    ctx.fillText('~ ' + banner.title + ' ~', W / 2, H * 0.24 - (1 - a) * 10);
    ctx.shadowBlur = 0;
    ctx.font = '700 ' + Math.round(clamp(W * 0.018, 13, 18)) + 'px ' + FONT;
    ctx.fillStyle = 'rgba(244,239,255,0.7)';
    ctx.fillText(banner.sub, W / 2, H * 0.24 + 30);
    ctx.restore();
  }

  function drawCursor() {
    if (!pointer.present) return;
    var x = pointer.x, y = pointer.y;
    ctx.save();
    // 呼吸的光晕（风的范围）
    var sp = Math.sqrt(pointer.vx * pointer.vx + pointer.vy * pointer.vy);
    var aura = clamp(0.05 + sp / 3000 + (pointer.down ? 0.12 : 0), 0, 0.3);
    if (mode === 'play') {
      var g = ctx.createRadialGradient(x, y, 0, x, y, 210 * S);
      g.addColorStop(0, 'rgba(200,240,255,' + aura.toFixed(3) + ')');
      g.addColorStop(1, 'rgba(200,240,255,0)');
      ctx.fillStyle = g;
      ctx.beginPath(); ctx.arc(x, y, 210 * S, 0, Math.PI * 2); ctx.fill();
    }
    if (pointer.type === 'mouse' || pointer.type === 'pen') {
      if (mode === 'play' && pointer.warn > 0) {
        ctx.fillStyle = 'rgba(255,80,120,' + (0.6 * pointer.warn * (0.6 + 0.4 * Math.sin(time * 25))).toFixed(3) + ')';
        ctx.beginPath(); ctx.arc(x, y, 7 + pointer.warn * 6, 0, Math.PI * 2); ctx.fill();
      }
      ctx.translate(x, y);
      ctx.shadowColor = 'rgba(0,0,0,0.35)'; ctx.shadowBlur = 4; ctx.shadowOffsetY = 2;
      cursorPath(ctx, 1.25);
      ctx.fillStyle = '#fff'; ctx.fill();
      ctx.shadowBlur = 0; ctx.shadowOffsetY = 0;
      ctx.lineJoin = 'round'; ctx.strokeStyle = '#000'; ctx.lineWidth = 1.2; ctx.stroke();
    }
    ctx.restore();
  }

  // ------------------------------------------------------------ 主循环
  var lastTs = 0;
  function frame(ts) {
    requestAnimationFrame(frame);
    if (!lastTs) lastTs = ts;
    var dt = Math.min(0.05, Math.max(0, (ts - lastTs) / 1000));
    lastTs = ts;
    time += dt; modeT += dt;
    try {
      update(dt);
      render();
    } catch (e) {
      console.error(e);
    }
  }
  document.addEventListener('visibilitychange', function () { lastTs = 0; physAcc = 0; });

  window.addEventListener('resize', resize);
  resize();
  setMode('loading');
  requestAnimationFrame(frame);

  PetKit.loadRoster(PETS_INDEX).then(function (list) {
    pets = list;
    if (!pets.length) throw new Error('no pets');
    layoutNap(true);
    // 只预加载会用到的几张，其他（整段动作）戳到时再懒加载
    return Promise.all(flyers.map(function (f) { return f.pet.preload(['sleep', 'fall', 'dizzy']); }));
  }).then(function () {
    if (mode === 'loading') setMode('nap');
  }).catch(function (e) {
    console.error(e);
    setMode('error');
    var hint = ui.title.querySelector('.hint');
    if (hint) hint.textContent = 'the pets overslept (couldn\'t load pets.json)';
  });

  // 调试用：在控制台里看状态
  window.__snot = { get flyers() { return flyers; }, get mode() { return mode; }, get run() { return run; } };
})();
