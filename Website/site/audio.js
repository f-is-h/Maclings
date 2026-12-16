/*
 * 声音：全部用 Web Audio 现场合成，不加载任何音频文件。
 * 第一次交互之后才创建 AudioContext（浏览器也只允许这样），默认音量小；可静音，静音状态记在 localStorage。
 * ?mute=1 强制静音（测试用），这时根本不创建 AudioContext。
 */
(function (root) {
  'use strict';

  var FORCE_MUTE = /[?&]mute=1/.test(location.search);
  var KEY = 'maclings.muted';
  var ctx = null, master = null, noiseBuf = null;
  var muted = FORCE_MUTE;
  try { if (!FORCE_MUTE && localStorage.getItem(KEY) === '1') muted = true; } catch (e) { /* 隐私模式 */ }
  var VOLUME = 0.32;
  var last = {};

  // 只在用户手势里调用；AudioContext 在这时才从 window 上取
  function unlock() {
    if (muted || FORCE_MUTE) return;
    if (ctx) { if (ctx.state === 'suspended') ctx.resume(); return; }
    var AC = root.AudioContext || root.webkitAudioContext;
    if (!AC) return;
    try {
      ctx = new AC();
      master = ctx.createGain();
      master.gain.value = VOLUME;
      master.connect(ctx.destination);
    } catch (e) { ctx = null; }
  }

  function setMuted(m) {
    if (FORCE_MUTE) m = true;
    muted = m;
    if (!FORCE_MUTE) { try { localStorage.setItem(KEY, m ? '1' : '0'); } catch (e) { /* 无所谓 */ } }
    if (m) stopMusic(false); // 挂起时排好的音会在恢复后接着响：先停掉，画面层发现派对还在会重新开
    if (ctx) {
      if (m) ctx.suspend(); else ctx.resume();
    }
    if (!m) unlock();
  }

  // 只在真正运行时发声：挂起时排队的声音会在恢复瞬间一起响
  function ok() { return ctx && !muted && ctx.state === 'running'; }

  // 页面隐藏时停掉音频线程
  function pause(hidden) {
    if (!ctx) return;
    if (hidden) { stopMusic(false); ctx.suspend(); } else if (!muted) ctx.resume();
  }

  function tone(f0, f1, dur, type, vol, delay) {
    if (!ok()) return;
    var t0 = ctx.currentTime + (delay || 0);
    var o = ctx.createOscillator();
    var g = ctx.createGain();
    o.type = type || 'square';
    o.frequency.setValueAtTime(f0, t0);
    o.frequency.exponentialRampToValueAtTime(Math.max(20, f1), t0 + dur);
    g.gain.setValueAtTime(0.0001, t0);
    g.gain.exponentialRampToValueAtTime(vol || 0.1, t0 + 0.008);
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
    o.connect(g); g.connect(master);
    o.start(t0); o.stop(t0 + dur + 0.03);
  }

  function noise(dur, f0, f1, q, vol, delay) {
    if (!ok()) return;
    if (!noiseBuf) {
      noiseBuf = ctx.createBuffer(1, ctx.sampleRate * 0.6, ctx.sampleRate);
      var d = noiseBuf.getChannelData(0);
      for (var i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    }
    var t0 = ctx.currentTime + (delay || 0);
    var s = ctx.createBufferSource();
    s.buffer = noiseBuf;
    s.loop = true;
    var f = ctx.createBiquadFilter();
    f.type = 'bandpass';
    f.Q.value = q || 1.2;
    f.frequency.setValueAtTime(f0, t0);
    f.frequency.exponentialRampToValueAtTime(Math.max(40, f1), t0 + dur);
    var g = ctx.createGain();
    g.gain.setValueAtTime(vol || 0.15, t0);
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
    s.connect(f); f.connect(g); g.connect(master);
    s.start(t0); s.stop(t0 + dur + 0.03);
  }

  // 摇篮曲（音乐盒）
  var LULLABY = [[659, 0], [587, 0.35], [523, 0.7], [587, 1.05], [659, 1.4], [659, 1.6], [659, 1.8],
    [587, 2.4], [587, 2.6], [587, 2.8], [659, 3.4], [784, 3.6], [784, 3.8], [659, 4.6], [587, 4.95], [523, 5.3], [523, 5.8]];

  function sfx(name) {
    if (!ok()) return;
    var now = performance.now();
    if (last[name] && now - last[name] < 70) return;
    last[name] = now;
    switch (name) {
      case 'grab': tone(520, 900, 0.08, 'triangle', 0.12); break;
      case 'bonk': tone(320, 70, 0.18, 'square', 0.1); break;
      case 'thud': tone(140, 45, 0.22, 'sine', 0.35); noise(0.12, 400, 100, 1, 0.2); break;
      case 'kick': tone(180, 700, 0.09, 'square', 0.08); tone(700, 300, 0.12, 'triangle', 0.08, 0.08); break;
      case 'plop': tone(600, 180, 0.22, 'sine', 0.25); break;
      case 'stomp': tone(110, 60, 0.12, 'square', 0.1); break;
      case 'spawn': tone(700, 1300, 0.14, 'triangle', 0.1); break;
      case 'ledge': tone(900, 1200, 0.06, 'sine', 0.12); break;
      case 'chute': noise(0.25, 2000, 600, 0.8, 0.12); tone(300, 500, 0.15, 'triangle', 0.08, 0.1); break;
      case 'yeet': noise(0.5, 3000, 300, 2, 0.2); tone(900, 200, 0.45, 'sine', 0.08); break;
      case 'trash': noise(0.18, 900, 500, 3, 0.3); tone(220, 160, 0.25, 'square', 0.06, 0.05); break;
      case 'boing': tone(180, 620, 0.25, 'sine', 0.22); tone(620, 300, 0.2, 'sine', 0.12, 0.2); break;
      case 'bubble': [500, 650, 800, 1000].forEach(function (f, i) { tone(f, f * 1.1, 0.08, 'sine', 0.1, i * 0.09); }); break;
      case 'pop': noise(0.06, 3500, 2000, 1, 0.3); tone(1400, 400, 0.06, 'sine', 0.15); break;
      case 'fight':
        for (var k = 0; k < 9; k++) {
          noise(0.12, 300 + Math.random() * 1200, 200, 1.5, 0.18, k * 0.22);
          if (k % 2) tone(200 + Math.random() * 500, 80, 0.1, 'square', 0.06, k * 0.22 + 0.05);
        }
        break;
      case 'shake': tone(300, 500, 0.06, 'triangle', 0.08); tone(500, 300, 0.06, 'triangle', 0.08, 0.07); break;
      case 'pat': tone(1200, 1500, 0.08, 'sine', 0.08); tone(1600, 1900, 0.1, 'sine', 0.06, 0.08); break;
      case 'click': tone(1800, 1200, 0.025, 'square', 0.03); break;
      case 'clear': [523, 659, 784, 1046].forEach(function (f, i) { tone(f, f, 0.16, 'triangle', 0.14, i * 0.1); }); break;
      case 'panic': tone(400, 40, 1.2, 'sawtooth', 0.1); break;
      case 'party': [523, 659, 784, 659, 523, 784, 1046].forEach(function (f, i) { tone(f, f, 0.12, 'square', 0.05, i * 0.11); }); break;
      case 'lullaby': LULLABY.forEach(function (n) { tone(n[0] * 2, n[0] * 2, 0.9, 'sine', 0.06, 0.6 + n[1]); tone(n[0], n[0], 0.5, 'triangle', 0.03, 0.6 + n[1]); }); break;
      case 'snore': noise(0.9, 300, 140, 2, 0.05); break;
      case 'stir': noise(0.3, 1400, 500, 0.9, 0.07); noise(0.25, 900, 400, 0.9, 0.05, 0.22); break; // 被窝里翻身的沙沙声
      case 'error': tone(220, 200, 0.12, 'square', 0.06); tone(180, 160, 0.16, 'square', 0.06, 0.13); break;
      // 创造亚当：一声"啊——"的和弦，再加一下电火花
      case 'creation':
        [262, 330, 392, 523].forEach(function (f, i) { tone(f, f, 2.4, 'sine', 0.06, i * 0.05); tone(f * 2, f * 2, 1.8, 'triangle', 0.02, 0.1 + i * 0.05); });
        noise(0.25, 5000, 2500, 3, 0.12, 0.2);
        break;
    }
  }

  /*
   * 派对音乐：过载电吉他强力和弦 riff + 简单鼓点，148 BPM，两小节一圈循环。
   * 全部走一条单独的音乐总线（压缩器收一收，音量比音效还小一点），停的时候总线淡出。
   * 合成写成 (ac, 输出节点, 起始时间) 的形式：真实播放和 OfflineAudioContext 离线渲染（测试用）共用一套。
   */
  var BPM = 148, EIGHTH = 60 / BPM / 2, BAR8 = 16; // 两小节 = 16 个八分音符
  // 每个八分音符：[根音 MIDI 号（null 休止）, 'm' 闷音短切 / 'o' 放开长音]
  var RIFF = [
    [40, 'm'], [40, 'm'], [43, 'o'], [40, 'm'], [45, 'o'], [40, 'm'], [47, 'o'], [45, 'm'],
    [40, 'm'], [40, 'm'], [43, 'o'], [40, 'm'], [38, 'o'], null, [36, 'o'], [38, 'o']
  ];
  // 鼓：k 底鼓 / s 军鼓 / h 踩镲（每个八分音符一格）
  var DRUM = ['kh', 'h', 'sh', 'h', 'kh', 'kh', 'sh', 'h', 'kh', 'h', 'sh', 'h', 'kh', 'kh', 'sh', 'sh'];

  function midiHz(m) { return 440 * Math.pow(2, (m - 69) / 12); }

  function distCurve(k) {
    var n = 1024, c = new Float32Array(n);
    for (var i = 0; i < n; i++) { var x = i / (n - 1) * 2 - 1; c[i] = (1 + k) * x / (1 + k * Math.abs(x)); }
    return c;
  }

  // 一条吉他音箱链：输入 → 过载 → 削掉刺耳的高频和浑的低频 → 输出
  function amp(ac, out) {
    var pre = ac.createGain(); pre.gain.value = 0.9;
    var hp = ac.createBiquadFilter(); hp.type = 'highpass'; hp.frequency.value = 90;
    var sh = ac.createWaveShaper(); sh.curve = distCurve(28); sh.oversample = '2x';
    var mid = ac.createBiquadFilter(); mid.type = 'peaking'; mid.frequency.value = 900; mid.Q.value = 0.8; mid.gain.value = 3;
    var lp = ac.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 3200; lp.Q.value = 0.7;
    var post = ac.createGain(); post.gain.value = 0.16;
    pre.connect(hp); hp.connect(sh); sh.connect(mid); mid.connect(lp); lp.connect(post); post.connect(out);
    return pre;
  }

  function noiseBufFor(ac) {
    if (ac === ctx && noiseBuf) return noiseBuf;
    var b = ac.createBuffer(1, Math.floor(ac.sampleRate * 0.5), ac.sampleRate);
    var d = b.getChannelData(0);
    for (var i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    if (ac === ctx) noiseBuf = b;
    return b;
  }

  // 排一个八分音符（第 i 格）的吉他和鼓
  function playStep(ac, gtr, drums, i, t) {
    var note = RIFF[i % BAR8];
    if (note) {
      var f = midiHz(note[0]);
      var len = note[1] === 'm' ? EIGHTH * 0.55 : EIGHTH * 1.6;
      var env = ac.createGain();
      env.gain.setValueAtTime(0.0001, t);
      env.gain.exponentialRampToValueAtTime(note[1] === 'm' ? 0.5 : 0.42, t + 0.006);
      env.gain.exponentialRampToValueAtTime(0.0001, t + len);
      env.connect(gtr);
      // 强力和弦：根音 + 五度 + 八度，每根弦微微走音才有厚度
      [[0, -6], [7, 5], [12, 3], [0, 7]].forEach(function (iv) {
        var o = ac.createOscillator();
        o.type = 'sawtooth';
        o.frequency.value = f * Math.pow(2, iv[0] / 12);
        o.detune.value = iv[1];
        o.connect(env);
        o.start(t); o.stop(t + len + 0.02);
      });
    }
    var dr = DRUM[i % BAR8];
    var nb = noiseBufFor(ac);
    if (dr.indexOf('k') >= 0) {
      var ko = ac.createOscillator(), kg = ac.createGain();
      ko.type = 'sine';
      ko.frequency.setValueAtTime(140, t); ko.frequency.exponentialRampToValueAtTime(44, t + 0.14);
      kg.gain.setValueAtTime(0.9, t); kg.gain.exponentialRampToValueAtTime(0.0001, t + 0.22);
      ko.connect(kg); kg.connect(drums); ko.start(t); ko.stop(t + 0.24);
    }
    if (dr.indexOf('s') >= 0) {
      var ss = ac.createBufferSource(); ss.buffer = nb;
      var sf = ac.createBiquadFilter(); sf.type = 'bandpass'; sf.frequency.value = 1900; sf.Q.value = 0.7;
      var sg = ac.createGain(); sg.gain.setValueAtTime(0.5, t); sg.gain.exponentialRampToValueAtTime(0.0001, t + 0.16);
      ss.connect(sf); sf.connect(sg); sg.connect(drums); ss.start(t); ss.stop(t + 0.18);
      var so = ac.createOscillator(), sog = ac.createGain();
      so.type = 'triangle'; so.frequency.setValueAtTime(220, t); so.frequency.exponentialRampToValueAtTime(150, t + 0.08);
      sog.gain.setValueAtTime(0.25, t); sog.gain.exponentialRampToValueAtTime(0.0001, t + 0.09);
      so.connect(sog); sog.connect(drums); so.start(t); so.stop(t + 0.1);
    }
    if (dr.indexOf('h') >= 0) {
      var hs = ac.createBufferSource(); hs.buffer = nb;
      var hf = ac.createBiquadFilter(); hf.type = 'highpass'; hf.frequency.value = 7000;
      var hg = ac.createGain(); hg.gain.setValueAtTime(i % 2 ? 0.08 : 0.14, t); hg.gain.exponentialRampToValueAtTime(0.0001, t + 0.04);
      hs.connect(hf); hf.connect(hg); hg.connect(drums); hs.start(t); hs.stop(t + 0.05);
    }
  }

  // 一套音乐总线：吉他音箱 + 鼓 → 压缩 → 总音量（返回 { bus, gtr, drums }）
  function musicBus(ac, dest, vol) {
    var bus = ac.createGain(); bus.gain.value = vol;
    var comp = ac.createDynamicsCompressor();
    comp.threshold.value = -16; comp.knee.value = 10; comp.ratio.value = 5; comp.attack.value = 0.004; comp.release.value = 0.12;
    comp.connect(bus); bus.connect(dest);
    var drums = ac.createGain(); drums.gain.value = 0.42; drums.connect(comp);
    return { bus: bus, gtr: amp(ac, comp), drums: drums };
  }

  // 离线渲染 dur 秒（测试用：不出声，检查不报错、不削波）
  function renderRiff(ac, dest, t0, dur) {
    var m = musicBus(ac, dest, 0.6);
    for (var i = 0; t0 + i * EIGHTH < t0 + dur; i++) playStep(ac, m.gtr, m.drums, i, t0 + i * EIGHTH);
    return m;
  }

  // 实时播放：边播边排（提前 0.25 秒），循环到 stopMusic
  var music = null;
  function startMusic() {
    if (!ok()) return false;
    if (music) return true;
    var m = musicBus(ctx, master, 0.0001);
    m.bus.gain.setTargetAtTime(0.62, ctx.currentTime, 0.15);
    m.i = 0;
    m.next = ctx.currentTime + 0.05;
    m.timer = setInterval(function () {
      if (!ctx || ctx.state !== 'running' || music !== m) return;
      if (m.next < ctx.currentTime) m.next = ctx.currentTime + 0.03; // 挂起过：别把落下的音一口气补出来
      while (m.next < ctx.currentTime + 0.25) {
        playStep(ctx, m.gtr, m.drums, m.i, m.next);
        m.i++;
        m.next += EIGHTH;
      }
    }, 50);
    music = m;
    return true;
  }

  // 停：fade=true 时淡出约 1 秒，否则立刻停
  function stopMusic(fade) {
    var m = music;
    if (!m) return;
    music = null;
    clearInterval(m.timer);
    if (ctx && fade && ctx.state === 'running') {
      m.bus.gain.cancelScheduledValues(ctx.currentTime);
      m.bus.gain.setValueAtTime(m.bus.gain.value, ctx.currentTime);
      m.bus.gain.setTargetAtTime(0.0001, ctx.currentTime, 0.3);
      setTimeout(function () { try { m.bus.disconnect(); } catch (e) { /* 已断开 */ } }, 1800);
    } else {
      try { m.bus.disconnect(); } catch (e) { /* 已断开 */ }
    }
  }

  // 宠物说话：摩尔斯就"滴滴答"，二进制就两种音高的"哔"
  function speak(code, dialect, pitch) {
    if (!ok()) return;
    var t = 0;
    var base = pitch || 1;
    if (dialect === 'morse') {
      for (var i = 0; i < code.length && t < 1.2; i++) {
        var c = code[i];
        if (c === '.') { tone(760 * base, 760 * base, 0.06, 'sine', 0.07, t); t += 0.1; }
        else if (c === '-') { tone(760 * base, 760 * base, 0.17, 'sine', 0.07, t); t += 0.21; }
        else t += 0.08;
      }
    } else {
      for (var j = 0; j < code.length && t < 1.0; j++) {
        var b = code[j];
        if (b === '0' || b === '1') { tone((b === '1' ? 1100 : 700) * base, (b === '1' ? 1100 : 700) * base, 0.03, 'square', 0.03, t); t += 0.045; }
        else if (/[0-9a-f]/.test(b)) { tone((500 + parseInt(b, 16) * 60) * base, 600, 0.04, 'square', 0.03, t); t += 0.06; }
        else t += 0.05;
      }
    }
  }

  root.MacAudio = {
    unlock: unlock, sfx: sfx, speak: speak, pause: pause,
    // 派对音乐：music(true) 开始（静音、没解锁时什么也不做，返回 false），music(false) 淡出
    music: function (on) { if (on) return startMusic(); stopMusic(true); return false; },
    musicOn: function () { return !!music; },
    renderRiff: renderRiff,
    setMuted: setMuted,
    isMuted: function () { return muted; },
    forced: FORCE_MUTE
  };
})(window);
