/*
 * 通用宠物加载与播放。
 * 只认 pets.json → <id>/pet.json 的格式，代码里不出现任何具体宠物的名字。
 * 每个物种的动画集合可以不同：缺什么就按 CHAINS 往下找退路，最后实在没有就画一团蜡笔球。
 * 精灵图按需加载（一张表解码后可能有几十 MB），先加载 idle / walk / fall，其余用到时再加载。
 */
(function (CW) {
  'use strict';

  // 逻辑姿势 → 依次尝试的动画。对象形式带"缺动画时的变换"。
  const CHAINS = {
    idle: ['idle'],
    walk: ['walk', 'run', 'idle'],
    run: ['run', 'walk', 'idle'],
    jump: ['jump', 'fall', 'idle'],
    fall: ['fall', 'jump', 'dragged', 'idle'],
    land: ['land', 'idle'],
    parachute: ['parachute', 'fall', 'idle'],
    climb: ['climb', { name: 'walk', rot: -0.12 }, { name: 'idle', rot: -0.12 }],
    hang: ['hang', { name: 'dragged', flipV: true }, { name: 'idle', flipV: true }],
    dragged: ['dragged', 'fall', 'idle'],
    dizzy: ['dizzy', 'gesture.hurt', 'gesture.confused', 'idle'],
    sleep: ['sleep', 'idle'],
    eat: ['gesture.eat', 'gesture.cheer', 'gesture.excited', 'gesture.laugh', 'idle'],
    cheer: ['gesture.cheer', 'gesture.excited', 'gesture.laugh', 'gesture.wave', 'gesture.peace', 'idle'],
    poke: ['gesture.laugh', 'gesture.hurt', 'gesture.angry', 'gesture.confused', 'idle'],
  };
  const EAGER = ['idle', 'walk', 'fall'];
  const CORE = ['parachute', 'jump', 'land', 'climb', 'hang', 'run', 'dragged', 'dizzy', 'sleep', 'gesture.eat', 'gesture.cheer'];

  const num = (v, d) => (typeof v === 'number' && isFinite(v) ? v : d);

  function hashHue(s) {
    let h = 0;
    for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) >>> 0;
    return h % 360;
  }

  class Species {
    constructor(entry, def, url) {
      this.id = String(def.id || entry.id || 'pet');
      this.name = String(def.name || entry.name || this.id);
      this.url = url;
      const cell = def.cell || {};
      this.cell = { w: num(cell.w, 160), h: num(cell.h, 200) };
      const foot = def.foot || {};
      this.foot = { x: num(foot.x, this.cell.w / 2), y: num(foot.y, this.cell.h * 0.8) };
      const body = def.body || {};
      this.body = { w: num(body.width, 48), h: num(body.height, 48) };
      this.pixelated = def.pixelated !== false;
      const p = def.personality || {};
      this.personality = {
        walkSpeed: num(p.walkSpeed, 50),
        adventurousness: num(p.adventurousness, 1),
        curiosity: num(p.curiosity, 1),
        playfulness: num(p.playfulness, 1),
        sleepiness: num(p.sleepiness, 1),
        sociability: num(p.sociability, 1),
      };
      this.anims = new Map();
      for (const a of (Array.isArray(def.anims) ? def.anims : [])) {
        if (!a || typeof a.name !== 'string' || typeof a.file !== 'string') continue;
        const frames = Math.max(1, Math.floor(num(a.frames, 1)));
        this.anims.set(a.name, {
          name: a.name,
          src: new URL(a.file, url).href,
          frames,
          cols: Math.max(1, Math.floor(num(a.cols, frames))),
          fps: num(a.fps, 12) || 12,
          loop: a.loop !== false,
          img: null, sw: 0, sh: 0,
          state: 'cold', promise: null,
        });
      }
      this.gestures = [...this.anims.keys()].filter(n => n.indexOf('gesture.') === 0);
      this.color = 'hsl(' + hashHue(this.id) + ',70%,50%)';
    }

    has(name) { return this.anims.has(name); }
    ready(name) { const a = this.anims.get(name); return !!a && a.state === 'ok'; }

    ensure(name) {
      const a = this.anims.get(name);
      if (!a) return Promise.resolve(false);
      if (a.promise) return a.promise;
      a.state = 'loading';
      a.promise = new Promise((resolve) => {
        const img = new Image();
        img.decoding = 'async';
        img.onload = () => {
          const rows = Math.ceil(a.frames / a.cols);
          a.sw = img.naturalWidth / a.cols;
          a.sh = img.naturalHeight / rows;
          a.img = img;
          a.state = 'ok';
          resolve(true);
        };
        img.onerror = () => { a.state = 'fail'; resolve(false); };
        img.src = a.src;
      });
      return a.promise;
    }

    chain(pose) { return CHAINS[pose] || [pose, 'idle']; }

    // 找到这一帧能画的动画；排在前面但还没加载的顺手开始加载
    resolve(pose) {
      for (const step of this.chain(pose)) {
        const s = typeof step === 'string' ? { name: step } : step;
        const a = this.anims.get(s.name);
        if (!a) continue;
        if (a.state === 'ok') return { a, fx: s };
        if (a.state === 'cold') this.ensure(s.name);
      }
      for (const a of this.anims.values()) if (a.state === 'ok') return { a, fx: {} };
      return null;
    }

    // 动作时长：按退路链里第一个存在的动画算
    duration(pose) {
      for (const step of this.chain(pose)) {
        const a = this.anims.get(typeof step === 'string' ? step : step.name);
        if (a) return a.frames / a.fps;
      }
      return 1;
    }

    frameIndex(a, t) {
      const i = Math.floor(t * a.fps);
      return a.loop ? ((i % a.frames) + a.frames) % a.frames : Math.min(a.frames - 1, Math.max(0, i));
    }

    // 以脚底 (x, y) 为原点画一帧；dir < 0 水平翻转
    draw(ctx, pose, t, x, y, dir, Z, alpha) {
      const r = this.resolve(pose);
      ctx.save();
      ctx.translate(x, y);
      if (alpha !== undefined) ctx.globalAlpha *= alpha;
      if (!r) { this.drawBlob(ctx, Z, t); ctx.restore(); return; }
      const a = r.a, fx = r.fx;
      if (dir < 0) ctx.scale(-1, 1);
      const bh = this.body.h * Z;
      if (fx.flipV) { ctx.translate(0, -bh); ctx.scale(1, -1); }
      if (fx.rot) { ctx.translate(0, -bh / 2); ctx.rotate(fx.rot); ctx.translate(0, bh / 2); }
      const i = this.frameIndex(a, t);
      const sx = (i % a.cols) * a.sw, sy = Math.floor(i / a.cols) * a.sh;
      ctx.imageSmoothingEnabled = !this.pixelated;
      ctx.drawImage(a.img, sx, sy, a.sw, a.sh, -this.foot.x * Z, -this.foot.y * Z, this.cell.w * Z, this.cell.h * Z);
      ctx.restore();
    }

    // 连一张图都没有时的退路：一团会喘气的蜡笔球
    drawBlob(ctx, Z, t) {
      const w = this.body.w * Z, h = this.body.h * Z;
      const s = 1 + Math.sin(t * 4) * 0.04;
      ctx.fillStyle = this.color;
      ctx.beginPath();
      ctx.ellipse(0, -h / 2, w / 2 * s, h / 2 / s, 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#222';
      ctx.fillRect(-w * 0.18, -h * 0.6, 3 * Z, 4 * Z);
      ctx.fillRect(w * 0.12, -h * 0.6, 3 * Z, 4 * Z);
    }

    // 从 idle 第一帧取主色，给涂鸦和名牌用；跨域或 file:// 取不到就用 id 算出来的颜色
    extractColor() {
      const a = this.anims.get('idle') || [...this.anims.values()].find(x => x.state === 'ok');
      if (!a || a.state !== 'ok') return;
      try {
        const w = 64, h = Math.round(64 * a.sh / a.sw);
        const c = document.createElement('canvas');
        c.width = w; c.height = h;
        const g = c.getContext('2d', { willReadFrequently: true });
        g.drawImage(a.img, 0, 0, a.sw, a.sh, 0, 0, w, h);
        const d = g.getImageData(0, 0, w, h).data;
        const bins = [];
        for (let i = 0; i < d.length; i += 4) {
          if (d[i + 3] < 200) continue;
          const r = d[i], gg = d[i + 1], b = d[i + 2];
          const mx = Math.max(r, gg, b), mn = Math.min(r, gg, b);
          const l = (mx + mn) / 510, sat = mx === mn ? 0 : (mx - mn) / (255 - Math.abs(mx + mn - 255));
          if (sat < 0.3 || l < 0.2 || l > 0.85) continue;
          let hue;
          if (mx === r) hue = ((gg - b) / (mx - mn) + 6) % 6;
          else if (mx === gg) hue = (b - r) / (mx - mn) + 2;
          else hue = (r - gg) / (mx - mn) + 4;
          const k = Math.floor(hue * 2) % 12;
          const bin = bins[k] || (bins[k] = { n: 0, r: 0, g: 0, b: 0 });
          bin.n += sat; bin.r += r * sat; bin.g += gg * sat; bin.b += b * sat;
        }
        let best = null;
        for (const bin of bins) if (bin && (!best || bin.n > best.n)) best = bin;
        if (best && best.n > 4) {
          this.color = 'rgb(' + Math.round(best.r / best.n) + ',' + Math.round(best.g / best.n) + ',' + Math.round(best.b / best.n) + ')';
        }
      } catch (e) { /* 画布被污染（file:// 打开），保留默认色 */ }
    }

    // 名牌上的小头像：裁出 idle 第一帧身体附近
    drawThumb(canvas) {
      const g = canvas.getContext('2d');
      const r = this.resolve('idle');
      g.clearRect(0, 0, canvas.width, canvas.height);
      if (!r) return;
      const a = r.a;
      const k = a.sw / this.cell.w;
      const size = Math.max(this.body.w, this.body.h) * 1.5;
      const sx = (this.foot.x - size / 2) * k, sy = (this.foot.y - size * 0.82) * k;
      g.imageSmoothingEnabled = !this.pixelated;
      g.drawImage(a.img, sx, sy, size * k, size * k, 0, 0, canvas.width, canvas.height);
    }
  }

  async function fetchJSON(url) {
    const res = await fetch(url, { cache: 'no-cache' });
    if (!res.ok) throw new Error(res.status + ' ' + url);
    return res.json();
  }

  // 读 pets.json → 每只的 pet.json。单只坏了跳过，不影响别的。
  CW.loadPets = async function (indexUrl) {
    const base = new URL(indexUrl, location.href);
    const index = await fetchJSON(base);
    const list = Array.isArray(index.pets) ? index.pets : [];
    const loaded = await Promise.all(list.map(async (entry) => {
      try {
        if (!entry || typeof entry.path !== 'string') return null;
        const url = new URL(entry.path, base);
        const def = await fetchJSON(url);
        return new Species(entry, def, url);
      } catch (e) {
        console.warn('[crayon-world] pet skipped:', entry && entry.id, e);
        return null;
      }
    }));
    const species = loaded.filter(s => s && s.anims.size);
    await Promise.all(species.map(async (s) => {
      await Promise.all(EAGER.map(n => s.ensure(n)));
      s.extractColor();
    }));
    // 其余基础动作排队慢慢加载
    let delay = 400;
    for (const n of CORE) {
      setTimeout(() => species.forEach(s => s.ensure(n)), delay);
      delay += 150;
    }
    return species;
  };

  CW.Species = Species;
  CW.POSE_CHAINS = CHAINS;
})(window.CW = window.CW || {});
