/*
 * 通用宠物加载与播放模块（不依赖任何具体物种）
 *
 * 用法：
 *   const pets = await PetKit.loadRoster('../../pets/pets.json');
 *   const sp = new PetKit.Sprite(pets[0]);
 *   sp.play('sleep');              // 按"角色"播放，缺动画时自动走回退链
 *   sp.play('gesture.wave');       // 也可以直接给动画名
 *   sp.update(dt); sp.draw(ctx, footX, footY, zoom, faceLeft);
 *
 * 约定：
 *   - 只读 pets.json → 各自 pet.json，不写死任何 id。
 *   - 精灵图按需懒加载（每张很大），加载失败的动画自动剔除并改走回退链。
 *   - 物种独有的整段动作用前缀 "gesture." 过滤，不维护固定清单。
 */
(function (root) {
  'use strict';

  var DEFAULT_PERSONALITY = {
    walkSpeed: 50, curiosity: 1, playfulness: 1,
    sleepiness: 1, sociability: 1, adventurousness: 1
  };

  // 角色 → 候选动画名（按顺序取第一个存在的）
  var ROLES = {
    idle: ['idle'],
    sleep: ['sleep', 'idle'],
    fall: ['fall', 'jump', 'dragged', 'idle'],
    dragged: ['dragged', 'fall', 'idle'],
    dizzy: ['dizzy', 'gesture.hurt', 'gesture.confused', 'idle'],
    land: ['land', 'idle'],
    cheer: ['gesture.cheer', 'gesture.excited', 'gesture.laugh', 'gesture.wave', 'idle'],
    yawn: ['gesture.yawn', 'gesture.stretch', 'idle'],
    scared: ['gesture.scared', 'gesture.coverEars', 'dragged', 'idle']
  };

  function num(v, d) {
    v = Number(v);
    return isFinite(v) ? v : d;
  }

  // ---------------------------------------------------------------- Pet
  function Pet(def, url) {
    var cell = def.cell || {};
    var foot = def.foot || {};
    var body = def.body || {};
    this.url = url;
    this.id = String(def.id || url);
    this.name = String(def.name || this.id);
    this.cell = { w: num(cell.w, 160), h: num(cell.h, 200) };
    this.scale = Math.max(0.01, num(def.scale, 1));
    this.foot = { x: num(foot.x, this.cell.w / 2), y: num(foot.y, this.cell.h * 0.8) };
    this.body = { w: num(body.width, 48), h: num(body.height, 48) };
    this.pixelated = def.pixelated !== false;
    this.facingLeft = def.facing === 'left';
    this.personality = {};
    var p = def.personality || {};
    for (var k in DEFAULT_PERSONALITY) {
      this.personality[k] = num(p[k], DEFAULT_PERSONALITY[k]);
    }
    for (var k2 in p) {
      if (!(k2 in this.personality)) this.personality[k2] = p[k2];
    }
    this.anims = new Map();
    var list = Array.isArray(def.anims) ? def.anims : [];
    for (var i = 0; i < list.length; i++) {
      var a = list[i];
      if (!a || !a.name || !a.file) continue;
      var frames = Math.max(1, Math.floor(num(a.frames, 1)));
      this.anims.set(String(a.name), {
        name: String(a.name),
        url: new URL(a.file, url).href,
        frames: frames,
        cols: Math.max(1, Math.floor(num(a.cols, frames))),
        fps: Math.max(0.1, num(a.fps, 12)),
        loop: a.loop !== false,
        img: null,
        state: 'new',      // new | loading | ready | failed
        promise: null
      });
    }
    this.tint = null;      // 从精灵图里采样出的主色 {r,g,b}
    this._tintTried = false;
  }

  Pet.prototype.has = function (name) {
    var a = this.anims.get(name);
    return !!a && a.state !== 'failed';
  };

  // 所有物种独有的整段动作名
  Pet.prototype.gestures = function () {
    var out = [];
    this.anims.forEach(function (a, name) {
      if (name.indexOf('gesture.') === 0 && a.state !== 'failed') out.push(name);
    });
    return out;
  };

  // 角色名 / 动画名 / 候选数组 → 动画对象（永远尽量返回点什么）
  Pet.prototype.resolve = function (role) {
    var list = Array.isArray(role) ? role : (ROLES[role] || [role, 'idle']);
    for (var i = 0; i < list.length; i++) {
      if (this.has(list[i])) return this.anims.get(list[i]);
    }
    var first = null;
    this.anims.forEach(function (a) {
      if (!first && a.state !== 'failed') first = a;
    });
    return first;
  };

  Pet.prototype.load = function (anim) {
    if (!anim) return Promise.resolve(null);
    if (anim.promise) return anim.promise;
    var self = this;
    anim.state = 'loading';
    anim.promise = new Promise(function (resolve) {
      var img = new Image();
      img.decoding = 'async';
      img.onload = function () {
        anim.img = img;
        anim.state = 'ready';
        self._sampleTint(anim);
        resolve(anim);
      };
      img.onerror = function () {
        anim.state = 'failed';
        console.warn('[PetKit] 动画加载失败，改走回退：', self.id, anim.name);
        resolve(null);
      };
      img.src = anim.url;
    });
    return anim.promise;
  };

  // 预加载若干角色（每个角色只加载回退链里实际选中的那一张）
  Pet.prototype.preload = function (roles) {
    var self = this;
    return Promise.all(roles.map(function (r) {
      return self.load(self.resolve(r)).then(function (a) {
        // 选中的那张失败了就再往下找一张
        if (!a && self.resolve(r)) return self.load(self.resolve(r));
        return a;
      });
    }));
  };

  // 取第 0 帧中不透明像素的平均色，当作这只宠物的"主色"
  Pet.prototype._sampleTint = function (anim) {
    if (this._tintTried) return;
    this._tintTried = true;
    try {
      var sw = this.cell.w * this.scale, sh = this.cell.h * this.scale;
      var w = 40, h = 50;
      var c = document.createElement('canvas');
      c.width = w; c.height = h;
      var g = c.getContext('2d');
      g.drawImage(anim.img, 0, 0, sw, sh, 0, 0, w, h);
      var d = g.getImageData(0, 0, w, h).data;
      var r = 0, gg = 0, b = 0, n = 0;
      for (var i = 0; i < d.length; i += 4) {
        if (d[i + 3] > 200) {
          // 跳过接近黑色的描边
          if (d[i] + d[i + 1] + d[i + 2] < 120) continue;
          r += d[i]; gg += d[i + 1]; b += d[i + 2]; n++;
        }
      }
      if (n > 0) this.tint = { r: Math.round(r / n), g: Math.round(gg / n), b: Math.round(b / n) };
    } catch (e) {
      // file:// 下会被污染，拿不到就算了
    }
  };

  // ---------------------------------------------------------------- Sprite
  function Sprite(pet) {
    this.pet = pet;
    this.role = null;
    this.anim = null;
    this.t = 0;
    this.done = false;
    this.onEnd = null;
    this.last = null; // 新动画还没加载好时，先画上一帧
  }

  Sprite.prototype.play = function (role, opts) {
    opts = opts || {};
    if (role === this.role && !opts.restart && !this.done) return this;
    if (this.anim && this.anim.state === 'ready') {
      this.last = { anim: this.anim, i: this.frameIndex() };
    }
    this.role = role;
    this.anim = this.pet.resolve(role);
    this.t = 0;
    this.done = false;
    this.onEnd = opts.onEnd || null;
    if (this.anim) this.pet.load(this.anim);
    return this;
  };

  Sprite.prototype.isLoop = function () {
    return !this.anim || this.anim.loop;
  };

  Sprite.prototype.update = function (dt) {
    var a = this.anim;
    if (!a) return;
    if (a.state === 'failed') {
      this.anim = this.pet.resolve(this.role);
      if (this.anim) this.pet.load(this.anim);
      return;
    }
    if (a.state !== 'ready') return;
    this.t += dt;
    if (!a.loop && !this.done && this.t >= a.frames / a.fps) {
      this.done = true;
      var cb = this.onEnd;
      this.onEnd = null;
      if (cb) cb(this);
    }
  };

  Sprite.prototype.frameIndex = function () {
    var a = this.anim;
    if (!a) return 0;
    var f = Math.floor(this.t * a.fps);
    return a.loop ? f % a.frames : Math.min(f, a.frames - 1);
  };

  // (x, y) 是脚底在画布上的位置；zoom 是"每个 pet 点"对应的 CSS 像素
  Sprite.prototype.draw = function (ctx, x, y, zoom, faceLeft, alpha) {
    var a = this.anim, i;
    if (a && a.state === 'ready') {
      i = this.frameIndex();
    } else if (this.last) {
      a = this.last.anim; i = this.last.i;
    } else {
      return false;
    }
    var pet = this.pet;
    var sw = pet.cell.w * pet.scale, sh = pet.cell.h * pet.scale;
    var sx = (i % a.cols) * sw, sy = Math.floor(i / a.cols) * sh;
    var flip = !!faceLeft !== pet.facingLeft;
    ctx.save();
    ctx.imageSmoothingEnabled = !pet.pixelated;
    if (alpha != null) ctx.globalAlpha *= alpha;
    ctx.translate(Math.round(x), Math.round(y));
    if (flip) ctx.scale(-1, 1);
    ctx.drawImage(a.img, sx, sy, sw, sh,
      -pet.foot.x * zoom, -pet.foot.y * zoom, pet.cell.w * zoom, pet.cell.h * zoom);
    ctx.restore();
    return true;
  };

  // ---------------------------------------------------------------- 名册
  function loadRoster(indexUrl) {
    var idxUrl = new URL(indexUrl, document.baseURI).href;
    return fetch(idxUrl).then(function (res) {
      if (!res.ok) throw new Error('pets.json ' + res.status);
      return res.json();
    }).then(function (idx) {
      var list = Array.isArray(idx && idx.pets) ? idx.pets : [];
      return Promise.all(list.map(function (entry) {
        if (!entry || !entry.path) return null;
        var url;
        try { url = new URL(entry.path, idxUrl).href; } catch (e) { return null; }
        return fetch(url).then(function (r) {
          if (!r.ok) throw new Error(r.status);
          return r.json();
        }).then(function (def) {
          if (!def.id) def.id = entry.id;
          if (!def.name) def.name = entry.name || entry.id;
          var pet = new Pet(def, url);
          return pet.anims.size > 0 ? pet : null;
        }).catch(function (e) {
          console.warn('[PetKit] 跳过加载失败的宠物：', entry.id, e);
          return null;
        });
      }));
    }).then(function (pets) {
      return pets.filter(Boolean);
    });
  }

  root.PetKit = {
    ROLES: ROLES,
    Pet: Pet,
    Sprite: Sprite,
    loadRoster: loadRoster
  };
})(window);
