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
    // 动画按位移播放要用的参数（App 导出这些动画时用的速度和步幅）。pet.json 没写就用 App 的默认值：
    // 跑步按 108 点/秒导出、倒挂按 50 点/秒导出；攀爬一下 0.9 秒、爬一个岩点（Clawd 15 点，Codex 16 点）
    this.runSpeed = num(def.runSpeed, 108);
    this.hangSpeed = num(def.hangSpeed, 50);
    this.climbStride = num(def.climbStride, 15.5);
    this.climbStep = num(def.climbStep, 0.9);

    var p = def.personality || {};
    this.personality = {};
    var k;
    for (k in DEFAULT_PERSONALITY) this.personality[k] = num(p[k], DEFAULT_PERSONALITY[k]);
    for (k in p) if (!(k in this.personality) && typeof p[k] === 'number') this.personality[k] = p[k];
    // walk 动画导出时的速度（稀有变体会改性格里的 walkSpeed，但用的还是原物种这张图，所以单独记一份）
    this.walkRef = this.personality.walkSpeed;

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
    // 说话方式：pet.json 里有 speech 字段就用（morse / binary / beep），没有时由 loadAll 按出场顺序分配
    this.speech = typeof def.speech === 'string' ? def.speech : null;
    this.refreshCaps();
  }

  // 同一时间最多留多少张手势图在内存里（解码后一张大图十几 MB，手机上要省着用）
  PetType.gestureBudget = 24;
  PetType.loadedGestures = []; // 所有物种共用的 LRU：{type, name}

  PetType.prototype.touch = function (a) {
    a.used = typeof performance !== 'undefined' ? performance.now() : Date.now();
  };

  // 超出预算时，把最久没画过的手势图释放掉（状态退回未加载，下次用到再拉）
  PetType.prototype.trimGestures = function () {
    var list = PetType.loadedGestures;
    if (list.length <= PetType.gestureBudget) return;
    var now = typeof performance !== 'undefined' ? performance.now() : Date.now();
    list.sort(function (x, y) { return (x.type.anims[x.name].used || 0) - (y.type.anims[y.name].used || 0); });
    while (list.length > PetType.gestureBudget) {
      var e = list[0];
      var a = e.type.anims[e.name];
      if (now - (a.used || 0) < 3000) break; // 最近还在画，不能扔
      list.shift();
      a.img = null;
      a.state = 'idle';
      a._p = null;
    }
  };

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

  // 走、跑、倒挂这几段动画导出时身体每秒移动多少点：按位移推进帧时，走过这么远就该播完 1 秒的帧
  PetType.prototype.gaitRef = function (name) {
    if (name === 'walk') return this.walkRef;
    if (name === 'run') return this.runSpeed;
    if (name === 'hang') return this.hangSpeed;
    return 0;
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
        a._p = null;
        self.touch(a);
        if (name.indexOf('gesture.') === 0) {
          PetType.loadedGestures.push({ type: self, name: name });
          self.trimGestures();
        }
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

  // 要用某段动画：没加载就开始加载。已就绪（或在 node 里根本不加载图片）返回 true，模拟层据此决定等不等
  PetType.prototype.want = function (name) {
    var a = this.anims[name];
    if (!a) return true;
    if (typeof Image === 'undefined') return true;
    if (a.state === 'ok' || a.state === 'bad') return true;
    this.load(name);
    return false;
  };

  // 后台慢慢把常用手势拉下来（每次 2 个，不抢带宽）；只拉给定的几个，不全拉
  PetType.prototype.prefetchGestures = function (names) {
    var self = this;
    var queue = (names || []).filter(function (n) { return self.anims[n]; }).slice(0, Math.max(0, PetType.gestureBudget / 2));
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
    this.touch(a);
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
      var ok = list.filter(function (t) { return t && t.resolve('idle'); });
      // 没写 speech 的，按出场顺序轮流分一种"语言"（与物种无关，只是让每只说得不一样）
      var used = {};
      ok.forEach(function (t) { if (t.speech) used[t.speech] = true; });
      var pool = DIALECTS.filter(function (d) { return !used[d]; });
      var k = 0;
      ok.forEach(function (t) { if (!t.speech) t.speech = pool.length ? pool[k++ % pool.length] : DIALECTS[0]; });
      return ok;
    });
  }

  // 可用的说话方式（宠物说的话都能翻译回来，见 desktop.js 的翻译器）
  var DIALECTS = ['morse', 'binary', 'beep', 'hex'];

  /*
   * 稀有变体：拿一只已有的宠物换个颜色、戴顶帽子，不用任何新素材。
   * 和原物种共用同一份动画图（Object.create 继承），所以不多占内存。
   * v = { key, name, color, tint（换色用的颜色，可省）, hat: 'nightcap' | 'crown' | 'party', speech, personality }
   * 换色在单格大小的离屏 canvas 上做：画一帧 → 用 'hue' 合成模式刷一层颜色 → 再用原帧把透明度抠回来。
   * 不用 ctx.filter（Safari 支持得晚）。lowFx 时只戴帽子不换色。
   */
  var scratch = null;
  function variant(base, v) {
    var t = Object.create(base);
    t.id = base.id + '.' + (v.key || 'rare');
    t.name = v.name || base.name;
    t.base = base;
    t.rare = v;
    t.color = v.color || base.color;
    t.speech = v.speech || base.speech;
    t.personality = {};
    for (var k in base.personality) t.personality[k] = base.personality[k];
    for (var k2 in (v.personality || {})) t.personality[k2] = v.personality[k2];
    t.can = base.can;
    t.refreshCaps = function () { base.refreshCaps(); this.can = base.can; };
    t.sampleColor = function () { /* 颜色由变体自己定 */ };
    t.draw = function (ctx, name, tt, x, y, facing, S, rot) {
      var ok;
      if (v.tint && !variant.plain && typeof document !== 'undefined') ok = drawTinted(this, ctx, name, tt, x, y, facing, S, rot);
      else ok = PetType.prototype.draw.call(this, ctx, name, tt, x, y, facing, S, rot);
      if (ok && v.hat) drawHat(this, ctx, name, x, y, facing, S, rot);
      return ok;
    };
    return t;
  }
  variant.plain = false; // 画面层在低端模式下设成 true：不换色

  function drawTinted(t, ctx, name, tt, x, y, facing, S, rot) {
    var m = ctx.getTransform ? ctx.getTransform() : null;
    var k = m ? Math.max(1, Math.min(3, Math.sqrt(m.a * m.a + m.b * m.b))) : 1;
    var cw = Math.ceil(t.cell.w * S * k), ch = Math.ceil(t.cell.h * S * k);
    if (!scratch) scratch = document.createElement('canvas');
    if (scratch.width !== cw || scratch.height !== ch) { scratch.width = cw; scratch.height = ch; }
    var g = scratch.getContext('2d');
    g.setTransform(1, 0, 0, 1, 0, 0);
    g.globalCompositeOperation = 'source-over';
    g.clearRect(0, 0, cw, ch);
    g.imageSmoothingEnabled = !t.pixelated;
    var fx = t.foot.x * S * k, fy = t.foot.y * S * k;
    if (!PetType.prototype.draw.call(t, g, name, tt, fx, fy, facing, S * k, 0)) return false;
    g.globalCompositeOperation = t.rare.blend || 'hue';
    g.fillStyle = t.rare.tint;
    g.fillRect(0, 0, cw, ch);
    g.globalCompositeOperation = 'destination-in';
    PetType.prototype.draw.call(t, g, name, tt, fx, fy, facing, S * k, 0);
    g.globalCompositeOperation = 'source-over';
    ctx.save();
    ctx.translate(x, y);
    if (rot) ctx.rotate(rot);
    var sm = ctx.imageSmoothingEnabled;
    ctx.imageSmoothingEnabled = !t.pixelated;
    ctx.drawImage(scratch, -t.foot.x * S, -t.foot.y * S, t.cell.w * S, t.cell.h * S);
    ctx.imageSmoothingEnabled = sm;
    ctx.restore();
    return true;
  }

  // 帽子戴在身体框顶上；倒挂、爬墙、睡觉这些头不在上面的姿势不画
  var NO_HAT = { hang: 1, climb: 1, sleep: 1, dizzy: 0 };
  function drawHat(t, ctx, name, x, y, facing, S, rot) {
    if (NO_HAT[name]) return;
    var hw = t.body.w * S / 2, top = -t.body.h * S;
    var u = Math.max(6, hw * 0.55);
    ctx.save();
    ctx.translate(x, y);
    if (rot) ctx.rotate(rot);
    ctx.translate(facing * hw * 0.15, top + u * 0.15);
    ctx.rotate(facing * -0.18);
    ctx.lineWidth = Math.max(1.5, u * 0.16);
    ctx.strokeStyle = '#1d1530';
    ctx.lineJoin = 'round';
    var kind = t.rare.hat;
    if (kind === 'crown') {
      ctx.beginPath();
      ctx.moveTo(-u, 0); ctx.lineTo(-u, -u * 0.9); ctx.lineTo(-u * 0.5, -u * 0.45); ctx.lineTo(0, -u * 1.1);
      ctx.lineTo(u * 0.5, -u * 0.45); ctx.lineTo(u, -u * 0.9); ctx.lineTo(u, 0); ctx.closePath();
      ctx.fillStyle = '#ffd23f'; ctx.fill(); ctx.stroke();
      ctx.fillStyle = '#ff6b8b';
      ctx.beginPath(); ctx.arc(0, -u * 0.35, u * 0.17, 0, Math.PI * 2); ctx.fill();
    } else if (kind === 'party') {
      ctx.beginPath();
      ctx.moveTo(-u * 0.7, 0); ctx.lineTo(0, -u * 1.9); ctx.lineTo(u * 0.7, 0); ctx.closePath();
      ctx.fillStyle = '#6c8cff'; ctx.fill(); ctx.stroke();
      ctx.fillStyle = '#ffe66d';
      ctx.beginPath(); ctx.arc(0, -u * 1.9, u * 0.28, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
    } else { // nightcap：软塌塌的睡帽，尖上一颗星
      ctx.beginPath();
      ctx.moveTo(-u, 0);
      ctx.quadraticCurveTo(-u * 0.6, -u * 1.5, u * 0.3, -u * 1.5);
      ctx.quadraticCurveTo(u * 1.4, -u * 1.4, u * 1.7, -u * 0.5);
      ctx.quadraticCurveTo(u * 0.9, -u * 0.9, u, 0);
      ctx.closePath();
      ctx.fillStyle = '#3d3a8c'; ctx.fill(); ctx.stroke();
      ctx.fillStyle = '#fff8ec';
      ctx.fillRect(-u * 1.1, -u * 0.25, u * 2.2, u * 0.4);
      ctx.strokeRect(-u * 1.1, -u * 0.25, u * 2.2, u * 0.4);
      ctx.fillStyle = '#ffe66d';
      ctx.beginPath(); ctx.arc(u * 1.7, -u * 0.5, u * 0.26, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
    }
    ctx.restore();
  }

  var api = { PetType: PetType, loadAll: loadAll, FALLBACK: FALLBACK, CORE: CORE, DIALECTS: DIALECTS, variant: variant };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.PetKit = api;
})(typeof window !== 'undefined' ? window : globalThis);
