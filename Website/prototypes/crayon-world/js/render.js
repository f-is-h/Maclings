/*
 * 蜡笔画法：纸张、蜡笔颗粒、抖动描边、橡皮擦、饼干、小装饰。
 * 所有"手绘"的东西每 ~120ms 换一次抖动种子（boil），看起来像逐帧手画的动画。
 */
(function (CW) {
  'use strict';

  const FONT = '"Marker Felt", "Chalkboard SE", "Comic Sans MS", "Bradley Hand", cursive';

  function hash(n) {
    n = (n ^ 61) ^ (n >>> 16);
    n = (n + (n << 3)) | 0;
    n = n ^ (n >>> 4);
    n = Math.imul(n, 0x27d4eb2d);
    n = n ^ (n >>> 15);
    return (n >>> 0) / 4294967296;
  }
  const jit = (i, seed, k) => (hash((i * 131 + seed * 7919 + k * 17) | 0) - 0.5) * 2;

  // ---------- 纸 ----------
  function makePaper(W, H, dpr, Z) {
    const c = document.createElement('canvas');
    c.width = Math.round(W * dpr); c.height = Math.round(H * dpr);
    const g = c.getContext('2d');
    g.setTransform(dpr, 0, 0, dpr, 0, 0);
    g.fillStyle = '#f6eedc';
    g.fillRect(0, 0, W, H);

    // 纸纹：一块噪点小图平铺
    const t = document.createElement('canvas');
    t.width = t.height = 128;
    const tg = t.getContext('2d');
    const img = tg.createImageData(128, 128);
    for (let i = 0; i < img.data.length; i += 4) {
      const v = Math.random();
      img.data[i] = 110; img.data[i + 1] = 80; img.data[i + 2] = 40;
      img.data[i + 3] = v > 0.5 ? (v - 0.5) * 34 : 0;
    }
    tg.putImageData(img, 0, 0);
    g.fillStyle = g.createPattern(t, 'repeat');
    g.fillRect(0, 0, W, H);

    // 纤维
    g.lineWidth = 0.7;
    const n = Math.round(W * H / 4500);
    for (let i = 0; i < n; i++) {
      const x = Math.random() * W, y = Math.random() * H, a = Math.random() * Math.PI, l = 4 + Math.random() * 14;
      g.strokeStyle = Math.random() < 0.5 ? 'rgba(130,100,60,0.09)' : 'rgba(255,255,255,0.5)';
      g.beginPath();
      g.moveTo(x, y);
      g.quadraticCurveTo(x + Math.cos(a) * l * 0.5 + 3, y + Math.sin(a) * l * 0.5 - 2, x + Math.cos(a) * l, y + Math.sin(a) * l);
      g.stroke();
    }

    // 四周发暗
    const vg = g.createRadialGradient(W / 2, H / 2, Math.min(W, H) * 0.35, W / 2, H / 2, Math.max(W, H) * 0.75);
    vg.addColorStop(0, 'rgba(120,90,40,0)');
    vg.addColorStop(1, 'rgba(120,90,40,0.16)');
    g.fillStyle = vg;
    g.fillRect(0, 0, W, H);

    // 速写本的线圈
    const step = 34 * Z;
    for (let x = step * 0.8; x < W - step * 0.5; x += step) {
      g.fillStyle = 'rgba(60,45,30,0.75)';
      g.beginPath();
      g.ellipse(x, 20 * Z, 4.2 * Z, 4.2 * Z, 0, 0, Math.PI * 2);
      g.fill();
      const grad = g.createLinearGradient(x - 6 * Z, 0, x + 6 * Z, 0);
      grad.addColorStop(0, '#6d727a'); grad.addColorStop(0.5, '#e8ebef'); grad.addColorStop(1, '#80858d');
      g.strokeStyle = grad;
      g.lineWidth = 3 * Z;
      g.lineCap = 'round';
      g.beginPath();
      g.moveTo(x - 1 * Z, 20 * Z);
      g.bezierCurveTo(x - 9 * Z, 12 * Z, x - 8 * Z, -2 * Z, x + 1 * Z, -3 * Z);
      g.stroke();
    }
    return c;
  }

  // ---------- 蜡笔颗粒（destination-out 打在线条层上）----------
  function makeGrain() {
    const S = 180;
    const t = document.createElement('canvas');
    t.width = t.height = S;
    const g = t.getContext('2d');
    const img = g.createImageData(S, S);
    const rowN = [];
    for (let y = 0; y < S; y++) rowN.push(Math.random());
    for (let y = 0; y < S; y++) {
      for (let x = 0; x < S; x++) {
        // 纸张"齿"：横向略有连贯的噪点，让蜡笔留下断断续续的白点
        const v = Math.random() * 0.68 + rowN[y] * 0.18 + rowN[(y + 3) % S] * 0.14;
        const i = (y * S + x) * 4;
        img.data[i + 3] = v > 0.62 ? Math.min(255, (v - 0.62) * 900) : 0;
      }
    }
    g.putImageData(img, 0, 0);
    return t;
  }

  // ---------- 描边 ----------
  function path(g, pts, seed, amp, ox, oy, k) {
    g.beginPath();
    for (let i = 0; i < pts.length; i++) {
      const p = pts[i];
      const x = p.x + jit(i, seed, k) * amp + ox, y = p.y + jit(i, seed, k + 1) * amp + oy;
      if (i === 0) g.moveTo(x, y); else g.lineTo(x, y);
    }
  }
  function crayon(g, pts, color, width, seed, amp, alpha) {
    if (pts.length < 2) {
      if (pts.length === 1) { g.fillStyle = color; g.beginPath(); g.arc(pts[0].x, pts[0].y, width / 2, 0, 7); g.fill(); }
      return;
    }
    const a0 = g.globalAlpha;
    g.lineCap = 'round';
    g.lineJoin = 'round';
    g.strokeStyle = color;
    g.globalAlpha = a0 * 0.9 * (alpha === undefined ? 1 : alpha);
    g.lineWidth = width;
    path(g, pts, seed, amp * 0.5, 0, 0, 1); g.stroke();
    g.globalAlpha = a0 * 0.55 * (alpha === undefined ? 1 : alpha);
    g.lineWidth = width * 0.55;
    path(g, pts, seed, amp * 1.3, width * 0.18, -width * 0.14, 5); g.stroke();
    g.lineWidth = width * 0.35;
    path(g, pts, seed, amp * 1.6, -width * 0.2, width * 0.18, 9); g.stroke();
    g.globalAlpha = a0;
  }

  function drawLine(g, line, opts) {
    let pts = line.visible();
    if (!pts.length) return;
    // 弹跳线被踩时晃一下
    if (line.wob) {
      const dt = opts.time - line.wob.t;
      if (dt > 1.2) line.wob = null;
      else {
        const A = 12 * opts.Z * Math.exp(-dt * 5) * Math.sin(dt * 34);
        const R = 80 * opts.Z;
        pts = pts.map(p => {
          const d = Math.abs(p.x - line.wob.x);
          return d < R ? { x: p.x, y: p.y + A * (1 - d / R) * (1 - d / R) } : p;
        });
      }
    }
    let alpha = 1;
    if (line.state === 'alive' && line.life !== Infinity && line.life - line.age < 1.5) {
      alpha = 0.55 + 0.45 * Math.abs(Math.cos((line.life - line.age) * 7));
    }
    crayon(g, pts, opts.color, opts.width, line.seed + opts.boil, opts.amp, alpha);
    if (line.kind === 'ice') {
      // 冰：白色小反光
      g.strokeStyle = 'rgba(255,255,255,0.9)';
      g.lineWidth = 1.6 * opts.Z;
      for (let i = 2; i < pts.length - 1; i += 5) {
        const p = pts[i];
        g.beginPath(); g.moveTo(p.x - 3 * opts.Z, p.y - 1); g.lineTo(p.x + 3 * opts.Z, p.y - 1); g.stroke();
      }
    } else if (line.kind === 'boing') {
      // 弹簧：线下面一串小圈
      g.strokeStyle = opts.color;
      g.lineWidth = 1.5 * opts.Z;
      g.globalAlpha = 0.6 * alpha;
      for (let i = 1; i < pts.length - 1; i += 2) {
        const p = pts[i];
        g.beginPath(); g.arc(p.x, p.y + 6 * opts.Z, 3 * opts.Z, 0, Math.PI * 2); g.stroke();
      }
      g.globalAlpha = 1;
    }
  }

  // ---------- 装饰（孩子画的太阳、云、草地）----------
  function makeDecor(W, H, Z, floorY) {
    const d = { clouds: [], grass: [], flowers: [], hatch: [] };
    const nc = W > 900 ? 3 : 2;
    for (let i = 0; i < nc; i++) {
      d.clouds.push({ x: (i + 0.3 + Math.random() * 0.4) * W / nc, y: (70 + Math.random() * 120) * Z, s: (0.8 + Math.random() * 0.5) * Z, v: 4 + Math.random() * 6, seed: i * 97 });
    }
    for (let x = -10; x < W + 20; x += 9 * Z) {
      d.hatch.push([{ x, y: floorY + 6 * Z }, { x: x - 22 * Z, y: H + 4 }]);
    }
    for (let x = 10; x < W; x += (16 + Math.random() * 22) * Z) {
      const h = (5 + Math.random() * 6) * Z;
      d.grass.push([{ x: x - 4 * Z, y: floorY + 4 * Z }, { x: x - 2 * Z, y: floorY + 4 * Z - h }, { x, y: floorY + 4 * Z }, { x: x + 2 * Z, y: floorY + 4 * Z - h * 0.8 }, { x: x + 4 * Z, y: floorY + 4 * Z }]);
    }
    for (let x = 40 * Z; x < W; x += (110 + Math.random() * 160) * Z) {
      d.flowers.push({ x, y: floorY + (16 + Math.random() * 18) * Z, c: ['#f06aa0', '#f3c13a', '#ffffff', '#b38be8'][Math.floor(Math.random() * 4)] });
    }
    d.sun = { x: W - 64 * Z, y: 78 * Z, r: 26 * Z };
    return d;
  }

  function drawDecor(g, d, t, boil, Z, W, H, floorY) {
    // 草地填色：斜线排线
    g.globalAlpha = 0.35;
    for (let i = 0; i < d.hatch.length; i++) crayon(g, d.hatch[i], '#7cc35a', 5 * Z, i * 13 + boil, 1.4 * Z);
    g.globalAlpha = 1;
    for (let i = 0; i < d.grass.length; i++) crayon(g, d.grass[i], '#4f9a36', 2.4 * Z, i * 7 + boil, 0.8 * Z);
    for (let i = 0; i < d.flowers.length; i++) {
      const f = d.flowers[i];
      const pts = [];
      for (let k = 0; k <= 10; k++) {
        const a = k / 10 * Math.PI * 2;
        const r = (k % 2 ? 2 : 5) * Z;
        pts.push({ x: f.x + Math.cos(a) * r, y: f.y + Math.sin(a) * r });
      }
      crayon(g, pts, f.c, 3 * Z, i * 31 + boil, 0.6 * Z);
    }
    // 太阳
    const s = d.sun;
    const sun = [];
    for (let k = 0; k <= 22; k++) { const a = k / 22 * Math.PI * 2; sun.push({ x: s.x + Math.cos(a) * s.r, y: s.y + Math.sin(a) * s.r }); }
    g.globalAlpha = 0.5;
    g.fillStyle = '#ffd34d';
    g.beginPath(); g.arc(s.x, s.y, s.r * 0.95, 0, 7); g.fill();
    g.globalAlpha = 1;
    crayon(g, sun, '#f5a524', 5 * Z, 3 + boil, 1.2 * Z);
    for (let k = 0; k < 10; k++) {
      const a = k / 10 * Math.PI * 2 + t * 0.15;
      const r0 = s.r * 1.3, r1 = s.r * (1.75 + 0.12 * Math.sin(t * 3 + k));
      crayon(g, [{ x: s.x + Math.cos(a) * r0, y: s.y + Math.sin(a) * r0 }, { x: s.x + Math.cos(a) * r1, y: s.y + Math.sin(a) * r1 }], '#f5a524', 4 * Z, k * 5 + boil, 1 * Z);
    }
    // 云：慢慢飘
    for (const c of d.clouds) {
      c.x += c.v * (1 / 60);
      if (c.x > W + 120 * Z) c.x = -120 * Z;
      const pts = [];
      const bumps = [[-40, 0, 22], [-14, -14, 24], [16, -10, 22], [38, 2, 18]];
      for (const b of bumps) {
        for (let k = 0; k <= 8; k++) {
          const a = Math.PI + k / 8 * Math.PI;
          pts.push({ x: c.x + (b[0] + Math.cos(a) * b[2]) * c.s, y: c.y + (b[1] + Math.sin(a) * b[2] * 0.85) * c.s });
        }
      }
      pts.push({ x: c.x + 56 * c.s, y: c.y + 8 * c.s }, { x: c.x - 62 * c.s, y: c.y + 8 * c.s }, pts[0]);
      g.globalAlpha = 0.85;
      crayon(g, pts, '#7fb8e0', 3.4 * Z, c.seed + boil, 1 * Z);
      g.globalAlpha = 1;
    }
  }

  // ---------- 饼干 ----------
  function drawCookie(g, x, y, r, seed, boil, t, Z) {
    const pts = [];
    for (let k = 0; k <= 22; k++) {
      const a = k / 22 * Math.PI * 2;
      const rr = r * (1 + 0.06 * Math.sin(a * 5 + seed));
      pts.push({ x: x + Math.cos(a) * rr, y: y + Math.sin(a) * rr });
    }
    g.fillStyle = '#e2ac68';
    g.beginPath(); g.arc(x, y, r * 0.96, 0, 7); g.fill();
    // 排线
    g.save();
    g.beginPath(); g.arc(x, y, r * 0.95, 0, 7); g.clip();
    for (let k = -4; k <= 4; k++) {
      crayon(g, [{ x: x + k * r * 0.28 - r, y: y + r }, { x: x + k * r * 0.28 + r, y: y - r }], '#c98840', 3 * Z, k + boil, 1 * Z, 0.5);
    }
    g.restore();
    crayon(g, pts, '#8d5626', 3.6 * Z, seed + boil, 1 * Z);
    const chips = [[-0.4, -0.3], [0.3, -0.45], [0.1, 0.1], [-0.25, 0.42], [0.48, 0.3]];
    g.fillStyle = '#4a2a14';
    for (let i = 0; i < chips.length; i++) {
      const c = chips[i];
      g.beginPath();
      g.ellipse(x + c[0] * r + jit(i, boil, 3) * Z, y + c[1] * r + jit(i, boil, 4) * Z, 3.4 * Z, 2.6 * Z, i, 0, 7);
      g.fill();
    }
    // 闪光
    for (let k = 0; k < 3; k++) {
      const a = t * 1.3 + k * 2.1;
      const sx = x + Math.cos(a) * r * 1.7, sy = y + Math.sin(a) * r * 1.5;
      const l = (3 + 2 * Math.sin(t * 6 + k)) * Z;
      crayon(g, [{ x: sx - l, y: sy }, { x: sx + l, y: sy }], '#f0b323', 2 * Z, k + boil, 0.4 * Z);
      crayon(g, [{ x: sx, y: sy - l }, { x: sx, y: sy + l }], '#f0b323', 2 * Z, k + 5 + boil, 0.4 * Z);
    }
  }

  // ---------- 橡皮擦 ----------
  function drawEraser(g, x, y, ang, Z, t, small) {
    const k = small ? 0.6 : 1;
    const w = 30 * Z * k, h = 15 * Z * k;
    const rub = Math.sin(t * 38) * 3 * Z * k;
    g.save();
    g.translate(x, y);
    g.rotate(ang + 0.25);
    g.translate(rub, -h * 0.35);
    g.fillStyle = 'rgba(0,0,0,0.12)';
    roundRect(g, -w / 2 + 2, -h / 2 + 3, w, h, 4 * Z * k); g.fill();
    g.fillStyle = '#f3a3b6';
    roundRect(g, -w / 2, -h / 2, w, h, 4 * Z * k); g.fill();
    g.fillStyle = '#3f6fcf';
    g.fillRect(-w * 0.05, -h / 2, w * 0.4, h);
    g.fillStyle = 'rgba(255,255,255,0.35)';
    g.fillRect(-w / 2 + 3 * Z * k, -h / 2 + 2 * Z * k, w * 0.35, 2 * Z * k);
    g.restore();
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

  // ---------- 蜡笔本体（笔尖在 x,y）----------
  function drawCrayonStick(g, x, y, color, Z, scale, ang) {
    const s = (scale || 1) * Z;
    g.save();
    g.translate(x, y);
    g.rotate(ang === undefined ? -0.75 : ang);
    // 笔尖朝下：局部坐标里笔身沿 -y 方向
    g.fillStyle = color;
    g.beginPath();
    g.moveTo(0, 0); g.lineTo(-4.5 * s, -10 * s); g.lineTo(4.5 * s, -10 * s); g.closePath(); g.fill();
    g.fillRect(-4.5 * s, -46 * s, 9 * s, 37 * s);
    g.fillStyle = 'rgba(255,255,255,0.75)';
    g.fillRect(-4.5 * s, -38 * s, 9 * s, 18 * s);
    g.fillStyle = color;
    g.fillRect(-4.5 * s, -34 * s, 9 * s, 2 * s);
    g.fillRect(-4.5 * s, -26 * s, 9 * s, 2 * s);
    g.fillStyle = 'rgba(0,0,0,0.15)';
    g.fillRect(1.5 * s, -46 * s, 3 * s, 37 * s);
    g.restore();
  }

  function text(g, str, x, y, size, color, align, rot, alpha) {
    g.save();
    g.translate(x, y);
    if (rot) g.rotate(rot);
    g.globalAlpha = alpha === undefined ? 1 : alpha;
    g.font = size + 'px ' + FONT;
    g.textAlign = align || 'center';
    g.textBaseline = 'middle';
    g.fillStyle = color;
    g.fillText(str, 0, 0);
    g.globalAlpha *= 0.5;
    g.fillText(str, 1, -0.8);
    g.restore();
  }

  CW.Render = { makePaper, makeGrain, crayon, drawLine, makeDecor, drawDecor, drawCookie, drawEraser, drawCrayonStick, text, FONT, jit };
})(window.CW = window.CW || {});
