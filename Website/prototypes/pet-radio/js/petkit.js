// 通用宠物加载与播放模块。
// 只认 pets.json → <id>/pet.json 的数据格式，不认任何具体物种：
// 第三只、第十只宠物只要按同样格式导出，丢进 pets/ 并登记到 pets.json 就能出场。
// - 所有 URL 逐级相对解析（pets.json → pet.json → 动画图片）
// - 动画图片懒加载：第一次播放某个动画才去取（一张图很大，全预载会吃掉大量内存）
// - 动画按"候选列表"播放，缺哪个就退到下一个，最后退到 idle，再退到第一个动画
// - 单只宠物加载失败直接跳过，不影响其他宠物
(function (root) {
  'use strict';

  // FNV-1a 32 位哈希：给宠物分配频率、文字、音高等"天生"属性，保证同一个 id 每次一样
  function hash(str) {
    let h = 0x811c9dc5;
    for (let i = 0; i < str.length; i++) { h ^= str.charCodeAt(i); h = Math.imul(h, 0x01000193) >>> 0; }
    return h >>> 0;
  }

  const DEFAULT_PERSONALITY = { walkSpeed: 50, curiosity: 1, playfulness: 1, sociability: 1, sleepiness: 1, adventurousness: 1 };

  class PetDef {
    constructor(entry, json, jsonUrl) {
      this.id = String(entry.id || json.id); // 以名册里的 id 为准
      this.name = String(entry.name || json.name || this.id);
      this.cell = { w: (json.cell && json.cell.w) || 160, h: (json.cell && json.cell.h) || 200 };
      this.scale = json.scale || 1;
      this.foot = { x: (json.foot && json.foot.x != null) ? json.foot.x : this.cell.w / 2, y: (json.foot && json.foot.y != null) ? json.foot.y : this.cell.h };
      this.body = { w: (json.body && json.body.width) || this.cell.w * 0.4, h: (json.body && json.body.height) || this.cell.h * 0.4 };
      this.facing = json.facing === 'left' ? -1 : 1;
      this.pixelated = json.pixelated !== false;
      this.personality = Object.assign({}, DEFAULT_PERSONALITY, json.personality || {});
      this.hash = hash(this.id);
      this.hue = (this.hash >>> 8) % 360; // 先用哈希色，idle 加载后换成从像素采样的主题色
      this.color = 'hsl(' + this.hue + ',80%,65%)';
      this.anims = new Map();
      for (const a of (json.anims || [])) {
        if (!a || !a.name || !a.file) continue;
        this.anims.set(a.name, {
          name: a.name,
          url: new URL(a.file, jsonUrl).href,
          frames: Math.max(1, a.frames | 0),
          cols: Math.max(1, a.cols | 0),
          fps: a.fps || 12,
          loop: a.loop !== false,
          img: null, ready: false, failed: false, promise: null,
        });
      }
      this.firstAnim = this.anims.size ? this.anims.keys().next().value : null;
    }

    has(name) { const a = this.anims.get(name); return !!a && !a.failed; }

    // 候选列表 → 实际能播的动画名
    resolve(candidates) {
      const list = Array.isArray(candidates) ? candidates : [candidates];
      for (const n of list) if (n && this.has(n)) return n;
      if (this.has('idle')) return 'idle';
      return this.firstAnim;
    }

    // 懒加载一张动画图
    ensure(name) {
      const a = this.anims.get(name);
      if (!a) return Promise.resolve(null);
      if (a.promise) return a.promise;
      a.promise = new Promise((resolve) => {
        const img = new Image();
        img.decoding = 'async';
        img.onload = () => {
          // 像素图且 scale 是整数：缩回 1 倍存成画布，内存省到 1/scale²，最近邻采样不丢像素
          let src = img, s = this.scale;
          if (this.pixelated && s > 1 && Number.isInteger(s)) {
            try {
              const c = document.createElement('canvas');
              c.width = Math.round(img.width / s); c.height = Math.round(img.height / s);
              const g = c.getContext('2d');
              g.imageSmoothingEnabled = false;
              g.drawImage(img, 0, 0, c.width, c.height);
              src = c; s = 1;
            } catch (e) { src = img; s = this.scale; }
          }
          a.img = src; a.s = s; a.ready = true; resolve(src);
        };
        img.onerror = () => { a.failed = true; resolve(null); };
        img.src = a.url;
      });
      return a.promise;
    }

    // 从 idle 第一帧采样主题色（取饱和度高的不透明像素的平均色）
    sampleColor() {
      const name = this.resolve(['idle']);
      const a = name && this.anims.get(name);
      if (!a || !a.ready) return;
      try {
        const fw = this.cell.w * a.s, fh = this.cell.h * a.s;
        const c = document.createElement('canvas');
        c.width = 64; c.height = 80;
        const g = c.getContext('2d');
        g.drawImage(a.img, 0, 0, fw, fh, 0, 0, 64, 80);
        const d = g.getImageData(0, 0, 64, 80).data;
        let r = 0, gg = 0, b = 0, wsum = 0;
        for (let i = 0; i < d.length; i += 4) {
          if (d[i + 3] < 200) continue;
          const mx = Math.max(d[i], d[i + 1], d[i + 2]), mn = Math.min(d[i], d[i + 1], d[i + 2]);
          const sat = mx ? (mx - mn) / mx : 0;
          const w = sat * sat * (mx / 255);
          r += d[i] * w; gg += d[i + 1] * w; b += d[i + 2] * w; wsum += w;
        }
        if (wsum < 1) return;
        r /= wsum; gg /= wsum; b /= wsum;
        const mx = Math.max(r, gg, b), mn = Math.min(r, gg, b);
        let h = 0;
        if (mx !== mn) {
          if (mx === r) h = ((gg - b) / (mx - mn)) % 6;
          else if (mx === gg) h = (b - r) / (mx - mn) + 2;
          else h = (r - gg) / (mx - mn) + 4;
        }
        this.hue = Math.round((h * 60 + 360) % 360);
        this.color = 'hsl(' + this.hue + ',85%,64%)';
      } catch (e) { /* file:// 下画布被污染，保留哈希色 */ }
    }

    // 画一帧到任意画布上（用于头像等）。返回是否画成功
    drawFrame(ctx, name, frame, dx, dy, dw, dh) {
      const a = this.anims.get(name);
      if (!a || !a.ready) return false;
      const fw = this.cell.w * a.s, fh = this.cell.h * a.s;
      const f = Math.min(frame, a.frames - 1);
      ctx.drawImage(a.img, (f % a.cols) * fw, Math.floor(f / a.cols) * fh, fw, fh, dx, dy, dw, dh);
      return true;
    }

    // 头像：从 idle 第一帧按 foot + body 裁出身体周围的正方形
    drawPortrait(ctx, size) {
      const a = this.anims.get(this.resolve(['idle']));
      if (!a || !a.ready) return false;
      const side = Math.min(Math.max(this.body.w, this.body.h) * 1.45, this.cell.w, this.cell.h);
      const sx = Math.max(0, Math.min(this.cell.w - side, this.foot.x - side / 2));
      const sy = Math.max(0, Math.min(this.cell.h - side, this.foot.y - this.body.h / 2 - side / 2));
      ctx.clearRect(0, 0, size, size);
      ctx.imageSmoothingEnabled = !this.pixelated;
      ctx.drawImage(a.img, sx * a.s, sy * a.s, side * a.s, side * a.s, 0, 0, size, size);
      return true;
    }
  }

  // 一只正在舞台上的宠物的动画播放器
  class Sprite {
    constructor(def) {
      this.def = def;
      this.name = def.resolve(['idle']);
      this.t = 0;
      this.loopOverride = null;
      this.onDone = null;
      this.done = false;
      if (this.name) def.ensure(this.name);
    }

    // candidates：动画名或候选列表；opts.loop 覆盖数据里的 loop；opts.onDone 非循环动画播完时回调
    play(candidates, opts) {
      opts = opts || {};
      const name = this.def.resolve(candidates);
      if (!name) return null;
      if (name === this.name && !opts.restart && !this.done) { this.onDone = opts.onDone || this.onDone; return name; }
      this.name = name;
      this.t = 0;
      this.done = false;
      this.loopOverride = (opts.loop === undefined) ? null : opts.loop;
      this.onDone = opts.onDone || null;
      this.def.ensure(name);
      return name;
    }

    get anim() { return this.def.anims.get(this.name); }
    get looping() { const a = this.anim; return this.loopOverride != null ? this.loopOverride : (a ? a.loop : true); }

    update(dt) {
      const a = this.anim;
      if (!a) return;
      if (!a.ready) { if (a.failed) this.play('idle', { restart: true }); return; } // 图还没到：时间不走，到了再从头播
      this.t += dt;
      const total = a.frames / a.fps;
      if (!this.looping && this.t >= total && !this.done) {
        this.done = true;
        const cb = this.onDone; this.onDone = null;
        if (cb) cb();
      }
    }

    frameIndex() {
      const a = this.anim;
      if (!a) return 0;
      const f = Math.floor(this.t * a.fps);
      return this.looping ? f % a.frames : Math.min(f, a.frames - 1);
    }

    // 以脚底为锚点绘制。k：每"点"多少画布像素；dir：1 朝右，-1 朝左
    draw(ctx, x, footY, k, dir, alpha) {
      const def = this.def;
      let a = this.anim, f = this.frameIndex();
      if (!a || !a.ready) { // 当前动画没加载好：先画 idle 第一帧
        const idle = def.anims.get(def.resolve(['idle']));
        if (!idle || !idle.ready) return;
        a = idle; f = 0;
      }
      const fw = def.cell.w * a.s, fh = def.cell.h * a.s;
      ctx.save();
      if (alpha != null) ctx.globalAlpha = alpha;
      ctx.translate(x, footY);
      ctx.scale(dir * def.facing, 1);
      ctx.imageSmoothingEnabled = !def.pixelated ? true : false;
      ctx.drawImage(a.img, (f % a.cols) * fw, Math.floor(f / a.cols) * fh, fw, fh,
        -def.foot.x * k, -def.foot.y * k, def.cell.w * k, def.cell.h * k);
      ctx.restore();
    }
  }

  // 读名册：pets.json → 每只的 pet.json。失败的跳过
  async function loadRoster(indexUrl) {
    const base = new URL(indexUrl, document.baseURI);
    const res = await fetch(base.href);
    if (!res.ok) throw new Error('pets.json ' + res.status);
    const index = await res.json();
    const entries = Array.isArray(index.pets) ? index.pets : [];
    const loaded = await Promise.all(entries.map(async (entry) => {
      try {
        const url = new URL(entry.path || (entry.id + '/pet.json'), base).href;
        const r = await fetch(url);
        if (!r.ok) throw new Error(r.status);
        const json = await r.json();
        const def = new PetDef(entry, json, url);
        if (!def.firstAnim) throw new Error('no anims');
        return def;
      } catch (e) {
        console.warn('[PetKit] 跳过宠物', entry && entry.id, e);
        return null;
      }
    }));
    const pets = loaded.filter(Boolean);
    // 先把每只的 idle 取回来，采样主题色
    await Promise.all(pets.map(p => p.ensure(p.resolve(['idle'])).then(() => p.sampleColor())));
    return pets;
  }

  root.PetKit = { hash, PetDef, Sprite, loadRoster };
})(window);
