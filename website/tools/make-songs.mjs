// Renders the demo's three songs, every sound made from scratch here: no samples, no libraries.
//   node tools/make-songs.mjs            (macOS: uses afconvert for the .m4a files)
// Each song is a whole number of bars, starting on its first beat, so page.js knows its beat grid exactly.
import { writeFileSync, unlinkSync } from 'node:fs';
import { execFileSync } from 'node:child_process';

const SR = 48000, TAU = Math.PI * 2;
let seed = 1;
const rnd = () => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed / 4294967296; };
const noise = () => rnd() * 2 - 1;
const hz = m => 440 * 2 ** ((m - 69) / 12);

// ── Filters ──
function biquad(type, f, q) {
  const w = TAU * Math.min(f, SR * 0.45) / SR, c = Math.cos(w), al = Math.sin(w) / (2 * q), a0 = 1 + al;
  let b0, b1, b2;
  if (type === 'lp') { b0 = b2 = (1 - c) / 2; b1 = 1 - c; } else if (type === 'hp') { b0 = b2 = (1 + c) / 2; b1 = -(1 + c); } else { b0 = al; b1 = 0; b2 = -al; }
  let z1 = 0, z2 = 0;
  b0 /= a0; b1 /= a0; b2 /= a0;
  const a1 = -2 * c / a0, a2 = (1 - al) / a0;
  return x => { const y = b0 * x + z1; z1 = b1 * x - a1 * y + z2; z2 = b2 * x - a2 * y; return y; };
}
// State-variable low-pass whose cutoff can move every sample
function svf(q) {
  let a = 0, b = 0;
  return (x, f) => {
    const g = Math.tan(Math.PI * Math.min(f, 18000) / SR), k = 1 / q, d = 1 / (1 + g * (g + k));
    const v1 = (a + g * (x - b)) * d, v2 = b + g * v1;
    a = 2 * v1 - a; b = 2 * v2 - b;
    return v2;
  };
}
// A saw without the harsh edge (polyBLEP)
function saw(phase, dt) {
  let y = 2 * phase - 1;
  if (phase < dt) { const t = phase / dt; y -= t + t - t * t - 1; } else if (phase > 1 - dt) { const t = (phase - 1) / dt; y -= t * t + t + t + 1; }
  return y;
}

// ── The mixing desk: a dry bus, a pumped bus (ducks under the kick), a reverb and an echo send ──
class Mix {
  constructor(bpm, bars, swing = 0) {
    this.beat = 60 / bpm * SR; this.step = this.beat / 4; this.swing = swing; this.n = Math.round(bars * 4 * this.beat);
    const b = () => [new Float32Array(this.n), new Float32Array(this.n)];
    this.dry = b(); this.pump = b(); this.verb = b(); this.echo = b(); this.kicks = [];
  }
  at(bar, step) { return Math.round((bar * 16 + step) * this.step + (step % 2 >= 1 ? this.swing * this.step : 0)); }
  // fn(t, i) gives a sample, or [l, r]
  put(start, seconds, fn, { gain = 1, pan = 0, pump = false, verb = 0, echo = 0 } = {}) {
    const len = Math.min(Math.round(seconds * SR), this.n - start), bus = pump ? this.pump : this.dry;
    const gl = gain * Math.cos((pan + 1) * Math.PI / 4) * 1.414, gr = gain * Math.sin((pan + 1) * Math.PI / 4) * 1.414;
    for (let i = 0; i < len; i++) {
      if (start + i < 0) continue;
      const v = fn(i / SR, i), fade = Math.min(1, (len - i) / 200);
      const l = (Array.isArray(v) ? v[0] : v) * gl * fade, r = (Array.isArray(v) ? v[1] : v) * gr * fade, k = start + i;
      bus[0][k] += l; bus[1][k] += r;
      if (verb) { this.verb[0][k] += l * verb; this.verb[1][k] += r * verb; }
      if (echo) { this.echo[0][k] += l * echo; this.echo[1][k] += r * echo; }
    }
  }
  finish(duck, echoSteps) {
    const { n } = this, out = [new Float32Array(n), new Float32Array(n)];
    // Echo: ping-pong, darker each time round
    const d = Math.round(echoSteps * this.step), el = new Float32Array(n), er = new Float32Array(n), fl = biquad('lp', 3200, .7), fr = biquad('lp', 3200, .7), hl = biquad('hp', 250, .7), hr = biquad('hp', 250, .7);
    for (let i = 0; i < n; i++) {
      const pl = i >= d ? el[i - d] : 0, pr = i >= d ? er[i - d] : 0;
      el[i] = hl(fl(this.echo[0][i] + pr * .46)); er[i] = hr(fr(this.echo[1][i] * .6 + pl * .46));
    }
    // Reverb: eight damped combs a side, then all-passes
    const wet = [0, 1].map(c => {
      const x = this.verb[c], y = new Float32Array(n);
      for (const len of [1557, 1617, 1491, 1422, 1277, 1356, 1188, 1116]) {
        const L = Math.round((len + c * 23) * 1.25), buf = new Float32Array(L);
        let p = 0, s = 0;
        for (let i = 0; i < n; i++) { const o = buf[p]; s = o * .72 + s * .28; buf[p] = x[i] + s * .855; y[i] += o; if (++p === L) p = 0; }
      }
      for (const len of [556, 441, 341, 225]) {
        const L = len + c * 23, buf = new Float32Array(L);
        let p = 0;
        for (let i = 0; i < n; i++) { const o = buf[p], v = y[i]; y[i] = o - v; buf[p] = v + o * .5; if (++p === L) p = 0; }
      }
      const hp = biquad('hp', 260, .7);
      return y.map(v => hp(v) * .05);
    });
    // The pump: down fast at each kick, back over most of a beat
    const env = new Float32Array(n).fill(1);
    for (const k of this.kicks) for (let i = 0; i < this.beat && k + i < n; i++) env[k + i] = Math.min(env[k + i], 1 - duck * (1 - Math.min(1, i / (this.beat * .62))) ** 1.6 * Math.min(1, i / 120));
    for (let c = 0; c < 2; c++) for (let i = 0; i < n; i++) out[c][i] = this.dry[c][i] + (this.pump[c][i] + (c ? er : el)[i] + wet[c][i]) * env[i];
    return out;
  }
}

// ── Instruments ──
const kick = (m, at, g = 1, { low = 47, decay = .17, click = .25 } = {}) => {
  let ph = 0;
  m.kicks.push(at);
  m.put(at, .5, t => { ph += TAU * (low + 120 * Math.exp(-t / .028)) / SR; return Math.tanh(1.5 * Math.sin(ph)) * Math.exp(-t / decay) + click * noise() * Math.exp(-t / .002); }, { gain: .82 * g });
};
const clap = (m, at, g = 1) => {
  const f = biquad('bp', 1400, 1.1), h = biquad('hp', 700, .7);
  m.put(at, .4, t => { let e = 0; for (const s of [0, .011, .022]) if (t >= s) e = Math.max(e, Math.exp(-(t - s) / .004)); if (t >= .03) e = Math.max(e, .85 * Math.exp(-(t - .03) / .085)); return h(f(noise())) * e; }, { gain: 1.25 * g, verb: .5 });
};
const snare = (m, at, g = 1) => {
  const f = biquad('hp', 1500, .7);
  m.put(at, .3, t => .6 * (Math.sin(TAU * 190 * t) + .5 * Math.sin(TAU * 333 * t)) * Math.exp(-t / .05) + f(noise()) * Math.exp(-t / .08) * .6, { gain: .7 * g, verb: .28 });
};
const hat = (m, at, g = 1, open = 0, pan = .15) => {
  const bp = biquad('bp', 9500, .9), hp = biquad('hp', 7200, .7), p = [2 * 205.3, 2 * 304.4, 2 * 369.6, 2 * 522.7, 2 * 540, 2 * 800];
  const tau = open || .022 + rnd() * .008;
  m.put(at, tau * 7, t => { let s = 0; for (const f of p) s += (f * 2 * t) % 1 < .5 ? 1 : -1; return hp(bp(s) * .5 + noise() * .5) * Math.exp(-t / tau); }, { gain: .46 * g, pan });
};
const shaker = (m, at, g = 1) => { const f = biquad('bp', 6200, 1.2); m.put(at, .12, t => f(noise()) * Math.min(1, t / .018) * Math.exp(-t / .03), { gain: .55 * g, pan: -.4 }); };
const rim = (m, at, g = 1, pan = .35) => m.put(at, .08, t => (Math.sin(TAU * 1720 * t) + .6 * Math.sin(TAU * 2480 * t)) * Math.exp(-t / .009), { gain: .2 * g, pan, verb: .5, echo: .3 });
const conga = (m, at, f, g = 1, pan = -.35) => { let ph = 0; m.put(at, .3, t => { ph += TAU * f * (1 + .35 * Math.exp(-t / .012)) / SR; return Math.sin(ph) * Math.exp(-t / .075) + noise() * .12 * Math.exp(-t / .004); }, { gain: .26 * g, pan, verb: .35 }); };

// An electric piano: a soft FM tone with a bell-like tine on the front, rocking slowly left and right
const keys = (m, at, secs, note, g = 1, o = {}) => {
  const f = hz(note), vel = .75 + .25 * g, d = 1 + noise() * .0012;
  m.put(at, secs + .35, t => {
    const env = Math.min(1, t / .004) * Math.exp(-t / 1.5) * (t > secs ? Math.exp(-(t - secs) / .07) : 1);
    const body = Math.sin(TAU * f * t + (1.5 * vel * Math.exp(-t / .5) + .25) * Math.sin(TAU * f * d * t));
    const tine = Math.sin(TAU * f * t + .9 * Math.sin(TAU * f * 14 * t)) * Math.exp(-t / .11) * .22 * vel;
    const s = (body * .8 + tine) * env, rock = .22 * Math.sin(TAU * 4.6 * (at / SR + t));
    return [s * (1 + rock), s * (1 - rock)];
  }, { gain: .17 * g, pump: true, verb: .3, ...o });
};
const bass = (m, at, secs, note, g = 1, { cut = 900, q = 1.1, sub = .6, square = 0 } = {}) => {
  const f = hz(note), dt = f / SR, lp = svf(q);
  let p = 0;
  m.put(at, secs + .06, t => {
    p = (p + dt) % 1;
    const env = Math.min(1, t / .003) * (t > secs ? Math.exp(-(t - secs) / .015) : 1);
    const o = square ? saw(p, dt) - saw((p + .5) % 1, dt) : saw(p, dt);
    return (Math.tanh(lp(o, 90 + cut * Math.exp(-t / .12)) * 1.3) * .6 + Math.sin(TAU * p) * sub) * env;
  }, { gain: .46 * g, pump: true });
};
// A bed of detuned saws
const pad = (m, at, secs, notes, g = 1, { cut = 1400, attack = .5, o = {} } = {}) => {
  for (const note of notes) for (const [det, pan] of [[-.09, -.7], [.0, 0], [.1, .7]]) {
    const f = hz(note + det), dt = f / SR, lp = svf(.7);
    let p = rnd();
    m.put(at, secs + .5, t => { p = (p + dt) % 1; const env = Math.min(1, t / attack) * (t > secs ? Math.exp(-(t - secs) / .16) : 1); return lp(saw(p, dt), cut * (1 + .35 * Math.sin(TAU * .13 * (at / SR + t)))) * env; }, { gain: .045 * g, pan, pump: true, verb: .5, ...o });
  }
};
const pluck = (m, at, note, g = 1, o = {}) => {
  const f = hz(note), dt = f / SR, lp = svf(1.6);
  let p = 0, p2 = .3;
  m.put(at, .6, t => { p = (p + dt) % 1; p2 = (p2 + dt * 1.006) % 1; return lp(saw(p, dt) + saw(p2, dt), 350 + 4200 * Math.exp(-t / .07)) * Math.exp(-t / .16) * Math.min(1, t / .002); }, { gain: .15 * g, pump: true, verb: .3, echo: .45, ...o });
};
const mallet = (m, at, note, g = 1, o = {}) => { const f = hz(note); m.put(at, 1, t => (Math.sin(TAU * f * t) * Math.exp(-t / .28) + .3 * Math.sin(TAU * f * 3.98 * t) * Math.exp(-t / .05) + .1 * Math.sin(TAU * f * 9.1 * t) * Math.exp(-t / .018)) * Math.min(1, t / .0015), { gain: .17 * g, verb: .4, echo: .4, ...o }); };
// A muted rhythm guitar: a plucked string, stopped quickly
const chank = (m, at, notes, g = 1, tau = .05, up = false) => (up ? [...notes].reverse() : notes).forEach((note, s) => {
  const L = Math.round(SR / hz(note)), buf = Float32Array.from({ length: L }, noise), hp = biquad('hp', 500, .7), bp = biquad('bp', 1900, .6);
  let p = 0;
  m.put(at + s * 190, tau * 7, t => { const a = buf[p], q = (p + 1) % L; buf[p] = (a * .5 + buf[q] * .5) * .996; p = q; const x = hp(a); return (x * .5 + bp(x)) * Math.exp(-t / tau); }, { gain: .15 * g, pan: .45, pump: true, verb: .16 });
});
// Someone singing "ooh", "ah" or "hey": a buzzing voice through the resonances of a mouth
const VOWEL = { ooh: [[330, 1], [800, .32], [2300, .05]], ah: [[760, 1], [1180, .6], [2600, .22], [3500, .1]], eh: [[560, 1], [1780, .5], [2500, .25], [3500, .1]], ee: [[300, 1], [2250, .4], [3000, .26]] };
const voice = (m, at, secs, note, from, to = from, g = 1, o = {}) => {
  for (const [det, pan] of [[-.05, -.35], [.06, .35]]) {
    const f0 = hz(note + det), hiss = biquad('hp', 2500, .7);
    const F = [0, 1, 2, 3].map(i => ({ a: VOWEL[from][i] || [3500, 0], b: VOWEL[to][i] || [3500, 0], z1: 0, z2: 0 }));
    let p = rnd();
    m.put(at, secs + .16, t => {
      const f = f0 * (1 + .0055 * Math.sin(TAU * 5.4 * t) * Math.min(1, t / .35)) * (1 - .035 * Math.exp(-t / .03)), dt = f / SR;
      p = (p + dt) % 1;
      const x = saw(p, dt) * .7 + hiss(noise()) * .05, k = Math.min(1, t / (secs * .7));
      let y = 0;
      for (const r of F) {   // Resonators that glide from one vowel to the other
        const c = r.a[0] + (r.b[0] - r.a[0]) * k, amp = r.a[1] + (r.b[1] - r.a[1]) * k, R = Math.exp(-Math.PI * (70 + c * .05) / SR);
        const v = x * (1 - R) + 2 * R * Math.cos(TAU * c / SR) * r.z1 - R * R * r.z2;
        r.z2 = r.z1; r.z1 = v; y += v * amp * (c / 900 + .5);
      }
      return y * Math.min(1, t / .025) * (t > secs ? Math.exp(-(t - secs) / .04) : 1);
    }, { gain: .075 * g, pan, pump: true, verb: .55, echo: .25, ...o });
  }
};
const riser = (m, at, secs, g = 1) => { const f = svf(2); m.put(at, secs, t => f(noise(), 300 + 7000 * (t / secs) ** 2) * (t / secs) ** 2, { gain: .12 * g, verb: .4 }); };
const crash = (m, at, g = 1) => { const f = biquad('hp', 4500, .7); m.put(at, 2, t => f(noise()) * Math.exp(-t / .45), { gain: .15 * g, pan: -.2, verb: .4 }); };

// ── The songs ──
const inRange = (b, ...rs) => rs.some(([a, z]) => b >= a && b < z);

// Deep house: warm piano chords, a walking bass, a voice that answers
function vending() {
  const m = new Mix(122, 64, .09);
  const ch = [[57, 60, 64, 67, 71], [53, 57, 60, 64, 67], [50, 57, 60, 65, 64], [52, 56, 62, 67, 71]], root = [33, 29, 38, 28];
  for (let b = 0; b < 64; b++) {
    const c = b % 4, full = inRange(b, [8, 32], [40, 60]), brk = inRange(b, [32, 40]), S = s => m.at(b, s);
    if (!brk || b >= 39) for (const s of b === 31 || b === 39 ? [0, 4, 8] : [0, 4, 8, 12]) kick(m, S(s));
    if (b >= 2 && !brk) { clap(m, S(4)); clap(m, S(12)); }
    if (!brk) for (const s of [2, 6, 10, 14]) hat(m, S(s), .9, .06);
    for (let s = 0; s < 16; s++) { if (b >= 4) shaker(m, S(s), [.9, .4, .65, .45][s % 4] * (brk ? .6 : 1)); if (full && s % 4 === 3) hat(m, S(s), .4); }
    if (b >= 4) { rim(m, S(3), .7); rim(m, S(10), .9); if (b % 2) rim(m, S(13), .6); }
    if (full && b % 2) { conga(m, S(7), 210); conga(m, S(11), 160, .8); conga(m, S(14), 210, .9); }
    // Chords: the hook, there from the first bar
    const hits = b % 2 ? [[0, 2.4], [3, 1.6], [10, 3]] : [[0, 2.4], [6, 1.6], [9, 1.4], [12, 2.5]];
    if (brk) ch[c].forEach((k, i) => keys(m, S(0) + i * 420, m.step * 15 / SR, k, 1.1, { verb: .6 }));
    else for (const [s, l] of hits) ch[c].forEach((k, i) => keys(m, S(s) + i * 90, m.step * l / SR, k, (s ? .82 : 1) * (b < 4 ? .8 : 1)));
    if (b >= 8 && !brk || b >= 36 && brk) for (const [s, l, o, g] of [[0, 2.2, 0, 1], [3, 1, 12, .7], [6, 1.6, 0, .9], [8, .8, 7, .6], [10, 1.6, 12, .85], [14, 1.4, c === 3 ? 1 : 10, .8]]) bass(m, S(s), m.step * l / SR, root[c] + o + (root[c] < 30 ? 0 : 0), g, { cut: 650 });
    if (brk || inRange(b, [16, 32], [40, 60])) pad(m, S(0), m.step * 16 / SR, ch[c].slice(1).map(k => k + (brk ? 0 : 12)), brk ? 1.5 : .7, { cut: brk ? 900 + (b - 32) * 260 : 1800 });
    // The voice, and the answer
    if (inRange(b, [8, 60]) && b % 4 === 0) { voice(m, S(2), .5, 69, 'ooh', 'ah', .9); voice(m, S(8), .95, 72, 'ah', 'ooh'); }
    if (inRange(b, [8, 60]) && b % 4 === 2) { voice(m, S(2), .3, 69, 'eh', 'ee', .85); voice(m, S(6), .3, 67, 'eh', 'ee', .8); voice(m, S(10), .8, 64, 'ah', 'ooh', .95); }
    if (inRange(b, [16, 32], [44, 60])) for (const [s, k] of [[[0, 76], [3, 79], [6, 81], [11, 76]], [[2, 84], [5, 81], [8, 79], [14, 76]], [[0, 77], [3, 81], [6, 84], [10, 81]], [[0, 80], [4, 83], [7, 79], [12, 76]]][c]) pluck(m, S(s), k, .75, { pan: s % 2 ? .4 : -.4 });
  }
  crash(m, m.at(8, 0)); crash(m, m.at(16, 0)); crash(m, m.at(40, 0), 1.3); riser(m, m.at(36, 0), m.step * 64 / SR, 1.2); riser(m, m.at(6, 0), m.step * 32 / SR, .8);
  return m.finish(.62, 3);
}

// Disco: octave bass, scratchy guitar, strings
function bus() {
  const m = new Mix(126, 68, .02);
  const ch = [[53, 57, 60, 64], [55, 59, 62, 65], [52, 55, 59, 62], [57, 60, 64, 67]], root = [29, 31, 28, 33];
  const line = [[[0, 72, 6], [6, 76, 6], [12, 77, 4]], [[0, 79, 10], [10, 77, 2], [12, 74, 4]], [[0, 76, 8], [8, 71, 8]], [[0, 72, 6], [6, 69, 10]]];
  for (let b = 0; b < 68; b++) {
    const c = b % 4, brk = inRange(b, [36, 44]), full = inRange(b, [12, 36], [44, 64]), S = s => m.at(b, s);
    if (!brk || b >= 40) for (const s of [0, 4, 8, 12]) kick(m, S(s), brk ? .85 : 1, { low: 50, decay: .15, click: .4 });
    if (!brk || b >= 42) { clap(m, S(4), .9); clap(m, S(12), .9); snare(m, S(4), .5); snare(m, S(12), .5); }
    if (b === 11 || b === 35 || b === 43 || b === 59) for (const s of [13, 14, 15]) snare(m, S(s), .55 + (s - 13) * .2);
    for (let s = 0; s < 16; s++) if (b >= 2 && s % 4 !== 2) hat(m, S(s), [.55, .3, 0, .35][s % 4]);
    if (!brk) for (const s of [2, 6, 10, 14]) hat(m, S(s), .95, .075);
    if (full) { conga(m, S(3), 230, .8); conga(m, S(6), 175, .9); conga(m, S(11), 230, .8); conga(m, S(14), 290, .6, .3); }
    if (b >= 4 && !(brk && b < 40)) for (let s = 0; s < 8; s++) { const up = s % 2 ? 12 : 0, walk = s === 7 ? [2, -3, 5, -4][c] : 0; bass(m, S(s * 2), m.step * 1.5 / SR, root[c] + up + (walk && 12 - 12 + walk), up ? .78 : 1, { cut: 1500, q: 1.5, sub: .5 }); }
    if (b < 60 || b % 2) for (const [s, g, l] of [[0, .9, .07], [3, .5, .03], [4, .8, .035], [6, .95, .09], [7, .4, .025], [10, .9, .07], [11, .45, .03], [12, .75, .035], [14, .95, .08], [15, .4, .025]]) chank(m, S(s), ch[c].map(k => k + 12), g, l, s % 2 === 1);
    if (inRange(b, [4, 64])) for (const s of brk ? [0] : [0, 6, 8, 14]) ch[c].forEach((k, i) => keys(m, S(s) + i * 60, m.step * (brk ? 14 : 1.7) / SR, k, brk ? 1.1 : .62));
    if (inRange(b, [12, 64])) pad(m, S(0), m.step * 16 / SR, ch[c].map(k => k + 12), brk ? 1.2 : .6, { cut: brk ? 1200 + (b - 36) * 350 : 2600, attack: .15 });
    if (inRange(b, [20, 36], [40, 64])) for (const [s, k, l] of line[c]) { pad(m, S(s), m.step * l / SR, [k, k + 12], 2, { cut: 3800, attack: .05 }); if (b >= 52) pluck(m, S(s), k + 12, .6); }
    if (inRange(b, [12, 64]) && !brk && b % 8 === 7) { voice(m, S(8), .16, 69, 'eh', 'ee', 1.25); voice(m, S(11), .16, 69, 'eh', 'ee', 1.1); voice(m, S(14), .2, 72, 'eh', 'ee', 1.25); }
    if (inRange(b, [4, 64]) && b % 8 === 3) voice(m, S(4), 1.1, 72, 'ah', 'ah', .95);
  }
  for (const b of [4, 12, 20, 44, 52]) crash(m, m.at(b, 0), b === 44 ? 1.3 : 1);
  riser(m, m.at(40, 0), m.step * 64 / SR, 1.2);
  return m.finish(.42, 3);
}

// Broken beat: off-kilter drums, a deep round bass, mallets and chopped-up voices
function laundry() {
  const m = new Mix(118, 62, .24);
  const ch = [[56, 60, 63, 67, 70], [55, 58, 62, 65, 69], [53, 56, 60, 63, 67], [58, 56, 62, 65, 67]], root = [32, 31, 29, 34];
  const tune = [[[0, 75], [3, 79], [6, 82], [9, 79], [14, 77]], [[0, 74], [5, 77], [8, 79], [11, 74]], [[0, 72], [3, 75], [6, 79], [10, 80], [13, 79]], [[2, 77], [5, 74], [8, 70], [12, 74]]];
  for (let b = 0; b < 62; b++) {
    const c = b % 4, brk = inRange(b, [30, 38]), full = inRange(b, [8, 30], [38, 58]), S = s => m.at(b, s);
    if (!brk || b >= 34) for (const s of b % 2 ? [0, 7, 10] : [0, 10]) kick(m, S(s), s ? .9 : 1, { low: 45, decay: .2, click: .2 });
    if (!brk || b >= 36) { for (const s of [4, 12]) { snare(m, S(s), 1.05); clap(m, S(s), .45); } for (const s of b % 2 ? [9, 15] : [7]) snare(m, S(s), .26); }
    for (let s = 0; s < 16; s++) { const g = [.7, .35, .8, .5][s % 4]; if (!(brk && b < 34) && !(s === 14 && b % 2)) hat(m, S(s), g * (.85 + rnd() * .3)); if (full) shaker(m, S(s), g * .5); }
    if (b % 2 && !brk) hat(m, S(14), .9, .09);
    rim(m, S(6), .6); rim(m, S(11), .8); if (b % 4 === 3) rim(m, S(14), .9, -.35);
    for (const [s, l, g] of brk ? [[0, 14, 1.1]] : [[0, 5, 1], [7, 2, .7], [10, 4.5, .85]]) ch[c].forEach((k, i) => keys(m, S(s) + i * 170, m.step * l / SR, k, g, { verb: brk ? .6 : .35 }));
    if (b >= 4 && !(brk && b < 34)) for (const [s, l, o, g] of b % 2 ? [[0, 2.6, 0, 1], [5, 1.2, 0, .7], [7, 2.4, 12, .8], [10, 2.5, 0, .95], [14, 1.4, 7, .75]] : [[0, 4.5, 0, 1], [7, 1.2, 10, .7], [10, 3, 0, .95], [14, 1.4, 12, .7]]) bass(m, S(s), m.step * l / SR, root[c] + o, g, { cut: 420, sub: .85, square: 1 });
    if (inRange(b, [8, 58])) for (const [s, k] of tune[c]) if (b >= 16 || s % 3 === 0) mallet(m, S(s), k + (b >= 46 && s > 8 ? 12 : 0), .9, { pan: s % 2 ? .3 : -.3, pump: true });
    if (inRange(b, [4, 58])) { if (b % 2 === 0) { voice(m, S(3), .13, 75, 'ah', 'ah', .9); voice(m, S(6), .13, 75, 'ah', 'eh', .8); voice(m, S(8), .42, 72, 'ooh', 'ah', .95); } else if (b % 4 === 3) { voice(m, S(8), .12, 70, 'eh', 'ee', .9); voice(m, S(10), .12, 70, 'eh', 'ee', .9); voice(m, S(12), .5, 67, 'ah', 'ooh', 1); } }
    if (brk || b >= 46 && b < 58) pad(m, S(0), m.step * 16 / SR, ch[c], brk ? 1.5 : .8, { cut: brk ? 800 + (b - 30) * 220 : 1500 });
  }
  for (const b of [4, 8, 16, 38, 46]) crash(m, m.at(b, 0), .8);
  riser(m, m.at(35, 0), m.step * 48 / SR);
  return m.finish(.38, 3);
}

// ── Master: gentle saturation, a limiter that looks ahead, the same loudness for every song ──
function master([l, r], rmsTarget = .185) {
  const n = l.length, hp = [biquad('hp', 28, .7), biquad('hp', 28, .7)];
  let e = 0;
  for (let i = 0; i < n; i++) { l[i] = hp[0](l[i]); r[i] = hp[1](r[i]); e += (l[i] ** 2 + r[i] ** 2) / 2; }
  const g = rmsTarget / Math.sqrt(e / n), look = 240, gain = new Float32Array(n);
  for (let i = 0; i < n; i++) { l[i] = Math.tanh(l[i] * g * .9) / .9; r[i] = Math.tanh(r[i] * g * .9) / .9; gain[i] = Math.min(1, .89 / Math.max(Math.abs(l[i]), Math.abs(r[i]), 1e-6)); }
  let cur = 1;
  for (let i = n - 1; i >= 0; i--) { cur = Math.min(gain[i], cur + 1 / (look * 4)); gain[i] = cur; }       // Ease down before a peak
  cur = 1;
  for (let i = 0; i < n; i++) { cur = Math.min(gain[i], cur + 1 / (SR * .12)); const edge = Math.min(1, i / 24, (n - 1 - i) / 480); l[i] *= cur * edge; r[i] *= cur * edge; }
  return [l, r];
}
function wav([l, r]) {
  const n = l.length, b = Buffer.alloc(44 + n * 4);
  b.write('RIFF', 0); b.writeUInt32LE(36 + n * 4, 4); b.write('WAVEfmt ', 8); b.writeUInt32LE(16, 16); b.writeUInt16LE(1, 20); b.writeUInt16LE(2, 22);
  b.writeUInt32LE(SR, 24); b.writeUInt32LE(SR * 4, 28); b.writeUInt16LE(4, 32); b.writeUInt16LE(16, 34); b.write('data', 36); b.writeUInt32LE(n * 4, 40);
  for (let i = 0; i < n; i++) { b.writeInt16LE(Math.round(l[i] * 32700), 44 + i * 4); b.writeInt16LE(Math.round(r[i] * 32700), 46 + i * 4); }
  return b;
}
const dir = new URL('../songs/', import.meta.url).pathname, only = process.argv[2];
for (const [name, make] of Object.entries({ vending, bus, laundry })) {
  if (only && only !== name) continue;
  seed = 7;
  const t = Date.now(), out = master(make());
  writeFileSync(`${dir}${name}.wav`, wav(out));
  execFileSync('afconvert', ['-f', 'm4af', '-d', 'aac', '-b', '144000', '-q', '127', `${dir}${name}.wav`, `${dir}${name}.m4a`]);
  if (!process.argv.includes('--keep')) unlinkSync(`${dir}${name}.wav`);
  console.log(name, (out[0].length / SR).toFixed(3) + ' s', `${Date.now() - t} ms`);
}
