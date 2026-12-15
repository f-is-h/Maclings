// 宠物语：移植自 App 里的 Sources/Maclings/Social/Language.swift。
// 气泡里的文字是真的按 App 的协议编出来的（4 字节：意思 ^ 掩码 + 变体 + CRC-8），
// 所以网站上偷听到的每一句，理论上 App 的翻译器也能读懂。
// 这个文件不碰 DOM，浏览器里挂到 window.PetLang，node 里可以 require 来自测。
(function (root) {
  'use strict';

  // 顺序必须和 Swift 的 rawValue 一致
  const ACTS = ['greet', 'askMood', 'answerMood', 'invite', 'accept', 'decline', 'compliment',
    'complain', 'insult', 'apologize', 'forgive', 'refuse', 'threaten', 'taunt', 'laugh',
    'cheer', 'comfort', 'boast', 'goodnight', 'sleepTalk', 'thank'];
  const TOPICS = ['none', 'play', 'food', 'water', 'bath', 'sleep', 'cursor', 'owner', 'window',
    'fight', 'hideAndSeek', 'piggyback', 'stack', 'imitate', 'weather', 'bubble'];
  const SCRIPTS = ['binary', 'morse', 'base64'];

  // ---------- 意思 ↔ 字节 ----------
  function masks(v) {
    return [((v * 0xA7) & 0xFF) ^ 0x3C, ((v * 0x5D) + 0x91) & 0xFF];
  }
  function crc8(bytes) {
    let crc = 0xB7;
    for (const b of bytes) {
      crc ^= b;
      for (let i = 0; i < 8; i++) crc = (crc & 0x80) ? (((crc << 1) & 0xFF) ^ 0x07) : ((crc << 1) & 0xFF);
    }
    return crc;
  }
  function encode(u) {
    const mood = Math.min(3, Math.max(-3, u.mood | 0));
    const intensity = Math.min(3, Math.max(0, u.intensity | 0));
    const act = ACTS.indexOf(u.act), topic = TOPICS.indexOf(u.topic || 'none');
    const p0 = ((act << 2) | intensity) & 0xFF;
    const p1 = ((topic << 3) | (mood + 3)) & 0xFF;
    const v = (u.variant | 0) & 0xFF;
    const [m0, m1] = masks(v);
    const b0 = p0 ^ m0, b1 = p1 ^ m1;
    return [b0, b1, v, crc8([b0, b1, v])];
  }
  function decode(bytes) {
    if (!bytes || bytes.length !== 4) return null;
    const v = bytes[2];
    if (crc8([bytes[0], bytes[1], v]) !== bytes[3]) return null;
    const [m0, m1] = masks(v);
    const p0 = bytes[0] ^ m0, p1 = bytes[1] ^ m1;
    const act = ACTS[p0 >> 2], topic = TOPICS[p1 >> 3];
    const moodBits = p1 & 7;
    if (!act || !topic || moodBits > 6) return null;
    return { act, topic, mood: moodBits - 3, intensity: p0 & 3, variant: v };
  }

  // ---------- 字节 ↔ 文字 ----------
  const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const MORSE32 = ['·−', '−···', '−·−·', '−··', '·', '··−·', '−−·', '····',
    '··', '·−−−', '−·−', '·−··', '−−', '−·', '−−−', '·−−·',
    '−−·−', '·−·', '···', '−', '··−', '···−', '·−−', '−··−',
    '−·−−', '−−··',
    '··−−−', '···−−', '····−', '·····', '−····', '−−···'];
  const MORSE_INDEX = {};
  MORSE32.forEach((c, i) => { MORSE_INDEX[c] = i; });

  function base32(bytes) {
    const out = []; let buffer = 0, bits = 0;
    for (const b of bytes) {
      buffer = ((buffer << 8) | b) & 0xFFFFFF; bits += 8;
      while (bits >= 5) { out.push((buffer >> (bits - 5)) & 31); bits -= 5; }
    }
    if (bits > 0) out.push((buffer << (5 - bits)) & 31);
    return out;
  }
  function unbase32(letters) {
    if (!letters.length) return null;
    const totalBits = letters.length * 5, byteCount = Math.floor(totalBits / 8);
    if (byteCount === 0 || totalBits - byteCount * 8 >= 5) return null;
    const out = []; let buffer = 0, bits = 0;
    for (const l of letters) {
      buffer = ((buffer << 5) | l) & 0xFFFF; bits += 5;
      if (bits >= 8) { out.push((buffer >> (bits - 8)) & 0xFF); bits -= 8; }
    }
    if (buffer & ((1 << bits) - 1)) return null;
    return out;
  }
  function b64encode(bytes) {
    let s = '';
    for (let i = 0; i < bytes.length; i += 3) {
      const n = (bytes[i] << 16) | ((bytes[i + 1] || 0) << 8) | (bytes[i + 2] || 0);
      s += B64[(n >> 18) & 63] + B64[(n >> 12) & 63];
      s += i + 1 < bytes.length ? B64[(n >> 6) & 63] : '=';
      s += i + 2 < bytes.length ? B64[n & 63] : '=';
    }
    return s;
  }
  function b64decode(text) {
    const s = text.replace(/\s+/g, '').replace(/=+$/, '');
    if (!s.length) return null;
    const out = []; let buffer = 0, bits = 0;
    for (const ch of s) {
      const i = B64.indexOf(ch); if (i < 0) return null;
      buffer = ((buffer << 6) | i) & 0xFFFFFF; bits += 6;
      if (bits >= 8) { out.push((buffer >> (bits - 8)) & 0xFF); bits -= 8; }
    }
    return out;
  }

  function write(bytes, script) {
    if (script === 'binary') return bytes.map(b => b.toString(2).padStart(8, '0')).join(' ');
    if (script === 'base64') return b64encode(bytes);
    // 摩斯：先 base32，再逐字母转摩斯，每 4 个字母一个"词"，词之间 " / "
    const letters = base32(bytes), words = [];
    for (let i = 0; i < letters.length; i += 4) words.push(letters.slice(i, i + 4).map(l => MORSE32[l]).join(' '));
    return words.join(' / ');
  }
  function read(text, script) {
    if (script === 'binary') {
      const bits = text.replace(/\s+/g, '');
      if (!bits.length || bits.length % 8 || /[^01]/.test(bits)) return null;
      const out = [];
      for (let i = 0; i < bits.length; i += 8) out.push(parseInt(bits.slice(i, i + 8), 2));
      return out;
    }
    if (script === 'base64') return b64decode(text);
    const letters = [];
    for (const token of text.split(/[\s/]+/)) {
      if (!token) continue;
      let code = '';
      for (const ch of token) {
        if ('·.•∙⋅'.includes(ch)) code += '·';
        else if ('−-–—_‒'.includes(ch)) code += '−';
        else return null;
      }
      if (!(code in MORSE_INDEX)) return null;
      letters.push(MORSE_INDEX[code]);
    }
    return unbase32(letters);
  }
  function speak(u, script) { return write(encode(u), script); }
  function hear(text, script) { const b = read(text, script); return b ? decode(b) : null; }

  // ---------- 玩家要猜的 6 类意思 ----------
  const CATEGORIES = [
    { key: 'hello', label: 'HELLO', hint: 'hi / how are you', acts: ['greet', 'askMood', 'answerMood'] },
    { key: 'invite', label: "LET'S…", hint: 'an invitation', acts: ['invite'] },
    { key: 'yay', label: 'YAY!', hint: 'yes / haha / brag', acts: ['accept', 'cheer', 'laugh', 'compliment', 'boast'] },
    { key: 'grr', label: 'GRRR', hint: 'no / rude / mad', acts: ['decline', 'complain', 'insult', 'refuse', 'threaten', 'taunt'] },
    { key: 'aww', label: 'AWW', hint: 'sorry / thanks / there there', acts: ['apologize', 'forgive', 'comfort', 'thank'] },
    { key: 'zzz', label: 'ZZZ', hint: 'sleepy talk', acts: ['goodnight', 'sleepTalk'] },
  ];
  function categoryOf(act) {
    for (let i = 0; i < CATEGORIES.length; i++) if (CATEGORIES[i].acts.includes(act)) return i;
    return 0;
  }

  // ---------- 英文小短语表（网站用；App 里是中文版） ----------
  const NOUN = { none: 'stuff', play: 'playtime', food: 'snacks', water: 'water', bath: 'bath time',
    sleep: 'naps', cursor: 'the cursor', owner: 'the human', window: 'my window', fight: 'that fight',
    hideAndSeek: 'hide-and-seek', piggyback: 'piggyback rides', stack: 'the tower', imitate: 'copycat',
    weather: 'the weather', bubble: 'snot bubbles' };
  const VERB = { none: 'hang out', play: 'play', food: 'go eat', water: 'get a drink', bath: 'take a bath',
    sleep: 'nap together', cursor: 'chase the cursor', owner: 'go bug the human', window: 'climb a window',
    fight: 'play-fight', hideAndSeek: 'play hide-and-seek', piggyback: 'do piggyback', stack: 'build a pet tower',
    imitate: 'play copycat', weather: 'look outside', bubble: 'blow snot bubbles' };
  const PHRASES = {
    greet: ['hi {L}!', 'oh hey {L}', '{L}! there you are', 'psst. hello.'],
    askMood: ['you okay, {L}?', "how's your day, {L}?", 'you good?'],
    answerMoodGood: ['i feel AMAZING', 'pretty good, thx', 'best night ever'],
    answerMoodMeh: ['meh. fine.', "i'm okay i guess", 'eh. normal.'],
    answerMoodBad: ['not great...', 'bad pixel day', 'leave me alone'],
    invite: ['wanna {V}?', "{L}, let's {V}!", 'come {V} with me', '{V}?? pleeease'],
    accept: ['yes!!', 'ok ok ok', 'deal.', "yesss let's go"],
    decline: ['nah.', 'not now, {L}', 'no thank you', 'hmm... no'],
    compliment: ['you look nice today', "you're the best, {L}", 'cool pixels, {L}'],
    complain: ['ugh, {N} again?', "i'm so done with {N}", 'who ruined {N}?!'],
    insult: ['{L}, you null pointer', 'you smell like the trash icon', 'bad {L}. BAD.'],
    apologize: ['sorry {L}...', "i didn't mean it", 'my bad. truly.'],
    forgive: ['okay. forgiven.', 'fine. hug?', "it's ok, {L}"],
    refuse: ['NO. not forgiven.', 'hmph.', 'still mad.'],
    threaten: ['say that again. i dare you', "i'll sit on your keyboard", "you're going in the trash"],
    taunt: ['slowpoke!', "bet you can't catch me", '{L} is a sleepy potato'],
    laugh: ['hahaha', 'hehehe', 'lol {L}'],
    cheer: ['yaaay!', 'woohoo!', 'best. night. ever.'],
    comfort: ['there there, {L}', "hey. it's okay.", "i'm here, buddy"],
    boast: ['i climbed the tallest window', "i'm faster than the cursor", 'look at me. LOOK.'],
    goodnight: ['night night, {L}', 'sleepy time...', 'see you at dawn'],
    sleepTalk: ['mmm... {N}...', 'zzz... five more minutes', 'no... my {N}...'],
    thank: ['thanks, {L}!', "you're sweet", 'ty ty'],
  };
  function translate(u, speaker, listener) {
    let key = u.act;
    if (key === 'answerMood') key = u.mood >= 1 ? 'answerMoodGood' : (u.mood <= -1 ? 'answerMoodBad' : 'answerMoodMeh');
    const list = PHRASES[key] || ['...'];
    let s = list[(u.variant | 0) % list.length];
    s = s.replace(/\{L\}/g, listener || 'moon').replace(/\{N\}/g, NOUN[u.topic] || 'stuff').replace(/\{V\}/g, VERB[u.topic] || 'hang out');
    if (u.intensity >= 3) s = s.toUpperCase() + '!';
    return s;
  }

  // ---------- 摩斯（给玩家回话用的普通字母表，A–Z） ----------
  const PLAIN_MORSE = { '·−': 'A', '−···': 'B', '−·−·': 'C', '−··': 'D', '·': 'E', '··−·': 'F', '−−·': 'G', '····': 'H',
    '··': 'I', '·−−−': 'J', '−·−': 'K', '·−··': 'L', '−−': 'M', '−·': 'N', '−−−': 'O', '·−−·': 'P', '−−·−': 'Q',
    '·−·': 'R', '···': 'S', '−': 'T', '··−': 'U', '···−': 'V', '·−−': 'W', '−··−': 'X', '−·−−': 'Y', '−−··': 'Z' };

  const api = { ACTS, TOPICS, SCRIPTS, CATEGORIES, encode, decode, write, read, speak, hear,
    translate, categoryOf, PLAIN_MORSE, MORSE32 };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.PetLang = api;
})(typeof window !== 'undefined' ? window : this);
