/*
 * 「你画，它们走」：把画布、输入、零食、界面串起来。
 * 宠物从 pets.json 读，有几只就能用几只。
 */
(function (CW) {
  'use strict';
  const R = CW.Render;

  const KINDS = {
    walk: { color: '#4a3f8c' },
    ice: { color: '#1f9bd6' },
    boing: { color: '#e2449a' },
  };
  const FLOOR_COLOR = '#58a53c';
  const MAX_PETS = 12;
  const LINE_LIFE = 6.5;
  const CONFETTI = ['#e8574a', '#f2b134', '#3fa7dd', '#4caf3f', '#b38be8', '#e2449a'];

  const canvas = document.getElementById('paper');
  const ctx = canvas.getContext('2d');
  const layer = document.createElement('canvas');
  const lctx = layer.getContext('2d');
  const $ = (id) => document.getElementById(id);

  let W = 0, H = 0, DPR = 1, Z = 1;
  let world = null, species = [];
  let paper = null, grainPattern = null, decor = null;
  let kind = 'walk';
  let maxInk = 1000;
  let drawing = null;   // { line, sx, sy, id }
  let pressing = null;  // { pet, x, y, hist, grabbed, offY, id }
  let demo = null;
  let hintAlpha = 1, hintDone = false;
  let lastSnack = null;
  const stats = { snacks: 0, used: 0, round: 0 };
  const parts = [];
  const pops = [];
  let boil = 0, boilT = 0;
  let clock = 0;
  let snackTimer = -1;

  // ---------- 尺寸 ----------
  function resize() {
    DPR = Math.min(2, window.devicePixelRatio || 1);
    W = window.innerWidth; H = window.innerHeight;
    Z = Math.min(W, H) < 560 ? 0.75 : (W > 2300 && H > 1300 ? 1.5 : 1);
    for (const c of [canvas, layer]) { c.width = Math.round(W * DPR); c.height = Math.round(H * DPR); }
    canvas.style.width = W + 'px'; canvas.style.height = H + 'px';
    paper = R.makePaper(W, H, DPR, Z);
    if (!grainPattern) grainPattern = lctx.createPattern(R.makeGrain(), 'repeat');
    if (world) world.resize(W, H, Z); else world = new CW.World(W, H, Z);
    decor = R.makeDecor(W, H, Z, world.floorY);
    maxInk = Math.round((W + H) * 0.55);
    const s = world.snack;
    if (s && (s.x > W - 30 || s.y > world.floorY - 40)) placeSnack();
    buildProps();
  }

  // 蜡笔盒和名牌在世界里是实心的：宠物会爬上去坐着
  function buildProps() {
    world.lines = world.lines.filter(l => l.kind !== 'prop');
    const els = [document.querySelector('#box .front'), $('roster')];
    for (const el of els) {
      if (!el) continue;
      const r = el.getBoundingClientRect();
      if (r.width < 10 || r.height < 10 || r.top > world.floorY) continue;
      const l = world.beginLine('prop', { life: Infinity, ink: false });
      const bottom = world.floorY + 30;
      l.push(r.left + 3, bottom);
      l.push(r.left + 3, r.top + 2);
      l.push(r.right - 3, r.top + 2);
      l.push(r.right - 3, bottom);
      l.state = 'alive';
    }
    world.buildSegs();
  }

  // ---------- 零食 ----------
  function placeSnack(fixed) {
    const fy = world.floorY;
    let x, y;
    if (fixed) { x = fixed.x; y = fixed.y; }
    else {
      const n = stats.snacks;
      const rise = (150 + 45 * Math.min(n, 8) + Math.random() * 70) * Z;
      y = Math.max(130 * Z, fy - rise);
      const blocks = overlayRects(36 * Z);
      for (let tries = 0; tries < 40; tries++) {
        x = W * (0.1 + Math.random() * 0.8);
        if (tries > 10) y = Math.max(130 * Z, fy - (150 + Math.random() * 260) * Z);
        const farEnough = tries > 25 || !lastSnack || Math.abs(x - lastSnack.x) > W * 0.22;
        const clear = !blocks.some(r => x > r.left && x < r.right && y > r.top && y < r.bottom);
        if (farEnough && clear) break;
      }
    }
    world.snack = { x, y, baseY: y, r: 17 * Z, eaten: false, seed: Math.floor(Math.random() * 999), born: clock };
    lastSnack = world.snack;
    stats.round = 0;
    updateHud();
  }

  // 页面上的 HTML 块（标题、便利贴、蜡笔盒、名牌），零食别放在它们后面
  function overlayRects(m) {
    const out = [];
    for (const id of ['title', 'hud', 'box', 'roster-wrap']) {
      const el = $(id);
      if (!el) continue;
      const r = el.getBoundingClientRect();
      if (r.width && r.height) out.push({ left: r.left - m, right: r.right + m, top: r.top - m, bottom: r.bottom + m });
    }
    return out;
  }

  // ---------- 示范线：一支看不见的手先画半条路 ----------
  function demoStartX() {
    const boxR = $('box').getBoundingClientRect().right;
    return Math.max(W * 0.1, boxR + 24 * Z);
  }
  function startDemo() {
    const fy = world.floorY;
    const a = { x: demoStartX(), y: fy + 1 };
    const run = Math.min(Math.max(W * 0.26, 170 * Z), W * 0.55);
    // 坡度别太陡，不然末端会被当成"墙"（末端斜率约为 rise/run × 1.55，要低于 1.15）
    const rise = Math.min(0.3 * (fy - 120 * Z), 260 * Z, run * 0.62);
    const b = { x: a.x + run, y: fy - rise };
    const c = { x: a.x + run * 0.45, y: fy - rise * 0.12 };
    const pts = [];
    for (let i = 0; i <= 40; i++) {
      const t = i / 40;
      pts.push({ x: (1 - t) * (1 - t) * a.x + 2 * (1 - t) * t * c.x + t * t * b.x, y: (1 - t) * (1 - t) * a.y + 2 * (1 - t) * t * c.y + t * t * b.y });
    }
    const line = world.beginLine('walk', { ink: false, life: 16, color: KINDS.walk.color, width: 7 * Z });
    demo = { pts, line, i: 0, t: 0, end: b, done: false, fade: 1 };
    placeSnack({ x: Math.min(W - 60 * Z, b.x + Math.max(W * 0.2, 150 * Z)), y: b.y - 60 * Z });
  }
  function updateDemo(dt) {
    if (!demo) return;
    if (!demo.done) {
      demo.t += dt;
      const want = Math.min(demo.pts.length, Math.floor(demo.t / 1.5 * demo.pts.length));
      while (demo.i < want) { const p = demo.pts[demo.i++]; demo.line.push(p.x, p.y); }
      if (demo.i >= demo.pts.length) { world.finishLine(demo.line); demo.done = true; }
    } else {
      demo.fade -= dt * 1.5;
      if (demo.fade <= 0 && hintDone) demo = null;
    }
  }

  // ---------- 输入 ----------
  function pos(e) { const r = canvas.getBoundingClientRect(); return { x: e.clientX - r.left, y: e.clientY - r.top }; }

  canvas.addEventListener('pointerdown', (e) => {
    if (e.pointerType === 'mouse' && e.button !== 0) return;
    if (!world || drawing || pressing) return;
    const p = pos(e);
    try { canvas.setPointerCapture(e.pointerId); } catch (err) { /* 有些浏览器不支持 */ }
    const pet = world.pickPet(p.x, p.y);
    if (pet) {
      pressing = { pet, x: p.x, y: p.y, hist: [{ x: p.x, y: p.y, t: performance.now() }], grabbed: false, offY: pet.y - p.y, id: e.pointerId };
      return;
    }
    if (world.inkOnPaper() >= maxInk - 4) { outOfInk(p); return; }
    const line = world.beginLine(kind, { ink: true, life: LINE_LIFE, color: KINDS[kind].color, width: 7 * Z });
    world.extendLine(line, p.x, p.y);
    drawing = { line, sx: p.x, sy: p.y, id: e.pointerId };
    e.preventDefault();
  });

  canvas.addEventListener('pointermove', (e) => {
    if (pressing && e.pointerId === pressing.id) {
      const p = pos(e);
      const pr = pressing;
      if (!pr.grabbed && Math.hypot(p.x - pr.x, p.y - pr.y) > 6) { pr.grabbed = true; pr.pet.grab(); }
      if (pr.grabbed) {
        pr.pet.x = Math.max(10, Math.min(W - 10, p.x));
        pr.pet.y = p.y + pr.offY;
        pr.hist.push({ x: p.x, y: p.y, t: performance.now() });
        if (pr.hist.length > 6) pr.hist.shift();
      }
      return;
    }
    if (!drawing || e.pointerId !== drawing.id) return;
    const evs = e.getCoalescedEvents ? e.getCoalescedEvents() : [e];
    for (const ev of (evs.length ? evs : [e])) {
      const p = pos(ev);
      drawing.sx += (p.x - drawing.sx) * 0.5;
      drawing.sy += (p.y - drawing.sy) * 0.5;
      if (world.inkOnPaper() >= maxInk) { outOfInk(p); endDraw(); return; }
      const add = world.extendLine(drawing.line, drawing.sx, drawing.sy, 7 * Z);
      stats.round += add; stats.used += add;
    }
  });

  function endDraw() {
    if (!drawing) return;
    world.finishLine(drawing.line);
    if (drawing.line.pts.length >= 3 && !hintDone) hintDone = true;
    drawing = null;
    updateHud();
  }
  function endPress(e) {
    const pr = pressing;
    if (!pr) return;
    if (pr.grabbed) {
      const h = pr.hist;
      let vx = 0, vy = 0;
      if (h.length >= 2) {
        const a = h[0], b = h[h.length - 1];
        const dt = Math.max(16, b.t - a.t) / 1000;
        vx = (b.x - a.x) / dt; vy = (b.y - a.y) / dt;
      }
      pr.pet.release(vx * 0.8, vy * 0.8);
    } else {
      pr.pet.poke();
      pop(pr.pet.x, pr.pet.y - pr.pet.h - 18 * Z, ['hey!', 'hehe', '?!', 'boop'][Math.floor(Math.random() * 4)], 20, '#555');
    }
    pressing = null;
  }
  function onUp(e) {
    if (pressing && e.pointerId === pressing.id) endPress(e);
    if (drawing && e.pointerId === drawing.id) {
      const p = pos(e);
      if (world.inkOnPaper() < maxInk) {
        const add = world.extendLine(drawing.line, p.x, p.y, 3 * Z);
        stats.round += add; stats.used += add;
      }
      endDraw();
    }
  }
  canvas.addEventListener('pointerup', onUp);
  canvas.addEventListener('pointercancel', onUp);
  canvas.addEventListener('contextmenu', (e) => e.preventDefault());

  let inkFlash = 0;
  function outOfInk(p) {
    if (clock - inkFlash < 0.8) return;
    inkFlash = clock;
    pop(p.x, p.y - 24 * Z, 'out of crayon! wait for the eraser…', 18, '#b33');
    const box = $('box');
    box.classList.remove('empty'); void box.offsetWidth; box.classList.add('empty');
  }

  // ---------- 蜡笔盒 ----------
  function selectKind(k) {
    if (!KINDS[k]) return;
    kind = k;
    for (const b of document.querySelectorAll('.crayon')) b.classList.toggle('sel', b.dataset.kind === k);
    const c = KINDS[k].color;
    const svg = "<svg xmlns='http://www.w3.org/2000/svg' width='32' height='32' viewBox='0 0 32 32'>" +
      "<g transform='rotate(40 16 16)'><path d='M16 1 L20 9 L12 9 Z' fill='" + c + "'/><rect x='12' y='9' width='8' height='22' rx='1' fill='" + c + "'/>" +
      "<rect x='12' y='14' width='8' height='9' fill='white' opacity='.75'/></g></svg>";
    canvas.style.cursor = 'url("data:image/svg+xml;utf8,' + encodeURIComponent(svg) + '") 6 4, crosshair';
  }
  for (const b of document.querySelectorAll('.crayon')) {
    b.style.setProperty('--c', KINDS[b.dataset.kind].color);
    b.addEventListener('click', () => selectKind(b.dataset.kind));
  }
  window.addEventListener('keydown', (e) => {
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.key === '1') selectKind('walk');
    else if (e.key === '2') selectKind('ice');
    else if (e.key === '3') selectKind('boing');
    else if (e.key === 'e' || e.key === 'E') { world.eraseAll(); pop(W / 2, H * 0.4, 'scrub scrub scrub', 26, '#d0708a'); }
  });

  // ---------- 名牌：点一下再空投一只 ----------
  function buildRoster() {
    const box = $('roster');
    box.innerHTML = '';
    for (const sp of species) {
      const b = document.createElement('button');
      b.className = 'friend';
      b.title = 'drop another ' + sp.name;
      b.style.setProperty('--pc', sp.color);
      const c = document.createElement('canvas');
      c.width = c.height = 96;
      sp.drawThumb(c);
      const label = document.createElement('span');
      label.textContent = sp.name;
      const n = document.createElement('i');
      n.className = 'count';
      b.append(c, label, n);
      b.addEventListener('click', () => {
        if (world.pets.length >= MAX_PETS) { pop(W / 2, 120 * Z, 'the paper is full!', 22, '#b33'); return; }
        const pet = world.addPet(sp, 60 * Z + Math.random() * (W - 120 * Z), -30 * Z, { parachute: true });
        pop(pet.x, 60 * Z, 'whee!', 22, sp.color);
        updateHud();
      });
      box.appendChild(b);
    }
  }

  function updateHud() {
    $('snacks').textContent = String(stats.snacks);
    $('used').textContent = String(Math.round(stats.used));
    $('round').textContent = String(Math.round(stats.round));
    const counts = new Map();
    for (const p of world.pets) counts.set(p.species, (counts.get(p.species) || 0) + 1);
    const items = $('roster').children;
    for (let i = 0; i < species.length && i < items.length; i++) {
      const n = counts.get(species[i]) || 0;
      items[i].querySelector('.count').textContent = n > 1 ? '×' + n : '';
    }
  }

  // ---------- 小特效 ----------
  function pop(x, y, str, size, color) {
    pops.push({ x, y, str, size: size * Z, color, t: 0, life: 1.6, rot: (Math.random() - 0.5) * 0.25 });
  }
  function burst(x, y, n, colors, speed) {
    for (let i = 0; i < n; i++) {
      const a = Math.random() * Math.PI * 2, v = (0.4 + Math.random()) * speed * Z;
      parts.push({ x, y, vx: Math.cos(a) * v, vy: Math.sin(a) * v - 200 * Z, g: 700, life: 1 + Math.random() * 0.6, t: 0, c: colors[i % colors.length], kind: 'dash', rot: Math.random() * 6, vr: (Math.random() - 0.5) * 12 });
    }
  }
  function crumbs(x, y) {
    parts.push({ x: x + (Math.random() - 0.5) * 10 * Z, y, vx: (Math.random() - 0.5) * 60 * Z, vy: -Math.random() * 60 * Z, g: 600, life: 0.7, t: 0, c: Math.random() < 0.5 ? '#e7a0b0' : '#9b8f86', kind: 'dot', rot: 0, vr: 0 });
  }

  function handleEvents() {
    for (const e of world.events) {
      if (e.type === 'eat') {
        stats.snacks++;
        pop(e.x, e.y - 30 * Z, 'NOM!', 40, '#c0392b');
        pop(e.x, e.y + 4 * Z, Math.round(stats.round) + ' crayon', 18, '#6b5a4a');
        burst(e.x, e.y, 36, CONFETTI, 320);
        for (const p of world.pets) if (p !== e.pet) p.cheer();
        world.snack = null;
        snackTimer = 1.8;
        hintDone = true;
        updateHud();
      } else if (e.type === 'boing') {
        if (Math.random() < 0.5) pop(e.x, e.y - 10 * Z, Math.random() < 0.5 ? 'boing!' : 'BOING', 20, KINDS.boing.color);
      } else if (e.type === 'zzz') {
        pops.push({ x: e.pet.x + e.pet.dir * e.pet.w * 0.4, y: e.pet.y - e.pet.h, str: 'z', size: (14 + Math.random() * 8) * Z, color: '#6c7fb8', t: 0, life: 1.8, rot: 0, drift: 18 });
      } else if (e.type === 'bonk') {
        pop(e.pet.x, e.pet.y - e.pet.h - 14 * Z, '@#%!', 22, '#555');
      }
    }
    world.events.length = 0;
  }

  // ---------- 主循环 ----------
  let last = performance.now();
  function frame(now) {
    const dt = Math.min(1 / 30, Math.max(0, (now - last) / 1000));
    last = now;
    tick(dt);
    render();
    requestAnimationFrame(frame);
  }

  function tick(dt) {
    clock += dt;
    boilT += dt;
    if (boilT > 0.12) { boilT = 0; boil = (boil + 1) % 1000; }

    updateDemo(dt);
    world.update(dt);
    handleEvents();
    if (snackTimer > 0) { snackTimer -= dt; if (snackTimer <= 0) placeSnack(); }
    if (world.snack) world.snack.y = world.snack.baseY + Math.sin(clock * 2.2) * 4 * Z;
    if (hintDone) hintAlpha = Math.max(0, hintAlpha - dt * 0.7);

    for (const l of world.lines) if (l.state === 'erasing' && Math.random() < dt * (l.kind === 'deco' ? 10 : 30)) { const h = l.head(); if (h) crumbs(h.x, h.y); }
    for (const p of parts) { p.t += dt; p.vy += p.g * Z * dt; p.x += p.vx * dt; p.y += p.vy * dt; p.rot += p.vr * dt; }
    for (let i = parts.length - 1; i >= 0; i--) if (parts[i].t > parts[i].life) parts.splice(i, 1);
    for (const p of pops) p.t += dt;
    for (let i = pops.length - 1; i >= 0; i--) if (pops[i].t > pops[i].life) pops.splice(i, 1);

    const ink = Math.max(0, 1 - world.inkOnPaper() / maxInk);
    $('box').style.setProperty('--ink', ink.toFixed(3));
    if (drawing) $('round').textContent = String(Math.round(stats.round));
  }

  function render() {
    ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    ctx.drawImage(paper, 0, 0, W, H);

    // ---- 蜡笔层 ----
    lctx.setTransform(1, 0, 0, 1, 0, 0);
    lctx.clearRect(0, 0, layer.width, layer.height);
    lctx.setTransform(DPR, 0, 0, DPR, 0, 0);
    R.drawDecor(lctx, decor, clock, boil, Z, W, H, world.floorY);

    for (const l of world.lines) {
      if (l.kind === 'prop') continue;
      const isFloor = l.kind === 'floor';
      R.drawLine(lctx, l, {
        color: isFloor ? FLOOR_COLOR : (l.color || KINDS[l.kind] && KINDS[l.kind].color || '#444'),
        width: isFloor ? 8 * Z : (l.width || 7 * Z),
        amp: (isFloor ? 1.2 : l.kind === 'deco' ? 0.6 : 0.8) * Z,
        boil: isFloor || l.kind === 'deco' ? boil : (l.state === 'drawing' ? 0 : boil),
        time: world.time, Z,
      });
    }

    const s = world.snack;
    if (s) {
      const born = Math.min(1, (clock - s.born) * 3);
      R.drawCookie(lctx, s.x, s.y, s.r * (0.3 + 0.7 * born), s.seed, boil, clock, Z);
      if (stats.snacks < 2) {
        const side = s.x > W - 120 * Z ? -1 : 1; // 太靠右就把标签写在左边
        R.text(lctx, 'snack!', s.x + side * 30 * Z, s.y - 34 * Z, 22 * Z, '#c0392b', side > 0 ? 'left' : 'right', -0.12 * side);
        R.crayon(lctx, [{ x: s.x + side * 30 * Z, y: s.y - 24 * Z }, { x: s.x + side * 18 * Z, y: s.y - 16 * Z }], '#c0392b', 2.5 * Z, boil, 0.6 * Z);
      }
    }

    // 开场提示
    if (hintAlpha > 0) {
      lctx.globalAlpha = hintAlpha;
      const big = Math.min(42 * Z, W / 13);
      R.text(lctx, 'draw a line.', W / 2, H * 0.3, big, '#3b3355', 'center', -0.03);
      R.text(lctx, 'they will walk on it.', W / 2 + 20 * Z, H * 0.3 + big * 1.1, big * 0.8, '#3b3355', 'center', -0.03);
      if (demo && demo.done) {
        R.text(lctx, 'finish the road ↗', demo.end.x + 8 * Z, demo.end.y - 34 * Z, 20 * Z, '#4a3f8c', 'right', -0.08);
      }
      lctx.globalAlpha = 1;
    }

    for (const p of pops) {
      const k = p.t / p.life;
      const sc = k < 0.15 ? 0.6 + k / 0.15 * 0.4 : 1;
      R.text(lctx, p.str, p.x + (p.drift ? Math.sin(p.t * 3) * 6 : 0), p.y - p.t * (p.drift || 30) * Z, p.size * sc, p.color, 'center', p.rot, Math.min(1, (1 - k) * 2.5));
    }

    // 蜡笔颗粒
    lctx.setTransform(1, 0, 0, 1, 0, 0);
    lctx.globalCompositeOperation = 'destination-out';
    lctx.fillStyle = grainPattern;
    lctx.fillRect(0, 0, layer.width, layer.height);
    lctx.globalCompositeOperation = 'source-over';
    ctx.drawImage(layer, 0, 0, W, H);

    // ---- 宠物 ----
    for (const p of world.pets) {
      const x = Math.round(p.x * DPR) / DPR, y = Math.round(p.y * DPR) / DPR;
      p.species.draw(ctx, p.pose, p.poseT, x, y, p.dir, Z);
      if (p.doodle) R.drawCrayonStick(ctx, p.doodle.tip.x, p.doodle.tip.y, p.species.color, Z, 0.55, p.dir > 0 ? 0.5 : -0.5);
    }

    // ---- 橡皮擦、示范的手、碎屑 ----
    for (const l of world.lines) {
      if (l.state !== 'erasing') continue;
      const h = l.head();
      if (h) R.drawEraser(ctx, h.x, h.y, h.ang || 0, Z, clock + l.id, l.kind === 'deco');
    }
    if (demo && !demo.done && demo.i > 0) {
      const p = demo.pts[Math.min(demo.i, demo.pts.length) - 1];
      R.drawCrayonStick(ctx, p.x, p.y, KINDS.walk.color, Z, 1.6);
    } else if (demo && demo.fade > 0) {
      ctx.globalAlpha = demo.fade;
      R.drawCrayonStick(ctx, demo.end.x + (1 - demo.fade) * 80 * Z, demo.end.y - (1 - demo.fade) * 120 * Z, KINDS.walk.color, Z, 1.6);
      ctx.globalAlpha = 1;
    }
    for (const p of parts) {
      const a = Math.min(1, (p.life - p.t) * 3);
      ctx.globalAlpha = a;
      ctx.fillStyle = p.c;
      if (p.kind === 'dot') { ctx.fillRect(p.x, p.y, 2.5 * Z, 2.5 * Z); }
      else {
        ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(p.rot);
        ctx.fillRect(-5 * Z, -1.6 * Z, 10 * Z, 3.2 * Z);
        ctx.restore();
      }
    }
    ctx.globalAlpha = 1;
  }

  // 控制台调试用：CW.debug().world
  CW.debug = () => ({
    world, species, stats, demo,
    // 后台标签页里 rAF 不跑时，手动快进
    run(seconds) { for (let t = 0; t < seconds; t += 1 / 60) tick(1 / 60); render(); },
    draw(pts, k) {
      const l = world.beginLine(k || kind, { ink: true, life: LINE_LIFE, color: KINDS[k || kind].color, width: 7 * Z });
      for (const p of pts) l.push(p[0], p[1]);
      world.finishLine(l);
      return l;
    },
  });

  // ---------- 启动 ----------
  function fail(msg) {
    const el = $('loading');
    el.textContent = msg;
    el.classList.add('error');
  }

  async function boot() {
    resize();
    window.addEventListener('resize', resize);
    selectKind('walk');
    requestAnimationFrame((t) => { last = t; frame(t); });
    try {
      species = await CW.loadPets('../../pets/pets.json');
    } catch (e) {
      console.error(e);
      fail('the pets are hiding (could not load pets.json). Serve the Website/ folder over http and reload.');
      return;
    }
    if (!species.length) { fail('no pets found in pets.json'); return; }
    $('loading').classList.add('gone');
    setTimeout(() => { $('loading').style.display = 'none'; }, 800);
    buildRoster();
    setTimeout(buildProps, 60);
    // 每个物种先来一只，从天上降落
    const order = species.slice();
    if (order.length === 1) order.push(order[0]);
    // 开场都降落在示范坡道的起点附近，往右走正好走上坡道
    const x0 = demoStartX();
    order.forEach((sp, i) => {
      const x = x0 - 10 * Z + (i % 4) * 34 * Z;
      const p = world.addPet(sp, x, H * 0.25 - i * 60 * Z, { parachute: true });
      p.dir = 1;
    });
    setTimeout(startDemo, 900);
    updateHud();
  }
  boot();
})(window.CW = window.CW || {});
