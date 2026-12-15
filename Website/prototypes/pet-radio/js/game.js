// 「偷听它们说话」：深夜宠物频道。
// 宠物们在显像管里自己过日子、用宠物语聊天；玩家转旋钮对准某只的频率，
// 在气泡消失前猜出它在说什么（6 类意思），猜对了它凑到玻璃前跟你挥手，猜错了它背过身生闷气、把频道堵住。
// 所有宠物从 pets.json 读，任何数量、任何动画集合都能跑。
(function () {
  'use strict';
  const L = window.PetLang, K = window.PetKit, S = window.Sound;
  const $ = (id) => document.getElementById(id);
  const rand = (a, b) => a + Math.random() * (b - a);
  const pick = (arr) => arr[(Math.random() * arr.length) | 0];
  const clamp = (v, a, b) => Math.max(a, Math.min(b, v));

  // ---------- 舞台常量（逻辑坐标） ----------
  const W = 960, H = 430;
  const DOCK = { x0: 80, x1: 880, y: H - 66, h: 46 };     // 宠物站在 Dock 顶上
  const WIN = { x: 600, y: 160, w: 240, h: 120 };        // 漂浮的小窗口，可以跳上去
  const NIGHT_SECONDS = 90;                              // 一晚：01:00 → 05:00
  const BAND = 0.055;                                    // 调谐带宽（拨盘 0…1）
  const DRIFT = 0.011;                                   // 频率会慢慢漂
  const GRAV = 1500;
  // 名册地址；调试时可以用 ?pets=<url> 换一份（比如测十只宠物）
  const PETS_INDEX = new URLSearchParams(location.search).get('pets') || '../../pets/pets.json';

  // ---------- 意思 → 动作候选（缺了往后退，最后退到 idle） ----------
  const ACT_GESTURES = {
    greet: ['gesture.wave', 'gesture.peace', 'gesture.talk'],
    askMood: ['gesture.think', 'gesture.talk'],
    answerMood: ['gesture.talk'],
    invite: ['gesture.point', 'gesture.excited', 'gesture.talk'],
    accept: ['gesture.excited', 'gesture.cheer', 'gesture.talk'],
    decline: ['gesture.turnAround', 'gesture.coverEars', 'gesture.talk'],
    compliment: ['gesture.peace', 'gesture.talk'],
    complain: ['gesture.tapFoot', 'gesture.facepalm', 'gesture.talk'],
    insult: ['gesture.angry', 'gesture.talk'],
    apologize: ['gesture.sad', 'gesture.facepalm', 'gesture.talk'],
    forgive: ['gesture.peace', 'gesture.wave', 'gesture.talk'],
    refuse: ['gesture.sulk', 'gesture.coverEars', 'gesture.turnAround'],
    threaten: ['gesture.angry', 'gesture.punch', 'gesture.kick'],
    taunt: ['gesture.laugh', 'gesture.dance', 'gesture.talk'],
    laugh: ['gesture.laugh', 'gesture.cheer'],
    cheer: ['gesture.cheer', 'gesture.confetti', 'gesture.excited'],
    comfort: ['gesture.paw', 'gesture.peace', 'gesture.talk'],
    boast: ['gesture.breakdance', 'gesture.hula', 'gesture.dance', 'gesture.spark', 'gesture.peace'],
    goodnight: ['gesture.yawn', 'gesture.stretch', 'gesture.talk'],
  };
  function gestureFor(u) {
    if (u.act === 'answerMood') {
      if (u.mood >= 1) return ['gesture.excited', 'gesture.cheer', 'gesture.talk'];
      if (u.mood <= -1) return ['gesture.sad', 'gesture.sulk', 'gesture.talk'];
    }
    return ACT_GESTURES[u.act] || ['gesture.talk'];
  }
  // 有含义的动作不拿来闲着玩，免得误导玩家；其余（包括新物种独有的特写）都可以当消遣
  const FIDGET_BLOCK = new Set(['angry', 'sulk', 'sad', 'wave', 'cheer', 'confetti', 'excited', 'punch', 'kick',
    'laugh', 'hurt', 'scared', 'eat', 'drink', 'bathe', 'putOn', 'takeOff', 'shakeDry', 'yawn', 'coverEars',
    'turnAround', 'facepalm', 'tapFoot', 'peace', 'point', 'paw', 'talk', 'dance', 'breakdance', 'hula', 'spark',
    'confused'].map(n => 'gesture.' + n));

  // ---------- 状态 ----------
  const state = {
    actors: [], dial: 0.5, time: 0, running: false, ended: false, night: 0,
    score: 0, streak: 0, decoded: 0, wrong: 0, log: [], locked: null, bestC: 0,
    convos: [], nextConvo: 1.5, particles: [], fogs: [], aff: new Map(), k0: 1.15,
    keysHeld: new Set(), lastTickDial: 0.5, flash: null,
    ptt: { down: false, downAt: 0, current: '', letters: [], lastUp: 0, bubble: null },
  };

  // ======================================================================
  // 舞台上的一只宠物
  // ======================================================================
  class Actor {
    constructor(def, i, n) {
      this.def = def;
      this.sprite = new K.Sprite(def);
      this.x = DOCK.x0 + 60 + (DOCK.x1 - DOCK.x0 - 120) * (i + 0.5) / n;
      this.y = DOCK.y; this.vx = 0; this.vy = 0;
      this.platform = 'floor';
      this.dir = Math.random() < 0.5 ? 1 : -1;
      this.mode = 'idle'; this.timer = rand(0.5, 2.5);
      this.z = 0; this.glassPhase = null;
      this.bubble = null; this.convo = null; this.after = null;
      this.jamUntil = 0; this.trust = 2; this.c = 0; this.freqNow = def.freq;
      this.speed = (def.personality.walkSpeed || 50);
      this.sulkPhase = null;
    }
    get k() { return state.k0 * (1 + 1.4 * this.z); }
    get footY() { return this.y + this.z * 40; }
    bounds() {
      return this.platform === 'window' ? [WIN.x + 18, WIN.x + WIN.w - 18] : [DOCK.x0 + 26, DOCK.x1 - 26];
    }
    busy() { return this.mode === 'glass' || this.mode === 'sulk' || this.mode === 'air' || this.mode === 'fight'; }

    setIdle(t) { this.mode = 'idle'; this.timer = t == null ? rand(0.8, 2.5) : t; this.sprite.play(['idle']); }

    playGesture(cands, then, opts) {
      this.mode = 'gesture';
      this.timer = 7; // 保险：图加载失败等情况下最多卡 7 秒
      this.sprite.play(cands, {
        restart: true, loop: false, onDone: () => {
          if (this.mode === 'gesture') this.setIdle(this.convo ? 99 : undefined);
          if (then) then();
        },
      });
    }

    walkTo(x, after, run) {
      const [a, b] = this.bounds();
      this.targetX = clamp(x, a, b);
      this.after = after || null;
      this.running = !!run;
      this.mode = 'walk';
      this.timer = 6;
      this.sprite.play(run ? ['run', 'walk'] : ['walk']);
    }

    sleep(t) {
      this.mode = 'sleep'; this.timer = t || rand(7, 12);
      this.sprite.play(['sleep', 'idle'], { loop: true });
    }

    face(other) { if (other && Math.abs(other.x - this.x) > 2) this.dir = other.x > this.x ? 1 : -1; }

    // 自己找点事干
    think() {
      const p = this.def.personality, night = state.night / NIGHT_SECONDS;
      const opts = [['walk', 3], ['idle', 1.5], ['fidget', 1.2 * p.curiosity]];
      if (this.platform === 'floor') opts.push(['climb', 0.7 * p.adventurousness]);
      else opts.push(['down', 1.6]);
      if (this.def.has('sleep')) opts.push(['sleep', 0.25 * p.sleepiness * (1 + 3 * night)]);
      let total = 0; for (const o of opts) total += o[1];
      let r = Math.random() * total, choice = 'idle';
      for (const o of opts) { r -= o[1]; if (r <= 0) { choice = o[0]; break; } }
      const [a, b] = this.bounds();
      if (choice === 'walk') this.walkTo(rand(a, b));
      else if (choice === 'fidget') {
        const list = [...this.def.anims.keys()].filter(n => n.startsWith('gesture.') && !FIDGET_BLOCK.has(n));
        if (list.length) this.playGesture([pick(list)]); else this.setIdle();
      } else if (choice === 'climb') {
        this.walkTo(rand(WIN.x + 30, WIN.x + WIN.w - 30), () => this.jumpUp());
      } else if (choice === 'down') {
        const edgeLeft = Math.random() < 0.5;
        this.walkTo(edgeLeft ? WIN.x + 18 : WIN.x + WIN.w - 18, () => this.hopDown(edgeLeft ? -1 : 1));
      } else if (choice === 'sleep') this.sleep();
      else this.setIdle();
    }

    jumpUp() {
      if (this.platform !== 'floor') return this.setIdle();
      this.mode = 'air'; this.airTarget = 'window';
      this.vx = 0; this.vy = -Math.sqrt(2 * GRAV * (DOCK.y - WIN.y + 34));
      this.sprite.play(['jump', 'fall', 'idle']);
    }
    hopDown(dir) {
      this.dir = dir; this.mode = 'air'; this.airTarget = 'floor'; this.platform = 'floor';
      this.vx = dir * 120; this.vy = -280;
      this.sprite.play(['jump', 'fall', 'idle']);
    }
    land(y, platform) {
      this.y = y; this.vy = 0; this.vx = 0; this.platform = platform;
      const [a, b] = this.bounds(); this.x = clamp(this.x, a, b);
      this.playGesture(['land', 'idle']);
    }

    // 开口说一句
    say(u, listener, opts) {
      opts = opts || {};
      const script = this.def.script;
      const text = L.speak(u, script);
      const plain = L.translate(u, this.def.name, listener ? listener.def.name : (opts.to || 'moon'));
      if (this.bubble && this.bubble.status === 'live') this.bubble.entry.result = 'lost';
      const letters = [];
      for (let i = 0; i < plain.length; i++) if (/[a-z0-9]/i.test(plain[i])) letters.push(i);
      for (let i = letters.length - 1; i > 0; i--) { const j = (Math.random() * (i + 1)) | 0; [letters[i], letters[j]] = [letters[j], letters[i]]; }
      const segs = voiceSegments(text, script, this.def.pitch);
      const entry = { speaker: this.def.name, color: this.def.color, listener: listener ? listener.def.name : (opts.to || 'moon'), text, plain, script, result: opts.gift ? 'gift' : 'live' };
      if (state.running || opts.gift) state.log.push(entry);
      this.bubble = {
        u, text, plain, script, entry, born: state.time, life: 7.5 + (script === 'morse' ? 1 : 0),
        reveal: 0, order: letters, lockT: 0, status: opts.gift ? 'gift' : 'live', statusTime: state.time,
        jag: u.mood <= -2 || u.act === 'insult' || u.act === 'threaten',
        sleepy: u.act === 'sleepTalk' || u.act === 'goodnight', shout: u.intensity >= 3,
        segs, voiceStart: state.time + 0.03, voiceDur: segs.length ? segs[segs.length - 1].t + segs[segs.length - 1].d : 0,
      };
      if (u.act !== 'sleepTalk' && this.mode !== 'glass') { this.face(listener); this.playGesture(gestureFor(u)); }
      S.playPattern(this.def.id, segs, script === 'binary' ? 'square' : (script === 'morse' ? 'sine' : 'triangle'));
    }

    // 猜对：走到玻璃前挥手
    goGlass() {
      endConvoOf(this);
      this.mode = 'glass'; this.glassPhase = 'in'; this.glassT = 0;
      this.sprite.play(['walk']);
    }
    // 猜错：生气 → 背过身 → 生闷气，频道被堵住
    sulk() {
      endConvoOf(this);
      this.mode = 'sulk'; this.sulkPhase = 'angry'; this.timer = 7;
      this.jamUntil = state.time + 6;
      this.sprite.play(['gesture.angry', 'gesture.tapFoot', 'idle'], {
        restart: true, loop: false, onDone: () => {
          if (this.mode !== 'sulk') return;
          this.sulkPhase = 'pout'; this.timer = 4.5;
          this.dir = this.x < W / 2 ? -1 : 1; // 背对舞台中央
          this.sprite.play(['gesture.sulk', 'gesture.sad', 'gesture.coverEars', 'idle'], { restart: true, loop: true });
        },
      });
    }

    update(dt) {
      this.sprite.update(dt);
      // 玻璃前的远近
      const zt = this.mode === 'glass' && this.glassPhase !== 'out' ? 1 : 0;
      this.z += (zt - this.z) * Math.min(1, dt * 3.2);

      switch (this.mode) {
        case 'idle':
          this.sprite.play(['idle']);
          this.timer -= dt;
          if (this.timer <= 0 && !this.convo) this.think();
          break;
        case 'walk': {
          this.timer -= dt;
          const d = this.targetX - this.x;
          const sp = this.speed * (this.running ? 2.4 : 1) * state.k0;
          if (Math.abs(d) < 3 || this.timer <= 0) {
            const cb = this.after; this.after = null;
            this.setIdle(this.convo ? 99 : undefined);
            if (cb) cb();
          } else {
            this.dir = d > 0 ? 1 : -1;
            this.x += this.dir * Math.min(Math.abs(d), sp * dt);
          }
          break;
        }
        case 'gesture':
          this.timer -= dt;
          if (this.timer <= 0) this.setIdle();
          break;
        case 'sleep':
          this.timer -= dt;
          if (this.timer <= 0 && state.running) this.playGesture(['gesture.stretch', 'gesture.yawn', 'idle']);
          if (Math.random() < dt * 0.7) addParticle('z', this.x + this.dir * 14, this.footY - this.def.body.h * this.k * 0.9);
          break;
        case 'air': {
          const prevY = this.y;
          this.vy += GRAV * dt; this.y += this.vy * dt; this.x += this.vx * dt;
          this.sprite.play(this.vy < 0 ? ['jump', 'fall', 'idle'] : ['fall', 'jump', 'idle']);
          if (this.vy > 0) {
            const inWin = this.x > WIN.x + 8 && this.x < WIN.x + WIN.w - 8;
            if (this.airTarget === 'window' && inWin && prevY <= WIN.y + 1 && this.y >= WIN.y) this.land(WIN.y, 'window');
            else if (this.y >= DOCK.y) { this.platform = 'floor'; this.land(DOCK.y, 'floor'); }
          }
          break;
        }
        case 'glass':
          this.glassT += dt;
          if (this.glassPhase === 'in') {
            this.x += (clamp(this.x, 170, W - 170) - this.x) * Math.min(1, dt * 2);
            if (this.z > 0.9) {
              this.glassPhase = 'wave';
              state.fogs.push({ x: this.x, y: this.footY - this.def.body.h * this.k * 0.55, r: this.def.body.w * this.k * 0.7, t: 0 });
              for (let i = 0; i < 5; i++) addParticle('heart', this.x + rand(-30, 30), this.footY - this.def.body.h * this.k - rand(0, 30), this.def.color);
              this.sprite.play(['gesture.wave', 'gesture.peace', 'gesture.cheer', 'gesture.excited', 'idle'], {
                restart: true, loop: false, onDone: () => { this.glassPhase = 'out'; this.sprite.play(['walk']); },
              });
              this.glassT = 0;
            }
          } else if (this.glassPhase === 'wave') {
            if (this.glassT > 5) { this.glassPhase = 'out'; this.sprite.play(['walk']); }
          } else if (this.glassPhase === 'out' && this.z < 0.04) {
            this.z = 0; this.glassPhase = null; this.setIdle();
          }
          break;
        case 'sulk':
          this.timer -= dt;
          if (this.timer <= 0) { this.sulkPhase = null; this.setIdle(); }
          break;
        case 'fight':
          this.timer -= dt;
          if (this.timer <= 0) this.setIdle();
          break;
      }
    }

    draw(ctx) {
      this.sprite.draw(ctx, this.x, this.footY, this.k, this.dir);
      // 睡觉时吹鼻涕泡
      if (this.mode === 'sleep' && this.sprite.name === 'sleep') {
        const r = 3 + 7 * Math.abs(Math.sin(state.time * 1.1 + this.def.hash % 7));
        const bx = this.x + this.dir * this.def.body.w * this.k * 0.42, by = this.footY - this.def.body.h * this.k * 0.42;
        ctx.save();
        ctx.strokeStyle = 'rgba(190,230,255,0.85)'; ctx.fillStyle = 'rgba(190,230,255,0.18)'; ctx.lineWidth = 1.5;
        ctx.beginPath(); ctx.arc(bx + this.dir * r * 0.8, by, r, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
        ctx.restore();
      }
    }
  }

  // ======================================================================
  // 发报声：把写出来的文字变成节奏（声音和示波器都用它）
  // ======================================================================
  const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  function voiceSegments(text, script, base) {
    const segs = []; let t = 0;
    if (script === 'binary') {
      for (const ch of text) {
        if (ch === ' ') { t += 0.05; continue; }
        segs.push({ t, d: 0.045, f: base * (ch === '1' ? 1.5 : 1) }); t += 0.062;
      }
    } else if (script === 'morse') {
      for (const ch of text) {
        if (ch === '·') { segs.push({ t, d: 0.06, f: base * 2 }); t += 0.12; }
        else if (ch === '−') { segs.push({ t, d: 0.18, f: base * 2 }); t += 0.24; }
        else if (ch === ' ') t += 0.09;
        else if (ch === '/') t += 0.16;
      }
    } else {
      for (const ch of text) {
        const i = B64.indexOf(ch);
        if (i < 0) { segs.push({ t, d: 0.07, f: base * 0.75 }); t += 0.1; continue; }
        segs.push({ t, d: 0.085, f: base * 1.4 * Math.pow(2, (i % 12) / 12) }); t += 0.11;
      }
    }
    return segs;
  }

  // ======================================================================
  // 对话：开场白 + 按语法接话
  // ======================================================================
  function affKey(a, b) { return a.def.id < b.def.id ? a.def.id + '|' + b.def.id : b.def.id + '|' + a.def.id; }
  function getAff(a, b) {
    if (!a || !b) return 0.5;
    const k = affKey(a, b);
    if (!state.aff.has(k)) state.aff.set(k, 0.45 + ((K.hash(k) % 100) / 100) * 0.3);
    return state.aff.get(k);
  }
  function bumpAff(a, b, d) { if (a && b) state.aff.set(affKey(a, b), clamp(getAff(a, b) + d, 0.08, 0.95)); }
  function mk(act, topic, mood, intensity) {
    return { act, topic: topic || 'none', mood, intensity: intensity == null ? 1 : intensity, variant: (Math.random() * 256) | 0 };
  }
  function weighted(list) {
    let total = 0; for (const o of list) total += Math.max(0, o[1]);
    let r = Math.random() * total;
    for (const o of list) { r -= Math.max(0, o[1]); if (r <= 0) return o[0]; }
    return list[0][0];
  }

  function opener(X, Y) {
    const p = X.def.personality, aff = getAff(X, Y), night = state.night / NIGHT_SECONDS;
    const options = [
      ['greet', 2], ['boast', 0.6 * p.adventurousness], ['complain', 0.8], ['askMood', Y ? 0.8 * p.sociability : 0.3],
    ];
    if (Y) {
      options.push(['invite', 1.7 * p.playfulness], ['taunt', 0.8 * p.playfulness * (1.3 - aff)],
        ['compliment', 0.6 * aff], ['goodnight', 0.25 * p.sleepiness * (1 + 3 * night)]);
    }
    const act = weighted(options);
    if (act === 'invite') return mk('invite', pick(['play', 'hideAndSeek', 'food', 'water', 'cursor', 'piggyback', 'stack', 'imitate', 'bubble', 'owner', 'window']), 2, rand(0, 3) | 0);
    if (act === 'complain') return mk('complain', pick(['food', 'cursor', 'owner', 'weather', 'window', 'bath']), -1 - ((Math.random() * 2) | 0), 1 + ((Math.random() * 2) | 0));
    if (act === 'taunt') return mk('taunt', pick(['none', 'fight', 'hideAndSeek']), 1, 2);
    if (act === 'boast') return mk('boast', pick(['window', 'cursor', 'stack']), 2, 2);
    if (act === 'goodnight') return mk('goodnight', 'sleep', 1, 0);
    if (act === 'compliment') return mk('compliment', 'none', 2, 1);
    if (act === 'askMood') return mk('askMood', 'none', 1, 1);
    return mk('greet', 'none', 2, (Math.random() * 4) | 0);
  }

  // Y 听到 X 说的 u，怎么接。返回 null = 不接了（对话结束），可以顺便写 convo.outcome
  function reply(u, Y, X, convo) {
    if (convo.turns >= 6) return null;
    const p = Y.def.personality, aff = getAff(X, Y), r = Math.random();
    switch (u.act) {
      case 'greet': return convo.turns >= 2 ? null : (r < 0.6 ? mk('greet', 'none', 2, 1) : mk('askMood', 'none', 1, 1));
      case 'askMood': return mk('answerMood', 'none', clamp(Math.round((Math.random() * 2 - 1) * 2 + (aff - 0.5) * 3), -3, 3), 1);
      case 'answerMood': return u.mood <= -1 ? mk('comfort', 'none', 1, 0) : (r < 0.5 ? mk('laugh', 'none', 2, 1) : null);
      case 'invite':
        if (r < aff * 0.8 + 0.15 * p.playfulness) { bumpAff(X, Y, 0.05); return mk('accept', u.topic, 2, 2); }
        return mk('decline', u.topic, -1, 1);
      case 'accept': convo.outcome = { type: 'accept', topic: u.topic }; return mk('cheer', u.topic, 3, 2);
      case 'decline': if (r < 0.55) return mk('complain', u.topic, -1, 1); convo.outcome = { type: 'sad', who: Y }; return null;
      case 'complain': return r < aff ? mk('comfort', 'none', 1, 0) : mk('taunt', u.topic, 1, 2);
      case 'taunt':
        if (r < aff * 0.6) return mk('laugh', 'none', 2, 2);
        bumpAff(X, Y, -0.06);
        return r < 0.8 ? mk('threaten', 'fight', -2, 2) : mk('insult', 'fight', -3, 3);
      case 'threaten': case 'insult':
        bumpAff(X, Y, -0.08);
        if (r < aff * 0.7) return mk('apologize', 'fight', -1, 0);
        if (convo.turns >= 3) { convo.outcome = { type: 'fight' }; return mk('threaten', 'fight', -3, 3); }
        return mk('insult', 'fight', -3, 2 + ((Math.random() * 2) | 0));
      case 'apologize':
        if (r < aff + 0.2) { bumpAff(X, Y, 0.1); return mk('forgive', 'fight', 1, 1); }
        convo.outcome = { type: 'sulk', who: Y }; return mk('refuse', 'fight', -2, 2);
      case 'forgive': return mk('thank', 'none', 2, 1);
      case 'compliment': bumpAff(X, Y, 0.05); return mk('thank', 'none', 2, 1);
      case 'comfort': bumpAff(X, Y, 0.05); return mk('thank', 'none', 1, 0);
      case 'boast': return r < 0.5 ? mk('laugh', 'none', 1, 1) : mk('taunt', 'none', 1, 2);
      case 'goodnight': convo.outcome = { type: 'sleep' }; return convo.turns >= 2 ? null : mk('goodnight', 'sleep', 1, 0);
      default: return null;
    }
  }

  function startConvo() {
    const free = state.actors.filter(a => !a.convo && !a.busy() && a.mode !== 'gesture' && !(a.bubble && a.bubble.status === 'live'));
    if (!free.length) return;
    const speaker = weighted(free.map(a => [a, a.def.personality.sociability * (a.mode === 'sleep' ? 0.4 : 1)]));
    if (speaker.mode === 'sleep') { speaker.say(mk('sleepTalk', pick(['food', 'bubble', 'cursor', 'owner', 'bath']), 1, 0), null, { to: 'nobody' }); return; }
    // 听的一方：只要醒着、没在别的对话里、没被玩家"占用"就行（正在做动作也能听）
    const awake = state.actors.filter(a => a !== speaker && !a.convo && !a.busy() && a.mode !== 'sleep');
    if (!awake.length && state.actors.length > 1 && Math.random() < 0.6) { state.nextConvo = 0.8; return; }
    let listener = null, best = 1e9;
    for (const a of awake) { const d = Math.abs(a.x - speaker.x) + (a.platform !== speaker.platform ? 200 : 0); if (d < best) { best = d; listener = a; } }
    const convo = { a: speaker, b: listener, turns: 0, next: 1e9, pending: null, outcome: null, done: false };
    speaker.convo = convo;
    if (listener) { listener.convo = convo; listener.setIdle(99); listener.face(speaker); }
    state.convos.push(convo);
    const first = opener(speaker, listener);
    const go = () => { if (!convo.done) convoSay(convo, speaker, listener, first); };
    if (listener && listener.platform === speaker.platform && Math.abs(listener.x - speaker.x) > 170) {
      speaker.walkTo(listener.x - Math.sign(listener.x - speaker.x) * 110, go);
    } else { speaker.setIdle(99); go(); }
  }

  function convoSay(convo, sp, li, u) {
    if (sp.busy()) return endConvo(convo);
    sp.say(u, li);
    convo.turns++;
    convo.pending = { from: sp, to: li, u };
    convo.next = state.time + clamp(sp.bubble.voiceDur + 1.6, 2.6, 4.4);
  }

  function updateConvos() {
    for (const c of state.convos) {
      if (c.done || state.time < c.next) continue;
      const pend = c.pending;
      if (!pend || !pend.to || pend.to.busy() || pend.from.busy()) { endConvo(c); continue; }
      const u = reply(pend.u, pend.to, pend.from, c);
      if (u) convoSay(c, pend.to, pend.from, u); else endConvo(c);
    }
    state.convos = state.convos.filter(c => !c.done);
  }

  function endConvoOf(actor) { if (actor.convo) endConvo(actor.convo, true); }
  function endConvo(c, interrupted) {
    if (c.done) return;
    c.done = true;
    for (const a of [c.a, c.b]) if (a && a.convo === c) { a.convo = null; if (a.mode === 'idle') a.timer = rand(0.8, 2.5); }
    if (interrupted || !c.outcome) return;
    const A = c.a, B = c.b, o = c.outcome;
    const both = [A, B].filter(x => x && !x.busy());
    if (o.type === 'sleep' || (o.type === 'accept' && o.topic === 'sleep')) both.forEach(x => x.sleep(rand(8, 13)));
    else if (o.type === 'accept') {
      const g = { food: ['gesture.eat'], water: ['gesture.drink'], bath: ['gesture.bathe'], stack: ['gesture.cheer'] }[o.topic];
      both.forEach(x => {
        if (g && x.def.has(g[0])) x.playGesture(g);
        else { const [a, b] = x.bounds(); x.walkTo(rand(a, b), () => x.playGesture(['gesture.cheer', 'gesture.excited', 'gesture.laugh']), true); }
      });
    } else if (o.type === 'fight' && A && B) {
      const win = Math.random() < 0.5 ? A : B, lose = win === A ? B : A;
      win.face(lose); lose.face(win);
      win.mode = 'fight'; win.timer = 3; win.sprite.play(['gesture.punch', 'gesture.kick', 'gesture.angry'], { restart: true, loop: true });
      lose.mode = 'fight'; lose.timer = 3.2; lose.sprite.play(['gesture.hurt', 'gesture.scared', 'gesture.sad'], {
        restart: true, loop: false, onDone: () => { if (lose.mode === 'fight') lose.sprite.play(['dizzy', 'idle'], { loop: true }); },
      });
      const mx = (A.x + B.x) / 2, my = DOCK.y - 30;
      for (let i = 0; i < 14; i++) addParticle('puff', mx + rand(-40, 40), my + rand(-30, 10));
    } else if (o.type === 'sulk' && o.who && !o.who.busy()) {
      const s = o.who; s.dir = s.x < W / 2 ? -1 : 1;
      s.playGesture(['gesture.sulk', 'gesture.sad', 'gesture.turnAround']);
    } else if (o.type === 'sad' && o.who) {
      const inviter = o.who === A ? B : A;
      if (inviter && !inviter.busy()) inviter.playGesture(['gesture.sad', 'gesture.sulk']);
    }
  }

  // ======================================================================
  // 粒子（爱心、烟尘、zzz、加分字）
  // ======================================================================
  function addParticle(kind, x, y, color, text) {
    state.particles.push({ kind, x, y, color, text, t: 0, life: kind === 'text' ? 1.6 : (kind === 'z' ? 2.4 : 1.4), vx: rand(-14, 14), vy: kind === 'puff' ? rand(-40, -5) : -rand(20, 45), r: rand(8, 18) });
  }

  // ======================================================================
  // 调谐
  // ======================================================================
  function updateTuning(dt) {
    let best = null, bestC = 0;
    for (const a of state.actors) {
      a.freqNow = clamp(a.def.freq + DRIFT * Math.sin(state.time * 0.21 + (a.def.hash % 628) / 100), 0.02, 0.98);
      let c = Math.max(0, 1 - Math.abs(state.dial - a.freqNow) / BAND);
      if (state.time < a.jamUntil) c *= 0.12; // 生闷气，把自己的频道堵了
      a.c = c;
      S.setTuning(a.def.id, c);
      if (c > bestC) { bestC = c; best = a; }
    }
    const wasLocked = state.locked;
    state.bestC = bestC;
    state.locked = best && bestC > 0.5 ? best : null;
    if (state.locked && state.locked !== wasLocked) S.lock();
    S.setStatic(1 - bestC);
    // 锁定时，翻译器一点点漏出字母
    const a = state.locked;
    if (a && a.bubble && a.bubble.status === 'live') {
      const b = a.bubble;
      b.reveal += dt * 3.0 * Math.pow(a.c, 3);
      if (a.c > 0.8) b.lockT += dt;
    }
  }

  // ======================================================================
  // 猜
  // ======================================================================
  function guess(i) {
    if (!state.running) return;
    const keyEl = document.querySelector('.key[data-i="' + i + '"]');
    const a = state.locked;
    if (!a || !a.bubble || a.bubble.status !== 'live') {
      flash(keyEl, 'nolock');
      setFlash(a ? (a.def.name + " isn't saying anything right now") : 'NO LOCK · tune to a glowing station first', 'warn');
      S.blip(220, 0.1, 'square', 0.05);
      return;
    }
    const b = a.bubble;
    const correct = L.categoryOf(b.u.act) === i;
    const frac = b.order.length ? clamp(b.reveal / b.order.length, 0, 1) : 1;
    if (correct) {
      const pts = Math.round((100 + 150 * (1 - frac)) * (1 + 0.5 * Math.min(state.streak, 4)));
      state.score += pts; state.streak++; state.decoded++;
      b.status = 'decoded'; b.statusTime = state.time; b.entry.result = 'decoded';
      a.trust = Math.min(5, a.trust + 1);
      addParticle('text', a.x, a.footY - a.def.body.h * a.k - 50, '#fff2a8', '+' + pts);
      a.goGlass();
      S.good();
      flash(keyEl, 'right');
      setFlash('DECODED · ' + a.def.name + ' noticed you', 'good');
    } else {
      state.streak = 0; state.wrong++;
      b.status = 'wrong'; b.statusTime = state.time; b.entry.result = 'wrong';
      a.trust = Math.max(0, a.trust - 1);
      addParticle('text', a.x, a.footY - a.def.body.h * a.k - 50, '#ff8a7a', 'RUDE.');
      a.sulk();
      S.bad();
      flash(keyEl, 'wrong');
      setFlash('MISHEARD · it meant: "' + b.plain + '" · ' + a.def.name + ' is jamming the channel', 'bad');
    }
    updateHud();
  }
  function flash(el, cls) {
    if (!el) return;
    el.classList.remove('right', 'wrong', 'nolock'); void el.offsetWidth; el.classList.add(cls);
  }
  function setFlash(text, kind) { state.flash = { text, kind, until: state.time + 2.6 }; }

  // ======================================================================
  // 回话（按住发报键，用普通摩斯码）
  // ======================================================================
  function pttDown() {
    if (!state.running || state.ptt.down) return;
    state.ptt.down = true; state.ptt.downAt = state.time;
    S.keyDown();
    $('ptt').classList.add('down');
  }
  function pttUp() {
    const p = state.ptt;
    if (!p.down) return;
    p.down = false; S.keyUp();
    $('ptt').classList.remove('down');
    p.current += (state.time - p.downAt) < 0.2 ? '·' : '−';
    p.lastUp = state.time;
  }
  function updatePtt() {
    const p = state.ptt;
    if (p.down) return;
    if (p.current && state.time - p.lastUp > 0.6) { p.letters.push(p.current); p.current = ''; }
    if (!p.current && p.letters.length && state.time - p.lastUp > 1.5) sendPtt();
    $('pttOut').textContent = (p.letters.join(' ') + ' ' + p.current).trim() || '···· ·· = hi';
  }
  function sendPtt() {
    const p = state.ptt;
    const morse = p.letters.join(' ');
    const plain = p.letters.map(c => L.PLAIN_MORSE[c] || '?').join('');
    p.letters = []; p.current = '';
    p.bubble = { morse, plain, t: state.time };
    const awake = state.actors.filter(a => a.mode !== 'sleep' && !a.busy());
    if (/HI|HEY|HELLO|YO/.test(plain)) {
      // 它们听懂了！挨个凑过来，回一句（这一句直接送你译文）
      awake.forEach((a, idx) => later(0.35 + idx * 0.5, () => {
        if (a.busy()) return;
        a.goGlass();
        a.say(mk('greet', 'owner', 3, 2), null, { to: 'human', gift: true });
      }));
      setFlash('THEY HEARD YOU. ' + (awake.length ? 'incoming greetings…' : 'but everyone is asleep'), 'good');
    } else if (/SOS/.test(plain)) {
      awake.forEach(a => a.playGesture(['gesture.scared', 'gesture.coverEars', 'gesture.confused']));
      setFlash('you sent SOS. now everyone is nervous.', 'warn');
    } else {
      awake.forEach(a => a.playGesture(['gesture.confused', 'gesture.lookAround', 'gesture.think']));
      const asker = pick(awake);
      if (asker) later(1.6, () => { if (!asker.busy() && !asker.convo) asker.say(mk('askMood', 'owner', 0, 1), null, { to: 'human' }); });
      setFlash('"' + (plain || '?') + '"?? they look around. who said that?', 'warn');
    }
  }

  // ======================================================================
  // 绘制舞台
  // ======================================================================
  const stage = $('stage'), sctx = stage.getContext('2d');
  const scope = $('scope'), pctx = scope.getContext('2d');
  const noise = document.createElement('canvas'); noise.width = 240; noise.height = 108;
  const nctx = noise.getContext('2d'); const nimg = nctx.createImageData(240, 108);
  const stars = Array.from({ length: 70 }, () => ({ x: Math.random() * W, y: Math.random() * (DOCK.y - 40), s: Math.random() < 0.15 ? 2 : 1, p: Math.random() * 6 }));
  let scale = 1;

  function resize() {
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const r = stage.getBoundingClientRect();
    stage.width = Math.max(1, Math.round(r.width * dpr)); stage.height = Math.max(1, Math.round(r.width * dpr * H / W));
    scale = stage.width / W;
    const q = scope.getBoundingClientRect();
    scope.width = Math.max(1, Math.round(q.width * dpr)); scope.height = Math.max(1, Math.round(q.height * dpr));
  }

  function roundRect(ctx, x, y, w, h, r) {
    ctx.beginPath();
    ctx.moveTo(x + r, y); ctx.arcTo(x + w, y, x + w, y + h, r); ctx.arcTo(x + w, y + h, x, y + h, r);
    ctx.arcTo(x, y + h, x, y, r); ctx.arcTo(x, y, x + w, y, r); ctx.closePath();
  }

  function drawBackground(ctx) {
    const g = ctx.createLinearGradient(0, 0, 0, H);
    g.addColorStop(0, '#1c0f24'); g.addColorStop(0.7, '#2a1426'); g.addColorStop(1, '#170b15');
    ctx.fillStyle = g; ctx.fillRect(0, 0, W, H);
    // 星星
    for (const s of stars) {
      ctx.globalAlpha = 0.35 + 0.35 * Math.sin(state.time * 1.3 + s.p);
      ctx.fillStyle = '#ffd9c2'; ctx.fillRect(s.x | 0, s.y | 0, s.s, s.s);
    }
    ctx.globalAlpha = 1;
    // 像素月亮（壁纸上的）
    ctx.fillStyle = '#ffe7b8';
    ctx.beginPath(); ctx.arc(140, 90, 34, 0, Math.PI * 2); ctx.fill();
    ctx.fillStyle = '#1e1026';
    ctx.beginPath(); ctx.arc(156, 80, 30, 0, Math.PI * 2); ctx.fill();
    // 漂浮的小窗口
    ctx.save();
    roundRect(ctx, WIN.x, WIN.y, WIN.w, WIN.h, 8);
    ctx.fillStyle = 'rgba(255,200,170,0.07)'; ctx.fill();
    ctx.strokeStyle = 'rgba(255,190,160,0.45)'; ctx.lineWidth = 1.5; ctx.stroke();
    ctx.fillStyle = 'rgba(255,190,160,0.12)'; ctx.fillRect(WIN.x + 1, WIN.y + 1, WIN.w - 2, 16);
    ['#ff6b5a', '#ffbd4a', '#5bd16a'].forEach((c, i) => { ctx.fillStyle = c; ctx.globalAlpha = 0.7; ctx.beginPath(); ctx.arc(WIN.x + 12 + i * 12, WIN.y + 9, 3.5, 0, Math.PI * 2); ctx.fill(); });
    ctx.globalAlpha = 0.5; ctx.fillStyle = '#ffd2bd'; ctx.font = '10px ui-monospace, Menlo, monospace';
    ctx.fillText('diary.txt', WIN.x + WIN.w / 2 - 24, WIN.y + 12);
    ctx.globalAlpha = 0.22;
    for (let i = 0; i < 5; i++) ctx.fillRect(WIN.x + 14, WIN.y + 32 + i * 16, 40 + ((K.hash('l' + i) % 150)), 5);
    ctx.restore();
    // Dock
    ctx.save();
    roundRect(ctx, DOCK.x0, DOCK.y, DOCK.x1 - DOCK.x0, DOCK.h, 14);
    ctx.fillStyle = 'rgba(255,225,210,0.10)'; ctx.fill();
    ctx.strokeStyle = 'rgba(255,210,190,0.35)'; ctx.lineWidth = 1.5; ctx.stroke();
    const icons = 13, gap = (DOCK.x1 - DOCK.x0 - 40) / icons;
    for (let i = 0; i < icons; i++) {
      const x = DOCK.x0 + 20 + i * gap + (gap - 28) / 2, y = DOCK.y + 8;
      roundRect(ctx, x, y, 28, 28, 7);
      ctx.fillStyle = 'hsla(' + ((i * 47 + 10) % 360) + ',70%,60%,0.32)'; ctx.fill();
      if (i % 4 === 1) { ctx.fillStyle = 'rgba(255,230,210,0.6)'; ctx.fillRect(x + 13, y + 33, 2, 2); }
    }
    ctx.restore();
  }

  // 没对准时，气泡里的字被噪声吃掉
  const GLYPHS = { binary: '01', morse: '·−', base64: B64 };
  function scramble(text, script, c, seed) {
    const p = Math.pow(1 - c, 1.4) * 0.92;
    if (p < 0.02) return text;
    let out = '';
    for (let i = 0; i < text.length; i++) {
      const ch = text[i];
      if (ch === ' ' || ch === '/') { out += ch; continue; }
      const r = ((K.hash(seed + ':' + i + ':' + Math.floor(state.time * 9)) % 1000) / 1000);
      if (r < p) { const g = r < p * 0.35 ? '░▒▓' : GLYPHS[script]; out += g[(r * 997 | 0) % g.length]; } else out += ch;
    }
    return out;
  }
  function wrapCode(text, script) {
    if (script === 'binary') { const p = text.split(' '); return [p.slice(0, 2).join(' '), p.slice(2).join(' ')]; }
    if (script === 'morse') return text.split(' / ');
    return [text];
  }
  function wrapPlain(text, max) {
    const words = text.split(' '), lines = []; let cur = '';
    for (const w of words) { if ((cur + ' ' + w).trim().length > max && cur) { lines.push(cur); cur = w; } else cur = (cur + ' ' + w).trim(); }
    if (cur) lines.push(cur);
    return lines;
  }

  function drawBubble(ctx, a, placed) {
    const b = a.bubble; if (!b) return;
    const age = state.time - b.born;
    let lines, font, ink = '#3a2131', fill = 'rgba(255,246,232,0.96)', lh = 16;
    const plainMode = b.status === 'decoded' || b.status === 'gift';
    if (plainMode) {
      lines = wrapPlain(b.plain, 24); font = 'bold 14px ui-rounded, "SF Pro Rounded", system-ui, sans-serif'; lh = 17;
      fill = 'rgba(255,250,225,0.98)';
    } else {
      const c = b.status === 'wrong' ? 0 : a.c;
      lines = wrapCode(b.text, b.script).map((l, i) => scramble(l, b.script, Math.max(c, b.status === 'lost' ? 0 : c), b.text + i));
      font = '13px ui-monospace, "SF Mono", Menlo, monospace';
      if (b.status === 'wrong') { fill = 'rgba(255,205,195,0.95)'; ink = '#8a1f1f'; }
      else fill = 'rgba(255,246,232,' + (0.55 + 0.41 * a.c).toFixed(2) + ')';
    }
    ctx.save();
    ctx.font = font;
    let w = 0; for (const l of lines) w = Math.max(w, ctx.measureText(l).width);
    const pad = 10, bw = w + pad * 2, bh = lines.length * lh + 12;
    const hx = a.x, top = a.footY - a.def.body.h * a.k * 1.25 - 14;
    let x = clamp(hx - bw / 2, 8, W - bw - 8), y = Math.max(6, top - bh);
    // 和已经画了的气泡重叠：往上挪；挪不动就往旁边挪
    for (let guard = 0; guard < 6; guard++) {
      const hit = placed.find(r => x < r.x + r.w + 6 && x + bw + 6 > r.x && y < r.y + r.h + 18 && y + bh + 18 > r.y);
      if (!hit) break;
      if (hit.y - bh - 20 >= 6) y = hit.y - bh - 20;
      else x = clamp(hx < hit.x + hit.w / 2 ? hit.x - bw - 10 : hit.x + hit.w + 10, 8, W - bw - 8);
    }
    placed.push({ x, y, w: bw, h: bh });
    // 抖动：没对准、大喊、生气
    const shake = (b.status === 'live' ? (1 - a.c) * 2.5 : 0) + (b.shout ? 1.6 : 0) + (b.jag ? 0.8 : 0);
    x += rand(-shake, shake); y += rand(-shake, shake) * 0.6;
    // 出场、退场
    let alpha = Math.min(1, age * 6);
    if (b.status === 'lost') alpha *= Math.max(0, 1 - (state.time - b.statusTime) / 0.4);
    ctx.globalAlpha = alpha;
    ctx.fillStyle = fill;
    ctx.strokeStyle = b.status === 'wrong' ? '#ff5a4a' : a.def.color; ctx.lineWidth = 2;
    if (b.jag && !plainMode) {
      // 锯齿边
      ctx.beginPath();
      const pts = []; const step = 10;
      for (let px = x; px < x + bw; px += step) pts.push([px, y], [px + step / 2, y - 6]);
      for (let py = y; py < y + bh; py += step) pts.push([x + bw, py], [x + bw + 6, py + step / 2]);
      for (let px = x + bw; px > x; px -= step) pts.push([px, y + bh], [px - step / 2, y + bh + 6]);
      for (let py = y + bh; py > y; py -= step) pts.push([x, py], [x - 6, py - step / 2]);
      ctx.moveTo(pts[0][0], pts[0][1]); for (const p of pts) ctx.lineTo(p[0], p[1]); ctx.closePath();
    } else if (b.sleepy && !plainMode) {
      roundRect(ctx, x, y, bw, bh, bh / 2);
    } else roundRect(ctx, x, y, bw, bh, 10);
    ctx.fill(); ctx.stroke();
    // 尾巴（睡觉说梦话用小圆圈）
    const tx = clamp(hx, x + 14, x + bw - 14);
    if (b.sleepy && !plainMode) {
      ctx.beginPath(); ctx.arc(tx, y + bh + 8, 4, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
      ctx.beginPath(); ctx.arc(tx + 4, y + bh + 16, 2.5, 0, Math.PI * 2); ctx.fill(); ctx.stroke();
    } else {
      ctx.beginPath(); ctx.moveTo(tx - 7, y + bh - 1); ctx.lineTo(tx, y + bh + 10); ctx.lineTo(tx + 7, y + bh - 1); ctx.closePath(); ctx.fill();
      ctx.beginPath(); ctx.moveTo(tx - 7, y + bh); ctx.lineTo(tx, y + bh + 10); ctx.lineTo(tx + 7, y + bh); ctx.stroke();
    }
    // 被挤开了：用虚线连回说话的那只
    if (top - (y + bh + 10) > 6 || Math.abs(tx - hx) > 10) {
      ctx.save(); ctx.setLineDash([3, 4]); ctx.lineWidth = 1.5;
      ctx.beginPath(); ctx.moveTo(tx, y + bh + 10); ctx.lineTo(hx, top + 10); ctx.stroke(); ctx.restore();
    }
    // 文字
    ctx.fillStyle = ink; ctx.textBaseline = 'top';
    lines.forEach((l, i) => ctx.fillText(l, x + pad, y + 7 + i * lh));
    // 剩余时间条
    if (b.status === 'live') {
      const left = clamp(1 - age / b.life, 0, 1);
      ctx.fillStyle = a.def.color; ctx.globalAlpha = alpha * 0.9;
      ctx.fillRect(x + 6, y + bh + 3 + (b.sleepy ? 20 : 10), (bw - 12) * left, 2);
    }
    if (b.status === 'wrong') { // 裂纹
      ctx.strokeStyle = '#8a1f1f'; ctx.lineWidth = 1.2; ctx.beginPath();
      ctx.moveTo(x + bw * 0.3, y); ctx.lineTo(x + bw * 0.38, y + bh * 0.4); ctx.lineTo(x + bw * 0.31, y + bh * 0.6); ctx.lineTo(x + bw * 0.4, y + bh); ctx.stroke();
    }
    ctx.restore();
  }

  function drawParticles(ctx, dt) {
    for (const p of state.particles) {
      p.t += dt; p.x += p.vx * dt; p.y += p.vy * dt;
      const k = 1 - p.t / p.life;
      ctx.save(); ctx.globalAlpha = Math.max(0, k);
      if (p.kind === 'heart') {
        ctx.fillStyle = p.color || '#ff7a9a';
        const s = 3; const hx = p.x | 0, hy = p.y | 0;
        const px = [[1, 0], [3, 0], [0, 1], [1, 1], [2, 1], [3, 1], [4, 1], [0, 2], [1, 2], [2, 2], [3, 2], [4, 2], [1, 3], [2, 3], [3, 3], [2, 4]];
        for (const q of px) ctx.fillRect(hx + q[0] * s, hy + q[1] * s, s, s);
      } else if (p.kind === 'puff') {
        ctx.fillStyle = 'rgba(240,220,210,0.55)';
        ctx.beginPath(); ctx.arc(p.x, p.y, p.r * (1 + p.t), 0, Math.PI * 2); ctx.fill();
      } else if (p.kind === 'z') {
        ctx.fillStyle = '#cfe6ff'; ctx.font = 'bold 13px ui-rounded, system-ui, sans-serif';
        ctx.fillText('z', p.x + Math.sin(p.t * 3) * 6, p.y);
      } else if (p.kind === 'text') {
        ctx.fillStyle = p.color; ctx.font = 'bold 22px ui-rounded, "SF Pro Rounded", system-ui, sans-serif';
        ctx.textAlign = 'center'; ctx.fillText(p.text, p.x, p.y);
      }
      ctx.restore();
    }
    state.particles = state.particles.filter(p => p.t < p.life);
  }

  function drawFogs(ctx, dt) {
    for (const f of state.fogs) {
      f.t += dt;
      const a = Math.max(0, 0.32 * (1 - f.t / 4));
      const g = ctx.createRadialGradient(f.x, f.y, 0, f.x, f.y, f.r);
      g.addColorStop(0, 'rgba(255,240,235,' + a + ')'); g.addColorStop(1, 'rgba(255,240,235,0)');
      ctx.fillStyle = g; ctx.beginPath(); ctx.arc(f.x, f.y, f.r, 0, Math.PI * 2); ctx.fill();
    }
    state.fogs = state.fogs.filter(f => f.t < 4);
  }

  function drawStatic(ctx) {
    const lvl = 1 - state.bestC;
    const d = nimg.data;
    for (let i = 0; i < d.length; i += 4) {
      const v = Math.random() * 255;
      d[i] = v; d[i + 1] = v * 0.85; d[i + 2] = v * 0.8; d[i + 3] = Math.random() < 0.5 ? 255 : 0;
    }
    nctx.putImageData(nimg, 0, 0);
    ctx.save();
    ctx.imageSmoothingEnabled = false;
    ctx.globalAlpha = 0.03 + lvl * 0.13;
    ctx.globalCompositeOperation = 'screen';
    ctx.drawImage(noise, 0, 0, W, H);
    // 滚动的亮带
    const by = ((state.time * 70) % (H + 80)) - 40;
    ctx.globalAlpha = 0.04 + lvl * 0.08;
    ctx.fillStyle = '#ffd8c8'; ctx.fillRect(0, by, W, 26);
    ctx.restore();
  }

  function drawPttBubble(ctx) {
    const p = state.ptt.bubble;
    if (!p) return;
    const age = state.time - p.t;
    if (age > 3.2) { state.ptt.bubble = null; return; }
    ctx.save();
    ctx.globalAlpha = Math.min(1, (3.2 - age) * 2);
    ctx.font = 'bold 13px ui-monospace, Menlo, monospace';
    const label = 'YOU: ' + p.morse;
    const w = ctx.measureText(label).width + 20, x = W / 2 - w / 2, y = H - 30 - (age < 0.3 ? (0.3 - age) * 60 : 0);
    roundRect(ctx, x, y - 12, w, 24, 12);
    ctx.fillStyle = 'rgba(255,107,74,0.92)'; ctx.fill();
    ctx.fillStyle = '#fff5e8'; ctx.textBaseline = 'middle'; ctx.fillText(label, x + 10, y);
    ctx.restore();
  }

  function drawStage(dt) {
    const ctx = sctx;
    ctx.setTransform(scale, 0, 0, scale, 0, 0);
    ctx.imageSmoothingEnabled = false;
    drawBackground(ctx);
    const order = state.actors.slice().sort((a, b) => a.z - b.z);
    for (const a of order) a.draw(ctx);
    drawFogs(ctx, dt);
    const placed = [];
    for (const a of order.slice().reverse()) drawBubble(ctx, a, placed);
    drawParticles(ctx, dt);
    drawPttBubble(ctx);
    drawStatic(ctx);
    if (state.ended) { ctx.fillStyle = 'rgba(255,170,120,' + Math.min(0.35, (state.time - state.endedAt) * 0.1) + ')'; ctx.fillRect(0, 0, W, H); }
  }

  function drawScope() {
    const ctx = pctx, w = scope.width, h = scope.height;
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    ctx.fillStyle = '#1d0f17'; ctx.fillRect(0, 0, w, h);
    ctx.strokeStyle = 'rgba(255,170,140,0.12)'; ctx.lineWidth = 1;
    for (let gx = 0; gx < w; gx += w / 8) { ctx.beginPath(); ctx.moveTo(gx, 0); ctx.lineTo(gx, h); ctx.stroke(); }
    ctx.beginPath(); ctx.moveTo(0, h / 2); ctx.lineTo(w, h / 2); ctx.stroke();
    const a = state.locked, b = a && a.bubble;
    const c = a ? a.c : 0, mid = h / 2;
    ctx.strokeStyle = a ? a.def.color : '#ffb59a'; ctx.lineWidth = Math.max(1.5, h / 40);
    ctx.shadowColor = ctx.strokeStyle; ctx.shadowBlur = 6;
    ctx.beginPath();
    for (let x = 0; x <= w; x += 2) {
      let y = 0;
      if (b && b.segs.length) {
        const tt = (state.time - b.voiceStart) - (w - x) / w * 0.7;
        let on = null;
        for (const s of b.segs) { if (tt >= s.t && tt < s.t + s.d) { on = s; break; } }
        if (on) {
          const ph = (tt * on.f * 0.08) * Math.PI * 2;
          const v = b.script === 'binary' ? (Math.sin(ph) > 0 ? 1 : -1) : (b.script === 'morse' ? Math.sin(ph) : (2 / Math.PI) * Math.asin(Math.sin(ph)));
          y = v * h * 0.32 * c;
        }
      }
      y += (Math.random() * 2 - 1) * h * 0.28 * (1 - c) * (state.running ? 1 : 0.4);
      if (x === 0) ctx.moveTo(x, mid + y); else ctx.lineTo(x, mid + y);
    }
    ctx.stroke();
    ctx.shadowBlur = 0;
  }

  // ======================================================================
  // HUD（DOM）
  // ======================================================================
  const tapeWho = $('tapeWho'), tapeText = $('tapeText'), tapeMood = $('tapeMood');
  let lastTape = '';
  function updateTape() {
    const a = state.locked, f = state.flash;
    let who = '', text = '', mood = '', cls = '';
    if (f && state.time < f.until) {
      who = f.kind === 'good' ? '✓' : (f.kind === 'bad' ? '✗' : '!'); text = f.text; cls = f.kind;
    } else if (!a) {
      who = state.bestC > 0.15 ? 'CLOSE…' : 'NO SIGNAL';
      text = state.running ? 'turn the knob · stations glow on the band when someone talks' : 'press start';
    } else {
      const b = a.bubble;
      who = a.def.name.toUpperCase() + ' · ' + a.def.script.toUpperCase();
      if (b && (b.status === 'live' || b.status === 'decoded' || b.status === 'gift')) {
        who = a.def.name.toUpperCase() + ' → ' + b.entry.listener.toUpperCase() + ' · ' + a.def.script.toUpperCase();
        if (b.status === 'live') {
          const shown = new Set(b.order.slice(0, Math.floor(b.reveal)));
          text = '';
          for (let i = 0; i < b.plain.length; i++) {
            const ch = b.plain[i];
            text += /[a-z0-9]/i.test(ch) && !shown.has(i) ? '▒' : ch;
          }
          if (b.lockT > 0.6) {
            const m = b.u.mood;
            mood = 'mood ☁ ' + [-3, -2, -1, 0, 1, 2, 3].map(v => v === m ? '●' : '·').join('') + ' ☀';
          }
          cls = 'live';
        } else { text = '"' + b.plain + '"'; cls = 'good'; }
      } else text = a.mode === 'sleep' ? 'zzz… (snoring in ' + a.def.script + ')' : a.def.name + ' is quiet. wait for it…';
    }
    const key = who + '|' + text + '|' + mood + '|' + cls;
    if (key === lastTape) return;
    lastTape = key;
    tapeWho.textContent = who; tapeText.textContent = text; tapeMood.textContent = mood;
    $('tape').className = 'tape ' + cls;
  }

  function updateHud() {
    $('score').textContent = state.score;
    $('streak').textContent = '×' + (1 + 0.5 * Math.min(state.streak, 4)).toFixed(1).replace('.0', '');
    for (const a of state.actors) {
      const el = a.stationEl; if (!el) continue;
      el.querySelector('.hearts').textContent = '♥'.repeat(a.trust) + '♡'.repeat(5 - a.trust);
    }
  }

  function updateDialUi() {
    $('knob').style.transform = 'rotate(' + (state.dial * 900).toFixed(1) + 'deg)';
    $('needle').style.left = (state.dial * 100).toFixed(2) + '%';
    $('freq').textContent = (88 + state.dial * 20).toFixed(1);
    const c = state.bestC;
    $('vuNeedle').style.transform = 'rotate(' + (-52 + 104 * c + (Math.random() - 0.5) * 6 * (1 - c)).toFixed(1) + 'deg)';
    const radio = $('radio');
    radio.classList.toggle('locked', !!state.locked && c > 0.8);
    radio.classList.toggle('near', !!state.locked);
    for (const a of state.actors) {
      const el = a.stationEl; if (!el) continue;
      el.style.left = (a.freqNow * 100).toFixed(2) + '%';
      el.classList.toggle('tx', !!(a.bubble && a.bubble.status === 'live'));
      el.classList.toggle('jam', state.time < a.jamUntil);
      el.classList.toggle('on', a === state.locked);
    }
    if (Math.abs(state.dial - state.lastTickDial) > 0.008) { state.lastTickDial = state.dial; S.tick(); }
  }

  function updateClock() {
    const mins = Math.min(240, Math.floor(state.night / NIGHT_SECONDS * 240));
    const hh = 1 + Math.floor(mins / 60), mm = mins % 60;
    $('clock').firstChild.nodeValue = '0' + hh + ':' + (mm < 10 ? '0' : '') + mm;
  }

  // ======================================================================
  // 输入
  // ======================================================================
  function setDial(v) { state.dial = clamp(v, 0, 1); }
  (function knobInput() {
    const knob = $('knob');
    let last = null;
    const ang = (e) => { const r = knob.getBoundingClientRect(); return Math.atan2(e.clientY - (r.top + r.height / 2), e.clientX - (r.left + r.width / 2)); };
    knob.addEventListener('pointerdown', (e) => { last = ang(e); knob.setPointerCapture(e.pointerId); e.preventDefault(); });
    knob.addEventListener('pointermove', (e) => {
      if (last == null) return;
      const a = ang(e); let d = a - last;
      if (d > Math.PI) d -= Math.PI * 2; if (d < -Math.PI) d += Math.PI * 2;
      last = a; setDial(state.dial + d / (Math.PI * 2 * 2.5));
    });
    const up = () => { last = null; };
    knob.addEventListener('pointerup', up); knob.addEventListener('pointercancel', up);
    const wheel = (e) => { e.preventDefault(); setDial(state.dial + clamp(e.deltaY, -60, 60) * 0.00012 * (e.shiftKey ? 0.3 : 1)); };
    knob.addEventListener('wheel', wheel, { passive: false });
    $('band').addEventListener('wheel', wheel, { passive: false });
    stage.addEventListener('wheel', wheel, { passive: false });
    // 刻度条可以直接拖（手机上方便）
    const band = $('band');
    let dragging = false;
    const setFromBand = (e) => { const r = $('bandScale').getBoundingClientRect(); setDial((e.clientX - r.left) / r.width); };
    band.addEventListener('pointerdown', (e) => { dragging = true; band.setPointerCapture(e.pointerId); setFromBand(e); });
    band.addEventListener('pointermove', (e) => { if (dragging) setFromBand(e); });
    band.addEventListener('pointerup', () => { dragging = false; });
    band.addEventListener('pointercancel', () => { dragging = false; });
  })();

  window.addEventListener('keydown', (e) => {
    if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) return;
    if (e.code === 'Space') { e.preventDefault(); if (!e.repeat) pttDown(); return; }
    if (/^Digit[1-9]$/.test(e.code) || /^Numpad[1-9]$/.test(e.code)) {
      const i = parseInt(e.code.slice(-1), 10) - 1;
      if (i < L.CATEGORIES.length) { guess(i); e.preventDefault(); }
      return;
    }
    if (['ArrowLeft', 'ArrowRight', 'KeyA', 'KeyD'].includes(e.code)) { state.keysHeld.add(e.code); e.preventDefault(); }
    if (e.code === 'KeyM') toggleMute();
  });
  window.addEventListener('keyup', (e) => {
    if (e.code === 'Space') { e.preventDefault(); pttUp(); }
    state.keysHeld.delete(e.code);
  });
  window.addEventListener('blur', () => { state.keysHeld.clear(); pttUp(); });

  function buildKeys() {
    const wrap = $('keys');
    L.CATEGORIES.forEach((c, i) => {
      const b = document.createElement('button');
      b.className = 'key k' + i; b.dataset.i = i;
      b.innerHTML = '<span class="num">' + (i + 1) + '</span><b></b><small></small>';
      b.querySelector('b').textContent = c.label; b.querySelector('small').textContent = c.hint;
      b.addEventListener('click', () => guess(i));
      wrap.appendChild(b);
    });
    const ptt = $('ptt');
    ptt.addEventListener('pointerdown', (e) => { e.preventDefault(); ptt.setPointerCapture(e.pointerId); pttDown(); });
    ptt.addEventListener('pointerup', pttUp); ptt.addEventListener('pointercancel', pttUp);
    $('mute').addEventListener('click', toggleMute);
  }
  function toggleMute() { S.setMuted(!S.muted); $('mute').classList.toggle('off', S.muted); }

  function buildStations() {
    const scaleEl = $('bandScale');
    for (const a of state.actors) {
      const el = document.createElement('div');
      el.className = 'station';
      el.style.setProperty('--pet', a.def.color);
      const cv = document.createElement('canvas'); cv.width = 64; cv.height = 64;
      a.def.drawPortrait(cv.getContext('2d'), 64);
      const name = document.createElement('span'); name.className = 'sname'; name.textContent = a.def.name;
      const sc = document.createElement('span'); sc.className = 'sscript'; sc.textContent = { binary: '01', morse: '·−', base64: 'b64' }[a.def.script];
      const hearts = document.createElement('span'); hearts.className = 'hearts';
      el.append(cv, name, sc, hearts);
      scaleEl.appendChild(el);
      a.stationEl = el;
    }
  }

  // ======================================================================
  // 一晚的开始与结束
  // ======================================================================
  function startNight() {
    S.init();
    S.setMuted(S.muted);
    state.running = true; state.ended = false; state.night = 0;
    state.score = 0; state.streak = 0; state.decoded = 0; state.wrong = 0; state.log = [];
    for (const a of state.actors) { a.trust = 2; a.jamUntil = 0; if (a.mode === 'sleep') a.timer = rand(0.5, 2); }
    state.nextConvo = 0.8;
    $('intro').classList.add('hidden'); $('report').classList.add('hidden');
    updateHud();
  }

  function endNight() {
    state.running = false; state.ended = true; state.endedAt = state.time;
    for (const c of state.convos) endConvo(c, true);
    for (const a of state.actors) {
      if (a.bubble && a.bubble.status === 'live') a.bubble.entry.result = 'lost';
      a.sleep(9999);
    }
    later(1.6, showReport);
  }

  function showReport() {
    const total = state.log.filter(e => e.result !== 'gift').length;
    const rank = state.decoded >= 8 ? 'Honorary Maclings' : state.decoded >= 5 ? 'Professional Snoop' : state.decoded >= 2 ? 'Nosy Neighbor' : 'Accidental Listener';
    $('rStats').textContent = state.decoded + ' decoded · ' + state.wrong + ' misheard · ' + Math.max(0, total - state.decoded - state.wrong) + ' lost to static · ' + state.score + ' pts';
    $('rRank').textContent = rank;
    const trust = $('rTrust'); trust.innerHTML = '';
    for (const a of state.actors) {
      const d = document.createElement('div');
      d.style.color = a.def.color;
      d.textContent = a.def.name + ' trusts you ' + '♥'.repeat(a.trust) + '♡'.repeat(5 - a.trust);
      trust.appendChild(d);
    }
    const list = $('rLog'); list.innerHTML = '';
    const lines = state.log.slice(-12);
    if (!lines.length) { const li = document.createElement('li'); li.textContent = '(you heard nothing. suspicious.)'; list.appendChild(li); }
    for (const e of lines) {
      const li = document.createElement('li');
      li.className = e.result;
      const who = document.createElement('b'); who.textContent = e.speaker; who.style.color = e.color;
      const code = document.createElement('code'); code.textContent = e.text;
      const tr = document.createElement('span');
      tr.textContent = (e.result === 'decoded' || e.result === 'gift') ? '"' + e.plain + '"' : (e.result === 'wrong' ? '✗ "' + e.plain + '"' : '▒▒▒ lost to static');
      li.append(who, code, tr);
      list.appendChild(li);
    }
    $('report').classList.remove('hidden');
  }

  // ======================================================================
  // 主循环
  // ======================================================================
  let lastT = 0;
  let timers = [];
  function later(sec, fn) { timers.push({ at: state.time + sec, fn }); }
  function frame(t) {
    const dt = Math.min(0.05, lastT ? (t - lastT) / 1000 : 0.016);
    lastT = t;
    tick(dt);
    requestAnimationFrame(frame);
  }
  function tick(dt) {
    state.time += dt;
    // 按游戏时间排队的小事（不用 setTimeout，切到后台时不会乱序）
    if (timers.length) {
      const due = timers.filter(t => t.at <= state.time);
      timers = timers.filter(t => t.at > state.time);
      due.forEach(t => t.fn());
    }
    // 键盘调谐
    if (state.keysHeld.size) {
      const sp = 0.09 * dt;
      if (state.keysHeld.has('ArrowLeft') || state.keysHeld.has('KeyA')) setDial(state.dial - sp);
      if (state.keysHeld.has('ArrowRight') || state.keysHeld.has('KeyD')) setDial(state.dial + sp);
    }
    if (state.running) {
      state.night += dt;
      if (state.night >= NIGHT_SECONDS) endNight();
    }
    if (!state.ended) {
      state.nextConvo -= dt;
      if (state.nextConvo <= 0) {
        const n = state.actors.length;
        state.nextConvo = rand(2.2, 4.5) / Math.max(1, Math.sqrt(n / 2));
        if (state.convos.length < Math.max(1, Math.floor(n / 2))) startConvo();
      }
      updateConvos();
    }
    for (const a of state.actors) {
      a.update(dt);
      const b = a.bubble;
      if (b) {
        const age = state.time - b.born;
        if (b.status === 'live' && age > b.life) { b.status = 'lost'; b.statusTime = state.time; if (b.entry.result === 'live') b.entry.result = 'lost'; }
        const hold = { decoded: 3.2, gift: 3.6, wrong: 2.2, lost: 0.4 }[b.status];
        if (hold != null && b.status !== 'live' && state.time - b.statusTime > hold) a.bubble = null;
      }
    }
    updateTuning(dt);
    updatePtt();
    drawStage(dt);
    drawScope();
    updateDialUi();
    updateTape();
    updateClock();
  }

  // ======================================================================
  // 启动
  // ======================================================================
  async function boot() {
    buildKeys();
    resize();
    window.addEventListener('resize', resize);
    let defs = [];
    try { defs = await K.loadRoster(PETS_INDEX); } catch (e) { console.error(e); }
    if (!defs.length) {
      $('introSubjects').textContent = "No pets found. Serve the Website/ folder over http (pets live at ../../pets/).";
      $('start').disabled = true;
      return;
    }
    // 按哈希排序后分配：频率均匀铺开、文字轮流用，前三只一定各不相同；同一 id 的位置稳定
    const sorted = defs.slice().sort((a, b) => a.hash - b.hash);
    const n = sorted.length;
    sorted.forEach((d, i) => {
      const slot = 0.84 / n;
      d.freq = 0.08 + slot * (i + 0.5) + (((d.hash >>> 4) % 1000) / 1000 - 0.5) * slot * 0.35;
      d.script = L.SCRIPTS[i % L.SCRIPTS.length];
      d.pitch = 240 + (d.hash % 9) * 35;
    });
    state.k0 = 1.6 * Math.min(1, Math.sqrt(3 / n));
    // 舞台上的顺序打乱一下，别让频率顺序和站位一致
    const stageOrder = defs.slice().sort((a, b) => (a.hash >>> 12) - (b.hash >>> 12));
    state.actors = stageOrder.map((d, i) => new Actor(d, i, n));
    state.actors.forEach(a => a.def.ensure(a.def.resolve(['walk'])));
    buildStations();
    updateHud();
    // 开局拨盘停在两个台中间，得自己去找
    state.dial = n > 1 ? (sorted[0].freq + sorted[1].freq) / 2 : clamp(sorted[0].freq + 0.15, 0, 1);
    $('introSubjects').textContent = n + (n === 1 ? ' subject' : ' subjects') + ' on air tonight: ' + defs.map(d => d.name).join(', ');
    $('start').disabled = false;
    requestAnimationFrame(frame);
  }

  window.__petRadio = { state, guess, setDial, tick, later, timers: () => timers }; // 只为调试：控制台里看状态、快进
  $('start').addEventListener('click', startNight);
  $('again').addEventListener('click', startNight);
  boot();
})();
