/*
 * 桌面世界的模拟层：窗口、图标、宠物、物理、行为、胜负。
 * 不碰 DOM，只读写纯数据；画面和输入由 desktop.js 负责。
 * 这样 node 里也能直接跑几千帧做冒烟测试。
 *
 * 宠物只通过 PetType 的接口（has / resolve / firstOf / duration / gestures / can / personality / body）
 * 来决定做什么，不判断物种。
 */
(function (root) {
  'use strict';

  var G = 2300;            // 重力 px/s²
  var MENU_H = 28;         // 菜单栏高度
  var MAX_PETS = 10;

  function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }
  function sign(v) { return v < 0 ? -1 : 1; }

  // 宠物冒出来的话（短，俏皮）
  var SAY = {
    grab: ['put me down', 'wheee', 'hey!', 'rude', 'again!'],
    bonk: ['ow', 'bonk', '@#!', 'my head'],
    kick: ['goal!', 'yoink', 'mine now', 'oops', 'heh'],
    stomp: ['boing', 'wheee', 'jump jump'],
    hang: ['hi from up here', 'nice view', 'ceiling time'],
    doodle: ['art.', 'masterpiece', 'signed it'],
    wake: ['5 more min', 'I\'m up', 'what did I miss', 'nope'],
    spawn: ['hello', 'I live here now', 'hi!!', 'moving in'],
    sleep: ['zzz', 'nap', 'g\'night']
  };

  // 视口尺寸 → 布局（纯函数，node 冒烟测试也用它）
  function layout(W, H, dockSlots) {
    var narrow = W < 760;
    var dockW = Math.min(W - 24, 40 + dockSlots * 62);
    var dockH = narrow ? 58 : 66;
    var floorY = H - 4;
    var wins = [];
    if (narrow) {
      wins.push({ id: 'readme', kind: 'normal', x: 10, y: MENU_H + 14, w: W - 20, h: 196, rot: -1, closable: true });
      wins.push({ id: 'bed', kind: 'bed', x: W / 2 - Math.min(300, W - 40) / 2, y: Math.max(MENU_H + 240, H * 0.5), w: Math.min(300, W - 40), h: 170, rot: 0 });
    } else {
      var rw = Math.min(380, W * 0.36);
      wins.push({ id: 'readme', kind: 'normal', x: W * 0.05, y: MENU_H + 52, w: rw, h: 262, rot: -1.5, closable: true });
      var tw = Math.min(420, W * 0.34);
      wins.push({ id: 'terminal', kind: 'normal', x: W * 0.56, y: MENU_H + 34, w: tw, h: 210, rot: 2.2, closable: true });
      var bw = Math.min(340, W * 0.3);
      wins.push({ id: 'bed', kind: 'bed', x: W * 0.62 - bw / 2 + 40, y: Math.max(MENU_H + 300, H * 0.5), w: bw, h: 200, rot: 0 });
      wins.push({ id: 'sticky', kind: 'normal', x: W * 0.06 + 40, y: Math.max(MENU_H + 360, H * 0.56), w: 220, h: 168, rot: -3, closable: true });
    }
    // 窗口别超出底部（让出 Dock）
    for (var i = 0; i < wins.length; i++) {
      var w = wins[i];
      w.y = Math.min(w.y, floorY - dockH - w.h - 30);
      w.y = Math.max(w.y, MENU_H + 8);
    }
    return {
      floorY: floorY,
      dock: { id: 'dock', kind: 'dock', x: (W - dockW) / 2, y: floorY - dockH, w: dockW, h: dockH, rot: 0 },
      windows: wins
    };
  }

  function World(types, opts) {
    opts = opts || {};
    this.types = types;
    this.rand = opts.rand || Math.random;
    this.iconSpecs = opts.icons || [];
    this.dockSlots = opts.dockSlots || (types.length + 2);
    this.events = [];
    this.nextId = 1;
    this.W = opts.W || 1280;
    this.H = opts.H || 800;
    this.reset();
  }

  World.prototype.emit = function (type, data) {
    data = data || {};
    data.type = type;
    this.events.push(data);
    if (this.events.length > 400) this.events.splice(0, this.events.length - 400);
  };

  World.prototype.log = function (text) { this.emit('log', { text: text }); };

  World.prototype.computeScale = function () {
    var W = this.W, H = this.H;
    if (W >= 1500 && H >= 820) return 2;
    if (W >= 900 && H >= 600) return 1.5;
    return 1;
  };

  World.prototype.reset = function () {
    var L = layout(this.W, this.H, this.dockSlots);
    this.S = this.computeScale();
    this.floorY = L.floorY;
    this.windows = [];
    var self = this;
    L.windows.forEach(function (w) { self.windows.push(self.makeWin(w)); });
    this.dock = this.makeWin(L.dock);
    this.windows.push(this.dock);
    this.bed = this.win('bed');
    this.ledges = [];
    this.icons = [];
    this.iconSpecs.forEach(function (sp) {
      self.icons.push({
        id: sp.id, w: sp.w || 76, h: sp.h || 86,
        x: clamp(sp.fx * self.W, 50, self.W - 50), y: MENU_H + 100 + (sp.dy || 0),
        vx: 0, vy: 0, rot: 0, spin: 0, state: 'air', owner: null, kickedBy: null
      });
    });
    // 窄屏时 clamp 会把几个图标挤到同一点：按 x 排好，至少隔一个图标宽
    var sorted = this.icons.slice().sort(function (a, b) { return a.x - b.x; });
    for (var si = 1; si < sorted.length; si++) {
      if (sorted[si].x - sorted[si - 1].x < sorted[si].w) sorted[si].x = sorted[si - 1].x + sorted[si].w;
    }
    for (var sj = sorted.length - 1; sj >= 0; sj--) {
      var maxX = this.W - sorted[sj].w / 2 - (sorted.length - 1 - sj) * sorted[sj].w;
      if (sorted[sj].x > maxX) sorted[sj].x = Math.max(sorted[sj].w / 2, maxX);
    }
    this.pets = [];
    this.stability = 100;
    this.round = 1;
    this.over = false;
    this.clearing = 0;
    this.spawnIdx = 0;
    this.time = 0;
    this.kicks = 0;
    this.surfs = [];
    this.buildSurfaces();
    // 开场：每种宠物空降一只（宠物再多也最多先来 4 只）
    var n = Math.min(this.types.length, 4);
    for (var i = 0; i < n; i++) {
      this.spawnPet(this.types[i], this.W * (0.22 + 0.56 * (n === 1 ? 0.5 : i / (n - 1))), i * 0.6);
    }
    this.spawnIdx = n;
    this.emit('reset', {});
  };

  World.prototype.makeWin = function (w) {
    return {
      id: w.id, kind: w.kind, x: w.x, y: w.y, w: w.w, h: w.h, rot: w.rot || 0,
      px: w.x, py: w.y, dx: 0, dy: 0, vx: 0, vy: 0,
      open: true, closable: !!w.closable, shake: 0, dragging: false
    };
  };

  World.prototype.win = function (id) {
    for (var i = 0; i < this.windows.length; i++) if (this.windows[i].id === id) return this.windows[i];
    return null;
  };

  // 视口变了：重新算底、Dock，并把窗口、图标、宠物夹回屏幕里
  World.prototype.resize = function (W, H) {
    this.W = W; this.H = H;
    var L = layout(W, H, this.dockSlots);
    this.S = this.computeScale();
    this.floorY = L.floorY;
    if (this.dock) {
      this.dock.x = L.dock.x; this.dock.y = L.dock.y; this.dock.w = L.dock.w; this.dock.h = L.dock.h;
      this.dock.px = this.dock.x; this.dock.py = this.dock.y;
    }
    var self = this;
    this.windows.forEach(function (w) {
      if (w.kind === 'dock') return;
      w.w = Math.min(w.w, W - 20);
      w.x = clamp(w.x, -w.w + 80, W - 80);
      w.y = clamp(w.y, MENU_H + 4, self.floorY - 60);
      w.px = w.x; w.py = w.y;
    });
    this.icons.forEach(function (ic) {
      ic.x = clamp(ic.x, ic.w / 2, W - ic.w / 2);
      if (ic.y > self.floorY) ic.y = self.floorY;
      if (ic.state === 'rest') { ic.state = 'air'; ic.owner = null; }
    });
    this.pets.forEach(function (p) {
      p.x = clamp(p.x, 10, W - 10);
      if (p.y > self.floorY) p.y = self.floorY;
      if (p.state !== 'dragged' && p.state !== 'sleep') self.toAir(p, 0, 0);
    });
    this.buildSurfaces();
  };

  /* ---------- 平台（可以站的上沿） ---------- */

  World.prototype.winSurf = function (w) {
    var th = w.rot * Math.PI / 180;
    var c = Math.cos(th), s = Math.sin(th);
    var cx = w.x + w.w / 2, cy = w.y + w.h / 2;
    var tx = cx + (w.h / 2) * s, ty = cy - (w.h / 2) * c;
    var hw = (w.w / 2) * c;
    return { owner: w, x1: tx - hw, x2: tx + hw, y0: ty, cx: tx, slope: Math.tan(th) };
  };

  World.prototype.buildSurfaces = function () {
    var out = [{ owner: null, x1: -50, x2: this.W + 50, y0: this.floorY, cx: 0, slope: 0 }];
    for (var i = 0; i < this.windows.length; i++) {
      if (this.windows[i].open) out.push(this.winSurf(this.windows[i]));
    }
    for (var j = 0; j < this.ledges.length; j++) {
      var l = this.ledges[j];
      out.push({ owner: l, x1: l.x, x2: l.x + l.w, y0: l.y, cx: l.x, slope: 0 });
    }
    this.surfs = out;
  };

  World.prototype.surfOf = function (owner) {
    for (var i = 0; i < this.surfs.length; i++) if (this.surfs[i].owner === owner) return this.surfs[i];
    return null;
  };

  function sy(s, x) { return s.y0 + (x - s.cx) * s.slope; }

  // 从 (px,py) 移到 (x,y) 的过程中向下穿过的最高平台
  World.prototype.landingSurf = function (px, py, x, y) {
    var best = null, bestY = Infinity;
    for (var i = 0; i < this.surfs.length; i++) {
      var s = this.surfs[i];
      if (x < s.x1 || x > s.x2) continue;
      var a = sy(s, x), b = sy(s, px);
      if (py <= b + 1 && y >= a && a < bestY) { best = s; bestY = a; }
    }
    return best;
  };

  /* ---------- 宠物 ---------- */

  World.prototype.spawnPet = function (type, x, delay) {
    if (this.pets.length >= MAX_PETS) return null;
    var same = this.pets.filter(function (q) { return q.type === type; }).length;
    var p = {
      id: this.nextId++, type: type,
      name: type.name + (same ? ' #' + (same + 1) : ''),
      x: x, y: MENU_H + type.body.h * this.S + 2, vx: 0, vy: 40 + (delay || 0) * 10,
      facing: this.rand() < 0.5 ? -1 : 1,
      state: 'air', anim: { name: null, t: 0 }, owner: null, task: null,
      chute: type.can.parachute, rot: 0, stunned: false, bedImmune: 0,
      sleepT: 0, waking: false, dizzyT: 0, wall: null, hangT: 0,
      bubble: null, stomp: null, idleGap: 0.5
    };
    this.pets.push(p);
    this.setAnim(p, p.chute ? 'parachute' : 'fall', true);
    this.say(p, 'spawn', 0.5);
    this.log(p.name + '.app has entered the chat');
    this.emit('sfx', { name: 'spawn' });
    return p;
  };

  World.prototype.hw = function (p) { return p.type.body.w * this.S / 2; };
  World.prototype.bh = function (p) { return p.type.body.h * this.S; };

  World.prototype.setAnim = function (p, name, restart) {
    var r = p.type.resolve(name);
    if (!r) return;
    if (p.anim.name !== r || restart) p.anim = { name: r, t: 0 };
  };

  World.prototype.animDone = function (p) {
    var info = p.type.info(p.anim.name);
    if (!info) return true;
    if (info.loop) return false;
    return p.anim.t >= info.frames / info.fps;
  };

  World.prototype.say = function (p, kind, chance) {
    if (chance !== undefined && this.rand() > chance) return;
    var list = SAY[kind];
    if (!list) return;
    p.bubble = { text: list[Math.floor(this.rand() * list.length)], t: 1.8 };
  };

  World.prototype.toAir = function (p, vx, vy) {
    p.state = 'air';
    p.owner = null;
    p.task = null;
    p.wall = null;
    p.vx = vx; p.vy = vy;
    p.waking = false;
  };

  World.prototype.hurt = function (amount, why) {
    if (this.over) return;
    // 第一回合手下留情，让人先摸清玩法
    if (this.round === 1) amount *= 0.6;
    this.stability = clamp(this.stability - amount, 0, 100);
    if (why) this.emit('hurt', { amount: amount, why: why });
  };

  World.prototype.step = function (dt) {
    dt = clamp(dt, 0, 1 / 30);
    this.time += dt;
    // 窗口这一帧挪了多少（站在上面的宠物、图标跟着走）
    for (var i = 0; i < this.windows.length; i++) {
      var w = this.windows[i];
      w.dx = w.x - w.px; w.dy = w.y - w.py;
      w.vx = dt > 0 ? w.dx / dt : 0; w.vy = dt > 0 ? w.dy / dt : 0;
      w.px = w.x; w.py = w.y;
      if (w.shake > 0) w.shake = Math.max(0, w.shake - dt * 2.5);
    }
    // 选区平台倒计时
    for (var j = this.ledges.length - 1; j >= 0; j--) {
      this.ledges[j].life -= dt;
      if (this.ledges[j].life <= 0) { this.ledges[j].dead = true; this.ledges.splice(j, 1); }
    }
    this.buildSurfaces();

    for (var k = 0; k < this.pets.length; k++) this.stepPet(this.pets[k], dt);
    for (var m = 0; m < this.icons.length; m++) this.stepIcon(this.icons[m], dt);
    this.stepRules(dt);
  };

  World.prototype.stepPet = function (p, dt) {
    p.anim.t += dt;
    if (p.bedImmune > 0) p.bedImmune -= dt;
    if (p.bubble) { p.bubble.t -= dt; if (p.bubble.t <= 0) p.bubble = null; }
    switch (p.state) {
      case 'dragged': this.setAnim(p, 'dragged'); break;
      case 'air': this.stepAir(p, dt); break;
      case 'ground': this.stepGround(p, dt); break;
      case 'climb': this.stepClimb(p, dt); break;
      case 'hang': this.stepHang(p, dt); break;
      case 'sleep': this.stepSleep(p, dt); break;
      case 'dizzy': this.stepDizzy(p, dt); break;
      default: this.toAir(p, 0, 0);
    }
    // 兜底：坐标坏了或飞出屏幕，就从天上重新空降
    if (!isFinite(p.x) || !isFinite(p.y) || !isFinite(p.vx) || !isFinite(p.vy) ||
      p.y > this.H + 300 || p.x < -300 || p.x > this.W + 300) {
      this.respawn(p);
    }
  };

  World.prototype.respawn = function (p) {
    this.toAir(p, 0, 40);
    p.x = 60 + this.rand() * (this.W - 120);
    p.y = MENU_H + 6;
    p.chute = p.type.can.parachute;
    p.rot = 0;
    p.stunned = false;
    this.log(p.name + ' respawned (it does that)');
  };

  /* --- 空中 --- */
  World.prototype.stepAir = function (p, dt) {
    var hw = this.hw(p), bh = this.bh(p);
    if (p.chute) {
      p.vy = Math.min(p.vy + G * dt, 120);
      p.vx = p.vx * Math.pow(0.3, dt) + Math.sin(this.time * 1.7 + p.id) * 40 * dt;
      this.setAnim(p, 'parachute');
    } else {
      p.vy = Math.min(p.vy + G * dt, 2600);
      this.setAnim(p, p.vy < 0 ? 'jump' : 'fall');
    }
    var px = p.x, py = p.y;
    p.x += p.vx * dt;
    p.y += p.vy * dt;
    p.rot = p.thrown ? clamp(p.vx * 0.0004, -0.6, 0.6) : 0;

    // 屏幕左右边
    if (p.x < hw) { p.x = hw; this.bonk(p, null, 'left'); }
    if (p.x > this.W - hw) { p.x = this.W - hw; this.bonk(p, null, 'right'); }
    // 菜单栏当天花板：往上冲得够快、又会倒挂，就直接挂上去
    if (p.y - bh < MENU_H) {
      p.y = MENU_H + bh;
      if (p.vy < 0) {
        if (p.type.can.hang && p.vy < -500 && this.rand() < 0.7) { this.startHang(p); return; }
        p.vy = -p.vy * 0.25;
      }
    }

    // 窗口侧壁、底边（床不挡：从侧面丢进去也算）
    for (var i = 0; i < this.windows.length; i++) {
      var w = this.windows[i];
      if (!w.open || w.kind === 'bed') continue;
      var L = w.x, R = w.x + w.w, T = w.y, B = w.y + w.h;
      if (p.y > T + 8 && p.y - bh < B) {
        // 自己跳过去、速度不快、又会爬：一把抓住窗口侧壁开始爬；否则撞上弹开
        var grip = !p.thrown && !p.chute && p.type.can.climb && Math.abs(p.vx) < 650 && w.kind !== 'dock';
        if (px + hw <= L && p.x + hw > L) {
          if (grip) { this.startClimb(p, L, w, 1); return; }
          p.x = L - hw; this.bonk(p, w, 'left');
        } else if (px - hw >= R && p.x - hw < R) {
          if (grip) { this.startClimb(p, R, w, -1); return; }
          p.x = R + hw; this.bonk(p, w, 'right');
        }
      }
      if (p.vy < 0 && p.x > L && p.x < R && py - bh >= B && p.y - bh < B) {
        p.y = B + bh;
        p.vy = -p.vy * 0.2;
        w.shake = Math.max(w.shake, 0.4);
      }
    }

    // 床：脚落进床的内容区就睡
    var bed = this.bed;
    if (bed && bed.open && p.bedImmune <= 0 && p.type) {
      var inX = p.x > bed.x + 14 && p.x < bed.x + bed.w - 14;
      var inY = p.y > bed.y + 30 && p.y < bed.y + bed.h - 6;
      if (inX && inY) { this.tuckIn(p); return; }
    }

    // 着陆
    var s = this.landingSurf(px, py, p.x, p.y);
    if (s && p.vy >= 0) this.land(p, s);
  };

  World.prototype.bonk = function (p, w, side) {
    var impact = Math.abs(p.vx);
    p.vx = -p.vx * 0.35;
    if (impact > 650) {
      p.stunned = true;
      this.say(p, 'bonk', 0.8);
      this.emit('sfx', { name: 'bonk' });
      if (w) {
        w.shake = 1;
        w.rot = clamp(w.rot + (side === 'left' ? 1 : -1) * Math.min(4, impact / 500), -10, 10);
        this.log(p.name + ' bonked into ' + w.id + (w.kind === 'dock' ? '' : '.app'));
      } else {
        this.emit('screenShake', { side: side });
        this.log(p.name + ' hit the edge of the screen');
      }
    }
  };

  World.prototype.land = function (p, s) {
    var impact = p.vy;
    p.y = sy(s, p.x);
    p.owner = s.owner;
    p.vx = 0; p.vy = 0;
    p.rot = 0;
    p.thrown = false;
    var wasChute = p.chute;
    p.chute = false;
    p.state = 'ground';
    p.task = null;
    if (p.stomp && p.stomp.owner === s.owner && s.owner) {
      this.stompHit(p, s.owner);
      return;
    }
    p.stomp = null;
    if (p.stunned || impact > 1500) {
      p.stunned = false;
      this.startDizzy(p, 2.2 + this.rand());
      if (s.owner) s.owner.shake = Math.max(s.owner.shake || 0, 0.6);
      this.emit('sfx', { name: 'thud' });
      return;
    }
    if (impact > 350 || wasChute) {
      p.task = { kind: 'anim', name: 'land', t: 0 };
      this.setAnim(p, 'land', true);
    }
  };

  World.prototype.startDizzy = function (p, t) {
    p.state = 'dizzy';
    p.dizzyT = t;
    this.setAnim(p, 'dizzy', true);
  };

  World.prototype.stepDizzy = function (p, dt) {
    if (!this.followOwner(p)) return;
    p.dizzyT -= dt;
    this.setAnim(p, 'dizzy');
    if (p.dizzyT <= 0) { p.state = 'ground'; p.task = null; }
  };

  // 站在平台上：跟着窗口走；平台没了就掉下去。返回 false 表示已经掉了
  World.prototype.followOwner = function (p) {
    var o = p.owner;
    if (o && (o.dead || o.open === false)) { this.toAir(p, 0, 0); return false; }
    if (o && (o.dx || o.dy)) {
      // 窗口被甩得太快，站不住
      if (Math.abs(o.vx) > 2200 || o.vy > 1800 || o.vy < -2600) {
        this.toAir(p, o.vx * 0.5, Math.min(o.vy, 0) - 250);
        p.thrown = true;
        this.say(p, 'grab', 0.6);
        return false;
      }
      p.x += o.dx;
    }
    var s = this.surfOf(o);
    if (!s) { this.toAir(p, 0, 0); return false; }
    if (p.x < s.x1 - 2 || p.x > s.x2 + 2) { this.toAir(p, 0, 0); return false; }
    p.y = sy(s, p.x);
    return true;
  };

  /* --- 地面：执行当前任务，没任务就挑一个 --- */
  World.prototype.stepGround = function (p, dt) {
    if (!this.followOwner(p)) return;
    var s = this.surfOf(p.owner);
    var hw = this.hw(p);
    // 斜窗口：站不稳，往低处滑
    if (Math.abs(s.slope) > 0.05) {
      p.x += s.slope * 320 * dt;
      if (p.x < s.x1 - 2 || p.x > s.x2 + 2) {
        this.toAir(p, s.slope * 200, 0);
        this.log(p.name + ' slid off a crooked window');
        return;
      }
      p.y = sy(s, p.x);
    }

    if (!p.task) {
      p.idleGap -= dt;
      this.setAnim(p, 'idle');
      if (p.idleGap > 0) return;
      p.task = this.chooseTask(p, s);
      p.idleGap = 0.2 + this.rand() * 0.8;
      if (!p.task) return;
    }
    var t = p.task;
    t.t = (t.t || 0) + dt;
    var speed = p.type.personality.walkSpeed * this.S;

    switch (t.kind) {
      case 'idle':
        this.setAnim(p, 'idle');
        if (t.t > t.dur) p.task = null;
        break;

      case 'anim': { // 播完一段不循环的动画（着陆、手势）；退路到循环动画时按时长收尾
        this.setAnim(p, t.name);
        var ai = p.type.info(p.anim.name);
        var finished = ai && !ai.loop ? this.animDone(p) : t.t > (t.dur || 1.2);
        if (finished || t.t > 8) p.task = t.then || null;
        break;
      }

      case 'walk':
        if (this.walkTo(p, s, t.tx, t.run ? speed * 2.2 : speed, dt)) p.task = null;
        break;

      case 'kick': this.doKick(p, s, t, speed, dt); break;

      case 'stomp': {
        var tx = t.side < 0 ? s.x1 + hw + 6 : s.x2 - hw - 6;
        if (this.walkTo(p, s, tx, speed * 1.6, dt)) {
          p.stomp = { owner: p.owner, left: 3, side: t.side };
          this.hop(p, 0, -560);
        }
        break;
      }

      case 'toEdge': {
        var ex = t.side < 0 ? hw : this.W - hw;
        if (this.walkTo(p, s, ex, speed * 1.4, dt, true)) {
          this.startClimb(p, t.side < 0 ? 0 : this.W, null, t.side);
        }
        break;
      }

      case 'doodle': this.doDoodle(p, t, dt); break;

      case 'sit':
        this.setAnim(p, 'sitEdge');
        if (t.t > t.dur) p.task = null;
        break;

      case 'peek': {
        var px = t.side < 0 ? s.x1 + hw * 0.7 : s.x2 - hw * 0.7;
        if (!t.there) {
          if (this.walkTo(p, s, px, speed, dt)) { t.there = true; t.t = 0; p.facing = t.side; }
        } else {
          this.setAnim(p, 'peekOver');
          p.facing = t.side;
          if (t.t > t.dur) p.task = null;
        }
        break;
      }

      case 'hop':
        this.hop(p, t.vx, t.vy);
        break;

      default:
        p.task = null;
    }
  };

  // 往 tx 走；到了返回 true。撞墙时可能改成爬墙或掉头。allowEdge：允许走到屏幕边上
  World.prototype.walkTo = function (p, s, tx, speed, dt, allowEdge) {
    var hw = this.hw(p);
    var lo = Math.max(allowEdge ? s.x1 : s.x1 + hw * 0.6, hw);
    var hi = Math.min(allowEdge ? s.x2 : s.x2 - hw * 0.6, this.W - hw);
    tx = clamp(tx, lo, hi);
    var dx = tx - p.x;
    if (Math.abs(dx) < 3) { this.setAnim(p, 'idle'); return true; }
    p.facing = sign(dx);
    this.setAnim(p, speed > p.type.personality.walkSpeed * this.S * 1.5 ? 'run' : 'walk');
    var step = Math.min(Math.abs(dx), speed * dt) * p.facing;
    var nx = p.x + step;
    var wall = this.wallBetween(p, p.x, nx);
    if (wall) {
      if (p.type.can.climb && this.rand() < 0.45 * p.type.personality.adventurousness) {
        this.startClimb(p, wall.x, wall.w, p.facing);
      } else {
        p.facing = -p.facing;
        p.task = null;
      }
      return false;
    }
    p.x = nx;
    p.y = sy(s, p.x);
    return false;
  };

  // 走路时前面有没有窗口 / Dock 的侧壁挡着
  World.prototype.wallBetween = function (p, x0, x1) {
    var hw = this.hw(p), bh = this.bh(p);
    for (var i = 0; i < this.windows.length; i++) {
      var w = this.windows[i];
      if (!w.open || w === p.owner) continue;
      if (!(p.y > w.y + 10 && p.y - bh < w.y + w.h)) continue;
      if (x0 + hw <= w.x + 1 && x1 + hw > w.x) return { x: w.x, w: w };
      if (x0 - hw >= w.x + w.w - 1 && x1 - hw < w.x + w.w) return { x: w.x + w.w, w: w };
    }
    return null;
  };

  World.prototype.hop = function (p, vx, vy) {
    var o = p.owner;
    this.toAir(p, vx, vy);
    p.bedImmune = 0.15;
    // stomp 跳起来后还要落回同一个窗口
    if (p.stomp && p.stomp.owner !== o) p.stomp = null;
  };

  World.prototype.stompHit = function (p, w) {
    var st = p.stomp;
    if (w.kind === 'normal' || w.kind === 'bed') {
      // 床只抖不转：入床判定和床垫都按未旋转的矩形算
      if (w.kind === 'normal') w.rot = clamp(w.rot + st.side * 1.8, -11, 11);
      w.y = Math.min(w.y + 4, this.floorY - w.h - 40);
      w.shake = Math.max(w.shake, 0.7);
      this.hurt(1.5, 'stomp');
      this.emit('sfx', { name: 'stomp' });
      if (st.left === 3) {
        this.say(p, 'stomp', 0.7);
        this.log(p.name + ' is stomping ' + w.id + '.app crooked');
      }
    }
    st.left--;
    if (st.left > 0) {
      p.task = { kind: 'hop', vx: 0, vy: -520 };
    } else {
      p.stomp = null;
      var laugh = p.type.firstOf(['gesture.laugh', 'gesture.cheer', 'gesture.excited']);
      p.task = laugh ? { kind: 'anim', name: laugh, t: 0 } : null;
      if (laugh) this.setAnim(p, laugh, true);
    }
  };

  /* --- 踢图标 --- */
  World.prototype.doKick = function (p, s, t, speed, dt) {
    var ic = t.icon;
    if (ic.state !== 'rest' || ic.owner !== p.owner) { p.task = null; return; }
    var hw = this.hw(p);
    if (t.phase === 'go') {
      var side = sign(p.x - ic.x);
      var tx = ic.x + side * (hw + ic.w * 0.3);
      if (this.walkTo(p, s, tx, speed * 2.2, dt)) {
        t.phase = 'kick';
        t.t = 0;
        p.facing = sign(ic.x - p.x);
        t.anim = p.type.firstOf(['gesture.kick', 'gesture.punch', 'gesture.paw']);
        t.hitAt = t.anim ? p.type.duration(t.anim) * 0.45 : 0;
        if (t.anim) this.setAnim(p, t.anim, true);
      } else if (t.t > 7) {
        p.task = null;
      }
      return;
    }
    if (t.anim) this.setAnim(p, t.anim);
    if (!t.hit && t.t >= t.hitAt) {
      t.hit = true;
      var power = 0.7 + 0.5 * p.type.personality.playfulness;
      ic.state = 'air';
      ic.owner = null;
      ic.vx = p.facing * (420 + this.rand() * 420) * power;
      ic.vy = -(520 + this.rand() * 420) * power;
      ic.spin = p.facing * (360 + this.rand() * 540);
      ic.kickedBy = p.name;
      this.kicks++;
      this.hurt(4, 'kick');
      this.emit('sfx', { name: 'kick' });
      this.emit('iconKicked', { id: ic.id });
      this.say(p, 'kick', 0.8);
      this.log(p.name + ' kicked ' + ic.id + ' across the desktop');
    }
    if (t.hit && (!t.anim || this.animDone(p))) {
      var laugh = p.type.firstOf(['gesture.laugh', 'gesture.cheer']);
      p.task = laugh && this.rand() < 0.6 ? { kind: 'anim', name: laugh, t: 0 } : null;
      if (p.task) this.setAnim(p, laugh, true);
    }
  };

  /* --- 涂鸦：在壁纸上乱画 --- */
  World.prototype.doDoodle = function (p, t, dt) {
    var bh = this.bh(p);
    if (!t.pen) {
      t.anim = p.type.firstOf(['gesture.paw', 'gesture.point', 'gesture.spark', 'gesture.talk', 'gesture.think']);
      t.cx = p.x + p.facing * this.hw(p) * 2.2;
      t.cy = p.y - bh * 0.9;
      t.pen = { x: t.cx, y: t.cy, a: this.rand() * Math.PI * 2 };
      this.hurt(2, 'doodle');
      this.say(p, 'doodle', 0.6);
      this.log(p.name + ' is drawing on your wallpaper');
    }
    if (t.anim) {
      this.setAnim(p, t.anim);
      if (this.animDone(p)) this.setAnim(p, t.anim, true);
    } else {
      this.setAnim(p, 'idle');
    }
    var pen = t.pen;
    var r = 26 * this.S;
    pen.a += (this.rand() - 0.5) * 1.6;
    var ddx = pen.x - t.cx, ddy = pen.y - t.cy;
    if (ddx * ddx + ddy * ddy > r * r) pen.a = Math.atan2(-ddy, -ddx) + (this.rand() - 0.5);
    var nx = pen.x + Math.cos(pen.a) * 170 * dt;
    var ny = pen.y + Math.sin(pen.a) * 170 * dt;
    ny = Math.min(ny, p.y - 6);
    this.emit('ink', { x1: pen.x, y1: pen.y, x2: nx, y2: ny, color: p.type.color, w: 2.5 * this.S });
    pen.x = nx; pen.y = ny;
    if (t.t > t.dur) p.task = null;
  };

  /* --- 爬墙 / 倒挂 --- */
  World.prototype.startClimb = function (p, wallX, w, dir) {
    if (!p.type.can.climb) { p.task = null; return; }
    p.state = 'climb';
    p.task = null;
    p.facing = dir;
    p.wall = { x: wallX, w: w, side: dir };
    p.x = wallX - dir * this.hw(p); // 动画里墙在 foot.x + body.w/2，朝左时镜像
    p.climbT = 0;
    this.setAnim(p, 'climb', true);
  };

  World.prototype.stepClimb = function (p, dt) {
    var wl = p.wall;
    var bh = this.bh(p);
    p.climbT = (p.climbT || 0) + dt;
    this.setAnim(p, 'climb');
    var speed = p.type.personality.walkSpeed * this.S * 0.9;
    if (wl.w) {
      var w = wl.w;
      if (!w.open) { this.toAir(p, 0, 0); return; }
      p.y += w.dy;
      wl.x = wl.side > 0 ? w.x : w.x + w.w;
      p.x = wl.x - wl.side * this.hw(p);
      p.y -= speed * dt;
      if (p.y > w.y + w.h + bh * 0.5) { this.toAir(p, 0, 0); return; }
      if (p.y <= w.y + 2) {
        // 翻上窗口顶
        var s = this.winSurf(w);
        p.state = 'ground';
        p.owner = w;
        p.wall = null;
        p.x = clamp(wl.x + wl.side * (this.hw(p) + 4), s.x1 + 2, s.x2 - 2);
        p.y = sy(s, p.x);
        var r = this.rand();
        if (r < 0.35 && p.type.can.peekOver) p.task = { kind: 'peek', side: -wl.side, dur: 2 + this.rand() * 2 };
        else p.task = null;
        return;
      }
    } else {
      // 屏幕边：爬到顶就倒挂在菜单栏下面
      p.y -= speed * dt;
      if (p.y - bh <= MENU_H + 2) {
        if (p.type.can.hang) { this.startHang(p); p.facing = -wl.side; }
        else this.toAir(p, -wl.side * 120, 0);
        return;
      }
    }
    // 偶尔手滑
    if (p.climbT > 1.2 && this.rand() < dt * 0.05) {
      this.toAir(p, -wl.side * 80, 0);
      this.log(p.name + ' lost grip');
    }
  };

  World.prototype.startHang = function (p) {
    p.state = 'hang';
    p.task = null;
    p.wall = null;
    p.vx = 0; p.vy = 0;
    p.y = MENU_H + this.bh(p); // 天花板在 foot.y - body.h
    p.hangT = 3 + this.rand() * 5;
    p.rot = 0;
    p.thrown = false;
    this.setAnim(p, 'hang', true);
    this.say(p, 'hang', 0.6);
    this.log(p.name + ' is hanging from the menu bar');
  };

  World.prototype.stepHang = function (p, dt) {
    var hw = this.hw(p);
    this.setAnim(p, 'hang');
    p.y = MENU_H + this.bh(p);
    p.x += p.facing * p.type.personality.walkSpeed * this.S * 0.5 * dt;
    if (p.x < hw) { p.x = hw; p.facing = 1; }
    if (p.x > this.W - hw) { p.x = this.W - hw; p.facing = -1; }
    this.hurt(0.6 * dt);
    p.hangT -= dt;
    if (p.hangT <= 0) this.toAir(p, 0, 0);
  };

  /* --- 睡觉 --- */
  World.prototype.sleepDuration = function (p) {
    var base = 6 + 5 * p.type.personality.sleepiness;
    var k = Math.max(0.4, 1 - 0.09 * (this.round - 1));
    return base * k * (0.85 + this.rand() * 0.3);
  };

  World.prototype.tuckIn = function (p) {
    var bed = this.bed;
    p.state = 'sleep';
    p.owner = bed;
    p.task = null;
    p.vx = 0; p.vy = 0; p.rot = 0;
    p.chute = false;
    p.stunned = false;
    p.thrown = false;
    p.stomp = null;
    p.x = clamp(p.x, bed.x + 20 + this.hw(p) * 0.6, bed.x + bed.w - 20 - this.hw(p) * 0.6);
    p.y = this.mattressY();
    p.sleepT = this.sleepDuration(p);
    p.sleepMax = p.sleepT;
    p.waking = false;
    this.setAnim(p, 'sleep', true);
    this.say(p, 'sleep', 0.5);
    this.emit('sfx', { name: 'plop' });
    this.emit('tucked', { id: p.id });
    this.log(p.name + ' fell asleep in bed.app');
  };

  World.prototype.mattressY = function () {
    return this.bed.y + this.bed.h - 30;
  };

  World.prototype.stepSleep = function (p, dt) {
    var bed = this.bed;
    if (!bed.open) { this.toAir(p, 0, 0); return; }
    p.x += bed.dx;
    p.y = this.mattressY();
    if (!p.waking) {
      this.setAnim(p, 'sleep');
      p.sleepT -= dt;
      if (p.sleepT <= 0) {
        p.waking = true;
        var yawn = p.type.firstOf(['gesture.yawn', 'gesture.stretch']);
        if (yawn) this.setAnim(p, yawn, true);
        else this.setAnim(p, 'idle', true);
        p.wakeT = 0;
      }
      return;
    }
    p.wakeT += dt;
    if (this.animDone(p) || p.wakeT > 2.5 || (p.anim.name === 'idle' && p.wakeT > 0.4)) {
      this.say(p, 'wake', 0.8);
      this.log(p.name + ' woke up and escaped');
      var dir = p.x < bed.x + bed.w / 2 ? -1 : 1;
      this.toAir(p, dir * (220 + this.rand() * 160), -(950 + this.rand() * 250));
      p.bedImmune = 1.6;
    }
  };

  /* --- 挑下一件事（按性格加权，只从会的里选） --- */
  World.prototype.chooseTask = function (p, s) {
    var P = p.type.personality, r = this.rand;
    var onFloor = !p.owner;
    var opts = [];
    var self = this;
    var hw = this.hw(p);
    function add(w, fn) { if (w > 0) opts.push({ w: w, fn: fn }); }

    add(3, function () {
      var range = Math.min(500, (s.x2 - s.x1) * 0.8);
      return { kind: 'walk', tx: p.x + (r() - 0.5) * 2 * range, run: r() < 0.3 * P.playfulness };
    });
    add(0.8, function () { return { kind: 'idle', dur: 1 + r() * 2 }; });

    if (p.type.gestures.length) {
      add(1.3 * P.sociability, function () {
        var g = p.type.gestures[Math.floor(r() * p.type.gestures.length)];
        return { kind: 'anim', name: g };
      });
    }

    var targets = this.icons.filter(function (ic) {
      return ic.state === 'rest' && ic.owner === p.owner && Math.abs(ic.x - p.x) < 700;
    });
    if (targets.length) {
      add(3.2 * P.playfulness, function () {
        return { kind: 'kick', icon: targets[Math.floor(r() * targets.length)], phase: 'go' };
      });
    }

    if (p.owner && (p.owner.kind === 'normal' || p.owner.kind === 'bed')) {
      add(1.4 * P.playfulness, function () { return { kind: 'stomp', side: r() < 0.5 ? -1 : 1 }; });
    }
    if (onFloor && p.type.can.climb) {
      add(1.0 * P.adventurousness, function () { return { kind: 'toEdge', side: p.x < self.W / 2 ? -1 : 1 }; });
    }
    if (onFloor) {
      add(1.0 * P.curiosity, function () { return { kind: 'doodle', dur: 2.5 + r() * 2 }; });
    }
    if (p.owner && p.type.can.sitEdge) {
      add(1.2 * P.sleepiness, function () { return { kind: 'sit', dur: 3 + r() * 4 }; });
    }
    if (p.owner && p.type.can.peekOver) {
      add(0.9 * P.curiosity, function () { return { kind: 'peek', side: r() < 0.5 ? -1 : 1, dur: 2 + r() * 2.5 }; });
    }
    add((p.owner ? 1.2 : 0.7) * P.adventurousness, function () {
      var dir = r() < 0.5 ? -1 : 1;
      p.facing = dir;
      return { kind: 'hop', vx: dir * (120 + r() * 260), vy: -(620 + r() * 520) };
    });

    var total = 0;
    for (var i = 0; i < opts.length; i++) total += opts[i].w;
    var x = r() * total;
    for (var j = 0; j < opts.length; j++) {
      x -= opts[j].w;
      if (x <= 0) return opts[j].fn();
    }
    return null;
  };

  /* ---------- 图标 ---------- */
  World.prototype.stepIcon = function (ic, dt) {
    if (ic.state === 'held') return;
    if (ic.state === 'rest') {
      var o = ic.owner;
      if (o && (o.dead || o.open === false)) { ic.state = 'air'; ic.owner = null; return; }
      if (o) ic.x += o.dx;
      var s = this.surfOf(o);
      if (!s || ic.x < s.x1 - 4 || ic.x > s.x2 + 4) { ic.state = 'air'; ic.owner = null; ic.vx = 0; ic.vy = 0; return; }
      // 斜窗口上也会滑
      if (Math.abs(s.slope) > 0.05) ic.x += s.slope * 260 * dt;
      ic.y = sy(s, ic.x);
      ic.rot *= Math.pow(0.001, dt);
      return;
    }
    var px = ic.x, py = ic.y;
    ic.vy = Math.min(ic.vy + G * dt, 2600);
    ic.x += ic.vx * dt;
    ic.y += ic.vy * dt;
    ic.rot += ic.spin * dt;
    var hw = ic.w / 2;
    if (ic.x < hw) { ic.x = hw; ic.vx = Math.abs(ic.vx) * 0.55; ic.spin = -ic.spin; }
    if (ic.x > this.W - hw) { ic.x = this.W - hw; ic.vx = -Math.abs(ic.vx) * 0.55; ic.spin = -ic.spin; }
    if (ic.y - ic.h < MENU_H) { ic.y = MENU_H + ic.h; ic.vy = Math.abs(ic.vy) * 0.4; }
    var s2 = this.landingSurf(px, py, ic.x, ic.y);
    if (s2 && ic.vy >= 0) {
      ic.y = sy(s2, ic.x);
      if (ic.vy > 420) {
        ic.vy = -ic.vy * 0.38;
        ic.vx *= 0.7;
        ic.spin *= 0.6;
      } else {
        ic.state = 'rest';
        ic.owner = s2.owner;
        ic.vx = 0; ic.vy = 0; ic.spin = 0;
        ic.rot = ((ic.rot % 360) + 540) % 360 - 180; // 归一化后慢慢摆正
      }
    }
    if (!isFinite(ic.x) || !isFinite(ic.y) || ic.y > this.H + 200) {
      ic.x = this.W / 2; ic.y = MENU_H + 80; ic.vx = 0; ic.vy = 0; ic.state = 'air';
    }
  };

  /* ---------- 规则：稳定度、回合 ---------- */
  World.prototype.asleepCount = function () {
    var n = 0;
    for (var i = 0; i < this.pets.length; i++) {
      if (this.pets[i].state === 'sleep' && !this.pets[i].waking) n++;
    }
    return n;
  };

  World.prototype.stepRules = function (dt) {
    if (this.over) return;
    // 先判崩溃（回血放在后面，不然稳定度永远到不了 0）
    if (this.stability <= 0) { this.panic(); return; }
    var asleep = this.asleepCount();
    this.stability = clamp(this.stability + dt * (0.12 + 0.6 * asleep), 0, 100);
    // 回合：全员同时睡着
    if (this.clearing > 0) {
      this.clearing -= dt;
      if (this.clearing <= 0) this.nextRound();
    } else if (asleep > 0 && asleep === this.pets.length) {
      this.clearing = 2.4;
      this.stability = clamp(this.stability + 20, 0, 100);
      this.emit('clear', { round: this.round, n: asleep });
      this.emit('sfx', { name: 'clear' });
      this.log('ALL QUIET. round ' + this.round + ' cleared');
      // 睡满这几秒再说
      for (var i = 0; i < this.pets.length; i++) this.pets[i].sleepT = Math.max(this.pets[i].sleepT, 3);
    }
  };

  World.prototype.panic = function () {
    this.over = true;
    this.emit('panic', { round: this.round });
    this.emit('sfx', { name: 'panic' });
    var self = this;
    // 宠物们开派对：全醒，跳起来
    this.pets.forEach(function (p) {
      if (p.state === 'sleep') { self.toAir(p, (self.rand() - 0.5) * 600, -900); p.bedImmune = 99; }
    });
  };

  World.prototype.nextRound = function () {
    this.round++;
    var type = this.types[this.spawnIdx % this.types.length];
    this.spawnIdx++;
    var newbie = this.spawnPet(type, 80 + this.rand() * (this.W - 160), 0);
    this.emit('round', { round: this.round, name: newbie ? newbie.name : null });
    // 新来的把大家吵醒（陆续醒）
    for (var i = 0; i < this.pets.length; i++) {
      var p = this.pets[i];
      if (p.state === 'sleep') p.sleepT = 0.4 + this.rand() * 2.2;
    }
  };

  /* ---------- 玩家输入接口 ---------- */
  World.prototype.petAt = function (x, y) {
    for (var i = this.pets.length - 1; i >= 0; i--) {
      var p = this.pets[i];
      var hw = Math.max(this.hw(p), 22) + 6, bh = this.bh(p);
      if (x > p.x - hw && x < p.x + hw && y > p.y - bh - 12 && y < p.y + 8) return p;
    }
    return null;
  };

  World.prototype.grab = function (p, x, y) {
    if (p.state === 'sleep') {
      this.log(p.name + ' was pulled out of bed (grumpy)');
      p.bedImmune = 0.6;
    }
    this.toAir(p, 0, 0);
    p.state = 'dragged';
    p.chute = false;
    p.stomp = null;
    p.stunned = false;
    p.offX = p.x - x;
    p.offY = p.y - y;
    this.say(p, 'grab', 0.5);
    this.emit('sfx', { name: 'grab' });
  };

  World.prototype.dragPet = function (p, x, y, vx) {
    // 抓点慢慢收拢到头顶，看起来像被拎着
    p.offX *= 0.85;
    var want = this.bh(p) + 6;
    p.offY += (want - p.offY) * 0.2;
    p.x = x + p.offX;
    p.y = y + p.offY;
    p.rot += (clamp(-vx * 0.0005, -0.7, 0.7) - p.rot) * 0.25;
  };

  World.prototype.release = function (p, vx, vy) {
    var sp = Math.sqrt(vx * vx + vy * vy);
    if (sp > 2600) { vx *= 2600 / sp; vy *= 2600 / sp; }
    this.toAir(p, vx, vy);
    p.thrown = sp > 300;
    if (sp > 1200) this.log('you yeeted ' + p.name);
  };

  World.prototype.moveWindow = function (w, x, y) {
    w.x = clamp(x, -w.w + 70, this.W - 70);
    w.y = clamp(y, MENU_H + 2, this.floorY - 36);
    w.rot *= 0.86; // 拖动时慢慢扶正
    if (Math.abs(w.rot) < 0.05) w.rot = 0;
  };

  World.prototype.closeWindow = function (w) {
    if (!w.closable) { w.shake = 1; return false; }
    w.open = false;
    this.log(w.id + '.app closed. everything on it fell.');
    return true;
  };

  World.prototype.openWindow = function (w) {
    if (w.open) { w.shake = 0.6; return; }
    w.open = true;
    w.x = clamp(w.x, 10, this.W - w.w - 10);
    w.y = clamp(w.y, MENU_H + 10, this.floorY - w.h - 80);
    w.px = w.x; w.py = w.y;
    w.rot = 0;
  };

  World.prototype.grabIcon = function (ic) {
    ic.state = 'held';
    ic.owner = null;
    ic.spin = 0;
  };

  World.prototype.moveIcon = function (ic, x, y) {
    ic.x = clamp(x, ic.w / 2, this.W - ic.w / 2);
    ic.y = clamp(y, MENU_H + ic.h, this.floorY);
  };

  World.prototype.releaseIcon = function (ic, vx, vy) {
    ic.state = 'air';
    ic.vx = clamp(vx, -2000, 2000);
    ic.vy = clamp(vy, -2000, 2000);
    ic.spin = vx * 0.3;
  };

  // 框选出来的矩形变成一块临时平台
  World.prototype.addLedge = function (x, y, w, h) {
    if (w < 30) return null;
    if (this.ledges.length >= 3) { this.ledges[0].dead = true; this.ledges.shift(); }
    var l = { kind: 'ledge', x: x, y: y, w: w, h: Math.max(h, 8), life: 10, max: 10, dead: false, dx: 0, dy: 0 };
    this.ledges.push(l);
    this.buildSurfaces();
    return l;
  };

  var api = { World: World, layout: layout, MENU_H: MENU_H, SAY: SAY };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.DeskSim = api;
})(typeof window !== 'undefined' ? window : globalThis);
