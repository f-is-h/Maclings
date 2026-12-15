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
    if (hidden) ctx.suspend(); else if (!muted) ctx.resume();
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
      case 'error': tone(220, 200, 0.12, 'square', 0.06); tone(180, 160, 0.16, 'square', 0.06, 0.13); break;
      // 创造亚当：一声"啊——"的和弦，再加一下电火花
      case 'creation':
        [262, 330, 392, 523].forEach(function (f, i) { tone(f, f, 2.4, 'sine', 0.06, i * 0.05); tone(f * 2, f * 2, 1.8, 'triangle', 0.02, 0.1 + i * 0.05); });
        noise(0.25, 5000, 2500, 3, 0.12, 0.2);
        break;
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
    setMuted: setMuted,
    isMuted: function () { return muted; },
    forced: FORCE_MUTE
  };
})(window);
