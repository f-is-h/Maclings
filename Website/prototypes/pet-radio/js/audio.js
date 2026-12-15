// 声音：底噪、每只宠物的"发报声"、按键声。全部用 Web Audio 现场合成，不加载任何文件。
// 第一次点击后才创建 AudioContext（浏览器要求）。
(function (root) {
  'use strict';

  const Sound = {
    ctx: null, master: null, noiseGain: null, muted: false,
    channels: new Map(), // 宠物 id → { gain, filter }

    init() {
      if (this.ctx) { if (this.ctx.state === 'suspended') this.ctx.resume(); return; }
      const AC = root.AudioContext || root.webkitAudioContext;
      if (!AC) return;
      const ctx = this.ctx = new AC();
      this.master = ctx.createGain();
      this.master.gain.value = this.muted ? 0 : 0.8;
      this.master.connect(ctx.destination);

      // 底噪：白噪声 → 带通 → 音量随失谐变化
      const len = ctx.sampleRate * 2;
      const buf = ctx.createBuffer(1, len, ctx.sampleRate);
      const d = buf.getChannelData(0);
      for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * (Math.random() < 0.002 ? 3 : 1);
      const src = ctx.createBufferSource();
      src.buffer = buf; src.loop = true;
      const bp = ctx.createBiquadFilter();
      bp.type = 'bandpass'; bp.frequency.value = 1600; bp.Q.value = 0.6;
      this.noiseGain = ctx.createGain();
      this.noiseGain.gain.value = 0;
      src.connect(bp).connect(this.noiseGain).connect(this.master);
      src.start();
    },

    setMuted(m) {
      this.muted = m;
      if (this.master) this.master.gain.setTargetAtTime(m ? 0 : 0.8, this.ctx.currentTime, 0.05);
    },

    setStatic(level) {
      if (!this.noiseGain) return;
      this.noiseGain.gain.setTargetAtTime(0.012 + level * 0.07, this.ctx.currentTime, 0.08);
    },

    channel(id) {
      if (!this.ctx) return null;
      let ch = this.channels.get(id);
      if (!ch) {
        const gain = this.ctx.createGain(); gain.gain.value = 0.02;
        const filter = this.ctx.createBiquadFilter(); filter.type = 'lowpass'; filter.frequency.value = 500;
        gain.connect(filter).connect(this.master);
        ch = { gain, filter };
        this.channels.set(id, ch);
      }
      return ch;
    },

    // 对准程度 c（0…1）决定这只宠物的声音有多清楚
    setTuning(id, c) {
      const ch = this.channel(id);
      if (!ch) return;
      const t = this.ctx.currentTime;
      ch.gain.gain.setTargetAtTime(0.015 + 0.2 * c * c, t, 0.05);
      ch.filter.frequency.setTargetAtTime(350 + 5000 * c * c, t, 0.05);
    },

    // 播放一段节奏。segs：[{t 起点秒, d 时长秒, f 频率}]，wave：振荡器波形
    playPattern(id, segs, wave) {
      const ch = this.channel(id);
      if (!ch || !segs.length) return;
      const ctx = this.ctx, t0 = ctx.currentTime + 0.03;
      const osc = ctx.createOscillator();
      osc.type = wave;
      const env = ctx.createGain();
      env.gain.value = 0;
      osc.connect(env).connect(ch.gain);
      for (const s of segs) {
        osc.frequency.setValueAtTime(s.f, t0 + s.t);
        env.gain.setValueAtTime(0, t0 + s.t);
        env.gain.linearRampToValueAtTime(0.5, t0 + s.t + 0.006);
        env.gain.setValueAtTime(0.5, t0 + s.t + s.d - 0.008);
        env.gain.linearRampToValueAtTime(0, t0 + s.t + s.d);
      }
      const end = segs[segs.length - 1];
      osc.start(t0);
      osc.stop(t0 + end.t + end.d + 0.05);
    },

    blip(f, d, wave, vol, when) {
      if (!this.ctx) return;
      const ctx = this.ctx, t = ctx.currentTime + (when || 0);
      const o = ctx.createOscillator(), g = ctx.createGain();
      o.type = wave || 'sine'; o.frequency.setValueAtTime(f, t);
      g.gain.setValueAtTime(0, t);
      g.gain.linearRampToValueAtTime(vol || 0.15, t + 0.005);
      g.gain.exponentialRampToValueAtTime(0.0001, t + d);
      o.connect(g).connect(this.master);
      o.start(t); o.stop(t + d + 0.02);
    },

    // 玩家按住发报键：持续的音，松开停
    keyDown() {
      if (!this.ctx || this.pttOsc) return;
      const o = this.ctx.createOscillator(), g = this.ctx.createGain();
      o.type = 'sine'; o.frequency.value = 620;
      g.gain.setValueAtTime(0, this.ctx.currentTime);
      g.gain.linearRampToValueAtTime(0.16, this.ctx.currentTime + 0.008);
      o.connect(g).connect(this.master); o.start();
      this.pttOsc = o; this.pttGain = g;
    },
    keyUp() {
      if (!this.pttOsc) return;
      const t = this.ctx.currentTime;
      this.pttGain.gain.setTargetAtTime(0, t, 0.01);
      this.pttOsc.stop(t + 0.08);
      this.pttOsc = null; this.pttGain = null;
    },

    tick() { this.blip(2400 + Math.random() * 400, 0.025, 'square', 0.025); },
    good() { [660, 880, 1320].forEach((f, i) => this.blip(f, 0.18, 'triangle', 0.16, i * 0.07)); },
    bad() { this.blip(140, 0.35, 'sawtooth', 0.12); this.blip(110, 0.4, 'square', 0.06, 0.05); },
    lock() { this.blip(1760, 0.06, 'sine', 0.06); },
    key(f) { this.blip(f || 700, 0.12, 'sine', 0.18); },
  };

  root.Sound = Sound;
})(window);
