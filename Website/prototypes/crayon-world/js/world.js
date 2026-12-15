/*
 * 蜡笔世界的模拟层：线条、地形查询、宠物状态机。
 * 不碰 DOM，不认具体是哪只宠物，只通过 species 接口拿身体尺寸、性格和动画时长，
 * 所以可以在 node 里单独跑测试。
 *
 * species 需要提供：
 *   body {w, h}（点）、personality {walkSpeed, adventurousness, curiosity, playfulness, sleepiness}
 *   color（涂鸦用的颜色）、gestures（gesture.* 名字列表）
 *   ready(name) → 动画已加载可用；ensure(name) → 开始加载；duration(pose) → 秒
 */
(function (CW) {
  'use strict';

  const G = 1500;          // 重力，px/s²（乘以 Z）
  const STEEP = 1.15;      // |dy| > STEEP·|dx| 的线段算墙
  const ERASE_SPEED = 260; // 橡皮擦追线的速度，px/s（乘以 Z）

  // 有些手势带道具或者需要特定场景，随便乱用会很怪
  const GESTURE_DENY = new Set(['gesture.putOn', 'gesture.takeOff', 'gesture.bathe', 'gesture.shakeDry',
    'gesture.drink', 'gesture.eat', 'gesture.hurt', 'gesture.desktop', 'gesture.laptop', 'gesture.peekBack']);

  const rnd = (a, b) => a + Math.random() * (b - a);
  const pick = (arr) => arr[Math.floor(Math.random() * arr.length)];
  const clamp = (v, a, b) => (v < a ? a : v > b ? b : v);

  function weighted(options) {
    let sum = 0;
    for (const o of options) sum += Math.max(0, o[1]);
    let r = Math.random() * sum;
    for (const o of options) { r -= Math.max(0, o[1]); if (r <= 0) return o[0]; }
    return options[0][0];
  }

  // ---------- 宠物自己画的涂鸦（局部坐标，单位 1 = size，y 向下）----------
  function circle(n, r, cx, cy, a0, a1) {
    const pts = [];
    a0 = a0 === undefined ? 0 : a0; a1 = a1 === undefined ? Math.PI * 2 : a1;
    for (let i = 0; i <= n; i++) {
      const a = a0 + (a1 - a0) * i / n;
      pts.push([(cx || 0) + Math.cos(a) * r, (cy || 0) + Math.sin(a) * r]);
    }
    return pts;
  }
  const DOODLES = {
    heart() {
      const pts = [];
      for (let i = 0; i <= 40; i++) {
        const t = i / 40 * Math.PI * 2;
        pts.push([Math.pow(Math.sin(t), 3), -(13 * Math.cos(t) - 5 * Math.cos(2 * t) - 2 * Math.cos(3 * t) - Math.cos(4 * t)) / 16]);
      }
      return [{ pts, color: '#e2445a' }];
    },
    star() {
      const pts = [];
      for (let i = 0; i <= 10; i++) {
        const a = -Math.PI / 2 + i * Math.PI / 5;
        const r = i % 2 ? 0.42 : 1;
        pts.push([Math.cos(a) * r, Math.sin(a) * r]);
      }
      return [{ pts, color: '#f0b323' }];
    },
    spiral() {
      const pts = [];
      for (let i = 0; i <= 60; i++) {
        const t = i / 60 * Math.PI * 4;
        const r = 0.08 + 0.92 * i / 60;
        pts.push([Math.cos(t) * r, Math.sin(t) * r]);
      }
      return [{ pts }];
    },
    cat() {
      return [
        { pts: circle(26, 0.8) },
        { pts: [[-0.62, -0.42], [-0.55, -1.05], [-0.18, -0.76]] },
        { pts: [[0.62, -0.42], [0.55, -1.05], [0.18, -0.76]] },
        { pts: [[-0.32, -0.15], [-0.28, -0.02]] },
        { pts: [[0.32, -0.15], [0.28, -0.02]] },
        { pts: [[-0.2, 0.25], [0, 0.38], [0.2, 0.25]] },
        { pts: [[-0.35, 0.2], [-1.15, 0.08]] },
        { pts: [[0.35, 0.2], [1.15, 0.08]] },
      ];
    },
    rainbow() {
      return [
        { pts: circle(20, 1, 0, 0.4, Math.PI, Math.PI * 2), color: '#e8574a' },
        { pts: circle(18, 0.75, 0, 0.4, Math.PI, Math.PI * 2), color: '#f2b134' },
        { pts: circle(16, 0.5, 0, 0.4, Math.PI, Math.PI * 2), color: '#3fa7dd' },
      ];
    },
    prompt() {
      return [
        { pts: [[-0.85, -0.5], [-0.2, 0], [-0.85, 0.5]] },
        { pts: [[0.05, 0.5], [0.85, 0.5]] },
      ];
    },
    smile() {
      return [
        { pts: circle(26, 0.9) },
        { pts: [[-0.32, -0.3], [-0.3, -0.12]] },
        { pts: [[0.32, -0.3], [0.3, -0.12]] },
        { pts: circle(10, 0.5, 0, 0.05, Math.PI * 0.2, Math.PI * 0.8) },
      ];
    },
  };
  const DOODLE_NAMES = Object.keys(DOODLES);

  // ---------- 线 ----------
  class Line {
    constructor(id, kind, opts) {
      opts = opts || {};
      this.id = id;
      this.kind = kind;            // walk / ice / boing / floor / deco
      this.pts = [];
      this.cum = [];               // 每个点的累计长度
      this.start = 0;              // 已经被擦掉的点数
      this.eraseAcc = 0;           // 当前首段已擦掉的长度
      this.state = 'drawing';      // drawing / alive / erasing
      this.age = 0;
      this.life = opts.life !== undefined ? opts.life : 6.5;
      this.solid = opts.solid !== false;
      this.ink = !!opts.ink;       // 是否占用玩家的蜡笔量
      this.color = opts.color || null;
      this.width = opts.width || 0;
      this.seed = Math.floor(Math.random() * 1e6);
      this.wob = null;             // 弹跳线被踩时的抖动 {x, y, t}
      this.dead = false;
    }
    push(x, y) {
      const n = this.pts.length;
      const prev = n ? this.cum[n - 1] + Math.hypot(x - this.pts[n - 1].x, y - this.pts[n - 1].y) : 0;
      this.pts.push({ x, y });
      this.cum.push(prev);
    }
    length() { return this.pts.length ? this.cum[this.cum.length - 1] : 0; }
    remaining() {
      if (this.pts.length < 2) return 0;
      return Math.max(0, this.length() - this.cum[this.start] - this.eraseAcc);
    }
    // 橡皮擦当前位置（被擦掉部分的末端）
    head() {
      const i = this.start;
      if (i >= this.pts.length - 1) return this.pts[this.pts.length - 1] || null;
      const a = this.pts[i], b = this.pts[i + 1];
      const len = this.cum[i + 1] - this.cum[i] || 1;
      const t = clamp(this.eraseAcc / len, 0, 1);
      return { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, ang: Math.atan2(b.y - a.y, b.x - a.x) };
    }
    // 剩下还看得见的点（首点按擦除进度插值）
    visible() {
      if (this.pts.length < 2) return this.pts.slice();
      const h = this.head();
      const out = [{ x: h.x, y: h.y }];
      for (let i = this.start + 1; i < this.pts.length; i++) out.push(this.pts[i]);
      return out;
    }
  }

  // ---------- 世界 ----------
  class World {
    constructor(w, h, Z) {
      this.lines = [];
      this.pets = [];
      this.segs = [];
      this.events = [];
      this.time = 0;
      this.snack = null;
      this.nextId = 1;
      this.resize(w, h, Z || 1);
    }

    resize(w, h, Z) {
      this.W = w; this.H = h; this.Z = Z;
      this.floorY = h - Math.round(58 * Z);
      // 底部的草地是一条永远不会被擦掉的线
      this.lines = this.lines.filter(l => l.kind !== 'floor');
      const floor = new Line(this.nextId++, 'floor', { life: Infinity });
      for (let x = -20; x <= w + 20; x += 14) floor.push(x, this.floorY + Math.sin(x / 97) * 3 * Z + Math.sin(x / 31) * 1.2 * Z);
      floor.state = 'alive';
      this.lines.unshift(floor);
      this.buildSegs();
      for (const p of this.pets) {
        p.x = clamp(p.x, 20, w - 20);
        if (p.y > this.floorY) { p.y = this.floorY - 2; p.toAir(0, 0); }
      }
    }

    // ----- 线的增删 -----
    beginLine(kind, opts) {
      const l = new Line(this.nextId++, kind, opts);
      this.lines.push(l);
      return l;
    }
    // 加一个点，返回新增长度
    extendLine(line, x, y, minStep) {
      const n = line.pts.length;
      if (!n) { line.push(x, y); return 0; }
      const last = line.pts[n - 1];
      const d = Math.hypot(x - last.x, y - last.y);
      if (d < (minStep || 7 * this.Z)) return 0;
      line.push(x, y);
      return d;
    }
    finishLine(line) {
      if (line.pts.length < 2) { line.dead = true; return; }
      line.state = 'alive';
      line.age = 0;
    }
    eraseAll() {
      for (const l of this.lines) if (l.life !== Infinity) { l.state = 'erasing'; }
    }
    inkOnPaper() {
      let s = 0;
      for (const l of this.lines) if (l.ink && !l.dead) s += l.remaining();
      return s;
    }

    buildSegs() {
      const segs = [];
      for (const l of this.lines) {
        if (!l.solid || l.dead || l.pts.length < 2) continue;
        for (let i = l.start; i < l.pts.length - 1; i++) {
          let a = l.pts[i];
          const b = l.pts[i + 1];
          if (i === l.start && l.eraseAcc > 0) { const h = l.head(); a = { x: h.x, y: h.y }; }
          const dx = b.x - a.x, dy = b.y - a.y;
          if (Math.abs(dx) < 1e-6 && Math.abs(dy) < 1e-6) continue;
          segs.push({
            ax: a.x, ay: a.y, bx: b.x, by: b.y,
            minx: Math.min(a.x, b.x), maxx: Math.max(a.x, b.x),
            miny: Math.min(a.y, b.y), maxy: Math.max(a.y, b.y),
            steep: Math.abs(dy) > STEEP * Math.abs(dx),
            kind: l.kind, line: l,
          });
        }
      }
      this.segs = segs;
    }

    // ----- 地形查询 -----
    static surfY(s, x) {
      const dx = s.bx - s.ax;
      if (Math.abs(dx) < 1e-6) return s.miny;
      return s.ay + (x - s.ax) * (s.by - s.ay) / dx;
    }
    static wallXAt(s, y) {
      const dy = s.by - s.ay;
      if (Math.abs(dy) < 1e-6) return s.ax;
      return s.ax + (y - s.ay) * (s.bx - s.ax) / dy;
    }
    // 脚下的地面：窗口 [y-up, y+down] 内最上面的那条
    groundAt(x, y, up, down) {
      let best = null;
      for (const s of this.segs) {
        if (s.steep || x < s.minx || x > s.maxx) continue;
        const sy = World.surfY(s, x);
        if (sy >= y - up && sy <= y + down && (!best || sy < best.y)) best = { y: sy, seg: s };
      }
      return best;
    }
    // 头顶的天花板：窗口 [y-up, y+down] 内最低的那条
    ceilingAt(x, y, up, down) {
      let best = null;
      for (const s of this.segs) {
        if (s.steep || x < s.minx || x > s.maxx) continue;
        const sy = World.surfY(s, x);
        if (sy >= y - up && sy <= y + down && (!best || sy > best.y)) best = { y: sy, seg: s };
      }
      return best;
    }
    // 朝向一侧 reach 范围内的墙
    wallAhead(x, y, dir, h, reach) {
      let best = null;
      const probes = [y - h * 0.22, y - h * 0.55, y - h * 0.88];
      for (const s of this.segs) {
        if (!s.steep) continue;
        for (const py of probes) {
          if (py < s.miny || py > s.maxy) continue;
          const sx = World.wallXAt(s, py);
          const d = (sx - x) * dir;
          if (d >= -1 && d <= reach && (!best || d < best.d)) best = { x: sx, d, seg: s };
        }
      }
      return best;
    }
    // 某个高度上、离 expect 最近的墙的 x
    wallNear(y, expect, tol) {
      let best = null, bd = Infinity;
      for (const s of this.segs) {
        if (!s.steep || y < s.miny || y > s.maxy) continue;
        const sx = World.wallXAt(s, y);
        const d = Math.abs(sx - expect);
        if (d <= tol && d < bd) { bd = d; best = sx; }
      }
      return best;
    }
    // 下落时脚底扫过的地面
    landing(x0, y0, x1, y1) {
      let best = null;
      for (const s of this.segs) {
        if (s.steep || x1 < s.minx || x1 > s.maxx) continue;
        const s1 = World.surfY(s, x1);
        const s0 = World.surfY(s, x0);
        if (y0 <= s0 + 1.5 && y1 >= s1 && (!best || s1 < best.y)) best = { y: s1, seg: s };
      }
      return best;
    }
    // 上升时头顶撞到的线
    headHit(x0, y0, x1, y1) {
      let best = null;
      for (const s of this.segs) {
        if (s.steep || x1 < s.minx || x1 > s.maxx) continue;
        const s1 = World.surfY(s, x1);
        const s0 = World.surfY(s, x0);
        if (y0 >= s0 - 1.5 && y1 <= s1 && (!best || s1 > best.y)) best = { y: s1, seg: s };
      }
      return best;
    }
    // 水平移动时身体中部穿过的墙
    wallCross(x0, x1, y) {
      if (Math.abs(x1 - x0) < 1e-6) return null;
      let best = null;
      for (const s of this.segs) {
        if (!s.steep || y < s.miny || y > s.maxy) continue;
        const sx = World.wallXAt(s, y);
        if ((sx - x0) * (sx - x1) <= 0 && (!best || Math.abs(sx - x0) < Math.abs(best - x0))) best = sx;
      }
      return best;
    }

    // ----- 宠物 -----
    addPet(species, x, y, opts) {
      const p = new Pet(this, species, x, y);
      if (opts && opts.parachute) { p.parachute = true; p.vy = 60 * this.Z; }
      this.pets.push(p);
      return p;
    }
    removePet(p) { this.pets = this.pets.filter(q => q !== p); }
    pickPet(x, y) {
      for (let i = this.pets.length - 1; i >= 0; i--) {
        const p = this.pets[i];
        if (Math.abs(x - p.x) < p.w * 0.65 && y < p.y + 6 * this.Z && y > p.y - p.h * 1.15) return p;
      }
      return null;
    }

    update(dt) {
      this.time += dt;
      const Z = this.Z;
      for (const l of this.lines) {
        if (l.dead) continue;
        if (l.state === 'alive' && l.life !== Infinity) {
          l.age += dt;
          if (l.age >= l.life) l.state = 'erasing';
        }
        if (l.state === 'erasing') {
          l.eraseAcc += ERASE_SPEED * Z * dt * (l.kind === 'deco' ? 0.6 : 1);
          while (l.start < l.pts.length - 1) {
            const len = l.cum[l.start + 1] - l.cum[l.start];
            if (l.eraseAcc >= len) { l.eraseAcc -= len; l.start++; } else break;
          }
          if (l.start >= l.pts.length - 1) l.dead = true;
        }
      }
      this.lines = this.lines.filter(l => !l.dead);
      this.buildSegs();

      for (const p of this.pets) p.update(dt);

      // 吃零食
      const s = this.snack;
      if (s && !s.eaten) {
        for (const p of this.pets) {
          // 被拎着、被扔出去、打着伞飘下来的都不算：得自己走过去
          if (p.state === 'drag' || p.handled || p.parachute) continue;
          const cy = p.y - p.h * 0.5;
          if (Math.hypot(p.x - s.x, cy - s.y) < s.r + Math.max(p.w, p.h) * 0.45) {
            s.eaten = true;
            this.events.push({ type: 'eat', pet: p, x: s.x, y: s.y });
            p.onEat();
            break;
          }
        }
      }
    }
  }

  // ---------- 宠物 ----------
  let petSerial = 1;
  class Pet {
    constructor(world, species, x, y) {
      this.id = petSerial++;
      this.world = world;
      this.species = species;
      this.x = x; this.y = y;
      this.vx = 0; this.vy = 0;
      this.dir = Math.random() < 0.5 ? -1 : 1;
      this.state = 'air';
      this.act = null;
      this.actT = 0;
      this.pose = 'fall';
      this.poseT = Math.random() * 3;
      this.parachute = false;
      this.apexY = y;
      this.chuteAt = rnd(80, 170);
      this.handled = false;
      this.ground = null;
      this.hangT = 0;
      this.jumpCool = 1;
      this.doodle = null;
      this.zzz = 0;
      this.syncSize();
    }
    get P() { return this.species.personality; }
    syncSize() {
      const Z = this.world.Z;
      this.w = this.species.body.w * Z;
      this.h = this.species.body.h * Z;
    }
    setPose(p) { if (p !== this.pose) { this.pose = p; this.poseT = 0; } }
    setAct(a, t, pose) { this.act = a; this.actT = t; if (pose) { this.pose = null; this.setPose(pose); } }

    toAir(vx, vy) {
      this.endDoodle();
      this.state = 'air';
      this.vx = vx; this.vy = vy;
      this.apexY = this.y;
      this.chuteAt = rnd(80, 170);
      this.act = null;
      this.ground = null;
    }

    update(dt) {
      this.syncSize();
      this.poseT += dt;
      this.actT -= dt;
      this.jumpCool -= dt;
      const W = this.world;
      switch (this.state) {
        case 'drag': this.setPose('dragged'); break;
        case 'air': this.updateAir(dt); break;
        case 'climb': this.updateClimb(dt); break;
        case 'hang': this.updateHang(dt); break;
        default: this.updateGround(dt);
      }
      // 掉出画面的保险：从顶上重新降落
      if (!(this.y < W.H + 300) || !isFinite(this.x)) {
        this.x = rnd(60, W.W - 60); this.y = -40; this.vx = 0; this.vy = 0;
        this.state = 'air'; this.parachute = true; this.apexY = this.y;
      }
    }

    // ----- 地面上 -----
    updateGround(dt) {
      const W = this.world, Z = W.Z;
      // 脚下的线被擦掉了
      if (this.act !== 'walk') {
        const g = W.groundAt(this.x, this.y, 3 * Z, 3 * Z);
        if (!g) { this.toAir(0, 0); return; }
        this.y = g.y; this.ground = g.seg;
        if (g.seg.kind === 'boing' && (this.act === 'idle' || this.act === 'sleep')) { this.bounce(g.seg, 0); return; }
      }
      if (!this.act) this.nextAct();

      switch (this.act) {
        case 'walk':
          this.setPose(this.ground && this.ground.kind === 'ice' ? 'run' : 'walk');
          this.stepWalk(dt);
          if (this.state !== 'ground') return;
          this.maybeJump(dt);
          break;
        case 'idle':
          this.setPose('idle');
          this.maybeJump(dt);
          break;
        case 'sleep':
          this.setPose('sleep');
          this.zzz -= dt;
          if (this.zzz <= 0) { this.zzz = 1.3; W.events.push({ type: 'zzz', pet: this }); }
          break;
        case 'doodle':
          this.setPose('idle');
          this.updateDoodle(dt);
          return;
        default:
          break; // gesture / land / dizzy / eat / cheer / poke：放完就换
      }
      if (this.state === 'ground' && this.actT <= 0) this.nextAct();
    }

    nextAct() {
      const P = this.P, W = this.world;
      const hungry = !!(W.snack && !W.snack.eaten);
      const act = weighted([
        ['walk', hungry ? 7 : 4.5],
        ['idle', 1.3],
        ['gesture', 1.1 * P.playfulness],
        ['doodle', 0.7 * P.curiosity],
        ['sleep', (hungry ? 0.08 : 0.3) * P.sleepiness],
      ]);
      if (act === 'walk') {
        const s = W.snack;
        if (s && !s.eaten && Math.abs(s.x - this.x) > 20 * W.Z && Math.random() < 0.68) this.dir = s.x > this.x ? 1 : -1;
        else if (Math.random() < 0.45) this.dir = -this.dir;
        this.setAct('walk', rnd(1.5, 5));
      } else if (act === 'gesture') {
        this.startGesture();
      } else if (act === 'doodle') {
        this.startDoodle();
      } else if (act === 'sleep') {
        this.zzz = 0.8;
        this.setAct('sleep', rnd(4, 9), 'sleep');
      } else {
        this.setAct('idle', rnd(0.7, 2.2), 'idle');
      }
    }

    startGesture() {
      const sp = this.species;
      const all = (sp.gestures || []).filter(g => !GESTURE_DENY.has(g));
      const ready = all.filter(g => sp.ready(g));
      // 顺手加载一个还没加载的，下次就有更多花样
      const cold = all.filter(g => !sp.ready(g));
      if (cold.length) sp.ensure(pick(cold));
      if (!ready.length) { this.setAct('idle', rnd(0.8, 1.6), 'idle'); return; }
      const g = pick(ready);
      this.setAct('gesture', sp.duration(g), g);
    }

    // 只播放一次的动作；pose 可以是逻辑名（eat / cheer / land）
    playOnce(act, pose, minT) {
      this.setAct(act, Math.max(minT || 0, this.species.duration(pose)), pose);
    }

    onEat() {
      if (this.state === 'ground') { this.endDoodle(); this.playOnce('eat', 'eat', 1.2); }
    }
    cheer() {
      if (this.state !== 'ground' || this.act === 'eat' || this.act === 'dizzy') return;
      this.endDoodle();
      this.playOnce('cheer', 'cheer', 1);
    }
    poke() {
      if (this.state !== 'ground') return;
      this.endDoodle();
      this.playOnce('poke', pick(['poke', 'poke', 'cheer']), 0.8);
    }

    stepWalk(dt) {
      const W = this.world, Z = W.Z;
      const ice = this.ground && this.ground.kind === 'ice';
      const sp = this.P.walkSpeed * Z * (ice ? 2.4 : 1);
      const m = 16 * Z;
      if (this.x < m && this.dir < 0) this.dir = 1;
      if (this.x > W.W - m && this.dir > 0) this.dir = -1;
      const wall = W.wallAhead(this.x, this.y, this.dir, this.h, this.w * 0.5 + sp * dt + 1);
      if (wall) {
        if (this.wantsClimb()) this.startClimb(wall.x);
        else this.dir = -this.dir;
        return;
      }
      const nx = this.x + this.dir * sp * dt;
      const g = W.groundAt(nx, this.y, 10 * Z, 12 * Z);
      if (g) {
        this.x = nx; this.y = g.y; this.ground = g.seg;
        if (g.seg.kind === 'boing') this.bounce(g.seg, 0);
      } else {
        // 走到线的尽头，掉下去
        this.x = nx;
        this.toAir(this.dir * sp * (ice ? 1 : 0.8), -40 * Z);
      }
    }

    wantsClimb() {
      const s = this.world.snack;
      if (s && !s.eaten && s.y < this.y - this.h) return Math.random() < 0.92;
      return Math.random() < 0.4 * this.P.adventurousness;
    }

    // 头顶有线就跳起来抓；零食就在正上方也会跳
    maybeJump(dt) {
      if (this.jumpCool > 0) return;
      const W = this.world, Z = W.Z;
      const head = this.y - this.h;
      const s = W.snack;
      if (s && !s.eaten && Math.abs(s.x - this.x) < 24 * Z && s.y < head && head - s.y < 120 * Z) {
        this.jumpCool = 1.5;
        this.endDoodle();
        this.toAir(0, -Math.sqrt(2 * G * Z * (head - s.y + 26 * Z)));
        return;
      }
      const c = W.ceilingAt(this.x, head - 8 * Z, 100 * Z, 0);
      if (c && Math.random() < dt * 0.9 * this.P.adventurousness) {
        this.jumpCool = 3;
        this.endDoodle();
        this.toAir(this.dir * 10 * Z, -Math.sqrt(2 * G * Z * (head - c.y + 16 * Z)));
      }
    }

    bounce(seg, impact) {
      const Z = this.world.Z;
      // 每弹一次更高一点，直到上限；弹起来的时候不开伞
      const v = clamp(impact * 1.12, 680 * Z, 1050 * Z);
      const sp = this.P.walkSpeed * Z;
      this.toAir(this.dir * Math.max(Math.abs(this.vx), sp * 1.3), -v);
      this.parachute = false;
      this.chuteAt = 420;
      seg.line.wob = { x: this.x, y: this.y, t: this.world.time };
      this.world.events.push({ type: 'boing', pet: this, x: this.x, y: this.y });
    }

    // ----- 爬墙 -----
    startClimb(wallX) {
      this.endDoodle();
      this.state = 'climb';
      this.act = null;
      this.x = wallX - this.dir * this.w * 0.5;
      this.setPose('climb');
    }
    updateClimb(dt) {
      const W = this.world, Z = W.Z;
      this.setPose('climb');
      this.y -= this.P.walkSpeed * Z * 0.8 * dt;
      // 头顶碰到横线：倒挂上去，转向离开墙的方向
      const c = W.ceilingAt(this.x, this.y - this.h, 3 * Z, 2 * Z);
      if (c) { this.startHang(c.y, -this.dir); return; }
      const probe = this.y - this.h * 0.5;
      const wx = W.wallNear(probe, this.x + this.dir * this.w * 0.5, this.w * 0.5 + 6 * Z);
      if (wx !== null) { this.x = wx - this.dir * this.w * 0.5; return; }
      // 爬到顶了：翻上去，或者翻过去掉下来
      const tx = this.x + this.dir * this.w * 0.75;
      const top = W.groundAt(tx, probe, this.h * 0.7, this.h * 0.6);
      if (top) {
        this.x = tx; this.y = top.y; this.ground = top.seg;
        this.state = 'ground';
        this.setAct('walk', rnd(1, 3), 'walk');
      } else {
        this.toAir(this.dir * 70 * Z, -220 * Z);
      }
    }

    // ----- 倒挂 -----
    startHang(ceilY, dir) {
      this.endDoodle();
      this.state = 'hang';
      this.act = null;
      this.dir = dir;
      this.y = ceilY + this.h;
      this.vx = 0; this.vy = 0;
      this.hangT = 0;
      this.setPose('hang');
    }
    updateHang(dt) {
      const W = this.world, Z = W.Z;
      this.setPose('hang');
      this.hangT += dt;
      const m = 16 * Z;
      if ((this.x < m && this.dir < 0) || (this.x > W.W - m && this.dir > 0)) this.dir = -this.dir;
      if (W.wallAhead(this.x, this.y, this.dir, this.h, this.w * 0.5 + 1)) this.dir = -this.dir;
      const nx = this.x + this.dir * this.P.walkSpeed * Z * 0.55 * dt;
      const c = W.ceilingAt(nx, this.y - this.h, 9 * Z, 9 * Z);
      const s = W.snack;
      const wantDrop = s && !s.eaten && s.y > this.y - this.h && Math.abs(s.x - this.x) < 22 * Z;
      if (!c || this.hangT > 14 || wantDrop) {
        this.jumpCool = 2.5;
        this.toAir(this.dir * 20 * Z, 0);
        return;
      }
      this.x = nx;
      this.y = c.y + this.h;
    }

    // ----- 空中 -----
    updateAir(dt) {
      const W = this.world, Z = W.Z;
      if (this.parachute) {
        this.vy += (95 * Z - this.vy) * Math.min(1, dt * 3);
        const drift = this.dir * 16 * Z + Math.sin(W.time * 1.7 + this.id) * 12 * Z;
        this.vx += (drift - this.vx) * Math.min(1, dt * 2);
      } else {
        this.vy += G * Z * dt;
      }
      if (this.vy < 0) this.apexY = Math.min(this.apexY, this.y);
      if (!this.parachute && this.vy > 0 && this.y - this.apexY > this.chuteAt * Z) {
        this.parachute = true;
        this.world.events.push({ type: 'chute', pet: this });
      }
      if (Math.abs(this.vx) > 5 * Z) this.dir = this.vx > 0 ? 1 : -1;
      this.setPose(this.parachute ? 'parachute' : this.vy < 0 ? 'jump' : 'fall');

      const n = Math.max(1, Math.ceil(Math.max(Math.abs(this.vx), Math.abs(this.vy)) * dt / (5 * Z)));
      const h = dt / n;
      for (let i = 0; i < n && this.state === 'air'; i++) this.moveAir(h);
    }

    moveAir(h) {
      const W = this.world, Z = W.Z;
      let nx = this.x + this.vx * h;
      const ny = this.y + this.vy * h;
      // 撞墙：挡住横向
      const wx = W.wallCross(this.x, nx, this.y - this.h * 0.5);
      if (wx !== null) {
        const side = this.x < wx ? -1 : 1;
        nx = wx + side * 1.5;
        this.vx = -this.vx * 0.2;
      }
      if (this.vy >= 0) {
        const land = W.landing(this.x, this.y, nx, ny);
        if (land) { this.x = nx; this.y = land.y; this.onLand(land.seg); return; }
      } else {
        const c = W.headHit(this.x, this.y - this.h, nx, ny - this.h);
        if (c) {
          if (!this.handled) { this.x = nx; this.startHang(c.y, this.dir); return; }
          this.vy = 0;
          this.x = nx;
          return;
        }
      }
      this.x = nx; this.y = ny;
      const m = 14 * Z;
      if (this.x < m) { this.x = m; this.vx = Math.abs(this.vx) * 0.3; }
      if (this.x > W.W - m) { this.x = W.W - m; this.vx = -Math.abs(this.vx) * 0.3; }
    }

    onLand(seg) {
      const W = this.world, Z = W.Z;
      const impact = this.vy;
      if (seg.kind === 'boing' && impact > 50 * Z) { this.bounce(seg, impact); return; }
      const fell = this.y - this.apexY;
      const wasHandled = this.handled;
      this.state = 'ground';
      this.ground = seg;
      this.vx = 0; this.vy = 0;
      this.parachute = false;
      this.handled = false;
      if ((wasHandled && impact > 520 * Z) || impact > 950 * Z) {
        this.setAct('dizzy', 1.8, 'dizzy');
        W.events.push({ type: 'bonk', pet: this });
      } else if (fell > 36 * Z) {
        this.playOnce('land', 'land', 0.35);
      } else {
        this.nextAct();
      }
    }

    // ----- 拖拽 -----
    grab() {
      this.endDoodle();
      this.state = 'drag';
      this.act = null;
      this.parachute = false;
      this.setPose('dragged');
    }
    release(vx, vy) {
      const Z = this.world.Z;
      const lim = 1500 * Z;
      this.handled = true;
      this.toAir(clamp(vx, -lim, lim), clamp(vy, -lim, lim));
    }

    // ----- 自己掏蜡笔涂鸦 -----
    startDoodle() {
      const W = this.world, Z = W.Z;
      const name = pick(DOODLE_NAMES);
      const size = rnd(13, 20) * Z;
      let cx = this.x + this.dir * (this.w * 0.55 + size + 8 * Z);
      const cy = this.y - this.h - size * 0.6 - 6 * Z;
      if (cx < size + 10 || cx > W.W - size - 10) { this.dir = -this.dir; cx = this.x + this.dir * (this.w * 0.55 + size + 8 * Z); }
      if (cy < size + 10) { this.setAct('idle', 1, 'idle'); return; }
      const strokes = DOODLES[name]().map(st => ({
        color: st.color || this.species.color,
        pts: st.pts.map(p => ({ x: cx + p[0] * size, y: cy + p[1] * size })),
      }));
      this.doodle = { name, strokes, si: 0, pi: 0, line: null, tip: { x: cx, y: cy }, lines: [] };
      this.setAct('doodle', 99, 'idle');
      W.events.push({ type: 'doodle', pet: this, name });
    }
    updateDoodle(dt) {
      const d = this.doodle;
      if (!d) { this.nextAct(); return; }
      const W = this.world;
      let budget = 170 * W.Z * dt;
      while (budget > 0 && d.si < d.strokes.length) {
        const st = d.strokes[d.si];
        if (!d.line) {
          d.line = W.beginLine('deco', { solid: false, life: 2.6, color: st.color, width: 3.2 * W.Z });
          d.lines.push(d.line);
          d.line.push(st.pts[0].x, st.pts[0].y);
          d.pi = 1;
          d.tip = { x: st.pts[0].x, y: st.pts[0].y };
        }
        if (d.pi >= st.pts.length) {
          W.finishLine(d.line); d.line = null; d.si++; continue;
        }
        const target = st.pts[d.pi];
        const dist = Math.hypot(target.x - d.tip.x, target.y - d.tip.y);
        if (dist <= budget) {
          budget -= dist;
          d.tip = { x: target.x, y: target.y };
          d.line.push(target.x, target.y);
          d.pi++;
        } else {
          const t = budget / dist;
          d.tip = { x: d.tip.x + (target.x - d.tip.x) * t, y: d.tip.y + (target.y - d.tip.y) * t };
          budget = 0;
        }
      }
      if (d.si >= d.strokes.length) {
        this.doodle = null;
        this.setAct('idle', rnd(0.6, 1.4), 'idle');
        W.events.push({ type: 'doodle-done', pet: this, name: d.name });
      }
    }
    endDoodle() {
      const d = this.doodle;
      if (!d) return;
      if (d.line) this.world.finishLine(d.line);
      this.doodle = null;
    }
  }

  CW.World = World;
  CW.Pet = Pet;
  CW.Line = Line;
  CW.DOODLES = DOODLES;
})(typeof globalThis !== 'undefined' ? (globalThis.CW = globalThis.CW || {}) : (window.CW = window.CW || {}));
