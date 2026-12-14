// The audio engine, ported from the app's ScratchEngine.swift: two decks, each with a touchable record, slip,
// backspin, reverse, loops, cues, filter and three-band EQ with kills; then faders, crossfader, echo and a soft clip.
//
// Where the app plays from a live buffer, this plays a playlist that goes round for ever. Positions are frames along
// that endless tape; `live` is where the pretend player has got to, a minute ahead of what you hear.
const clamp = (x, a, b) => x < a ? a : x > b ? b : x;

class Filter {
  constructor() { this.b0 = 1; this.b1 = this.b2 = this.a1 = this.a2 = 0; this.l1 = this.l2 = this.r1 = this.r2 = 0; this.flat = true; this.last = NaN; }
  set(b0, b1, b2, a0, a1, a2) { this.b0 = b0 / a0; this.b1 = b1 / a0; this.b2 = b2 / a0; this.a1 = a1 / a0; this.a2 = a2 / a0; this.flat = false; }
  reset() { this.l1 = this.l2 = this.r1 = this.r2 = 0; }
  left(x) { const y = this.b0 * x + this.l1; this.l1 = this.b1 * x - this.a1 * y + this.l2; this.l2 = this.b2 * x - this.a2 * y; return y; }
  right(x) { const y = this.b0 * x + this.r1; this.r1 = this.b1 * x - this.a1 * y + this.r2; this.r2 = this.b2 * x - this.a2 * y; return y; }
  flatten() { this.b0 = 1; this.b1 = this.b2 = this.a1 = this.a2 = 0; this.reset(); this.flat = true; }
  // One-knob DJ filter: low-pass to the left, high-pass to the right
  sweep(x) {
    if (x === this.last) return;
    this.last = x;
    const ax = Math.abs(x);
    if (ax < .02) return this.flatten();
    const low = x < 0, fc = Math.min(low ? 20000 * (.01 ** ax) : 20 * (250 ** ax), .45 * sampleRate);
    const w = 2 * Math.PI * fc / sampleRate, c = Math.cos(w), al = Math.sin(w) / 1.8;
    if (low) this.set((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + al, -2 * c, 1 - al);
    else this.set((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + al, -2 * c, 1 - al);
  }
  band(kind, f, db) {
    const a = 10 ** (db / 40), w = 2 * Math.PI * f / sampleRate, c = Math.cos(w), s = Math.sin(w);
    if (kind === 1) { const al = s / 1.4; return this.set(1 + al * a, -2 * c, 1 - al * a, 1 + al / a, -2 * c, 1 - al / a); }
    const k = Math.sqrt(a) * s * Math.SQRT2, p = a + 1, m = a - 1;
    if (kind === 0) this.set(a * (p - m * c + k), 2 * a * (m - p * c), a * (p - m * c - k), p + m * c + k, -2 * (m + p * c), p + m * c - k);
    else this.set(a * (p + m * c + k), -2 * a * (m + p * c), a * (p + m * c - k), p - m * c + k, 2 * (m - p * c), p - m * c - k);
  }
}
const BANDS = [250, 1000, 4000];
class EQ {   // One band: the knob's filter, and a kill beside it that is blended in
  constructor(i) { this.i = i; this.eq = new Filter(); this.cut = new Filter(); this.cut.band(i, BANDS[i], -60); this.amount = 0; }
  knob(x) {
    if (x === this.eq.last) return;
    this.eq.last = x;
    if (Math.abs(x) < .01) this.eq.flatten(); else this.eq.band(this.i, BANDS[this.i], x >= 0 ? 6 * x : -40 * (-x) ** 1.6);
  }
}

class Deck {
  constructor(tape) {
    this.tape = tape;
    Object.assign(this, { touching: false, accum: 0, motorOn: false, halted: false, gain: 1, filter: 0, eq: [0, 0, 0], kill: [0, 0, 0], slip: false, reverse: false, cut: false, pitch: 0, bend: 0,
      pos: 0, vel: 0, following: false, spinning: false, slipping: false, slipPos: 0, stopAt: Infinity, loopOn: false, loopStart: 0, loopLen: 0, wasLoop: false, handoff: false,
      cues: [-1, -1, -1, -1], ends: 0, handoffs: 0, peak: 0, gate: 0, wasTouch: false, anchorPos: 0, anchorAcc: 0, smooth: 0, wasRev: false, xfOld: 0, xfLeft: 0, xfGate: 0, outL: 0, outR: 0 });
    this.bq = new Filter();
    this.bands = [new EQ(0), new EQ(1), new EQ(2)];
  }
  get running() { return this.motorOn && !this.halted; }
  fadeFrom(pos) { this.xfOld = pos; this.xfLeft = 384; this.xfGate = this.gate; }
  jump(to) { this.fadeFrom(this.pos); this.pos = to; this.following = this.halted = this.spinning = this.slipping = this.wasTouch = false; if (this.vel < 0) this.vel = 0; }
  beginSlip() { if (this.slip && !this.slipping && this.running) { this.slipping = true; this.slipPos = this.pos; } }
  // Once a block, before its frames
  prepare(paused) {
    const t = this.touching, rev = this.reverse;
    if (this.loopOn !== this.wasLoop) { this.wasLoop = this.loopOn; if (this.loopOn) this.beginSlip(); }
    if (t && !this.wasTouch) { this.beginSlip(); this.following = false; this.anchorPos = this.smooth = this.pos; this.anchorAcc = this.accum; this.spinning = false; }
    this.wasTouch = t;
    if (rev && !this.wasRev) this.beginSlip();
    this.wasRev = rev;
    this.speed = Math.max(.5, 1 + this.pitch + this.bend);
    this.motor = this.running && !paused;
    this.paused = paused && this.running;
    if (!this.motor || rev || this.speed !== 1) this.following = false;
    this.bq.sweep(this.filter);
    for (let i = 0; i < 3; i++) this.bands[i].knob(this.eq[i]);
    this.peak = 0;
  }
  frame(K) {
    const held = this.touching, loop = this.loopOn && this.loopLen > 32;
    if (this.slipping) {
      if (held || this.spinning || this.reverse || loop) { if (!this.paused) this.slipPos += 1 + this.pitch; } else { this.slipping = false; this.fadeFrom(this.pos); this.pos = this.slipPos; this.vel = 1; }
    }
    if (held) {
      this.smooth += (this.anchorPos + this.accum - this.anchorAcc - this.smooth) * K.pos;
      const np = this.pos + (this.smooth - this.pos) * K.pos;
      this.vel = np - this.pos; this.pos = np;
    } else if (this.spinning) {
      this.vel *= K.spin;
      if (this.vel > -.02) { this.vel = 0; this.spinning = false; if (!this.slipping) { this.halted = true; this.motor = false; } }
      this.pos += this.vel;
    } else {
      if (this.motor) this.vel += this.reverse ? (-this.speed - this.vel) * K.rev : (this.speed - this.vel) * K.motor;
      else if (this.paused) { this.vel -= this.vel * K.motor; if (Math.abs(this.vel) < 1e-4) this.vel = 0; } else this.vel = this.vel > 0 ? Math.max(0, this.vel - K.brake) : Math.min(0, this.vel + K.brake);
      this.pos += this.vel;
      if (loop && this.vel > 0 && this.pos >= this.loopStart + this.loopLen) { this.fadeFrom(this.pos); this.pos = this.loopStart + (this.pos - this.loopStart) % this.loopLen; }
      if (this.motor && this.vel > 0 && this.pos >= this.stopAt) { this.pos = this.stopAt; this.vel = 0; this.halted = true; this.motor = false; this.ends++; }
    }
    if (this.pos < 0) { this.pos = 0; if (!held && this.vel < 0) this.vel = 0; }
    // Like a real cartridge, a record that isn't moving makes no sound
    const g = Math.min(1, Math.abs(this.vel) * 12);
    this.gate += (g - this.gate) * K.gain;
    let l = 0, r = 0;
    if (this.gate > 1e-6) { this.tape.read(this.pos); l = this.tape.l * this.gate; r = this.tape.r * this.gate; } else if (!g) this.gate = 0;
    if (this.xfLeft) {
      const a = this.xfLeft-- / 384;
      this.tape.read(this.xfOld++);
      l = l * (1 - a) + this.tape.l * a * this.xfGate; r = r * (1 - a) + this.tape.r * a * this.xfGate;
    }
    if (!this.bq.flat) { l = this.bq.left(l); r = this.bq.right(r); }
    for (let i = 0; i < 3; i++) {
      const b = this.bands[i], k = this.kill[i], il = l, ir = r;
      if (!b.eq.flat) { l = b.eq.left(l); r = b.eq.right(r); }
      if (b.amount || k) {
        if (!b.amount) b.cut.reset();
        b.amount = k > b.amount ? Math.min(k, b.amount + K.kill) : Math.max(k, b.amount - K.kill);
        l += (b.cut.left(il) - l) * b.amount; r += (b.cut.right(ir) - r) * b.amount;
      }
    }
    this.outL = l; this.outR = r;
    const p = Math.max(Math.abs(l), Math.abs(r)) * this.gain;
    if (p > this.peak) this.peak = p;
  }
}

// The endless playlist
class Tape {
  constructor() { this.songs = []; this.order = []; this.total = 0; this.l = this.r = 0; this.s = null; this.from = 0; this.to = -1; }
  arrange(songs) { this.songs = songs; this.total = songs.reduce((t, s) => t + s.len, 0); this.to = -1; this.from = 0; }
  seek(pos) {
    if (!this.total || pos < 0) { this.s = null; return; }
    let at = Math.floor(pos / this.total) * this.total;
    for (const s of this.songs) { if (pos < at + s.len) { this.s = s; this.from = at; this.to = at + s.len; return; } at += s.len; }
    this.s = null;
  }
  read(pos) {
    if (pos < this.from || pos >= this.to) this.seek(pos);
    const s = this.s;
    if (!s || !s.L) { this.l = this.r = 0; return; }
    const x = pos - this.from, i = Math.floor(x), t = x - i, L = s.L, R = s.R;
    this.l = hermite(L[i - 1] || 0, L[i] || 0, L[i + 1] || 0, L[i + 2] || 0, t);
    this.r = hermite(R[i - 1] || 0, R[i] || 0, R[i + 1] || 0, R[i + 2] || 0, t);
  }
}
const hermite = (a, b, c, d, t) => (((.5 * (d - a) + 1.5 * (b - c)) * t + a - 2.5 * b + 2 * c - .5 * d) * t + .5 * (c - a)) * t + b;
const soft = x => { const a = Math.abs(x); if (a <= .8) return x; const y = .8 + .2 * Math.tanh((a - .8) / .2); return x < 0 ? -y : y; };

class Engine extends AudioWorkletProcessor {
  constructor() {
    super();
    const k = t => 1 - Math.exp(-1 / (t * sampleRate));
    this.K = { pos: k(.004), motor: k(.05), brake: 1 / (.7 * sampleRate), spin: Math.exp(-1 / (.116 * sampleRate)), rev: k(.007), gain: k(.003), cut: k(.001), kill: 1 / (.005 * sampleRate) };
    this.audio = {};
    this.decks = [new Deck(new Tape()), new Deck(new Tape())];
    this.mix = { cross: 0, hold: -1, curve: 0, echo: 0, fdbk: .45, time: .25 };
    this.live = 0; this.paused = true; this.g = [0, 0]; this.cutLeft = 0; this.wet = 0; this.peak = 0; this.tick = 0;
    this.cap = Math.ceil(2.2 * sampleRate); this.eL = new Float32Array(this.cap); this.eR = new Float32Array(this.cap); this.eW = 0;
    this.master = 1; this.next = null; this.later = [];
    this.port.onmessage = e => this.on(e.data);
  }
  on(m) {
    const [what, k, a, b] = m;
    if (this.next && !['song', 'load', 'pause', 'mix', 'seq'].includes(what)) return this.later.push(m);   // For the decks as they will be
    const d = this.decks[k];
    switch (what) {
      case 'song': this.audio[k] = { L: a, R: b }; for (const x of this.decks) for (const s of x.tape.songs) if (s.id === k) { s.L = a; s.R = b; } break;
      case 'load': this.next = k; break;                       // { songs, pos: [a, b], live }: after a short fade
      case 'seq': this.seq = k; break;                         // Echoed back, so the page can tell old news from new
      case 'pause': this.paused = k; break;
      case 'player': this.live = k; break;
      case 'mix': if (k.hold !== undefined && k.hold !== this.mix.hold) this.cutLeft = .02 * sampleRate; Object.assign(this.mix, k); break;
      case 'deck': Object.assign(d, a); break;                 // gain, filter, eq, kill, slip, reverse, pitch, bend, cut, stopAt, handoff, loop…
      case 'touch': d.touching = a; break;
      case 'move': d.accum += a; break;
      case 'motor': d.motorOn = a; d.halted = d.spinning = false; break;
      case 'spin': d.beginSlip(); d.following = false; d.vel = -20; d.spinning = true; d.halted = false; break;
      case 'live': d.fadeFrom(d.pos); d.pos = this.live; d.vel = 1; d.motorOn = true; d.halted = d.spinning = d.slipping = d.wasTouch = false; d.following = true; break;
      case 'seek': { const h = d.halted; d.jump(a); d.halted = h; break; }
      case 'nudge': d.jump(d.pos + a); break;              // By, not to: the page's idea of where it is runs a little late
      case 'cue': if (d.cues[a] < 0) d.cues[a] = d.pos; else d.jump(d.cues[a]); break;
      case 'setcue': d.cues[a] = b; break;
    }
  }
  process(_, [out]) {
    const L = out[0], R = out[1] || L, n = L.length, [A, B] = this.decks, K = this.K, m = this.mix;
    if (this.next && this.master <= 0) {
      const { songs, pos, live } = this.next;
      this.next = null; this.live = live;
      this.decks.forEach((d, i) => {
        d.tape.arrange(songs.map(s => ({ ...s, ...this.audio[s.id] })));
        Object.assign(d, { pos: pos[i], vel: 0, motorOn: i === 0, halted: false, following: false, spinning: false, slipping: false, loopOn: false, wasLoop: false, wasTouch: false, xfLeft: 0, gate: 0, stopAt: Infinity, handoff: false, cues: [-1, -1, -1, -1] });
      });
      this.eL.fill(0); this.eR.fill(0);
      for (const m of this.later.splice(0)) this.on(m);
    }
    A.prepare(this.paused); B.prepare(this.paused);
    const x = clamp(m.hold >= 0 ? m.hold : m.cross, 0, 1), k = this.cutLeft > 0 ? K.cut : K.gain;
    this.cutLeft = Math.max(0, this.cutLeft - n);
    const tA = A.cut ? 0 : A.gain * (m.curve ? Math.min(1, (1 - x) / .1) : Math.cos(x * Math.PI / 2));
    const tB = B.cut ? 0 : B.gain * (m.curve ? Math.min(1, x / .1) : Math.sin(x * Math.PI / 2));
    const delay = clamp(Math.round(m.time * sampleRate), 1, this.cap - 1), step = 1 / (.03 * sampleRate);
    for (let i = 0; i < n; i++) {
      const ea = A.ends, eb = B.ends;
      A.frame(K);
      if (A.ends !== ea && B.handoff && !B.running) this.take(B);   // B comes in on this very frame
      B.frame(K);
      if (B.ends !== eb && A.handoff && !A.running) this.take(A);
      this.g[0] += (tA - this.g[0]) * k; this.g[1] += (tB - this.g[1]) * k; this.wet += (m.echo - this.wet) * K.gain;
      let l = A.outL * this.g[0] + B.outL * this.g[1], r = A.outR * this.g[0] + B.outR * this.g[1];
      let rd = this.eW - delay;
      if (rd < 0) rd += this.cap;
      const wl = this.eL[rd], wr = this.eR[rd];
      this.eL[this.eW] = l + wl * m.fdbk; this.eR[this.eW] = r + wr * m.fdbk;
      if (++this.eW === this.cap) this.eW = 0;
      this.master = this.next ? Math.max(0, this.master - step) : Math.min(1, this.master + step);
      L[i] = l = soft((l + wl * this.wet) * this.master); R[i] = r = soft((r + wr * this.wet) * this.master);
      const p = Math.max(Math.abs(l), Math.abs(r));
      if (p > this.peak) this.peak = p;
    }
    if (!this.paused) this.live += n;
    for (const d of this.decks) if (d.following) d.vel = 1;
    this.peaks = [Math.max(this.peaks?.[0] || 0, A.peak), Math.max(this.peaks?.[1] || 0, B.peak)];
    if (++this.tick % 5 === 0) {
      this.port.postMessage({ seq: this.seq || 0, live: this.live, peak: this.peak, peaks: this.peaks, loading: !!this.next, decks: this.decks.map(d => ({ pos: d.pos, vel: d.vel, running: d.running, following: d.following, spinning: d.spinning, ends: d.ends, handoffs: d.handoffs, cues: d.cues.slice() })) });
      this.peak = 0; this.peaks = [0, 0];
    }
    return true;
  }
  take(d) { d.motorOn = true; d.halted = d.spinning = false; d.vel = 1; d.gate = 1; d.handoffs++; }
}
registerProcessor('nightshift', Engine);
