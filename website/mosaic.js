// What a record shows besides its cover, ported from the app (Sand.swift, CoverEffects.swift): the hourglass while Deck A
// waits, and the moving mosaics while you scratch, spin, echo or filter. All of it is one grid of lamps, 25 by 25, that
// stands still while the cover turns underneath; each lamp has the cover's color at its spot.
const LAMP = {
  side: 25, half: 12, edge: 11.22, size: 148,   // edge: from the middle to the record's edge, in lamps; size: across, in points
  index: (i, j) => (j + 12) * 25 + i + 12,
  reach: j => Math.max(0, Math.abs(j) - 1),     // How far the glass goes to either side: a neck three rows long and one lamp wide, then ever wider
};
LAMP.pitch = LAMP.size / 2 / LAMP.edge;
const LAMPS = Array.from({ length: 625 }, (_, k) => ({ i: k % 25 - 12, j: (k / 25 | 0) - 12, k })).filter(l => Math.hypot(l.i, l.j) < LAMP.edge + .6).map(l => {
  const x = Math.sin(l.i * 127.1 + l.j * 311.7 + 17.3) * 43758.5453;
  return { ...l, r: Math.hypot(l.i, l.j), angle: Math.atan2(l.j, l.i), along: (l.i + l.j) * .7071 + (x - Math.floor(x)) * 2.4,   // Uneven, so the light's edge is not a ruler's
    around: Math.abs(l.i) > LAMP.reach(l.j) + 1 };   // Beside the hourglass, past its wall, which is one lamp thick
});
const lampBox = (l, at = .067) => [LAMP.size / 2 + (l.i - .5 + at) * LAMP.pitch, LAMP.size / 2 + (l.j - .5 + at) * LAMP.pitch, LAMP.pitch * .866];
const layer = (w, h = w) => { const c = document.createElement('canvas'); c.width = w; c.height = h; return c; };

// ── The covers in lamps ──
// A cover in side × side cells, each its average there, evened out so a mosaic reads as well on a black cover as on a white one
function averages(image, side, across, inside) {
  const fine = 8, big = side * fine, c = layer(big).getContext('2d', { willReadFrequently: true }), w = across * fine, out = new Float32Array(side * side * 3).fill(115);
  if (image?.naturalWidth) {
    c.fillRect(0, 0, big, big); c.drawImage(image, (big - w) / 2, (big - w) / 2, w, w);
    const d = c.getImageData(0, 0, big, big).data;
    out.fill(0);
    for (let y = 0; y < big; y++) for (let x = 0; x < big; x++) for (let n = 0; n < 3; n++) out[((y / fine | 0) * side + (x / fine | 0)) * 3 + n] += d[(y * big + x) * 4 + n] / fine / fine;
  }
  let sum = 0;
  for (const k of inside) sum += .2126 * out[k * 3] + .7152 * out[k * 3 + 1] + .0722 * out[k * 3 + 2];
  const gain = Math.min(3, Math.max(.75, 115 / (sum / inside.length + 8)));
  return out.map(v => Math.min(255, v * gain + 26));
}
const COPY = 47;   // Cells across the copy that turns
const mosaics = new Map();
function mosaicOf(src) {   // { glass: the colors the hourglass stands on, as a 25 × 25 picture; copy: the cover itself, small }
  if (!mosaics.has(src)) {
    const made = {}, make = image => {
      const colors = averages(image, 25, 2 * LAMP.edge, LAMPS.map(l => l.k)), picture = layer(25), c = picture.getContext('2d'), d = c.createImageData(25, 25);
      for (const l of LAMPS) { for (let n = 0; n < 3; n++) d.data[l.k * 4 + n] = colors[l.k * 3 + n] * (l.around ? .5 : .26); d.data[l.k * 4 + 3] = 255; }
      c.putImageData(d, 0, 0);
      made.glass = picture;
      made.copy = averages(image, COPY, COPY, Array.from({ length: COPY * COPY }, (_, k) => k).filter(k => Math.hypot(k % COPY + .5 - COPY / 2, (k / COPY | 0) + .5 - COPY / 2) <= COPY / 2));
    };
    mosaics.set(src, made);
    make();   // Gray, until the cover is there, or without one
    if (src) { made.image = new Image(); made.image.src = src; made.ready = made.image.decode().then(() => make(made.image)); made.ready.catch(() => {}); }
  }
  return mosaics.get(src);
}

// ── The wait before Deck A starts, as an hourglass ──
// The sand of the upper half runs through the neck and heaps up in the lower one, so how much is on either side says how
// far the wait is. The app's minute takes a few seconds here, and its sand runs that much faster
class Sand {
  static SWEEP = 1.4; static FILL = .8; static TAIL = 1.5; static RUSH = 2.5;
  constructor(seconds) {
    Object.assign(this, { total: seconds * Sand.RUSH, time: 0, through: 0, due: 0, pass: 0, grains: [], cells: new Int16Array(625).fill(-1), lamps: new Float32Array(625) });
    const room = [];
    for (let j = -1; j > -12; j--) for (let n = 0; n < 25; n++) { const i = n % 2 ? (n + 1) / 2 : -n / 2; if (Sand.inside(i, j)) room.push([i, j]); }   // From the middle out, so a row that is not full is a small heap
    for (const [i, j] of room.slice(0, Math.round(room.length * Sand.FILL))) {
      const tone = .3 + Math.random() * .25, k = LAMP.index(i, j);
      this.cells[k] = this.grains.length; this.lamps[k] = tone;
      this.grains.push({ i, j, y: 0, speed: 0, loose: 0, glow: 0, tone, way: 0, pass: 0 });
    }
  }
  static inside(i, j) { return i * i + j * j <= 117 && Math.abs(i) <= LAMP.reach(j); }
  free(i, j) { return Sand.inside(i, j) && this.cells[LAMP.index(i, j)] < 0; }
  taken(i, j) { return Sand.inside(i, j) && this.cells[LAMP.index(i, j)] >= 0; }
  falls(i, j) { return this.free(i, j + 1) && (j !== -1 || this.through < this.due); }   // The neck lets one through only when it is time for it
  put(n, i, j) { const g = this.grains[n]; this.cells[LAMP.index(g.i, g.j)] = -1; g.i = i; g.j = j; this.cells[LAMP.index(i, j)] = n; }
  advance(done) { for (const goal = Math.min(1, done) * this.total; this.time + 1 / 60 <= goal; ) this.step(); }   // done: how much of the wait is over, 0…1
  step() {
    const dt = 1 / 60;
    this.time += dt; this.pass++;
    this.due = Math.min(this.grains.length, Math.floor(this.time / Math.max(1, this.total - Sand.TAIL) * this.grains.length) + 1);
    for (let j = 11; j >= -11; j--) {   // From the bottom row up, so a column falls together
      const way = Math.random() < .5 ? 1 : -1;
      for (let n = -11; n < 12; n++) { const g = this.cells[LAMP.index(n * way, j)]; if (g >= 0 && this.grains[g].pass !== this.pass) this.move(g); }
    }
    for (let k = 0; k < 625; k++) {   // On at once, off a little slower: that is a falling grain's tail
      const g = this.grains[this.cells[k]], want = g ? g.tone + (1 - g.tone) * g.glow : 0, was = this.lamps[k];
      this.lamps[k] = want >= was ? want : Math.max(want, was - dt * (was > .5 ? 7 : 4));
    }
  }
  move(n) {
    const dt = 1 / 60, q = this.grains[n], upper = q.j < 0;
    q.pass = this.pass; q.glow = Math.max(0, q.glow - dt * 1.7);
    if (this.falls(q.i, q.j)) {   // In the upper half the sand only settles; past the neck it falls
      q.speed = Math.min(upper ? 9 : 30, Math.max(q.speed, upper ? 6 : 3) + 48 * dt); q.y += q.speed * dt; q.glow = Math.max(q.glow, upper ? .25 : .9); q.loose = 1;
      while (q.y >= 1 && this.falls(q.i, q.j)) { if (q.j === -1) this.through++; this.put(n, q.i, q.j + 1); q.y--; }
      if (q.y >= 1) q.y = 0;
      return;
    }
    if (!upper && q.speed > 6) {   // It lands: a knock that loosens what lies around it
      for (let i = -2; i < 3; i++) for (let j = 0; j < 3; j++) if (Math.abs(q.i + i) < 12 && Math.abs(q.j + j) < 12) { const o = this.grains[this.cells[LAMP.index(q.i + i, q.j + j)]]; if (o && o !== q) o.loose = Math.max(o.loose, .55 * Math.random() * q.speed / 25); }
      q.way ||= Math.random() < .5 ? -1 : 1;
    }
    q.speed = q.y = 0;
    if (upper) this.settle(n, q); else this.slide(n, q);
    q.loose = Math.max(0, q.loose - dt * 1.1);
    if (!q.loose) q.way = 0;
  }
  slide(n, q) {   // Down the side of the heap
    const first = q.way || 1, way = [first, -first].find(w => this.free(q.i + w, q.j) && this.free(q.i + w, q.j + 1));
    if (way && Math.random() < (this.free(q.i + way, q.j + 2) ? 18 : 16 * q.loose * q.loose) / 60) this.shift(n, q, way, .45);
  }
  settle(n, q) {   // Toward the middle of the upper half, where the sand sinks, and only on top of the sand there
    const way = -Math.sign(q.i);
    if (way && this.free(q.i + way, q.j) && !this.taken(q.i + way, q.j - 1) && Math.random() < (q.j === -1 || this.free(q.i + way, q.j + 1) ? 7 : 2.5) / 60) this.shift(n, q, way, .2);
  }
  shift(n, q, way, glow) { this.put(n, q.i + way, q.j); q.way = way; q.glow = Math.max(q.glow, glow); q.speed = 3; }
  // On the cover's mosaic. `since`: seconds after the wait, as one slanted row of light rolls over the record and leaves the cover behind it
  draw(canvas, glass, since) {
    const S = LAMP.size, p = LAMP.pitch, c = sized(canvas, S, S, 3), still = lessMotion.matches, front = since === undefined || still ? -1e9 : -15 + since * 31, back = front - 9;
    const base = since !== undefined && still ? Math.max(0, 1 - since / .4) : 1, dark = new Path2D(), plain = new Path2D(), lit = [];
    for (const l of LAMPS) {
      const passed = l.along < back, [x, y, a] = lampBox(l);
      let v = this.lamps[l.k];
      if (still && v > .55) v = .42;   // The sand changes sides, and nothing flashes
      if (passed) v = Math.max(0, .62 - (back - l.along) * .17);
      else if (l.along < front) v = 1;
      else if (l.along < front + 1.6) v = Math.max(v, .5);
      if (!passed) { dark.rect(...lampBox(l, 0).slice(0, 2), p + .3, p + .3); if (v < 1) plain.roundRect(x, y, a, a, p * .18); }
      if (v > .03) lit.push([x, y, a, v]);
    }
    c.globalAlpha = base; c.fillStyle = '#050607'; c.fill(dark);
    c.save(); c.clip(plain); c.imageSmoothingEnabled = false; c.drawImage(glass, S / 2 - 12.5 * p, S / 2 - 12.5 * p, 25 * p, 25 * p); c.restore();
    for (const [x, y, a, v] of lit) if (v > .18) { c.globalAlpha = base * v * v * .8; c.drawImage(HALO, x - p * .467, y - p * .467, p * 1.8, p * 1.8); }
    c.fillStyle = '#f4fcfe';
    for (const [x, y, a, v] of lit) { c.globalAlpha = base * v; c.beginPath(); c.roundRect(x, y, a, a, p * .18); c.fill(); }
  }
}

// ── The moving mosaics while something is done to a deck's sound ──
// Only a picture of what the engine does: they draw the real movement, the real repeats and the real filter
const NEEDLE = Math.atan2(70.4 - 88, 132 - 88), TAU = 2 * Math.PI;   // Seen from the middle of the record: clockwise from the right
const around = x => (x %= TAU) < 0 ? x + TAU : x;
const lampNoise = (i, tick, n) => { const x = Math.sin(i * 127.1 + tick % 1000 * 311.7 + n * 74.7) * 43758.5453; return x - Math.floor(x); };
class CoverEffects {
  static DETENT = .02; static SILENCE = .003; static TRACE = .6; static ARM = .13; static RING = 1.1;
  light = new Float32Array(625); edge = new Float32Array(625); covered = new Uint8Array(625); fade = 0; traces = []; rings = []; last = null;
  // Whether something is being done that shows, or its light is still going out
  static doing = s => s.touching || s.spinning || Math.abs(s.filter) >= CoverEffects.DETENT || s.echoMix > 0 && s.peak > CoverEffects.SILENCE;
  get dark() { return this.fade < .01 && !this.covered.some(Boolean) && !this.light.some(Boolean) && !this.edge.some(Boolean); }
  get over() { return this.dark && !this.traces.length && !this.rings.length && !this.repeat; }
  // s: { turned: turns of the record so far, speed: 1 = normal, touching, spinning, peak, filter: -1…1, beat: 0…1, echoMix, echoFeedback, echoTime }
  advance(t, s) {
    const dt = t - this.last;
    if (this.last === null || dt >= 1 || dt < 0) return this.restart(t, s);
    if (!dt) return;
    this.last = t;
    for (let k = 0; k < 625; k++) { this.light[k] = Math.max(0, this.light[k] - 5 * dt); this.edge[k] = Math.max(0, this.edge[k] - 9 * dt); }
    this.loudest = Math.max(s.peak, this.loudest * Math.exp(-dt / 20), .05);   // Lately: a player that is turned down draws like any other
    if (!(s.still ?? lessMotion.matches)) { this.scratch(t, dt, s); this.echo(t, s); }
    this.filter(t, s);
    this.turned = s.turned;
    const mean = LAMPS.reduce((a, l) => a + this.light[l.k], 0) / LAMPS.length;
    this.fade += (Math.min(1, 9 * mean) - this.fade) * (1 - .7 ** (dt * 30));
    if (this.fade < .01 && !mean) this.fade = 0;
  }
  restart(t, s) {
    Object.assign(this, { last: t, turned: s.turned, pull: 0, loud: s.peak, loudest: Math.max(s.peak, .05), traces: [], rings: [], line: 0, heard: 0, repeat: 0, fade: 0 });
    this.light.fill(0); this.edge.fill(0);
    this.filter(t, s);
  }
  // The needle writes light onto the record, which carries it away; or, on a Spin, two arms fly round
  scratch(t, dt, s) {
    this.traces = this.traces.filter(x => t - x.at < CoverEffects.TRACE);
    if (s.spinning) { this.traces = []; if (-s.speed > .9) this.arms(s.turned, -s.speed); return; }
    const way = s.turned - this.turned, jumped = Math.abs(way) > 30 * dt / 1.8;   // A jump to somewhere else in the song is not a way the record turned
    this.loud = Math.max(s.peak, this.loud * Math.exp(-dt / .08));
    if (!s.touching) this.pull = 0; else if (!jumped) this.pull += (way * 1.8 / dt - this.pull) * (1 - Math.exp(-dt / .05));
    if (Math.abs(this.pull) > .35 && way && !jumped) this.traces.push({ at: t, from: this.turned, to: s.turned, loud: Math.min(1, this.loud / this.loudest), power: Math.min(1, Math.max(0, .25 + (Math.abs(this.pull) - .4) / 1.8)) });
    for (const x of this.traces) {
      const v = Math.min(1, 1.7 * x.power * (1 - (t - x.at) / CoverEffects.TRACE) ** .9), half = (.15 + .26 * x.loud) * LAMP.edge;
      const a = NEEDLE + (s.turned - x.from) * TAU, b = NEEDLE + (s.turned - x.to) * TAU, low = Math.min(a, b), span = Math.abs(a - b);   // The needle went from one angle to the other; now those have turned on
      for (const l of LAMPS) {
        if (Math.abs(l.r - .63 * LAMP.edge) > half || this.light[l.k] >= v) continue;
        const own = .5 / Math.max(1, l.r);   // Half a lamp, as an angle
        if (span + 2 * own >= TAU || around(l.angle - low + own) <= span + 2 * own) this.light[l.k] = v;
      }
    }
  }
  arms(turned, speed) {
    const power = Math.min(1, (speed - .6) / 3), rate = speed * TAU / 1.8;   // Backward, so counterclockwise
    for (const l of LAMPS) {
      const own = .6 / Math.max(1, l.r), behind = around(l.angle - NEEDLE - turned * TAU - .021 * 92 * l.r / LAMP.edge + own) % Math.PI;   // Bent back: the farther out, the later
      this.light[l.k] = Math.max(this.light[l.k], power * Math.max(0, 1 - Math.max(0, behind - 2 * own) / rate / CoverEffects.ARM));
    }
  }
  // A ring from the middle out with each repeat, as strong as the repeat is
  echo(t, s) {
    this.rings = this.rings.filter(r => t - r.born < CoverEffects.RING);
    if (!s.echoMix) { this.rings = []; this.line = this.heard = this.repeat = 0; return; }
    if (s.peak > CoverEffects.SILENCE) this.heard = Math.max(this.heard, s.peak / this.loudest);
    if (this.repeat) {
      if (t >= this.repeat) {
        this.line = Math.min(1, this.heard + s.echoFeedback * this.line); this.heard = 0;
        if (this.line > .03) { this.rings.push({ born: this.repeat, strength: this.line * Math.min(1, 2 * s.echoMix) }); this.repeat = Math.max(this.repeat + s.echoTime, t); }
        else this.line = this.repeat = 0;
      }
    } else if (this.heard) this.repeat = t + s.echoTime;
    if (this.traces.length || s.spinning) return;   // The hand comes first
    for (const ring of this.rings) {
      const age = t - ring.born, front = age * 1.17 * LAMP.edge, power = ring.strength * Math.min(1, Math.max(0, 1 - (age - .75) / .35));
      for (const l of LAMPS) {
        const q = front - l.r, v = power * (Math.abs(q) <= .5 ? 1 : q > 0 ? Math.max(0, .45 * (1 - q / (.32 * LAMP.edge))) : 0);
        if (v > this.light[l.k]) this.light[l.k] = v;
      }
    }
  }
  // The cover is the sound, its highs at the top: the mosaic covers what the filter takes away
  filter(t, s) {
    const w = Math.abs(s.filter);
    if (w < CoverEffects.DETENT) return this.covered.fill(0);
    const moves = !(s.still ?? lessMotion.matches) && s.peak > CoverEffects.SILENCE && Math.abs(s.speed) > .05, beat = (s.beat - 1) ** 2, tick = Math.floor(t * 10);
    const edges = Array.from({ length: 25 }, (_, n) => -11.1 + 16 * w - (moves ? (1.6 * lampNoise(n - 12, tick, 1) + 1.3 * beat * lampNoise(n - 12, tick, 2)) * Math.min(1, 3 * w) : 0));
    for (const l of LAMPS) {
      const y = s.filter < 0 ? l.j : -l.j, edge = edges[l.i + 12], v = y >= edge ? 0 : y + 1 >= edge ? .95 : y + 2 >= edge ? .4 : 0;
      this.covered[l.k] = y < edge;
      if (v > this.edge[l.k]) this.edge[l.k] = v;
    }
  }
  static pictures = [0, 1].map(() => { const c = layer(25).getContext('2d'); return { c, d: c.createImageData(25, 25) }; });
  static scale = 3;
  static work = layer(LAMP.size * 3);
  static cells = (() => {   // Every lamp's shape
    const g = layer(LAMP.size * 3), c = g.getContext('2d'); c.scale(3, 3);
    for (const l of LAMPS) { const [x, y, a] = lampBox(l); c.beginPath(); c.roundRect(x, y, a, a, LAMP.pitch * .18); c.fill(); }
    return g;
  })();
  draw(canvas, copy, turned) {
    const [gaps, lamps] = CoverEffects.pictures, a = -turned * TAU, cos = Math.cos(a), sin = Math.sin(a), scale = COPY / 2 / LAMP.edge;
    for (const l of LAMPS) {
      const k = l.k, v = Math.max(this.light[k], this.edge[k]), there = Math.max(this.fade, this.covered[k] ? 1 : Math.min(1, this.edge[k] * 3));
      const x = (l.i * cos - l.j * sin) * scale + COPY / 2 - .5, y = (l.i * sin + l.j * cos) * scale + COPY / 2 - .5;   // Where on the cover the lamp is right now
      const x0 = Math.min(COPY - 2, Math.max(0, Math.floor(x))), y0 = Math.min(COPY - 2, Math.max(0, Math.floor(y))), fx = Math.min(1, Math.max(0, x - x0)), fy = Math.min(1, Math.max(0, y - y0));
      const bright = (this.covered[k] ? .3 : .42) + .7 * v, white = .42 * v * v, at = (y0 * COPY + x0) * 3;
      for (let n = 0; n < 3; n++) {
        const color = (copy[at + n] * (1 - fx) + copy[at + 3 + n] * fx) * (1 - fy) + (copy[at + COPY * 3 + n] * (1 - fx) + copy[at + COPY * 3 + 3 + n] * fx) * fy;
        lamps.d.data[k * 4 + n] = Math.min(255, color * bright) * (1 - white) + 250 * white;
        gaps.d.data[k * 4 + n] = 5 + n;
      }
      lamps.d.data[k * 4 + 3] = gaps.d.data[k * 4 + 3] = 255 * there;
    }
    // The lamps and what lies between them, side by side and not one over the other: while the mosaic comes or goes, both are see-through
    const S = LAMP.size, out = sized(canvas, S, S, 3), g = CoverEffects.work, c = g.getContext('2d'), side = 25 * LAMP.pitch * 3, from = (g.width - side) / 2;
    for (const [p, how] of [[gaps, 'destination-out'], [lamps, 'destination-in']]) {
      p.c.putImageData(p.d, 0, 0);
      c.globalCompositeOperation = 'copy'; c.imageSmoothingEnabled = false; c.drawImage(p.c.canvas, from, from, side, side);
      c.globalCompositeOperation = how; c.drawImage(CoverEffects.cells, 0, 0);
      out.drawImage(g, 0, 0, S, S);
    }
  }
}

// ── The warm-up record on Deck B ──
// While Deck A waits there is a needle drop, crackle and drums to hear, and this is the record they come from (WarmUp.swift)
class WarmUp {
  constructor() { Object.assign(this, { time: 0, speed: 0, turns: 0, ended: false, up: true }); }
  advance(dt, sounds) {   // sounds: the crackle or the drums can still be heard
    this.time += dt;
    if (this.time >= .2 && !this.ended) this.up = false;   // The arm hops: up, and down again with the sound of the needle
    if (!sounds && !this.ended) { this.ended = this.up = true; this.time = 0; }
    this.speed = Math.max(0, Math.min(1, this.speed + (this.ended ? -dt / 1.3 : dt / .7)));
    this.turns += this.speed * dt / 1.8;
    return !(this.ended && this.time >= 1.3);   // Until it has run down
  }
}
// Plain vinyl with a white label, like a DJ's own pressing. Only the label turns, as nothing else on it would show that it does
function warmUpFace() {
  // The light on the grooves, clockwise from the right, in slices of three degrees
  const slices = [[.03, .125, .22, .09], [.5, .625, .75, .15], [0, .08, .2, .03]].map(([from, top, to, most]) => Array.from({ length: 120 }, (_, n) => (n + .5) / 120).filter(x => x > from && x < to).map(x => {
    const o = most * (x < top ? (x - from) / (top - from) : (to - x) / (to - top)), at = y => `${(92.6 * Math.cos(y * TAU)).toFixed(2)} ${(92.6 * Math.sin(y * TAU)).toFixed(2)}`;
    return `<path d="M0 0L${at(x - 1 / 240)}A92.6 92.6 0 0 1 ${at(x + 1 / 200)}Z" fill="#fff" fill-opacity="${o.toFixed(4)}"/>`;
  }).join('')).join('');
  const r = 20.6;
  return `<g transform="translate(88 88) scale(.799)"><circle r="92.6" fill="#0b0c0d"/><circle r="52" fill="none" stroke="#1b1d1f" stroke-width="1.6"/><circle r="71" fill="none" stroke="#1b1d1f" stroke-width="1.6"/>${slices}`
    + `<g class="label"><circle r="33" fill="#dfe3e3"/><circle r="31.2" fill="none" stroke="#000" stroke-opacity=".13" stroke-width=".7"/><circle r="15" fill="none" stroke="#000" stroke-opacity=".13" stroke-width=".7"/>`
    + `<path id="aroundlabel" d="M0 ${-r}A${r} ${r} 0 0 1 0 ${r}A${r} ${r} 0 0 1 0 ${-r}" fill="none"/><text transform="rotate(-62)" font-family="-apple-system,BlinkMacSystemFont,Inter,sans-serif" font-size="9.4" font-weight="700" fill="#17191a"><textPath href="#aroundlabel" textLength="${(TAU * r - 2.6).toFixed(1)}">Warm-up • Nightshift •</textPath></text><circle r="2.6"/></g></g>`;
}
