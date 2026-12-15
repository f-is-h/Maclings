/*
 * PetKit：通用宠物加载与播放模块
 *
 * 只认 pets.json → <id>/pet.json 的格式，不认识任何具体物种。
 * 以后加第三只、第十只宠物，只要 pet.json 格式一样就能直接用；
 * 动画集合可以不同：缺的动画走退路链，缺的能力（爬墙、倒挂……）在 can 表里是 false，
 * 行为层据此不去选这类行为。
 *
 * 浏览器里挂到 window.PetKit；在 node 里可以 require（只用元数据，不加载图片），方便冒烟测试。
 */
(function (root) {
  'use strict';

  // personality 缺字段时的默认值
  var DEFAULT_PERSONALITY = {
    walkSpeed: 50,
    curiosity: 1,
    playfulness: 1,
    sleepiness: 1,
    sociability: 1,
    adventurousness: 1
  };

  // 退路链：要的动画没有时依次尝试；最后兜底到 idle，再兜底到任意一个可用动画
  var FALLBACK = {
    walk: ['idle'],
    run: ['walk', 'idle'],
    jump: ['fall', 'idle'],
    fall: ['jump', 'idle'],
    land: ['idle'],
    dragged: ['fall', 'jump', 'idle'],
    dizzy: ['gesture.hurt', 'gesture.confused', 'idle'],
    sleep: ['idle'],
    parachute: ['fall', 'idle'],
    sitEdge: ['idle'],
    peekOver: ['sitEdge', 'idle']
  };

  // 启动时先加载的"移动类"动画；手势第一次用到时再加载（之后也会在后台慢慢预取）
  var CORE = ['idle', 'walk', 'run', 'jump', 'fall', 'land', 'dragged', 'dizzy',
    'sleep', 'parachute', 'climb', 'hang', 'sitEdge', 'peekOver'];

  function num(v, d) {
    return typeof v === 'number' && isFinite(v) ? v : d;
  }

  function resolveUrl(rel, base) {
    try {
      if (base && typeof URL !== 'undefined') return new URL(rel, base).href;
    } catch (e) { /* 落到下面 */ }
    return rel;
  }

  function PetType(def, jsonUrl) {
    def = def || {};
    this.id = String(def.id || 'pet');
    this.name = String(def.name || this.id);
    this.url = jsonUrl || '';
    var cell = def.cell || {};
    this.cell = { w: num(cell.w, 160), h: num(cell.h, 200) };
    this.scale = num(def.scale, 1);
    var foot = def.foot || {};
    this.foot = { x: num(foot.x, this.cell.w / 2), y: num(foot.y, this.cell.h * 0.8) };
    var body = def.body || {};
    this.body = { w: num(body.width, 48), h: num(body.height, 48) };
    this.pixelated = def.pixelated !== false;

    var p = def.personality || {};
    this.personality = {};
    var k;
    for (k in DEFAULT_PERSONALITY) this.personality[k] = num(p[k], DEFAULT_PERSONALITY[k]);
    for (k in p) if (!(k in this.personality) && typeof p[k] === 'number') this.personality[k] = p[k];

    this.anims = {};
    this.gestures = [];
    var list = Array.isArray(def.anims) ? def.anims : [];
    for (var i = 0; i < list.length; i++) {
      var a = list[i];
      if (!a || typeof a.name !== 'string' || typeof a.file !== 'string') continue;
      var frames = Math.max(1, Math.floor(num(a.frames, 1)));
      var fps = num(a.fps, 12);
      if (fps <= 0) fps = 12;
      this.anims[a.name] = {
        name: a.name,
        url: resolveUrl(a.file, this.url),
        frames: frames,
        cols: Math.max(1, Math.floor(num(a.cols, frames))),
        fps: fps,
        loop: a.loop !== false,
        img: null,
        state: 'idle' // idle 未加载 / loading / ok / bad
      };
      if (a.name.indexOf('gesture.') === 0) this.gestures.push(a.name);
    }
    this.color = '#8a7cff';
    this.refreshCaps();
  }

  // 能力表：行为层只从"会的"里选
  PetType.prototype.refreshCaps = function () {
    this.can = {
      climb: this.has('climb'),
      hang: this.has('hang'),
      sitEdge: this.has('sitEdge'),
      peekOver: this.has('peekOver'),
      parachute: this.has('parachute'),
      sleep: this.has('sleep')
    };
  };

  PetType.prototype.has = function (name) {
    var a = this.anims[name];
    return !!a && a.state !== 'bad';
  };

  // 名字 → 实际要播放的动画名（走退路链）
  PetType.prototype.resolve = function (name) {
    if (this.has(name)) return name;
    var chain = FALLBACK[name] || ['idle'];
    for (var i = 0; i < chain.length; i++) if (this.has(chain[i])) return chain[i];
    if (this.has('idle')) return 'idle';
    for (var k in this.anims) if (this.has(k)) return k;
    return null;
  };

  // 在候选里挑第一个会的（用于"踢"这种物种间不一定都有的动作）
  PetType.prototype.firstOf = function (names) {
    for (var i = 0; i < names.length; i++) if (this.has(names[i])) return names[i];
    return null;
  };

  PetType.prototype.info = function (name) {
    return this.anims[name] || null;
  };

  // 一段动画播一遍要多久（秒）
  PetType.prototype.duration = function (name) {
    var a = this.anims[name];
    return a ? a.frames / a.fps : 0;
  };

  PetType.prototype.frameAt = function (name, t) {
    var a = this.anims[name];
    if (!a) return 0;
    var f = Math.floor(Math.max(0, t) * a.fps);
    return a.loop ? f % a.frames : Math.min(a.frames - 1, f);
  };

  // 加载一段动画的图片；失败的标记为 bad（视为缺失，能力表随之更新）
  PetType.prototype.load = function (name) {
    var a = this.anims[name];
    var self = this;
    if (!a) return Promise.resolve(false);
    if (a.state === 'ok') return Promise.resolve(true);
    if (a.state === 'bad') return Promise.resolve(false);
    if (a._p) return a._p;
    if (typeof Image === 'undefined') return Promise.resolve(false); // node 里不加载图片
    a.state = 'loading';
    a._p = new Promise(function (resolve) {
      var img = new Image();
      img.decoding = 'async';
      img.onload = function () {
        a.img = img;
        a.state = 'ok';
        resolve(true);
      };
      img.onerror = function () {
        a.state = 'bad';
        self.refreshCaps();
        if (typeof console !== 'undefined') console.warn('[PetKit] 动画加载失败，按缺失处理：', self.id, name);
        resolve(false);
      };
      img.src = a.url;
    });
    return a._p;
  };

  PetType.prototype.preloadCore = function () {
    var self = this;
    var jobs = CORE.filter(function (n) { return self.anims[n]; }).map(function (n) { return self.load(n); });
    return Promise.all(jobs).then(function () {
      self.refreshCaps();
      self.sampleColor();
    });
  };

  // 后台慢慢把手势也拉下来（每次 2 个，不抢带宽）
  PetType.prototype.prefetchGestures = function () {
    var self = this;
    var queue = this.gestures.slice();
    function next() {
      if (!queue.length) return;
      var batch = queue.splice(0, 2);
      Promise.all(batch.map(function (n) { return self.load(n); })).then(function () {
        setTimeout(next, 120);
      });
    }
    next();
  };

  PetType.prototype.isReady = function (name) {
    var a = this.anims[name];
    return !!a && a.state === 'ok';
  };

  // 从 idle 第一帧取一个"代表色"（涂鸦、日志名字用），任何宠物都通用
  PetType.prototype.sampleColor = function () {
    var name = this.resolve('idle');
    var a = name && this.anims[name];
    if (!a || a.state !== 'ok' || typeof document === 'undefined') return;
    try {
      var c = document.createElement('canvas');
      c.width = 40; c.height = 50;
      var g = c.getContext('2d');
      var sw = a.img.naturalWidth / a.cols;
      var sh = a.img.naturalHeight / Math.ceil(a.frames / a.cols);
      g.drawImage(a.img, 0, 0, sw, sh, 0, 0, 40, 50);
      var d = g.getImageData(0, 0, 40, 50).data;
      var r = 0, gg = 0, b = 0, n = 0;
      for (var i = 0; i < d.length; i += 4) {
        if (d[i + 3] < 200) continue;
        var lum = d[i] + d[i + 1] + d[i + 2];
        if (lum < 120) continue; // 跳过黑色描边和眼睛
        r += d[i]; gg += d[i + 1]; b += d[i + 2]; n++;
      }
      if (n > 0) this.color = 'rgb(' + Math.round(r / n) + ',' + Math.round(gg / n) + ',' + Math.round(b / n) + ')';
    } catch (e) { /* file:// 下画布被污染时保持默认色 */ }
  };

  /*
   * 画一帧。(x, y) 是脚底在屏幕上的位置，S 是"每个 pet.json 的点 = 多少 CSS 像素"。
   * 源矩形从图片实际尺寸和 cols / frames 推出，不写死 320×400。
   * 要的动画还没加载完时先画 idle，同时触发加载。
   */
  PetType.prototype.draw = function (ctx, name, t, x, y, facing, S, rot) {
    var a = this.anims[name];
    if (!a || a.state !== 'ok') {
      if (a && a.state === 'idle') this.load(name);
      var fb = this.resolve('idle');
      a = fb && this.anims[fb];
      if (!a || a.state !== 'ok') return false;
      name = fb;
    }
    var fi = this.frameAt(name, t);
    var rows = Math.ceil(a.frames / a.cols);
    var sw = a.img.naturalWidth / a.cols;
    var sh = a.img.naturalHeight / rows;
    var col = fi % a.cols;
    var row = Math.floor(fi / a.cols);
    ctx.save();
    ctx.translate(x, y);
    if (rot) ctx.rotate(rot);
    if (facing < 0) ctx.scale(-1, 1);
    ctx.drawImage(a.img, col * sw, row * sh, sw, sh,
      -this.foot.x * S, -this.foot.y * S, this.cell.w * S, this.cell.h * S);
    ctx.restore();
    return true;
  };

  // Dock 图标：把身体框放大到给定尺寸
  PetType.prototype.drawThumb = function (canvas) {
    var name = this.resolve('idle');
    var a = name && this.anims[name];
    if (!a || a.state !== 'ok') return;
    var g = canvas.getContext('2d');
    g.clearRect(0, 0, canvas.width, canvas.height);
    g.imageSmoothingEnabled = !this.pixelated;
    var S = Math.min(canvas.width / (this.body.w * 1.5), canvas.height / (this.body.h * 1.5));
    this.draw(g, name, 0, canvas.width / 2, canvas.height / 2 + this.body.h * S / 2, 1, S, 0);
  };

  // 读索引 → 逐只读 pet.json → 预载移动类动画。单只失败就跳过，不影响别的宠物。
  function loadAll(indexUrl) {
    var base = resolveUrl(indexUrl, typeof location !== 'undefined' ? location.href : '');
    return fetch(base, { cache: 'no-cache' }).then(function (r) {
      if (!r.ok) throw new Error('pets.json ' + r.status);
      return r.json();
    }).then(function (idx) {
      var entries = Array.isArray(idx && idx.pets) ? idx.pets : [];
      return Promise.all(entries.map(function (entry) {
        if (!entry) return null;
        var path = entry.path || (entry.id + '/pet.json');
        var url = resolveUrl(path, base);
        return fetch(url).then(function (r) {
          if (!r.ok) throw new Error(url + ' ' + r.status);
          return r.json();
        }).then(function (def) {
          if (!def.id) def.id = entry.id;
          if (!def.name) def.name = entry.name;
          var t = new PetType(def, url);
          return t.preloadCore().then(function () { return t; });
        }).catch(function (e) {
          console.warn('[PetKit] 跳过这只宠物：', entry.id, e);
          return null;
        });
      }));
    }).then(function (list) {
      return list.filter(function (t) { return t && t.resolve('idle'); });
    });
  }

  var api = { PetType: PetType, loadAll: loadAll, FALLBACK: FALLBACK, CORE: CORE };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.PetKit = api;
})(typeof window !== 'undefined' ? window : globalThis);
