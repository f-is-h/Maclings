/*
 * 桌面世界的模拟层：窗口、图标、宠物、物理、行为、回合与结局。
 * 不碰 DOM，只读写纯数据；画面和输入由 desktop.js 负责，node 里也能直接跑几千帧做冒烟测试。
 *
 * 宠物只通过 PetType 的接口（has / resolve / firstOf / duration / gestures / can / personality / body / want）
 * 决定做什么，不判断物种。说的话、日志都只给出 key 和参数，由画面层按语言翻译。
 */
(function (root) {
  'use strict';

  var G = 2300;            // 重力 px/s²
  var MENU_H = 28;         // 菜单栏高度
  var MAX_PETS = 30;       // 桌面上最多几只（画面层在手机、低端设备上会调低 world.maxPets）

  function clamp(v, a, b) { return v < a ? a : v > b ? b : v; }
  function sign(v) { return v < 0 ? -1 : 1; }

  /*
   * 逐回合难度（纯函数，冒烟测试和汇报里的变化表都用它）。前三回合只有"睡醒了会溜"，后面一项一项加：
   *   sleepK   睡眠时长倍数（另外每多一只宠物多睡 perPet 秒，只数多时也来得及全哄睡）
   *   stir     醒来前在被窝里翻身多久（这段时间点它一下就能哄回去）
   *   restless 睡着的每只每秒提前翻身的概率
   *   dodge    光标靠近时躲开的概率（只对鼠标）
   *   wriggle  被拎着几秒后挣脱（0 = 不会）
   *   rescue   醒着的去把同伴拽出被窝的冷却秒数（0 = 不会）
   *   bedSpeed 睡觉.app 自己左右挪的速度（px/s）
   *   bedScale 睡觉.app 的宽度倍数
   *   hurtK    捣乱伤害倍数
   *   drain    每只醒着的宠物每秒磨掉的稳定度
   *   regen    回血倍数（按睡着的比例回血）
   *   energy   走路、爬墙快慢倍数
   */
  function difficulty(r) {
    r = Math.max(1, r | 0);
    return {
      sleepK: r === 1 ? 1.3 : r === 2 ? 1.15 : Math.max(0.55, 1 - 0.04 * (r - 3)),
      perPet: 1.4,
      stir: r <= 3 ? 3 : Math.max(1.1, 3 - 0.14 * (r - 3)),
      restless: r < 3 ? 0 : Math.min(0.03, 0.004 * (r - 2)),
      dodge: r < 4 ? 0 : Math.min(0.75, 0.25 + 0.05 * (r - 4)),
      wriggle: r < 6 ? 0 : Math.max(1.3, 3.6 - 0.15 * (r - 6)),
      rescue: r < 7 ? 0 : Math.max(5, 16 - (r - 7)),
      bedSpeed: r < 5 ? 0 : Math.min(70, 16 + 6 * (r - 5)),
      bedScale: r < 9 ? 1 : Math.max(0.62, 1 - 0.04 * (r - 8)),
      hurtK: r === 1 ? 0.6 : r === 2 ? 0.85 : Math.min(1.6, 1 + 0.03 * (r - 3)),
      drain: r < 4 ? 0 : Math.min(0.2, 0.012 * (r - 3)),
      regen: Math.max(0.5, 1 - 0.025 * (r - 1)),
      energy: Math.min(1.35, 1 + 0.025 * (r - 1))
    };
  }

  // 活泼等级越低越好过，得分按等级打折（等级 0 不会关机）
  var SCORE_K = [0.2, 0.5, 0.75, 1];

  // 攀爬：和 App 导出的 climb 一致。一下分两半：前半下伸手（身子不动），后半下把身子拉上去一个岩点（慢起慢停）。
  // k 是爬了几下（可以带小数），返回身子总共被拉上去几个岩点
  function climbLift(k) {
    var n = Math.floor(k), ph = k - n;
    var u = clamp((ph - 0.5) / 0.5, 0, 1);
    return n + u * u * (3 - 2 * u);
  }

  // 随手做的小动作里不选这些：要么有前因后果（受伤、生气、戴东西），要么由专门的行为调用
  var NOT_FIDGET = ['gesture.hurt', 'gesture.putOn', 'gesture.takeOff', 'gesture.bathe', 'gesture.shakeDry',
    'gesture.scared', 'gesture.sad', 'gesture.facepalm', 'gesture.coverEars', 'gesture.angry', 'gesture.sulk',
    'gesture.peekBack', 'gesture.kick', 'gesture.punch', 'gesture.paw', 'gesture.turnAround', 'gesture.tiptoe',
    'gesture.confused', 'gesture.guitar'];
  // 弹吉他：pet.json 里叫 guitar（也认 gesture.guitar）；没有这段动画就当不会
  var GUITAR = ['guitar', 'gesture.guitar'];
  // 打字（终端、备忘录）时用的动作，没有就退到说话、思考
  var TYPING = ['gesture.laptop', 'gesture.desktop', 'gesture.talk', 'gesture.think'];
  var HAPPY = ['gesture.laugh', 'gesture.cheer', 'gesture.excited', 'gesture.peace', 'gesture.wave'];
  var DANCE = ['gesture.dance', 'gesture.hula', 'gesture.breakdance', 'gesture.march', 'gesture.sway', 'gesture.excited', 'gesture.cheer'];
  var HIT = ['gesture.kick', 'gesture.punch', 'gesture.paw'];

  // 捣蛋等级（和 App 的"活泼等级"一致）：0 乖巧 / 1 调皮 / 2 捣蛋 / 3 大闹
  var HURT_K = [0, 0.45, 0.75, 1];

  // 视口尺寸 → 布局（纯函数，node 冒烟测试也用它）
  function layout(W, H, dockSlots) {
    var narrow = W < 760;
    var dockW = Math.min(W - 16, 40 + dockSlots * (narrow ? 50 : 62));
    var dockH = narrow ? 58 : 66;
    var floorY = H - 4;
    var wins = [];
    if (narrow) {
      wins.push({ id: 'readme', kind: 'normal', x: 10, y: MENU_H + 12, w: W - 20, h: Math.min(206, H * 0.3), rot: -1, closable: true });
      var nbw = Math.min(300, W - 40);
      wins.push({ id: 'bed', kind: 'bed', x: W / 2 - nbw / 2, y: Math.max(MENU_H + 250, H * 0.5), w: nbw, h: 160, rot: 0 });
      wins.push({ id: 'terminal', kind: 'normal', x: 14, y: MENU_H + 60, w: W - 28, h: 170, rot: 1.5, closable: true, open: false });
      wins.push({ id: 'sticky', kind: 'normal', x: W / 2 - 110, y: MENU_H + 90, w: 220, h: 168, rot: -3, closable: true, open: false });
    } else {
      var rw = Math.min(400, W * 0.36);
      wins.push({ id: 'readme', kind: 'normal', x: W * 0.05, y: MENU_H + 48, w: rw, h: 336, rot: -1.5, closable: true });
      var tw = Math.min(420, W * 0.34);
      wins.push({ id: 'terminal', kind: 'normal', x: W * 0.56, y: MENU_H + 34, w: tw, h: 200, rot: 2.2, closable: true });
      var bw = Math.min(340, W * 0.3);
      wins.push({ id: 'bed', kind: 'bed', x: W * 0.62 - bw / 2 + 40, y: Math.max(MENU_H + 300, H * 0.5), w: bw, h: 200, rot: 0 });
      wins.push({ id: 'sticky', kind: 'normal', x: W * 0.06 + 40, y: Math.max(MENU_H + 370, H * 0.57), w: 220, h: 168, rot: -3, closable: true });
    }
    // 这些窗口从菜单打开，开局是关着的
    var aw = Math.min(360, W - 24);
    wins.push({ id: 'about', kind: 'normal', x: W / 2 - aw / 2, y: MENU_H + 60, w: aw, h: 392, rot: 0, closable: true, open: false });
    var sw = Math.min(330, W - 24);
    wins.push({ id: 'settings', kind: 'normal', x: W / 2 - sw / 2 + 30, y: MENU_H + 90, w: sw, h: 260, rot: 0, closable: true, open: false });
    // 宠物自己会打开的备忘录，和 Dock 里的计算器、照片
    var mw = Math.min(280, W - 28);
    wins.push({ id: 'memo', kind: 'normal', x: narrow ? W / 2 - mw / 2 : W * 0.3, y: MENU_H + (narrow ? 70 : 130), w: mw, h: 210, rot: -1, closable: true, open: false });
    wins.push({ id: 'calc', kind: 'normal', x: narrow ? W / 2 - 105 : W * 0.72 - 105, y: MENU_H + (narrow ? 60 : 90), w: 210, h: 292, rot: 1, closable: true, open: false });
    var pw = Math.min(352, W - 24);
    wins.push({ id: 'photos', kind: 'normal', x: W / 2 - pw / 2 - (narrow ? 0 : 60), y: MENU_H + (narrow ? 60 : 70), w: pw, h: narrow ? 330 : 352, rot: 0, closable: true, open: false });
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
    this.dockSlots = opts.dockSlots || (types.length + 3);
    this.events = [];
    this.nextId = 1;
    this.W = opts.W || 1280;
    this.H = opts.H || 800;
    this.mischief = 3;           // 网站默认"大闹"，可在设置里调低
    this.maxPets = opts.maxPets || MAX_PETS;
    this.cursor = { x: 0, y: 0, vx: 0, vy: 0, on: false };
    this.trash = null;           // 垃圾桶在屏幕上的矩形，由画面层每次布局后告诉我们
    this.endingSeen = false;
    this.reset();
  }

  World.prototype.emit = function (type, data) {
    data = data || {};
    data.type = type;
    this.events.push(data);
    if (this.events.length > 400) this.events.splice(0, this.events.length - 400);
  };

  // 日志只给 key 和参数（a 一般是宠物名，b 是对象名）
  World.prototype.log = function (k, a, b) { this.emit('log', { k: k, a: a, b: b }); };
  World.prototype.fx = function (kind, x, y, n) { this.emit('fx', { kind: kind, x: x, y: y, n: n || 1 }); };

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
    this.bedBaseW = this.bed.w;
    this.bed.dir = 1;
    this.bed.held = false;       // 主人正拖着床：床不自己挪
    this.ledges = [];
    this.icons = [];
    this.iconSpecs.forEach(function (sp) { self.addIcon(sp); });
    this.spreadIcons();
    this.pets = [];
    this.scenes = [];
    this.stability = 100;
    this.round = 1;
    this.D = difficulty(1);
    this.phase = 'play';         // play / ending / over
    this.endingSeen = false;     // 看过第一次结局了（之后的结局卡片简短一点）
    this.over = false;
    this.clearing = 0;
    this.spawnIdx = 0;
    this.time = 0;
    // 成绩：只算真正在玩的时间（结局卡片、定格、关机画面不算）
    this.runTime = 0;
    this.roundT = 0;
    this.score = 0;
    this.lastGain = 0;           // 上一回合得了多少分
    this.roundMinM = this.mischief; // 这一回合里最低的活泼等级（得分按它打折，免得中途调高骗分）
    this.runMinM = this.mischief;   // 这一局里最低的活泼等级（分享图上标出来；乖巧等级不记纪录）
    this.tuckN = 0;              // 入睡顺序（床位按它排）
    this.rescueCool = 0;
    this.kicks = 0;
    this.yeets = 0;
    this.throws = 0;             // 用力扔出的次数（结局分享图用）
    this.snacks = 0;             // 喂过的零食（计算器会"算"出这个数）
    this.partyT = 0;
    this.partyGuitar = 0;        // 派对上弹吉他的那只（id）
    this.cursorThief = null;     // 正拿着主人光标的宠物
    this.pauseT = 0;             // 定格（创造亚当彩蛋）剩余秒数：期间整个世界不动
    this.creation = null;
    this.creationCool = 0;
    this.creationHold = 0;
    this.napCool = 6;
    this.sceneCool = 8;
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

  World.prototype.addIcon = function (sp) {
    var ic = {
      id: sp.id, w: sp.w || 76, h: sp.h || 86,
      x: clamp(sp.fx * this.W, 50, this.W - 50), y: sp.y || (MENU_H + 100 + (sp.dy || 0)),
      vx: 0, vy: 0, rot: 0, spin: 0, state: 'air', owner: null, kickedBy: null
    };
    this.icons.push(ic);
    return ic;
  };

  World.prototype.removeIcon = function (id) {
    this.icons = this.icons.filter(function (ic) { return ic.id !== id; });
  };

  // 窄屏时 clamp 会把几个图标挤到同一点：按 x 排好，至少隔一个图标宽
  World.prototype.spreadIcons = function () {
    var sorted = this.icons.slice().sort(function (a, b) { return a.x - b.x; });
    for (var si = 1; si < sorted.length; si++) {
      if (sorted[si].x - sorted[si - 1].x < sorted[si].w) sorted[si].x = sorted[si - 1].x + sorted[si].w;
    }
    for (var sj = sorted.length - 1; sj >= 0; sj--) {
      var maxX = this.W - sorted[sj].w / 2 - (sorted.length - 1 - sj) * sorted[sj].w;
      if (sorted[sj].x > maxX) sorted[sj].x = Math.max(sorted[sj].w / 2, maxX);
    }
  };

  // "整理"：图标飞回一排
  World.prototype.cleanUp = function () {
    var self = this;
    var x = 50;
    this.icons.forEach(function (ic) {
      ic.state = 'air'; ic.owner = null;
      ic.vx = (x - ic.x) * 1.6; ic.vy = -700 - self.rand() * 200; ic.spin = 0;
      ic.rot = 0;
      x += ic.w + 6;
      if (x > self.W - 40) x = 50;
    });
  };

  World.prototype.makeWin = function (w) {
    return {
      id: w.id, kind: w.kind, x: w.x, y: w.y, w: w.w, h: w.h, rot: w.rot || 0,
      px: w.x, py: w.y, dx: 0, dy: 0, vx: 0, vy: 0,
      open: w.open !== false, closable: !!w.closable, shake: 0, dragging: false, minimized: false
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
    // 床的宽度按新视口重算（后面回合会缩小）
    for (var bi = 0; bi < L.windows.length; bi++) if (L.windows[bi].kind === 'bed') this.bedBaseW = L.windows[bi].w;
    if (this.bed) this.bed.w = Math.round(this.bedBaseW * this.D.bedScale);
    this.windows.forEach(function (w) {
      if (w.kind === 'dock') return;
      w.w = Math.min(w.w, W - 20);
      w.x = clamp(w.x, -w.w + 80, W - 80);
      w.y = clamp(w.y, MENU_H + 4, Math.max(MENU_H + 4, self.floorY - 60));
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
      if (p.state === 'ground' || p.state === 'dizzy' || p.state === 'climb' || p.state === 'hang' || p.state === 'nap') self.toAir(p, 0, 0);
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
    if (this.pets.length >= this.maxPets) return null;
    var same = this.pets.filter(function (q) { return q.type === type; }).length;
    var p = {
      id: this.nextId++, type: type,
      name: type.name + (same ? ' #' + (same + 1) : ''),
      x: x, y: MENU_H + type.body.h * this.S + 2, vx: 0, vy: 40 + (delay || 0) * 10,
      facing: this.rand() < 0.5 ? -1 : 1,
      state: 'air', anim: { name: null, t: 0 }, owner: null, task: null,
      chute: type.can.parachute, rot: 0, stunned: false, bedImmune: 0,
      sleepT: 0, waking: false, dizzyT: 0, wall: null, hangT: 0,
      bubble: null, stomp: null, idleGap: 0.5, hidden: false, injury: 0,
      shakeN: 0, shakeDir: 0, shakeT: 0, pats: 0, afterLand: null, reach: false
    };
    this.pets.push(p);
    this.setAnim(p, p.chute ? 'parachute' : 'fall', true);
    this.say(p, 'spawn', 0.6);
    this.log('spawn', p.name);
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

  // 气泡：kind 是话题，r 决定选哪一句（画面层按语言挑），speech=true 时用宠物自己的"语言"说
  World.prototype.say = function (p, kind, chance, speech) {
    if (chance !== undefined && chance !== null && this.rand() > chance) return;
    p.bubble = { kind: kind, r: this.rand(), t: speech ? 1.5 : 1.9, max: speech ? 1.5 : 1.9, speech: !!speech };
    if (speech) this.emit('speak', { id: p.id, kind: kind, r: p.bubble.r });
  };

  World.prototype.toAir = function (p, vx, vy) {
    p.state = 'air';
    p.owner = null;
    p.task = null;
    p.wall = null;
    p.vx = vx; p.vy = vy;
    p.waking = false;
    p.hidden = false;
    p.reach = false;
  };

  World.prototype.hurt = function (amount, why) {
    if (this.over || this.phase !== 'play') return;
    amount *= HURT_K[this.mischief] * this.D.hurtK; // 第一回合手下留情，后面越来越狠
    // 人多分摊：醒着的超过 6 只后，总伤害按只数的平方根涨（还是越多越危险）。
    // 不然每回合开局全员醒着，伤害随只数平方涨，再强的人也会在十几回合撞墙，30 只永远见不到
    var aw = this.awakeN || 0;
    if (aw > 6) amount *= Math.sqrt(6 / aw);
    if (amount <= 0) return;
    this.stability = clamp(this.stability - amount, 0, 100);
    if (why) this.emit('hurt', { amount: amount, why: why });
  };

  World.prototype.step = function (dt) {
    dt = clamp(dt, 0, 1 / 30);
    // 定格：只走定格的计时，别的全停（窗口位移也不算，免得恢复时站在上面的东西被甩飞）
    if (this.pauseT > 0) {
      this.pauseT -= dt;
      if (this.creation) this.creation.t += dt;
      if (this.pauseT <= 0) this.endCreation();
      return;
    }
    this.time += dt;
    if (this.creationCool > 0) this.creationCool -= dt;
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
    if (this.partyT > 0) this.partyT -= dt;
    if (this.napCool > 0) this.napCool -= dt;
    if (this.sceneCool > 0) this.sceneCool -= dt;
    if (this.rescueCool > 0) this.rescueCool -= dt;
    if (this.phase === 'play' && !this.over) {
      this.runTime += dt;
      this.roundT += dt;
      this.roundMinM = Math.min(this.roundMinM, this.mischief);
      this.runMinM = Math.min(this.runMinM, this.mischief);
      this.moveBed(dt);
    }
    this.arrangeBed(dt);

    for (var k = 0; k < this.pets.length; k++) this.stepPet(this.pets[k], dt);
    for (var s = this.scenes.length - 1; s >= 0; s--) {
      this.stepScene(this.scenes[s], dt);
      if (this.scenes[s].dead) this.scenes.splice(s, 1);
    }
    for (var m = 0; m < this.icons.length; m++) this.stepIcon(this.icons[m], dt);
    this.checkCreation(dt);
    this.stepRules(dt);
  };

  /* --- 彩蛋：创造亚当。拎着一只慢慢靠近另一只，摆成"一只在左下、一只在右上、指尖快碰上" --- */
  var CREATION_OK = ['ground', 'dizzy', 'nap', 'hang', 'climb', 'float'];
  World.prototype.creationPair = function (d) {
    for (var i = 0; i < this.pets.length; i++) {
      var q = this.pets[i];
      if (q === d || q.hidden || CREATION_OK.indexOf(q.state) < 0) continue;
      var L = d.x < q.x ? d : q, U = L === d ? q : d;
      var dx = U.x - L.x, dy = L.y - U.y;
      var hs = this.hw(L) + this.hw(U), bh = this.bh(L);
      if (dx > hs * 0.8 && dx < hs * 2.2 && dy > bh * 0.25 && dy < bh * 1.7) return { l: L, u: U };
    }
    return null;
  };

  World.prototype.checkCreation = function (dt) {
    if (this.phase !== 'play' || this.creationCool > 0 || this.pauseT > 0) return;
    var d = null;
    for (var i = 0; i < this.pets.length; i++) if (this.pets[i].state === 'dragged') { d = this.pets[i]; break; }
    if (!d) { this.creationHold = 0; return; }
    // 要慢慢对准、停一下才算（往床里扔的时候一晃而过不触发）
    var mv = d.lastX === undefined ? 0 : Math.abs(d.x - d.lastX) + Math.abs(d.y - d.lastY);
    d.lastX = d.x; d.lastY = d.y;
    var pair = this.creationPair(d);
    if (!pair || mv > 500 * dt) { this.creationHold = 0; return; }
    this.creationHold += dt;
    if (this.creationHold >= 0.4) this.startCreation(pair.l, pair.u, d);
  };

  World.prototype.startCreation = function (L, U, dragged) {
    var self = this;
    this.creationHold = 0;
    this.creationCool = 40;
    if (this.cursorThief === L || this.cursorThief === U) this.returnCursor('drop');
    var hs = this.hw(L) + this.hw(U), bh = this.bh(L);
    // 没被拎着的那只不动，拎着的那只吸附到标准构图上
    if (dragged === U) {
      U.x = L.x + hs * 1.3; U.y = L.y - bh * 0.9;
    } else {
      L.x = U.x - hs * 1.3; L.y = U.y + bh * 0.9;
    }
    U.x = clamp(U.x, this.hw(U), this.W - this.hw(U));
    U.y = Math.max(U.y, MENU_H + this.bh(U) + 4);
    L.x = clamp(L.x, this.hw(L), this.W - this.hw(L));
    L.y = Math.min(L.y, this.floorY);
    [L, U].forEach(function (p, k) {
      self.cancelScene(p);
      self.toAir(p, 0, 0);
      p.state = 'pose';
      p.steal = false;
      p.chute = false;
      p.thrown = false;
      p.facing = k === 0 ? 1 : -1;
      p.rot = k === 0 ? -0.2 : -0.08;  // 亚当往后半躺，上帝往前探
      var n = p.type.firstOf(['gesture.point', 'gesture.paw', 'gesture.wave', 'gesture.peace']) || 'idle';
      p.type.want(n);
      self.setAnim(p, n, true);
      p.anim.t = p.type.duration(n) * 0.5; // 取动作中段那一帧，定住
    });
    this.creation = { l: L, u: U, t: 0, dur: 3.6 };
    this.pauseT = 3.6;
    this.emit('creation', { l: L.id, u: U.id });
    this.emit('sfx', { name: 'creation' });
    this.log('creation', U.name, L.name);
  };

  World.prototype.endCreation = function () {
    var c = this.creation;
    this.creation = null;
    this.pauseT = 0;
    if (!c) return;
    var self = this;
    [c.l, c.u].forEach(function (p, k) {
      if (p.state !== 'pose') return;
      self.toAir(p, (k === 0 ? -1 : 1) * 120, -380);
      p.rot = 0;
      p.afterLand = p.type.firstOf(['gesture.cheer', 'gesture.excited', 'gesture.laugh', 'gesture.peace']);
    });
    this.say(c.l, 'creation', 1);
    this.fx('hearts', (c.l.x + c.u.x) / 2, (c.l.y + c.u.y) / 2 - this.bh(c.l), 6);
    this.emit('creationEnd', {});
  };

  World.prototype.stepPet = function (p, dt) {
    p.anim.t += dt;
    if (p.bedImmune > 0) p.bedImmune -= dt;
    // 伤慢慢好：睡觉好得快，大约一两分钟揭掉
    if (p.injury > 0) p.injury = Math.max(0, p.injury - dt * (p.state === 'sleep' ? 1 / 25 : 1 / 75));
    if (p.bubble) { p.bubble.t -= dt; if (p.bubble.t <= 0) p.bubble = null; }
    if (p.shakeT > 0) { p.shakeT -= dt; if (p.shakeT <= 0) p.shakeN = 0; }
    switch (p.state) {
      case 'dragged':
        this.setAnim(p, 'dragged');
        // 后面的回合拎久了会扭来扭去挣脱
        p.heldT = (p.heldT || 0) + dt;
        if (this.phase === 'play' && this.D.wriggle > 0 && p.heldT > this.D.wriggle) this.wriggleFree(p);
        break;
      case 'air': this.stepAir(p, dt); break;
      case 'ground': this.stepGround(p, dt); break;
      case 'climb': this.stepClimb(p, dt); break;
      case 'hang': this.stepHang(p, dt); break;
      case 'sleep': this.stepSleep(p, dt); break;
      case 'nap': this.stepNap(p, dt); break;
      case 'float': this.stepFloat(p, dt); break;
      case 'dizzy': this.stepDizzy(p, dt); break;
      case 'cursor': this.stepCursor(p, dt); break;
      case 'gone': this.stepGone(p, dt); break;
      case 'trash': this.stepTrash(p, dt); break;
      case 'pose': break; // 定格摆姿势：由 endCreation 放开
      default: this.toAir(p, 0, 0);
    }
    // 拿着光标的被拎走、扔进床、飞出屏幕、进了垃圾桶：光标掉了
    if (this.cursorThief === p && (p.state === 'dragged' || p.state === 'sleep' || p.state === 'gone' || p.state === 'trash' || p.state === 'pose')) {
      this.returnCursor(p.state === 'dragged' ? 'grab' : 'drop');
    }
    // 兜底：坐标坏了或飞出屏幕太远，就从天上重新空降
    if (p.state !== 'gone' && (!isFinite(p.x) || !isFinite(p.y) || !isFinite(p.vx) || !isFinite(p.vy) ||
      p.y > this.H + 300 || p.x < -400 || p.x > this.W + 400)) {
      this.respawn(p);
    }
  };

  World.prototype.respawn = function (p) {
    this.toAir(p, 0, 40);
    p.x = 60 + this.rand() * Math.max(10, this.W - 120);
    p.y = MENU_H + this.bh(p) + 2;
    p.chute = p.type.can.parachute;
    p.rot = 0;
    p.stunned = false;
    p.thrown = false;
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
      // 从高处自己掉下来（不是被扔的）：有时候降落伞会打开
      if (!p.thrown && !p.chuteTried && p.vy > 650 && p.y < this.floorY - this.H * 0.4 && p.type.can.parachute) {
        p.chuteTried = true;
        if (this.rand() < 0.55) { p.chute = true; p.vy = 160; this.emit('sfx', { name: 'chute' }); }
      }
    }
    var px = p.x, py = p.y;
    p.x += p.vx * dt;
    p.y += p.vy * dt;
    p.rot = p.thrown ? clamp(p.vx * 0.0004, -0.6, 0.6) : 0;

    // 扔得够狠就直接飞出屏幕，过一会儿再回来
    var yeet = p.thrown && Math.abs(p.vx) > 1300;
    if (yeet) {
      if (p.x < -hw * 2 || p.x > this.W + hw * 2) { this.goOff(p); return; }
    } else {
      if (p.x < hw) { p.x = hw; this.bonk(p, null, 'left'); }
      if (p.x > this.W - hw) { p.x = this.W - hw; this.bonk(p, null, 'right'); }
    }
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

    // 扔出去撞到别的宠物、图标：保龄球
    if (p.thrown) this.bowl(p);

    // 跳起来够主人的光标
    if (p.reach && this.cursor.on) {
      var cdx = this.cursor.x - p.x, cdy = this.cursor.y - (p.y - bh);
      var tol = p.steal ? 40 : 26; // 来偷光标的手长一点
      if (Math.abs(cdx) < hw + 10 && Math.abs(cdy) < tol) { this.startCursor(p); return; }
    }

    // 跳过去救同伴：碰到被窝里那只就把它拽出来
    if (p.rescue) {
      var q = p.rescue;
      if (q.state !== 'sleep' || q.waking) p.rescue = null;
      else if (Math.abs(q.x - p.x) < hw + this.hw(q) && Math.abs((q.y - this.bh(q) / 2) - (p.y - bh / 2)) < (bh + this.bh(q)) * 0.6) {
        this.yank(p, q);
      }
    }

    // 掉进 Dock 里的垃圾桶
    var tr = this.trash;
    if (tr && p.vy > 0 && p.x > tr.x && p.x < tr.x + tr.w && p.y >= tr.y - 2 && py < tr.y + tr.h * 0.5) {
      this.trashIn(p); return;
    }

    // 床：脚落进床的内容区就睡
    var bed = this.bed;
    if (bed && bed.open && p.bedImmune <= 0) {
      var inX = p.x > bed.x + 14 && p.x < bed.x + bed.w - 14;
      var inY = p.y > bed.y + 30 && p.y < bed.y + bed.h - 6;
      if (inX && inY) { this.tuckIn(p); return; }
    }

    // 着陆
    var s = this.landingSurf(px, py, p.x, p.y);
    if (s && p.vy >= 0) this.land(p, s);
  };

  World.prototype.bowl = function (p) {
    var sp = Math.abs(p.vx) + Math.abs(p.vy);
    if (sp < 700) return;
    var hw = this.hw(p), bh = this.bh(p);
    for (var i = 0; i < this.pets.length; i++) {
      var q = this.pets[i];
      if (q === p || (q.state !== 'ground' && q.state !== 'dizzy' && q.state !== 'nap')) continue;
      if (Math.abs(q.x - p.x) < hw + this.hw(q) && Math.abs((q.y - this.bh(q) / 2) - (p.y - bh / 2)) < (bh + this.bh(q)) / 2) {
        this.cancelScene(q);
        this.toAir(q, p.vx * 0.6 + sign(q.x - p.x) * 200, -520);
        q.thrown = true;
        q.stunned = true;
        p.vx *= 0.4;
        this.say(q, 'bonk', 0.9);
        this.fx('stars', (p.x + q.x) / 2, p.y - bh * 0.6, 6);
        this.emit('sfx', { name: 'bonk' });
        this.log('bowl', p.name, q.name);
      }
    }
    for (var j = 0; j < this.icons.length; j++) {
      var ic = this.icons[j];
      if (ic.state !== 'rest') continue;
      if (Math.abs(ic.x - p.x) < hw + ic.w * 0.35 && p.y > ic.y - ic.h && p.y - bh < ic.y) {
        ic.state = 'air'; ic.owner = null;
        ic.vx = p.vx * 0.8; ic.vy = -520; ic.spin = sign(p.vx) * 600;
        this.emit('sfx', { name: 'kick' });
      }
    }
  };

  World.prototype.goOff = function (p) {
    p.state = 'gone';
    p.hidden = true;
    p.goneT = 1.3 + this.rand() * 0.9;
    p.goneSide = p.x < 0 ? -1 : 1;
    this.yeets++;
    this.emit('yeet', { id: p.id, side: p.goneSide, y: p.y });
    this.emit('sfx', { name: 'yeet' });
    this.log('yeet', p.name);
  };

  World.prototype.stepGone = function (p, dt) {
    p.goneT -= dt;
    if (p.goneT > 0) return;
    // 回来了：从天上空降，落地先发个脾气
    this.respawn(p);
    p.x = clamp(this.W / 2 + p.goneSide * this.W * (0.15 + this.rand() * 0.25), 40, this.W - 40);
    p.afterLand = p.type.firstOf(['gesture.angry', 'gesture.sulk', 'gesture.facepalm']);
    this.say(p, 'back', 1);
    this.log('back', p.name);
    this.emit('sfx', { name: 'spawn' });
  };

  World.prototype.trashIn = function (p) {
    p.state = 'trash';
    p.hidden = true;
    p.trashT = 1.4;
    p.vx = 0; p.vy = 0;
    this.emit('trashed', { id: p.id });
    this.emit('sfx', { name: 'trash' });
    this.log('trash', p.name);
  };

  World.prototype.stepTrash = function (p, dt) {
    p.trashT -= dt;
    if (p.trashT > 0) return;
    var tr = this.trash;
    if (tr) { p.x = tr.x + tr.w / 2; p.y = tr.y + 4; } else { p.y = this.floorY - 70; }
    this.toAir(p, (this.rand() < 0.5 ? -1 : 1) * (160 + this.rand() * 160), -1050);
    p.bedImmune = 0.8;
    p.afterLand = p.type.firstOf(['gesture.angry', 'gesture.shakeDry', 'gesture.facepalm']);
    this.say(p, 'notTrash', 1);
    this.emit('sfx', { name: 'boing' });
  };

  World.prototype.bonk = function (p, w, side) {
    var impact = Math.abs(p.vx);
    p.vx = -p.vx * 0.35;
    if (impact > 650) {
      p.stunned = true;
      this.say(p, 'bonk', 0.8);
      this.emit('sfx', { name: 'bonk' });
      this.fx('stars', p.x, p.y - this.bh(p), 4);
      if (w) {
        w.shake = 1;
        w.rot = clamp(w.rot + (side === 'left' ? 1 : -1) * Math.min(4, impact / 500), -10, 10);
        this.log('bonkWin', p.name, w.id);
      } else {
        this.emit('screenShake', { side: side });
        this.log('bonkEdge', p.name);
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
    p.reach = false;
    p.rescue = null;
    p.chuteTried = false;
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
    var after = p.afterLand;
    p.afterLand = null;
    if (after) { p.task = { kind: 'anim', name: after, t: 0 }; this.setAnim(p, after, true); return; }
    if (impact > 350 || wasChute) {
      p.task = { kind: 'anim', name: 'land', t: 0 };
      this.setAnim(p, 'land', true);
    }
  };

  World.prototype.startDizzy = function (p, t) {
    p.state = 'dizzy';
    p.dizzyT = t;
    p.task = null;
    this.setAnim(p, 'dizzy', true);
  };

  World.prototype.stepDizzy = function (p, dt) {
    if (!this.followOwner(p)) return;
    p.dizzyT -= dt;
    this.setAnim(p, 'dizzy');
    if (p.dizzyT <= 0) {
      p.state = 'ground';
      var after = p.afterLand;
      p.afterLand = null;
      p.task = after ? { kind: 'anim', name: after, t: 0 } : null;
    }
  };

  // 站在平台上：跟着窗口走；平台没了就掉下去。返回 false 表示已经掉了
  World.prototype.followOwner = function (p) {
    var o = p.owner;
    if (o && (o.dead || o.open === false)) { this.cancelScene(p); this.toAir(p, 0, 0); return false; }
    if (o && (o.dx || o.dy)) {
      // 窗口被甩得太快，站不住
      if (Math.abs(o.vx) > 2200 || o.vy > 1800 || o.vy < -2600) {
        this.cancelScene(p);
        this.toAir(p, o.vx * 0.5, Math.min(o.vy, 0) - 250);
        p.thrown = true;
        this.say(p, 'grab', 0.6);
        return false;
      }
      p.x += o.dx;
    }
    var s = this.surfOf(o);
    if (!s) { this.cancelScene(p); this.toAir(p, 0, 0); return false; }
    if (p.x < s.x1 - 2 || p.x > s.x2 + 2) { this.cancelScene(p); this.toAir(p, 0, 0); return false; }
    p.y = sy(s, p.x);
    return true;
  };

  /* --- 地面：执行当前任务，没任务就挑一个 --- */
  World.prototype.stepGround = function (p, dt) {
    if (!this.followOwner(p)) return;
    var s = this.surfOf(p.owner);
    var hw = this.hw(p);
    // 斜窗口：站不稳，往低处滑
    if (Math.abs(s.slope) > 0.05 && !(p.task && p.task.kind === 'scene')) {
      p.x += s.slope * 320 * dt;
      if (p.x < s.x1 - 2 || p.x > s.x2 + 2) {
        this.toAir(p, s.slope * 200, 0);
        this.log('slid', p.name);
        return;
      }
      p.y = sy(s, p.x);
    }

    if (this.dodgeCursor(p, dt)) return;

    // 偷光标：拿到手的往屏幕边上藏；还没拿到的接着去够
    if (!p.task && p.carry) p.task = { kind: 'stash', t: 0 };
    else if (!p.task && p.steal) p.task = { kind: 'steal', t: 0 };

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
    var speed = p.type.personality.walkSpeed * this.S * this.D.energy;

    switch (t.kind) {
      case 'idle':
        this.setAnim(p, 'idle');
        if (t.t > t.dur) p.task = null;
        break;

      case 'anim': { // 播完一段不循环的动画；图还没加载好就先等一下（最多 2 秒），别顶着 idle 画面"做动作"
        if (!t.started) {
          if (!p.type.want(t.name) && t.t < 2) { this.setAnim(p, 'idle'); break; }
          t.started = true; t.t = 0;
          this.setAnim(p, t.name, true);
        }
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

      case 'sit': { // 走到窗口边上坐下，腿垂在外面晃
        var sx = t.side < 0 ? s.x1 + hw * 0.3 : s.x2 - hw * 0.3;
        if (!t.there) {
          if (this.walkTo(p, s, sx, speed, dt, true)) { t.there = true; t.t = 0; }
        } else {
          p.facing = t.side;
          this.setAnim(p, 'sitEdge');
          if (t.t > t.dur) p.task = null;
        }
        break;
      }

      case 'peek': {
        var pxx = t.side < 0 ? s.x1 + hw * 0.7 : s.x2 - hw * 0.7;
        if (!t.there) {
          if (this.walkTo(p, s, pxx, speed, dt)) { t.there = true; t.t = 0; p.facing = t.side; }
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

      case 'scoot': this.doScoot(p, s, t, speed, dt); break;
      case 'push': this.doPush(p, t, dt); break;
      case 'prank': this.doPrank(p, s, t, speed, dt); break;
      case 'cursor': this.doReach(p, s, t, speed, dt); break;
      case 'nap': this.startNap(p); break;
      case 'busy': { // 一直做某个动作（打字、弹吉他……），到时间为止；不循环的动画播完重来
        var bn = p.type.firstOf(t.names);
        if (!bn) { p.task = null; break; }
        if (!t.started) {
          if (!p.type.want(bn) && t.t < 2) { this.setAnim(p, 'idle'); break; }
          t.started = true; t.t = 0;
          this.setAnim(p, bn, true);
        }
        if (t.face) p.facing = t.face;
        this.setAnim(p, bn);
        if (this.animDone(p)) this.setAnim(p, bn, true);
        if (t.t > t.dur) p.task = t.then || null;
        break;
      }
      case 'steal': this.doSteal(p, s, t, speed, dt); break;
      case 'rescue': this.doRescue(p, s, t, speed, dt); break;
      case 'stash': this.doStash(p, s, t, speed, dt); break;
      case 'scene':
        if (!t.scene || t.scene.dead) p.task = null; // 剧情由 stepScene 驱动
        break;

      default:
        p.task = null;
    }
  };

  // 往 tx 走；到了返回 true。撞墙时可能改成爬墙、推窗口或掉头。allowEdge：允许走到屏幕边上
  World.prototype.walkTo = function (p, s, tx, speed, dt, allowEdge) {
    var hw = this.hw(p);
    var lo = Math.max(allowEdge ? s.x1 : s.x1 + hw * 0.6, hw);
    var hi = Math.min(allowEdge ? s.x2 : s.x2 - hw * 0.6, this.W - hw);
    tx = clamp(tx, lo, hi);
    var dx = tx - p.x;
    if (Math.abs(dx) < 3) { this.setAnim(p, 'idle'); return true; }
    p.facing = sign(dx);
    if (!p.walkAnim) this.setAnim(p, speed > p.type.personality.walkSpeed * this.S * 1.5 ? 'run' : 'walk');
    else this.setAnim(p, p.walkAnim);
    var step = Math.min(Math.abs(dx), speed * dt) * p.facing;
    var nx = p.x + step;
    var wall = this.wallBetween(p, p.x, nx);
    if (wall) {
      if (wall.w.kind === 'normal' && this.mischief >= 2 && this.rand() < 0.5) {
        p.task = { kind: 'push', w: wall.w, dir: p.facing, dur: 1.4 + this.rand() * 1.2, t: 0 };
        this.say(p, 'push', 0.7);
        this.log('push', p.name, wall.w.id);
      } else if (p.type.can.climb && this.rand() < 0.45 * p.type.personality.adventurousness) {
        this.startClimb(p, wall.x, wall.w, p.facing);
      } else {
        p.facing = -p.facing;
        p.task = null;
      }
      return false;
    }
    p.x = nx;
    p.y = sy(s, p.x);
    if (!p.walkAnim) this.gait(p, Math.abs(step), dt);
    // 在床顶上走来走去会吵到下面睡着的（跑比走吵）
    if (s.owner === this.bed && s.owner) this.bedNoise(p.x, (speed > p.type.personality.walkSpeed * this.S * 1.5 ? 0.6 : 0.22) * dt);
    return false;
  };

  // 走、跑、倒挂按位移推进帧：动画导出时身体每秒走 ref 点，这一帧走了 dist 像素，就只播 dist / (ref × S) 秒的帧。
  // （stepPet 开头已经按时间加过 dt，这里换成按位移）
  World.prototype.gait = function (p, dist, dt) {
    var ref = p.type.gaitRef ? p.type.gaitRef(p.anim.name) : 0;
    if (!ref) return;
    p.anim.t = Math.max(0, p.anim.t - dt + dist / (ref * this.S));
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

  World.prototype.nudgeWindow = function (w, dx) {
    w.x = clamp(w.x + dx, -w.w + 70, this.W - 70);
  };

  // 在地上顶着窗口侧壁往前推
  World.prototype.doPush = function (p, t, dt) {
    var w = t.w;
    if (!w.open) { p.task = null; return; }
    p.facing = t.dir;
    this.setAnim(p, 'run');
    var dx = t.dir * 70 * this.S * dt;
    this.nudgeWindow(w, dx);
    var ox = p.x;
    p.x = t.dir > 0 ? w.x - this.hw(p) : w.x + w.w + this.hw(p);
    p.x = clamp(p.x, this.hw(p), this.W - this.hw(p));
    this.gait(p, Math.abs(p.x - ox), dt);
    this.hurt(1.2 * dt, 'push');
    if (t.t > t.dur) {
      p.task = { kind: 'anim', name: p.type.firstOf(HAPPY) || 'idle', t: 0, dur: 1 };
    }
  };

  // 站在窗口顶上，像滑板一样一脚一脚把窗口蹬着走
  World.prototype.doScoot = function (p, s, t, speed, dt) {
    var w = p.owner;
    if (!w || w.kind !== 'normal') { p.task = null; return; }
    var hw = this.hw(p);
    if (!t.there) {
      var ex = t.dir > 0 ? s.x1 + hw * 1.2 : s.x2 - hw * 1.2; // 站到车尾
      if (this.walkTo(p, s, ex, speed * 1.3, dt)) { t.there = true; t.t = 0; this.say(p, 'scoot', 0.8); this.log('scoot', p.name, w.id); }
      return;
    }
    p.facing = t.dir;
    this.setAnim(p, 'run');
    var room = t.dir > 0 ? (this.W - 70) - w.x : w.x + w.w - 70;
    var v = 90 * this.S * Math.min(1, t.t * 2);
    if (room <= 4 || t.t > t.dur) {
      w.shake = Math.max(w.shake, 0.5);
      var laugh = p.type.firstOf(HAPPY);
      p.task = laugh ? { kind: 'anim', name: laugh, t: 0 } : null;
      return;
    }
    this.nudgeWindow(w, t.dir * v * dt);
    this.hurt(1.5 * dt, 'scoot');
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
      if (w.kind === 'bed') this.bedNoise(p.x, 1);
      if (st.left === 3) {
        this.say(p, 'stomp', 0.7);
        this.log('stomp', p.name, w.id);
      }
    }
    st.left--;
    if (st.left > 0) {
      p.task = { kind: 'hop', vx: 0, vy: -520 };
    } else {
      p.stomp = null;
      var laugh = p.type.firstOf(['gesture.laugh', 'gesture.cheer', 'gesture.excited']);
      p.task = laugh ? { kind: 'anim', name: laugh, t: 0 } : null;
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
        t.anim = p.type.firstOf(HIT);
        if (t.anim && !p.type.want(t.anim) && t.t < 9) { this.setAnim(p, 'idle'); return; } // 等踢的图加载好
        t.phase = 'kick';
        t.t = 0;
        p.facing = sign(ic.x - p.x);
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
      this.log('kick', p.name, ic.id);
    }
    if (t.hit && (!t.anim || this.animDone(p))) {
      var laugh = p.type.firstOf(['gesture.laugh', 'gesture.cheer']);
      p.task = laugh && this.rand() < 0.6 ? { kind: 'anim', name: laugh, t: 0 } : null;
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
      this.log('doodle', p.name);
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

  /* --- 恶作剧：踮脚溜到同伴身后，推一把，看它掉下去 --- */
  World.prototype.doPrank = function (p, s, t, speed, dt) {
    var q = t.target;
    if (q.state !== 'ground' || q.owner !== p.owner || (q.task && q.task.kind === 'scene')) { p.walkAnim = null; p.task = null; return; }
    var side = (q.x - s.x1) < (s.x2 - q.x) ? -1 : 1; // 推向近的那一边
    if (t.phase === 'sneak') {
      var tx = q.x - side * (this.hw(p) + this.hw(q) * 0.8);
      p.walkAnim = p.type.firstOf(['gesture.tiptoe']) || null;
      if (p.walkAnim && this.animDone(p)) this.setAnim(p, p.walkAnim, true);
      var done = this.walkTo(p, s, tx, speed * 0.6, dt);
      p.walkAnim = null;
      if (done) {
        t.phase = 'push'; t.t = 0;
        p.facing = side;
        t.anim = p.type.firstOf(['gesture.punch', 'gesture.paw', 'gesture.kick']);
        if (t.anim) this.setAnim(p, t.anim, true);
        t.hitAt = t.anim ? p.type.duration(t.anim) * 0.4 : 0.1;
      } else if (t.t > 8) p.task = null;
      return;
    }
    if (t.anim) this.setAnim(p, t.anim);
    if (!t.hit && t.t >= t.hitAt) {
      t.hit = true;
      if (Math.abs(q.x - p.x) < this.hw(p) + this.hw(q) + 20 * this.S) {
        this.toAir(q, side * (360 + this.rand() * 200), -340);
        q.afterLand = q.type.firstOf(['gesture.angry', 'gesture.facepalm', 'gesture.confused']);
        this.say(q, 'pushed', 1);
        this.emit('sfx', { name: 'boing' });
        this.log('prank', p.name, q.name);
      }
    }
    if (t.hit && (!t.anim || this.animDone(p))) {
      var laugh = p.type.firstOf(['gesture.laugh', 'gesture.peace', 'gesture.cheer']);
      this.say(p, 'giggle', 0.9);
      p.task = laugh ? { kind: 'anim', name: laugh, t: 0 } : null;
    }
  };

  /* --- 跳起来挂到主人的光标上 --- */
  World.prototype.doReach = function (p, s, t, speed, dt) {
    var c = this.cursor;
    if (!c.on || t.t > 5) { p.task = null; return; }
    var h = p.y - this.bh(p) - c.y;
    if (h < 20 || h > 300 * this.S) { p.task = null; return; }
    if (Math.abs(c.x - p.x) > 20 * this.S) {
      this.walkTo(p, s, c.x, speed * 1.8, dt);
      return;
    }
    p.facing = sign(c.x - p.x);
    var vy = -Math.sqrt(2 * G * (h + 18));
    this.hop(p, (c.x - p.x) * 2, vy);
    p.reach = true;
  };

  /* --- 偷光标：主人很久没动鼠标，就有一只跑过来把光标拖走藏起来 --- */
  // 画面层发现光标闲置时调用；返回派出去的那只（没有合适的就 null）
  World.prototype.stealCursor = function () {
    var c = this.cursor;
    if (!c.on || this.cursorThief || this.phase !== 'play' || this.mischief < 1 || this.pauseT > 0) return null;
    var best = null, bd = Infinity;
    for (var i = 0; i < this.pets.length; i++) {
      var p = this.pets[i];
      if (p.state !== 'ground' || p.hidden || p.steal || (p.task && (p.task.kind === 'scene' || p.task.kind === 'busy'))) continue;
      var d = Math.abs(p.x - c.x) + Math.max(0, p.y - c.y) * 0.3;
      if (d < bd) { bd = d; best = p; }
    }
    if (!best) return null;
    best.steal = true;
    best.stealTries = 0;
    best.task = { kind: 'steal', t: 0 };
    this.say(best, 'sneak', 1);
    this.log('sneak', best.name);
    return best;
  };

  // 主人动了鼠标：还没得手的放弃
  World.prototype.cancelSteal = function () {
    for (var i = 0; i < this.pets.length; i++) {
      var p = this.pets[i];
      if (!p.steal) continue;
      p.steal = false;
      if (p.task && p.task.kind === 'steal') p.task = null;
      if (p.state === 'air') p.reach = false;
    }
  };

  World.prototype.doSteal = function (p, s, t, speed, dt) {
    var c = this.cursor;
    if (!c.on || this.cursorThief || t.t > 9) { p.steal = false; p.task = null; return; }
    // 光标在脚下（比如在自己站的窗口里面）：先走到边上跳下去，再从下面够
    if (p.owner && c.y > p.y - this.bh(p) * 0.5) {
      var side = c.x < (s.x1 + s.x2) / 2 ? -1 : 1;
      var room = 1.05 * this.hw(p);
      if (side > 0 ? this.W - s.x2 < room : s.x1 < room) side = -side; // 那边贴着屏幕边，跳不下去
      if (this.walkTo(p, s, side < 0 ? s.x1 : s.x2, speed * 2.2, dt, true)) {
        p.stealTries = (p.stealTries || 0) + 1;
        if (p.stealTries > 4) { p.steal = false; p.task = null; return; }
        this.hop(p, side * 110, -160); // 小小一跳，刚好越过边沿掉下去
        p.bedImmune = 1.2;
      }
      return;
    }
    if (Math.abs(c.x - p.x) > 16 * this.S) {
      if (this.walkTo(p, s, c.x, speed * 2.2, dt) || t.t > 6) {
        // 走不过去（平台到头了）：直接跳过去
        if (Math.abs(c.x - p.x) > 16 * this.S) this.stealHop(p);
      }
      return;
    }
    this.stealHop(p);
  };

  World.prototype.stealHop = function (p) {
    var c = this.cursor;
    p.stealTries = (p.stealTries || 0) + 1;
    if (p.stealTries > 4) { p.steal = false; p.task = null; this.say(p, 'sulk', 0.8); return; }
    var h = p.y - this.bh(p) - c.y;
    var vy = h > 0 ? -Math.sqrt(2 * G * (h + 20)) : -260;
    var tUp = -vy / G;
    p.facing = sign(c.x - p.x);
    this.hop(p, clamp((c.x - p.x) / Math.max(0.15, tUp), -900, 900), vy);
    p.reach = true;
    p.bedImmune = tUp + 0.5; // 光标正好在床上方时，别半路掉进床里睡着
  };

  // 往近的那边屏幕边跑，把光标藏在身后
  World.prototype.doStash = function (p, s, t, speed, dt) {
    if (t.side === undefined) t.side = p.x < this.W / 2 ? -1 : 1;
    var hw = this.hw(p);
    var ex = t.side < 0 ? hw : this.W - hw;
    if (!t.there) {
      if (this.walkTo(p, s, ex, speed * 2.2, dt, true) || Math.abs(p.x - ex) < 4) { t.there = true; t.t = 0; this.say(p, 'mine', 1); }
      else if (t.t > 8) { t.there = true; t.t = 0; } // 到不了边就原地藏
      return;
    }
    p.facing = -t.side; // 背对屏幕边，光标藏在身后
    var look = p.type.firstOf(['gesture.peekBack', 'gesture.lookAround', 'gesture.laugh']);
    if (look && t.t > 2.5) {
      if (!t.anim) { t.anim = look; this.setAnim(p, look, true); }
      if (this.animDone(p)) { t.anim = null; t.t = 0; this.setAnim(p, 'idle', true); if (this.rand() < 0.5) this.say(p, 'mine', 1); }
    } else if (!t.anim) {
      this.setAnim(p, 'idle');
    }
  };

  // 光标还回来（晃鼠标抢回来，或者小偷被拎起来、睡着、飞走）
  World.prototype.returnCursor = function (why) {
    var p = this.cursorThief;
    this.cursorThief = null;
    if (!p) return null;
    p.carry = false;
    if (p.task && p.task.kind === 'stash') p.task = null;
    if (p.state === 'ground' || p.state === 'air') {
      this.say(p, why === 'wiggle' ? 'cursorBack' : 'oops', 1);
      this.react(p, why === 'wiggle' ? ['gesture.sulk', 'gesture.angry', 'gesture.sad'] : ['gesture.confused', 'gesture.facepalm']);
    }
    this.log('cursorBack', p.name);
    this.emit('sfx', { name: 'boing' });
    this.emit('cursorBack', { id: p.id, why: why || 'drop', x: p.x, y: p.y - this.bh(p) });
    return p;
  };

  World.prototype.startCursor = function (p) {
    if (p.steal) {
      // 得手：抓住光标一起掉下来，然后拿去藏
      p.steal = false;
      p.carry = true;
      this.cursorThief = p;
      this.cursor.on = false;
      this.toAir(p, (p.x < this.W / 2 ? -1 : 1) * 160, -200);
      this.say(p, 'gotcha', 1);
      this.emit('stolen', { id: p.id });
      this.emit('sfx', { name: 'grab' });
      this.log('stolen', p.name);
      return;
    }
    p.state = 'cursor';
    p.task = null;
    p.vx = 0; p.vy = 0;
    p.rot = 0;
    p.reach = false;
    p.hangT = 3 + this.rand() * 4;
    this.setAnim(p, 'hang', true);
    this.say(p, 'cursor', 0.9);
    this.emit('sfx', { name: 'grab' });
    this.log('cursor', p.name);
  };

  World.prototype.stepCursor = function (p, dt) {
    var c = this.cursor;
    this.setAnim(p, 'hang');
    if (!c.on) { this.toAir(p, 0, 0); return; }
    // 甩得太狠就被甩飞
    if (Math.abs(c.vx) > 2600 || Math.abs(c.vy) > 2600) {
      this.toAir(p, c.vx * 0.5, c.vy * 0.5 - 200);
      p.thrown = true;
      this.say(p, 'grab', 1);
      return;
    }
    var k = Math.min(1, dt * 16);
    p.x += (c.x - p.x) * k;
    p.y = c.y + this.bh(p) + 2;
    if (c.vx) p.facing = sign(c.vx);
    p.hangT -= dt;
    this.hurt(0.5 * dt);
    if (p.hangT <= 0) this.toAir(p, 0, 0);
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
    p.climbK = 0;
    this.setAnim(p, 'climb', true);
  };

  // 一下爬多快：一下至少 0.5 秒（和 App 一样），腿快的爬得快一点
  World.prototype.climbRate = function (p) {
    return clamp(1.5 * p.type.personality.walkSpeed / 50 * this.D.energy, 1, p.type.climbStep / 0.5);
  };

  World.prototype.stepClimb = function (p, dt) {
    var wl = p.wall;
    var bh = this.bh(p);
    p.climbT = (p.climbT || 0) + dt;
    this.setAnim(p, 'climb');
    // 身子只在每一下的后半段被拉上去，帧和位移用同一个相位，手脚才钉得住墙
    var step = p.type.climbStep;
    var k0 = p.climbK || 0;
    var k1 = k0 + dt * this.climbRate(p) / step;
    p.climbK = k1;
    var lift = (climbLift(k1) - climbLift(k0)) * p.type.climbStride * this.S;
    var info = p.type.info(p.anim.name);
    var per = info ? Math.max(1, Math.round(info.frames / info.fps / step)) : 2; // 一圈动画是几下（导出的是两下）
    p.anim.t = (k1 % per) * step;
    if (wl.w) {
      var w = wl.w;
      if (!w.open) { this.toAir(p, 0, 0); return; }
      p.y += w.dy;
      wl.x = wl.side > 0 ? w.x : w.x + w.w;
      p.x = wl.x - wl.side * this.hw(p);
      p.y -= lift;
      if (p.y > w.y + w.h + bh * 0.5) { this.toAir(p, 0, 0); return; }
      if (p.y <= w.y + 2) {
        // 翻上窗口顶
        var s = this.winSurf(w);
        p.state = 'ground';
        p.owner = w;
        p.wall = null;
        p.x = clamp(wl.x + wl.side * (this.hw(p) + 4), s.x1 + 2, s.x2 - 2);
        p.y = sy(s, p.x);
        if (this.rand() < 0.35 && p.type.can.peekOver) p.task = { kind: 'peek', side: -wl.side, dur: 2 + this.rand() * 2 };
        else p.task = null;
        return;
      }
    } else {
      // 屏幕边：爬到顶就倒挂在菜单栏下面
      p.y -= lift;
      if (p.y - bh <= MENU_H + 2) {
        if (p.type.can.hang) { this.startHang(p); p.facing = -wl.side; }
        else this.toAir(p, -wl.side * 120, 0);
        return;
      }
    }
    // 偶尔没力气了手一滑（高处会开伞）
    if (p.climbT > 1.2 && this.rand() < dt * 0.035) {
      this.toAir(p, -wl.side * 80, 0);
      this.say(p, 'slip', 0.7);
      this.log('slip', p.name);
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
    this.log('hang', p.name);
  };

  World.prototype.stepHang = function (p, dt) {
    var hw = this.hw(p);
    this.setAnim(p, 'hang');
    p.y = MENU_H + this.bh(p);
    var hx = p.x;
    p.x += p.facing * p.type.personality.walkSpeed * this.S * 0.5 * this.D.energy * dt;
    this.gait(p, Math.abs(p.x - hx), dt);
    if (p.x < hw) { p.x = hw; p.facing = 1; }
    if (p.x > this.W - hw) { p.x = this.W - hw; p.facing = -1; }
    this.hurt(0.6 * dt);
    p.hangT -= dt;
    if (p.hangT <= 0) this.toAir(p, 0, 0);
  };

  /* --- 随地打盹：鼻涕泡够大会把自己飘起来，到顶"啪"地破掉 --- */
  World.prototype.startNap = function (p) {
    p.state = 'nap';
    p.task = null;
    p.napT = 5 + this.rand() * 4 * p.type.personality.sleepiness;
    p.snot = 0;
    this.napCool = 10 + this.rand() * 8;
    this.setAnim(p, 'sleep', true);
    this.say(p, 'nap', 0.6);
    this.log('nap', p.name);
  };

  World.prototype.stepNap = function (p, dt) {
    if (!this.followOwner(p)) return;
    this.setAnim(p, 'sleep');
    p.napT -= dt;
    if (p.napT > 0) return;
    if (this.rand() < 0.55) {
      // 泡泡把它带上天
      p.state = 'float';
      p.owner = null;
      p.floatT = 0;
      p.vx = 0; p.vy = 0;
      this.emit('sfx', { name: 'bubble' });
      this.log('float', p.name);
    } else {
      p.state = 'ground';
      var yawn = p.type.firstOf(['gesture.yawn', 'gesture.stretch']);
      p.task = yawn ? { kind: 'anim', name: yawn, t: 0 } : null;
    }
  };

  World.prototype.stepFloat = function (p, dt) {
    this.setAnim(p, 'sleep');
    p.floatT += dt;
    p.y -= 55 * this.S * dt;
    p.x += Math.sin(this.time * 2 + p.id) * 20 * dt;
    var top = MENU_H + this.bh(p) * 1.9;
    if (p.y < top || p.floatT > 7) {
      // 啪！
      this.fx('pop', p.x, p.y - this.bh(p) * 0.8, 1);
      this.emit('sfx', { name: 'pop' });
      this.toAir(p, 0, 0);
      p.chuteTried = true;
      p.chute = p.type.can.parachute;
      this.say(p, 'pop', 1);
    }
  };

  /* --- 床上睡觉 --- */
  // 睡多久：后面回合更精神（睡得短），但只数多时每多一只多睡一会儿，全员哄睡始终来得及
  World.prototype.sleepDuration = function (p) {
    var base = 6 + 5 * p.type.personality.sleepiness;
    return (base * this.D.sleepK + this.D.perPet * (this.pets.length - 1)) * (0.85 + this.rand() * 0.3);
  };

  World.prototype.tuckIn = function (p) {
    var bed = this.bed;
    this.cancelScene(p);
    p.state = 'sleep';
    p.owner = bed;
    p.task = null;
    p.vx = 0; p.vy = 0; p.rot = 0;
    p.chute = false;
    p.stunned = false;
    p.thrown = false;
    p.stomp = null;
    p.afterLand = null;
    p.hidden = false;
    p.rescue = null;
    p.x = clamp(p.x, bed.x + 20 + this.hw(p) * 0.6, bed.x + bed.w - 20 - this.hw(p) * 0.6);
    p.y = this.mattressY();
    p.sleepT = this.sleepDuration(p);
    p.sleepMax = p.sleepT;
    p.waking = false;
    p.stir = false;
    p.rouse = false;
    p.soothes = 0;
    p.noiseSaid = false;
    p.tuckN = ++this.tuckN;
    this.setAnim(p, 'sleep', true);
    this.say(p, 'sleep', 0.5);
    this.emit('sfx', { name: 'plop' });
    this.emit('tucked', { id: p.id });
    this.log('tuck', p.name);
  };

  World.prototype.mattressY = function () {
    return this.bed.y + this.bed.h - 30;
  };

  // 床位：按入睡顺序一排排躺好（只数多时往上叠一排），慢慢挪过去，不瞬移
  World.prototype.arrangeBed = function (dt) {
    var bed = this.bed;
    if (!bed) return;
    var list = [];
    for (var i = 0; i < this.pets.length; i++) if (this.pets[i].state === 'sleep') list.push(this.pets[i]);
    if (!list.length) return;
    list.sort(function (a, b) { return (a.tuckN || 0) - (b.tuckN || 0); });
    // 挨着躺、可以互相压一点（只数多时床才装得下）
    var hw = this.hw(list[0]), bh = this.bh(list[0]);
    var inner = Math.max(hw * 2, bed.w - 40);
    // 最多叠 4 排：再多就每排挤得更紧（30 只挤在缩小的床上也不会高出窗口）
    var cap = Math.max(1, Math.floor(inner / (hw * 1.35)), Math.ceil(list.length / 4));
    var rows = Math.ceil(list.length / cap);
    var my = this.mattressY();
    // 排距：最高一排的头顶别超过标题栏
    var room = my - (bed.y + 30 + bh * 0.8);
    var rowH = rows > 1 ? clamp(room / (rows - 1), bh * 0.12, bh * 0.36) : 0;
    var k = Math.min(1, dt * 7);
    for (var r = 0; r * cap < list.length; r++) {
      // 同一排里按现在的左右顺序分位置，免得互相穿过去
      var row = list.slice(r * cap, (r + 1) * cap).sort(function (a, b) { return a.x - b.x; });
      var gap = inner / row.length;
      for (var j = 0; j < row.length; j++) {
        var p = row[j];
        var tx = bed.x + 20 + gap * (j + 0.5) + (r % 2 ? gap * 0.25 : 0);
        p.x += bed.dx + (tx - p.x) * k;
        p.bedRow = r;
        p.y = my - r * rowH;
      }
    }
  };

  // 后面的回合床会自己左右挪（主人拖着时不挪）
  World.prototype.moveBed = function (dt) {
    var bed = this.bed, v = this.D.bedSpeed;
    if (!bed || !bed.open || bed.held || v <= 0) return;
    var lo = 8, hi = Math.max(lo, this.W - bed.w - 8);
    bed.x += bed.dir * v * dt;
    if (bed.x < lo) { bed.x = lo; bed.dir = 1; }
    if (bed.x > hi) { bed.x = hi; bed.dir = -1; }
  };

  // 新回合按难度改床宽（以中心缩放），画面层收到 bedSize 后改 DOM 尺寸
  World.prototype.applyBedSize = function () {
    var bed = this.bed;
    var w = Math.round(this.bedBaseW * this.D.bedScale);
    if (w === bed.w) return;
    bed.x += (bed.w - w) / 2;
    bed.w = w;
    bed.px = bed.x;
    this.buildSurfaces();
    this.emit('bedSize', { w: w });
  };

  // 床顶上有动静：脚下附近睡着的被吵到。amt=1 是跺一脚（直接开始翻身，已经在翻身的再缩短），
  // 小数是走路跑步的持续噪音（按 dt 累积缩短睡眠）。前两回合只吵到翻身，不会直接吵醒。
  World.prototype.bedNoise = function (x, amt) {
    if (this.phase !== 'play' || this.clearing > 0) return;
    var d = this.D, range = 170 * this.S;
    for (var i = 0; i < this.pets.length; i++) {
      var q = this.pets[i];
      if (q.state !== 'sleep' || q.waking || q.rouse) continue;
      var near = 1 - Math.abs(q.x - x) / range;
      if (near <= 0) continue;
      if (amt >= 1) {
        if (q.stir) { if (this.round >= 3) q.sleepT -= 0.8 * near; }
        else if (q.sleepT > d.stir) {
          q.sleepT = Math.min(q.sleepT, d.stir + (1 - near) * 4);
          if (near > 0.5) q.sleepT = Math.min(q.sleepT, d.stir);
        }
        if (q.sleepT <= d.stir && !q.noiseSaid) { q.noiseSaid = true; this.say(q, 'stir', 0.9); }
      } else {
        q.sleepT -= amt * near;
        if (this.round < 3) q.sleepT = Math.max(q.sleepT, d.stir * 0.5);
      }
    }
  };

  // 摸摸床上的：翻身的哄回去（越哄越不管用），睡得好好的就掖掖被子（多睡一小会儿，不超过本来的时长）
  World.prototype.soothe = function (p) {
    if (p.rouse || p.waking || this.phase !== 'play') return;
    var d = this.D;
    var k = Math.pow(0.8, p.soothes || 0);
    if (p.stir) {
      p.stir = false;
      p.soothes = (p.soothes || 0) + 1;
      p.sleepT = d.stir + Math.max(2.5, 7 * k);
      this.emit('soothed', { id: p.id });
      this.log('soothe', p.name);
    } else {
      p.sleepT = Math.min(Math.max(p.sleepT, p.sleepMax || p.sleepT), p.sleepT + 1.5 * k);
    }
  };

  // 被同伴拽出被窝
  World.prototype.yank = function (p, q) {
    this.toAir(q, sign(q.x - p.x) * (260 + this.rand() * 120), -760);
    q.bedImmune = 1.3;
    q.afterLand = q.type.firstOf(['gesture.confused', 'gesture.angry', 'gesture.yawn']);
    p.rescue = null;
    p.vx *= -0.4;
    p.bedImmune = Math.max(p.bedImmune, 0.6);
    this.say(q, 'rescued', 1);
    this.fx('stars', q.x, q.y - this.bh(q), 4);
    this.emit('sfx', { name: 'boing' });
    this.emit('rescued', { id: q.id, by: p.id });
    this.log('rescue', p.name, q.name);
  };

  // 拎太久，扭着挣脱了
  World.prototype.wriggleFree = function (p) {
    this.toAir(p, (this.rand() < 0.5 ? -1 : 1) * (180 + this.rand() * 140), -420);
    p.bedImmune = 0.5;
    p.heldT = 0;
    this.say(p, 'wriggle', 1);
    this.emit('wriggle', { id: p.id });
    this.emit('sfx', { name: 'shake' });
    this.log('wriggle', p.name);
  };

  // 拎着的还有几秒挣脱（画面层用来抖一抖提醒）；不会挣脱时返回 Infinity
  World.prototype.wriggleIn = function (p) {
    if (p.state !== 'dragged' || this.D.wriggle <= 0 || this.phase !== 'play') return Infinity;
    return this.D.wriggle - (p.heldT || 0);
  };

  // 光标凑近时一蹦躲开（只对鼠标；每次靠近只掷一次骰子）。返回 true 表示这一帧跳走了
  World.prototype.dodgeCursor = function (p, dt) {
    if (p.dodgeCool > 0) p.dodgeCool -= dt;
    var c = this.cursor;
    if (this.D.dodge <= 0 || !c.on || this.phase !== 'play' || p.steal || p.carry) return false;
    var hw = this.hw(p), bh = this.bh(p);
    var near = Math.abs(c.x - p.x) < hw + 46 * this.S && c.y > p.y - bh - 46 * this.S && c.y < p.y + 20;
    if (!near) { p.dodgeArmed = true; return false; }
    if (!p.dodgeArmed || p.dodgeCool > 0) return false;
    p.dodgeArmed = false;
    if (this.rand() >= this.D.dodge) return false;
    if (p.task && p.task.kind === 'scene') this.cancelScene(p);
    var dir = c.x < p.x ? 1 : -1;
    if (p.x < hw * 3) dir = 1; else if (p.x > this.W - hw * 3) dir = -1;
    p.facing = dir;
    this.hop(p, dir * (320 + this.rand() * 160), -(520 + this.rand() * 160));
    p.dodgeCool = 2.2;
    this.say(p, 'dodge', 0.8);
    this.emit('dodged', { id: p.id });
    this.log('dodge', p.name);
    return true;
  };

  // 去救床上的同伴：走到床附近，算好抛物线跳过去
  World.prototype.doRescue = function (p, s, t, speed, dt) {
    var q = t.target;
    if (!q || q.state !== 'sleep' || q.waking || t.t > 8) { p.task = null; return; }
    var dx = q.x - p.x;
    var reach = 240 * this.S;
    if (Math.abs(dx) > reach && !t.hopNow) {
      if (this.walkTo(p, s, q.x - sign(dx) * reach * 0.6, speed * 1.5, dt) || t.t > 4) t.hopNow = true;
      return;
    }
    // 落点：被窝里那只的身体中间
    var tx = q.x, ty = q.y - this.bh(q) * 0.4;
    var up = Math.max(60 * this.S, p.y - ty + 50 * this.S);
    var vy = -Math.sqrt(2 * G * up);
    var disc = vy * vy - 2 * G * (p.y - ty);
    var T = disc > 0 ? (-vy + Math.sqrt(disc)) / G : 0.6;
    p.facing = sign(dx);
    this.hop(p, clamp((tx - p.x) / Math.max(0.2, T), -1100, 1100), vy);
    p.rescue = q;
    p.bedImmune = T + 0.6;
    this.say(p, 'rescue', 1);
  };

  World.prototype.stepSleep = function (p, dt) {
    var bed = this.bed;
    if (!bed.open) { this.toAir(p, 0, 0); return; }
    if (!p.waking) {
      this.setAnim(p, 'sleep');
      if (this.phase === 'ending') return; // 结局里一直睡
      if (this.clearing > 0) return;       // 全员睡着的那几秒不翻身
      var d = this.D;
      p.sleepT -= dt;
      // 睡不踏实：提前翻身（后面的回合）
      if (!p.stir && p.sleepT > d.stir && d.restless > 0 && this.rand() < d.restless * dt) p.sleepT = d.stir;
      if (!p.stir && !p.rouse && p.sleepT <= d.stir && p.sleepT > 0) {
        p.stir = true;
        this.say(p, 'stir', 0.7);
        this.emit('stir', { id: p.id });
      }
      if (p.sleepT <= 0) {
        p.stir = false;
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
      this.log('wake', p.name);
      var dir = p.x < bed.x + bed.w / 2 ? -1 : 1;
      this.toAir(p, dir * (220 + this.rand() * 160), -(950 + this.rand() * 250));
      p.bedImmune = 1.6;
    }
  };

  /* --- 两只之间的剧情：聊天 → （可能）吵架 → 打成一团烟 → 背对背生闷气 → 偷看 → 和好 --- */
  World.prototype.startScene = function (a, b) {
    var sc = {
      a: a, b: b, phase: 'approach', t: 0, line: 0, lines: 4,
      bad: this.rand() < 0.3 + 0.3 * Math.max(0, Math.max(a.type.personality.playfulness, b.type.personality.playfulness) - 0.8),
      cloud: null, dead: false
    };
    a.task = { kind: 'scene', scene: sc };
    b.task = { kind: 'scene', scene: sc };
    this.scenes.push(sc);
    this.sceneCool = 18 + this.rand() * 12;
    this.log('chat', a.name, b.name);
    return sc;
  };

  World.prototype.cancelScene = function (p) {
    var t = p.task;
    if (!t || t.kind !== 'scene' || !t.scene) return;
    var sc = t.scene;
    if (sc.dead) return;
    sc.dead = true;
    p.hidden = false;
    var other = sc.a === p ? sc.b : sc.a;
    other.hidden = false;
    if (other.task && other.task.scene === sc) {
      var c = other.type.firstOf(['gesture.confused', 'gesture.lookAround']);
      other.task = c ? { kind: 'anim', name: c, t: 0 } : null;
    }
  };

  World.prototype.endScene = function (sc) {
    sc.dead = true;
    sc.a.hidden = false; sc.b.hidden = false;
    if (sc.a.task && sc.a.task.scene === sc) sc.a.task = null;
    if (sc.b.task && sc.b.task.scene === sc) sc.b.task = null;
  };

  World.prototype.stepScene = function (sc, dt) {
    if (sc.dead) return;
    var a = sc.a, b = sc.b;
    var ok = function (p) { return p.state === 'ground' && p.task && p.task.scene === sc; };
    if (!ok(a) || !ok(b)) {
      if (ok(a)) this.cancelScene(a); else if (ok(b)) this.cancelScene(b); else sc.dead = true;
      a.hidden = false; b.hidden = false;
      return;
    }
    sc.t += dt;
    var s = this.surfOf(a.owner);
    var self = this;
    var play = function (p, names, restart) {
      var n = p.type.firstOf(names);
      self.setAnim(p, n || 'idle', restart);
      return n;
    };
    switch (sc.phase) {
      case 'approach': {
        var side = sign(b.x - a.x);
        var gap = this.hw(a) + this.hw(b) + 10 * this.S;
        b.facing = -side;
        this.setAnim(b, 'idle');
        if (this.walkTo(a, s, b.x - side * gap, a.type.personality.walkSpeed * this.S * 1.3, dt)) {
          if (Math.abs(Math.abs(b.x - a.x) - gap) > 30 * this.S) { this.endScene(sc); return; } // 被挡住了，算了
          a.facing = side;
          sc.phase = 'talk'; sc.t = 0; sc.line = 0; sc.lineT = 0;
        } else if (sc.t > 6) { this.endScene(sc); }
        break;
      }
      case 'talk': {
        sc.lineT = (sc.lineT || 0) - dt;
        if (sc.lineT <= 0) {
          if (sc.line >= sc.lines) {
            sc.phase = sc.bad ? 'fight' : 'happy'; sc.t = 0;
            if (sc.bad) {
              sc.cloud = { x: (a.x + b.x) / 2, y: a.y };
              a.hidden = true; b.hidden = true;
              this.emit('sfx', { name: 'fight' });
              this.log('fight', a.name, b.name);
              this.hurt(5, 'fight');
            } else {
              play(a, HAPPY, true); play(b, HAPPY, true);
              this.fx('hearts', (a.x + b.x) / 2, a.y - this.bh(a) * 1.2, 4);
              this.log('chatNice', a.name, b.name);
            }
            break;
          }
          var spk = sc.line % 2 ? b : a, lis = sc.line % 2 ? a : b;
          // 越吵越凶：后半段用"生气"的说法
          var rude = sc.bad && sc.line >= 1;
          this.say(spk, rude ? 'rude' : 'nice', null, true);
          play(spk, rude ? ['gesture.angry', 'gesture.talk'] : ['gesture.talk', 'gesture.wave'], true);
          play(lis, rude ? ['gesture.angry', 'gesture.facepalm', 'idle'] : ['gesture.think', 'gesture.lookAround', 'idle'], true);
          sc.line++;
          sc.lineT = 1.5;
        }
        break;
      }
      case 'happy':
        if (sc.t > 1.8) this.endScene(sc);
        break;
      case 'fight':
        if (sc.t > 2.4) {
          // 打完：背对背生闷气
          a.hidden = false; b.hidden = false;
          var mid = sc.cloud.x;
          var ga = this.hw(a) * 1.3, gb = this.hw(b) * 1.3;
          a.x = clamp(mid - ga, s.x1 + this.hw(a) * 0.5, s.x2 - this.hw(a) * 0.5);
          b.x = clamp(mid + gb, s.x1 + this.hw(b) * 0.5, s.x2 - this.hw(b) * 0.5);
          if (a.x > b.x) { var tmp = a.x; a.x = b.x; b.x = tmp; }
          sc.left = a.x <= b.x ? a : b;
          sc.right = sc.left === a ? b : a;
          sc.left.facing = -1; sc.right.facing = 1;
          sc.cloud = null;
          sc.phase = 'sulk'; sc.t = 0;
          // 打完都挂彩：贴创可贴（伤得重的身上再贴一条），过一阵自己好
          var hurtA = this.rand() < 0.5;
          a.injury = hurtA ? 1 : 0.4; b.injury = hurtA ? 0.4 : 1;
          this.fx('stars', mid, a.y - this.bh(a), 5);
          this.say(a, 'sulk', 0.8);
          this.log('sulk', a.name, b.name);
        }
        break;
      case 'sulk': {
        a.y = sy(s, a.x); b.y = sy(s, b.x);
        if (this.animDone(a) || a.anim.name === 'idle') play(a, ['gesture.sulk', 'idle'], true);
        if (this.animDone(b) || b.anim.name === 'idle') play(b, ['gesture.sulk', 'idle'], true);
        if (sc.t > 3.2) { sc.phase = 'peek'; sc.t = 0; play(sc.left, ['gesture.peekBack', 'gesture.turnAround', 'idle'], true); }
        break;
      }
      case 'peek':
        if (sc.t > 1.6 && !sc.peek2) { sc.peek2 = true; play(sc.right, ['gesture.peekBack', 'gesture.turnAround', 'idle'], true); }
        if (sc.t > 3.4) {
          // 和好
          sc.left.facing = 1; sc.right.facing = -1;
          play(a, ['gesture.peace', 'gesture.laugh', 'gesture.wave'], true);
          play(b, ['gesture.peace', 'gesture.laugh', 'gesture.wave'], true);
          this.say(b, 'makeup', 0.9, true);
          this.fx('hearts', (a.x + b.x) / 2, a.y - this.bh(a) * 1.2, 5);
          this.log('makeup', a.name, b.name);
          sc.phase = 'makeup'; sc.t = 0;
        }
        break;
      case 'makeup':
        if (sc.t > 2) this.endScene(sc);
        break;
    }
  };

  /* --- 挑下一件事（按性格加权，只从会的里选；捣蛋等级决定能不能动你的东西） --- */
  World.prototype.chooseTask = function (p, s) {
    var P = p.type.personality, r = this.rand;
    var M = this.mischief;
    var onFloor = !p.owner;
    var opts = [];
    var self = this;
    function add(w, fn) { if (w > 0) opts.push({ w: w, fn: fn }); }

    // 开派对时只跳舞；会弹吉他的那只负责伴奏
    if (this.partyT > 0) {
      if (p.id === this.partyGuitar && p.type.firstOf(GUITAR)) {
        return { kind: 'busy', names: GUITAR, dur: Math.max(1, this.partyT), t: 0 };
      }
      var moves = DANCE.filter(function (n) { return p.type.has(n); });
      if (moves.length) return { kind: 'anim', name: moves[Math.floor(r() * moves.length)], t: 0 };
    }

    add(3, function () {
      var range = Math.min(500, (s.x2 - s.x1) * 0.8);
      return { kind: 'walk', tx: p.x + (r() - 0.5) * 2 * range, run: r() < 0.3 * P.playfulness };
    });
    add(0.8, function () { return { kind: 'idle', dur: 1 + r() * 2 }; });

    var fidget = p.type.gestures.filter(function (g) { return NOT_FIDGET.indexOf(g) < 0; });
    if (fidget.length) {
      add(1.3 * P.sociability, function () {
        return { kind: 'anim', name: fidget[Math.floor(r() * fidget.length)], t: 0 };
      });
    }

    if (M >= 3) {
      var targets = this.icons.filter(function (ic) {
        return ic.state === 'rest' && ic.owner === p.owner && Math.abs(ic.x - p.x) < 700;
      });
      if (targets.length) {
        add(3.2 * P.playfulness, function () {
          return { kind: 'kick', icon: targets[Math.floor(r() * targets.length)], phase: 'go' };
        });
      }
    }
    if (M >= 2 && p.owner && (p.owner.kind === 'normal' || p.owner.kind === 'bed')) {
      add(1.2 * P.playfulness, function () { return { kind: 'stomp', side: r() < 0.5 ? -1 : 1 }; });
    }
    if (M >= 2 && p.owner && p.owner.kind === 'normal') {
      add(1.0 * P.playfulness, function () { return { kind: 'scoot', dir: r() < 0.5 ? -1 : 1, dur: 1.2 + r() * 1.4 }; });
    }
    if (onFloor && p.type.can.climb) {
      add(1.0 * P.adventurousness, function () { return { kind: 'toEdge', side: p.x < self.W / 2 ? -1 : 1 }; });
    }
    if (M >= 1 && onFloor) {
      add(0.9 * P.curiosity, function () { return { kind: 'doodle', dur: 2.5 + r() * 2 }; });
    }
    if (p.owner && p.type.can.sitEdge) {
      add(1.2 * P.sleepiness, function () { return { kind: 'sit', side: r() < 0.5 ? -1 : 1, dur: 3 + r() * 4 }; });
    }
    if (p.owner && p.type.can.peekOver) {
      add(0.9 * P.curiosity, function () { return { kind: 'peek', side: r() < 0.5 ? -1 : 1, dur: 2 + r() * 2.5 }; });
    }
    if (p.type.can.sleep && this.napCool <= 0) {
      add(0.9 * P.sleepiness, function () { return { kind: 'nap' }; });
    }
    // 主人的光标就在头顶：跳起来抓
    var c = this.cursor;
    if (M >= 1 && c.on && p.type.can.hang && Math.abs(c.x - p.x) < 320 * this.S) {
      var h = p.y - this.bh(p) - c.y;
      if (h > 30 && h < 260 * this.S) add(1.6 * P.curiosity, function () { return { kind: 'cursor' }; });
    }
    // 同一块平台上的同伴：找它聊天，或者推它下去
    var mates = this.pets.filter(function (q) {
      return q !== p && q.state === 'ground' && q.owner === p.owner && (!q.task || q.task.kind === 'idle' || q.task.kind === 'walk' || q.task.kind === 'anim') && Math.abs(q.x - p.x) < 420 * self.S;
    });
    if (mates.length) {
      var q = mates[Math.floor(r() * mates.length)];
      if (this.sceneCool <= 0) {
        add(2.2 * P.sociability, function () { self.startScene(p, q); return p.task; });
      }
      if (M >= 1 && p.owner) {
        add(1.1 * P.playfulness, function () { return { kind: 'prank', target: q, phase: 'sneak' }; });
      }
    }
    // 后面的回合：去把床上睡着的同伴拽出来（全场共用一个冷却）
    if (this.D.rescue > 0 && this.rescueCool <= 0 && M >= 1 && this.phase === 'play' && this.bed.open) {
      var sleepers = this.pets.filter(function (q) { return q.state === 'sleep' && !q.waking; });
      if (sleepers.length) {
        add(3 * P.sociability, function () {
          self.rescueCool = self.D.rescue;
          sleepers.sort(function (a, b) { return Math.abs(a.x - p.x) - Math.abs(b.x - p.x); });
          self.log('rescueGo', p.name, sleepers[0].name);
          return { kind: 'rescue', target: sleepers[0], t: 0 };
        });
      }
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
      if (o && (Math.abs(o.vx) > 2200 || o.vy < -2600)) { ic.state = 'air'; ic.owner = null; ic.vx = o.vx * 0.5; ic.vy = -400; return; }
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

  /* ---------- 规则：稳定度、回合、结局 ---------- */
  World.prototype.asleepCount = function () {
    var n = 0;
    for (var i = 0; i < this.pets.length; i++) {
      if (this.pets[i].state === 'sleep' && !this.pets[i].waking) n++;
    }
    return n;
  };

  World.prototype.stepRules = function (dt) {
    if (this.over || this.phase !== 'play') return;
    // 先判崩溃（回血放在后面，不然稳定度永远到不了 0）
    if (this.stability <= 0) { this.panic(); return; }
    var asleep = this.asleepCount();
    var n = this.pets.length;
    var d = this.D;
    // 按睡着的比例回血（只数多不再白送）；醒着的越多，磨掉的越多
    this.stability = clamp(this.stability + dt * (0.15 + 2.4 * (n ? asleep / n : 0) * d.regen), 0, 100);
    // 一回合拖得比标准时间久，越拖越乱（避免一直僵持）
    var over = 1 + Math.max(0, this.roundT - (15 + 8 * n)) / 30;
    this.awakeN = n - asleep;
    if (d.drain > 0 && this.clearing <= 0) this.hurt(this.awakeN * d.drain * over * dt);
    // 全员同时睡着
    if (this.clearing > 0) {
      this.clearing -= dt;
      if (this.clearing <= 0) {
        if (asleep !== n) return; // 这几秒里又有谁醒了：不算
        this.finishRound();
      }
    } else if (asleep > 0 && asleep === n) {
      this.clearing = 2.4;
      this.stability = clamp(this.stability + 25, 0, 100); // 全员睡着：喘口气
      this.emit('clear', { round: this.round, n: asleep });
      this.emit('sfx', { name: 'clear' });
      this.log('clear', null, this.round);
      // 睡满这几秒再说
      for (var i = 0; i < this.pets.length; i++) { this.pets[i].sleepT = Math.max(this.pets[i].sleepT, 3); this.pets[i].stir = false; }
    }
  };

  // 这一回合的得分：只数 × 100 + 快的奖励（比标准时间每快 1 秒 10 分）+ 剩下的稳定度 × 2，再按活泼等级打折
  World.prototype.roundScore = function (n, secs, stab, m) {
    var par = 15 + 8 * n;
    return Math.round((100 * n + Math.max(0, par - secs) * 10 + Math.floor(stab) * 2) * SCORE_K[m]);
  };

  // 全员睡着：结算这一回合，出结局卡片（点"叫醒"进下一回合）
  World.prototype.finishRound = function () {
    var n = this.pets.length;
    this.lastGain = this.roundScore(n, this.roundT, this.stability, Math.min(this.roundMinM, this.mischief));
    this.score += this.lastGain;
    var first = !this.endingSeen;
    this.endingSeen = true;
    this.phase = 'ending';
    this.emit('ending', {
      n: n, round: this.round, first: first, yeets: this.yeets, kicks: this.kicks,
      gain: this.lastGain, score: this.score, runTime: this.runTime, roundT: this.roundT, mischief: Math.min(this.roundMinM, this.mischief),
      runM: Math.min(this.runMinM, this.mischief)
    });
    this.emit('sfx', { name: 'lullaby' });
    this.log('ending');
  };

  // 结局之后接着玩：大家醒来，再搬进来一只
  World.prototype.wakeUp = function () {
    if (this.phase !== 'ending') return;
    this.phase = 'play';
    this.nextRound();
  };

  World.prototype.panic = function () {
    this.over = true;
    this.phase = 'over';
    this.emit('panic', { round: this.round, cleared: this.round - 1, score: this.score, runTime: this.runTime, n: this.pets.length, runM: Math.min(this.runMinM, this.mischief) });
    this.emit('sfx', { name: 'panic' });
    var self = this;
    // 宠物们开派对：全醒，跳起来
    this.pets.forEach(function (p) {
      self.cancelScene(p);
      if (p.state === 'sleep' || p.state === 'nap') { self.toAir(p, (self.rand() - 0.5) * 600, -900); p.bedImmune = 99; }
    });
  };

  World.prototype.nextRound = function () {
    var prev = this.D;
    this.round++;
    this.D = difficulty(this.round);
    this.roundT = 0;
    this.roundMinM = this.mischief;
    this.applyBedSize();
    // 满员之后不再来新的，难度接着往上走
    var newbie = null;
    if (this.pets.length < this.maxPets) {
      var type = this.types[this.spawnIdx % this.types.length];
      this.spawnIdx++;
      newbie = this.spawnPet(type, 80 + this.rand() * (this.W - 160), 0);
    }
    // 这一回合新加了哪些花样（画面层第一次遇到时提示一下）
    var news = [];
    var D = this.D;
    if (D.restless > 0 && !prev.restless) news.push('restless');
    if (D.dodge > 0 && !prev.dodge) news.push('dodge');
    if (D.bedSpeed > 0 && !prev.bedSpeed) news.push('bedMove');
    if (D.wriggle > 0 && !prev.wriggle) news.push('wriggle');
    if (D.rescue > 0 && !prev.rescue) news.push('rescue');
    if (D.bedScale < 1 && prev.bedScale >= 1) news.push('bedShrink');
    if (D.drain > 0 && !prev.drain) news.push('drain');
    this.emit('round', { round: this.round, name: newbie ? newbie.name : null, news: news });
    // 新来的把大家吵醒（陆续醒）
    for (var i = 0; i < this.pets.length; i++) {
      var p = this.pets[i];
      if (p.state === 'sleep') { p.sleepT = 0.4 + this.rand() * 2.2; p.stir = false; p.rouse = true; }
    }
  };

  /* ---------- 玩家输入接口 ---------- */
  World.prototype.petAt = function (x, y) {
    // 床上挤成一堆时，优先点中正在翻身的那只（要哄的就是它）
    for (var pass = 0; pass < 2; pass++) {
      for (var i = this.pets.length - 1; i >= 0; i--) {
        var p = this.pets[i];
        if (p.hidden || (pass === 0 && !(p.state === 'sleep' && p.stir))) continue;
        var hw = Math.max(this.hw(p), 22) + 6, bh = this.bh(p);
        if (x > p.x - hw && x < p.x + hw && y > p.y - bh - 12 && y < p.y + 8) return p;
      }
    }
    return null;
  };

  World.prototype.grab = function (p, x, y) {
    if (p.state === 'sleep') {
      this.log('unbed', p.name);
      p.bedImmune = 0.6;
    }
    this.cancelScene(p);
    this.toAir(p, 0, 0);
    p.state = 'dragged';
    p.chute = false;
    p.stomp = null;
    p.stunned = false;
    p.afterLand = null;
    p.offX = p.x - x;
    p.offY = p.y - y;
    p.steal = false;
    p.rescue = null;
    p.stir = false;
    p.heldT = 0;
    p.lastX = undefined;
    p.shakeN = 0; p.shakeDir = 0; p.shakeT = 0;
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
    // 摇晃：快速来回换方向
    if (Math.abs(vx) > 700) {
      var d = sign(vx);
      if (p.shakeDir && d !== p.shakeDir) {
        p.shakeN++;
        p.shakeT = 0.9;
        if (p.shakeN === 4) {
          this.say(p, 'shaken', 1);
          this.fx('stars', p.x, p.y - this.bh(p), 5);
          this.emit('sfx', { name: 'shake' });
          this.log('shaken', p.name);
        }
      }
      p.shakeDir = d;
    }
  };

  World.prototype.release = function (p, vx, vy) {
    var sp = Math.sqrt(vx * vx + vy * vy);
    if (sp > 2600) { vx *= 2600 / sp; vy *= 2600 / sp; }
    this.toAir(p, vx, vy);
    p.thrown = sp > 300;
    if (p.shakeN >= 4) { p.stunned = true; p.afterLand = p.type.firstOf(['gesture.hurt', 'gesture.confused']); }
    p.shakeN = 0;
    if (sp > 700) this.throws++;
    if (sp > 1200) this.log('throw', p.name);
  };

  // 轻点一下：摸摸（睡着的只冒爱心，不吵醒）
  World.prototype.pat = function (p) {
    p.pats = (p.pats || 0) + 1;
    this.fx('hearts', p.x, p.y - this.bh(p) * 1.1, 3);
    this.emit('sfx', { name: 'pat' });
    if (p.state === 'sleep') this.soothe(p);
    if (p.state === 'sleep' || p.state === 'nap' || p.state === 'float') { this.say(p, 'zzz', 1); return; }
    this.say(p, p.pats % 6 === 0 ? 'clingy' : 'pat', 0.8);
    this.react(p, HAPPY);
  };

  // 照顾：喂零食、喂水、洗澡（和 App 右键菜单一样）
  World.prototype.care = function (p, kind) {
    var chain = { feed: ['gesture.eat'], water: ['gesture.drink'], bath: ['gesture.bathe', 'gesture.shakeDry'] }[kind] || [];
    var list = chain.filter(function (n) { return p.type.has(n); });
    this.say(p, kind, 1);
    this.emit('sfx', { name: 'pat' });
    this.log(kind, p.name);
    if (kind === 'feed') this.snacks++;
    if (!list.length) { this.react(p, HAPPY); return; }
    if (p.state === 'sleep') { p.bedImmune = 0.6; }
    var task = null;
    for (var i = list.length - 1; i >= 0; i--) task = { kind: 'anim', name: list[i], t: 0, then: task };
    if (p.state === 'ground' || p.state === 'sleep' || p.state === 'nap' || p.state === 'dizzy') {
      if (p.state !== 'ground') {
        if (p.state === 'sleep') { this.toAir(p, 0, -300); p.afterLand = list[0]; return; }
        p.state = 'ground';
      }
      this.cancelScene(p);
      p.task = task;
    } else {
      p.afterLand = list[0];
    }
  };

  World.prototype.react = function (p, names) {
    var n = p.type.firstOf(names.slice().sort(function () { return 0.5 - Math.random(); }));
    if (!n) return;
    if (p.state === 'ground' && !(p.task && p.task.kind === 'scene')) p.task = { kind: 'anim', name: n, t: 0 };
    else if (p.state === 'air') p.afterLand = n;
  };

  // 彩蛋：开派对（全员跳舞）
  World.prototype.party = function (sec) {
    this.partyT = sec || 9;
    // 有 guitar 动画的挑一只弹吉他（优先挑已经站在地上的），其余跳舞；谁都没有就照旧全员跳舞
    var players = this.pets.filter(function (p) { return !p.hidden && p.type.firstOf(GUITAR); });
    players.sort(function (a, b) { return (a.state === 'ground' ? 0 : 1) - (b.state === 'ground' ? 0 : 1); });
    this.partyGuitar = players.length ? players[0].id : 0;
    this.pets.forEach(function (p) {
      if (p.state === 'ground' && !(p.task && p.task.kind === 'scene') && !p.carry) p.task = null, p.idleGap = 0;
      if (p.state === 'nap') { p.state = 'ground'; p.task = null; p.idleGap = 0; }
    });
    this.log(this.partyGuitar ? 'partyGuitar' : 'party', players.length ? players[0].name : null);
  };

  // 派对上正在弹吉他的那只（画面层给它冒音符）
  World.prototype.guitarist = function () {
    if (this.partyT <= 0 || !this.partyGuitar) return null;
    for (var i = 0; i < this.pets.length; i++) {
      var p = this.pets[i];
      if (p.id === this.partyGuitar && p.state === 'ground' && p.task && p.task.kind === 'busy' && p.task.names === GUITAR && p.task.started) return p;
    }
    return null;
  };

  // 让一只宠物专心做一件事一段时间（终端里打字、写备忘录）。返回 false 表示它现在没空
  World.prototype.busy = function (p, names, dur, face) {
    if (!p || p.state !== 'ground' || p.carry || p.steal || (p.task && (p.task.kind === 'scene' || p.task.kind === 'busy'))) return false;
    p.task = { kind: 'busy', names: names || TYPING, dur: dur, t: 0, face: face || 0 };
    return true;
  };

  // 找一只有空的（可以排除某只）
  World.prototype.idlePet = function (except) {
    var list = this.pets.filter(function (p) {
      return p !== except && p.state === 'ground' && !p.hidden && !p.carry && !p.steal && !(p.task && (p.task.kind === 'scene' || p.task.kind === 'busy'));
    });
    return list.length ? list[Math.floor(this.rand() * list.length)] : null;
  };

  // 菜单"睡眠"：叫它们去睡，它们不肯（不让用户直接下命令）
  World.prototype.refuse = function () {
    var self = this;
    this.pets.forEach(function (p) {
      if (p.state === 'sleep' || p.state === 'gone' || p.state === 'trash') return;
      self.say(p, 'refuse', 1);
      self.react(p, ['gesture.coverEars', 'gesture.angry', 'gesture.facepalm', 'gesture.laugh']);
    });
  };

  // 有人叫它们（彩蛋：在键盘上打 hi）
  World.prototype.greet = function () {
    var self = this;
    this.pets.forEach(function (p) {
      if (p.state === 'ground') { self.say(p, 'hi', 1, true); self.react(p, ['gesture.wave', 'gesture.peace']); }
    });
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
    this.log('close', null, w.id);
    return true;
  };

  World.prototype.minimizeWindow = function (w) {
    if (!w.closable) { w.shake = 1; return false; }
    w.open = false;
    w.minimized = true;
    return true;
  };

  // 绿色按钮：窗口猛地一弹，上面的宠物和图标全被弹飞
  World.prototype.launchWindow = function (w) {
    w.shake = 1;
    var self = this, n = 0;
    this.pets.forEach(function (p) {
      if (p.owner === w && (p.state === 'ground' || p.state === 'dizzy' || p.state === 'nap')) {
        self.cancelScene(p);
        self.toAir(p, (self.rand() - 0.5) * 500, -1250 - self.rand() * 300);
        p.thrown = true;
        self.say(p, 'launch', 0.9);
        n++;
      }
    });
    this.icons.forEach(function (ic) {
      if (ic.owner === w && ic.state === 'rest') {
        ic.state = 'air'; ic.owner = null;
        ic.vx = (self.rand() - 0.5) * 600; ic.vy = -1000; ic.spin = (self.rand() - 0.5) * 900;
      }
    });
    this.emit('sfx', { name: 'boing' });
    if (n) this.log('launch', null, w.id);
    return n;
  };

  World.prototype.openWindow = function (w) {
    if (w.open) { w.shake = 0.6; return; }
    w.open = true;
    w.minimized = false;
    w.x = clamp(w.x, 10, Math.max(10, this.W - w.w - 10));
    w.y = clamp(w.y, MENU_H + 10, Math.max(MENU_H + 10, this.floorY - w.h - 80));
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

  var api = { World: World, layout: layout, difficulty: difficulty, climbLift: climbLift, SCORE_K: SCORE_K, MENU_H: MENU_H, MAX_PETS: MAX_PETS, TYPING: TYPING, GUITAR: GUITAR };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.DeskSim = api;
})(typeof window !== 'undefined' ? window : globalThis);
