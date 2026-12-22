// Cells of light, as the app draws them (Metal.swift): words, digits, the level meter and the sand on a waiting record.
const LIGHT = '#f8fdff', WARN = '#ff7a45';

// ── Letters, ten cells high: Fusion Pixel, SIL Open Font License (fonts/FusionPixel-OFL.txt), by tools/pixel-font.py ──
const GLYPHS = Object.fromEntries(/*font*/"!005u0000 \"000600060000 #247u247u2400 $2c4ifv4i3400 %044a340g2c522000 &304s4i5c205g00 '00060000 (001o66810000 )0081661o0000 *180g3s0g1800 +0g0g3s0g0g00 ,g0c00000 -0g0g0g0g0g00 .00400000 /c03g0c0300 03s4i4a3s00 100447u4000 264524i4c00 324424i3c00 43g2c227u00 54u4i4i3200 63s4i4i3400 702027i0e00 83c4i4i3c00 92c4i4i3s00 :00480000 ;g0c80000 <0g182400 =181818181800 >24180g00 ?0402520i0c00 @7s82biaa3s00 A601o161o6000 B7u4i4i4i3c00 C3s4242422400 D7u4242423s00 E7u4i4i4i4200 F7u0i0i0i0200 G3s4242527400 H7u0g0g0g7u00 I427u4200 J3040403u00 K7u0g18244200 L7u40404000 M7u0c1g601g0c7u00 N7u0c0g307u00 O3s4242423s00 P7u0i0i0i0c00 Q3s4252225s00 R7u0i0i1i6c00 S2c4i4i4i3400 T02027u020200 U3u4040403u00 V061o601o0600 W1u601g0e1g601u00 X66180g186600 Y060o700o0600 Z62524i4a4600 [00fv81810000 \\030c3gc000 ]008181fv0000 ^04020400 _g0g0g0g000 `0002040000 a2058587g00 b7u48483g00 c3g48482g00 d3g48487u00 e3g58581g00 f087s0a0a00 g3gk8k8fo00 h7u08087g00 i487q4000 jg8g8fq00 k7u102g4800 l027u4000 m7o087g087g00 n7o08087g00 o3g48483g00 pvo48483g00 q3g4848vo00 r7o0g080800 s4g58582800 t083u484800 u3o40407o00 v0o3040300o00 w1o601o601o00 x482g102g4800 ygoj0c0300o00 z68584o4800 {000g7e81810000 |00fv0000 }0081817e0g0000 ~0g080g100g00 ’000b0700000000000000 ±4g4g7s4g4g00 ½8i4v2g100g08ckai9100 ÷0g0g2k0g0g00 ×24180g182400 −fv8080808080808080fv ·000000001g1g00000000"/*end*/.split(' ').map(g => [g[0], g.slice(1).match(/../g).map(c => parseInt(c, 32))]));
GLYPHS[' '] = [0, 0, 0, 0];
const columns = text => [...text].flatMap(c => GLYPHS[c] || GLYPHS['?']);
// The readouts' digits, three cells by five
const DIGITS = { 0: 'vhv', 1: '9v1', 2: 'nlt', 3: 'llv', 4: 's4v', 5: 'tln', 6: 'vln', 7: 'ggv', 8: 'vlv', 9: 'tlv', ':': 'a', '.': '1', '−': '444' };
const digitColumns = text => [...text].flatMap((c, i) => [...i ? [0] : [], ...[...DIGITS[c]].map(d => { const v = parseInt(d, 32); return [0, 1, 2, 3, 4].reduce((s, y) => s | (v >> 4 - y & 1) << y, 0); })]);

// The cells of `cols` that are on, as one path
function cellPath(cols, rows, pitch, cell, x0, y0, all) {
  const p = new Path2D();
  cols.forEach((c, x) => { for (let y = 0; y < rows; y++) if (all || c >> y & 1) p.rect(x0 + x * pitch, y0 + y * pitch, cell, cell); });
  return p;
}
// A canvas of so many points, and its context in points; four pixels to a point, as the panel is shown larger than it is
function sized(canvas, w, h, k = 4) {
  if (canvas.width !== Math.round(w * k) || canvas.height !== Math.round(h * k)) { canvas.width = Math.round(w * k); canvas.height = Math.round(h * k); canvas.style.width = w + 'px'; canvas.style.height = h + 'px'; }
  const c = canvas.getContext('2d');
  c.setTransform(k, 0, 0, k, 0, 0); c.clearRect(0, 0, w, h);
  return c;
}
function shine(c, path, color, alpha, halo) {   // Lit cells, with a little light round them
  c.fillStyle = color;
  c.save(); c.globalAlpha = alpha * halo; c.shadowColor = color; c.shadowBlur = 8; c.fill(path); c.restore();
  c.globalAlpha = alpha; c.fill(path); c.globalAlpha = 1;
}

// A song's name and its artist, dimmer, straight through the metal; what doesn't fit ends in "..."
const NAME = 1.35;
function fit(text, limit) {
  let cols = columns(text);
  for (let s = text; cols.length > limit && s; ) { s = s.slice(0, -1); cols = columns(s.trim() + '...'); }
  return cols;
}
function drawName(canvas, title, artist, quiet) {
  const is = title + '\n' + artist + quiet;
  if (canvas.is === is) return;
  canvas.is = is;
  canvas.setAttribute('aria-label', artist ? `${title}, ${artist}` : title);
  const W = 238, limit = Math.floor((W - 4) / NAME), c = sized(canvas, W, 16), name = fit(title, limit), left = limit - name.length - 5;
  shine(c, cellPath(name, 10, NAME, 1.33, 2, 1.2), LIGHT, quiet ? .43 : .85, .25);
  if (artist && left > 20) shine(c, cellPath(fit(artist, left), 10, NAME, 1.33, 2 + (name.length + 5) * NAME, 1.2), LIGHT, .43, .25);
}
// The deck's letter on the same cells, its strokes two wide
const LETTERS = [[126, 127, 9, 9, 127, 126], [127, 127, 73, 73, 127, 54]];
const drawLetter = (canvas, k) => shine(sized(canvas, 12, 16), cellPath(LETTERS[k], 7, NAME, 1.33, 2, 1.2 + NAME), LIGHT, .85, .25);

// A readout in its black window: digits, with the unlit cells faint behind them, or a word
function drawReadout(canvas, value, tone) {
  const is = value + tone;
  if (canvas.is === is) return;
  canvas.is = is;
  const digits = [...value].every(c => c in DIGITS), cols = digits ? digitColumns(value) : columns(value);
  const pitch = digits ? 2.1 : NAME, cell = digits ? 1.7 : 1.33, y = digits ? 3.4 : 1.9, rows = digits ? 5 : 10;
  const c = sized(canvas, cols.length * pitch - (pitch - cell) + 6.8, 17);
  if (digits) { c.fillStyle = '#191b1c'; c.fill(cellPath(cols, 5, pitch, cell, 3.4, y, true)); }
  shine(c, cellPath(cols, rows, pitch, cell, 3.4, y), tone === 'warn' ? WARN : LIGHT, tone === 'dim' ? .5 : 1, .45);
}

// ── Blasted metal: fine light and dark specks, two to a point ──
const speckle = strength => {
  const g = document.createElement('canvas'), n = 320; g.width = g.height = n;
  const c = g.getContext('2d'), d = c.createImageData(n, n);
  for (let i = 0; i < d.data.length; i += 4) { const v = Math.random() + Math.random() - 1; d.data[i] = d.data[i + 1] = d.data[i + 2] = v > 0 ? 255 : 0; d.data[i + 3] = Math.abs(v) * strength; }
  c.putImageData(d, 0, 0);
  return g;
};
const SPECKS = speckle(46);
document.documentElement.style.setProperty('--grain', `url(${speckle(20).toDataURL()})`);

// ── The level meter: A, the mix and B, in the bare metal ──
// A cell comes on at once; when it goes off it drops to a faint afterimage that is gone a beat later, so only the last
// hit shows. When a source starts, a slanted bar of light rolls over all the cells before the levels come up
const lessMotion = matchMedia('(prefers-reduced-motion:reduce)');
const METER = { w: 8, h: 19, pitch: 5, cell: 4.4, pad: 6, sweep: 1100 };
const uneven = Array.from({ length: METER.w * METER.h }, () => .84 + .16 * Math.random()), ghost = new Float32Array(METER.w * METER.h);
let meterAt = 0, meterOn = false, meterFrom = -1e9, meterDark = false;
function drawMeter(canvas, levels, running, beat, now) {   // levels: 0…1; beat: seconds
  const { w, h, pitch, cell, pad, sweep } = METER;
  if (!running && !meterOn && meterDark) return;
  if (running && !meterOn) { ghost.fill(0); meterFrom = lessMotion.matches ? -1e9 : now; }
  meterOn = running; meterDark = !running;
  const t = Math.min(1, (now - meterFrom) / sweep), front = -5 + 39 * (t < .5 ? 2 * t * t : 1 - 2 * (1 - t) ** 2);
  const up = Math.min(1, Math.max(0, ((now - meterFrom) / sweep - .95) * 3)), fade = Math.min(.1, Math.max(0, now - meterAt) / 1000) / beat;
  meterAt = now;
  const on = ghost.map((_, i) => {
    if (!running) return 0;
    const x = i % w, y = i / w | 0, v = x % 3 === 2 ? 0 : Math.min(1, Math.max(0, levels[x / 3 | 0] * up * h - (h - 1 - y)));
    return t < 1 ? Math.max(v, Math.exp(-(((x * 1.5 + y - front) / 1.9) ** 2))) : v;
  });
  const c = sized(canvas, w * pitch - (pitch - cell) + pad * 2, h * pitch - (pitch - cell) + pad * 2);
  const unlit = new Path2D(), at = (x, y) => x < 0 || y < 0 || x >= w || y >= h ? 0 : on[y * w + x];
  on.forEach((v, i) => {
    const x = i % w, y = i / w | 0, px = pad + x * pitch, py = pad + y * pitch;
    ghost[i] = running ? v >= ghost[i] ? v : Math.max(v, ghost[i] - fade) : 0;
    unlit.roundRect(px, py, cell, cell, .7);
    const lit = Math.max(.85 * v * uneven[i], .24 * ghost[i] * uneven[i], .05 * (at(x - 1, y) + at(x + 1, y) + at(x, y - 1) + at(x, y + 1)));
    if (lit < .004) return;
    c.globalAlpha = lit; c.fillStyle = LIGHT;
    c.drawImage(HALO, px - 2.6, py - 2.6, cell + 5.2, cell + 5.2);
    c.beginPath(); c.roundRect(px, py, cell, cell, .7); c.fill();
  });
  c.globalAlpha = 1; c.fillStyle = '#ffffff09'; c.fill(unlit);
  // The light comes through the metal, so the metal's grain shows in it
  c.globalCompositeOperation = 'destination-out'; c.setTransform(2, 0, 0, 2, 0, 0); c.fillStyle = c.createPattern(SPECKS, 'repeat'); c.fillRect(0, 0, canvas.width, canvas.height); c.globalCompositeOperation = 'source-over';
}
const HALO = (() => {
  const g = document.createElement('canvas'); g.width = g.height = 48;
  const c = g.getContext('2d'), r = c.createRadialGradient(24, 24, 8, 24, 24, 24);
  r.addColorStop(0, '#f8fdff73'); r.addColorStop(1, '#f8fdff00'); c.fillStyle = r; c.fillRect(0, 0, 48, 48);
  return g;
})();

// ── The wait before Deck A starts, as an hourglass (Sand.swift) ──
// The record is one grid of lamps. Grains drop from the top and heap up at the bottom, straight through the digits,
// which are the same lamps. The app's minute takes a few seconds here, so the sand comes that much thicker, but falls as fast
class Sand {
  static R = 11.22; static HALF = 12; static SIDE = 25; static GRAINS = 120;
  static index = (i, j) => (j + 12) * 25 + i + 12;
  constructor(seconds) { Object.assign(this, { seconds, time: 0, made: 0, grains: [], cells: new Int16Array(625).fill(-1), lamps: new Float32Array(625), digits: new Set(), shown: '' }); }
  free(i, j) { return Math.abs(i) < 12 && Math.abs(j) < 12 && (i * i + j * j <= 117 || j < -6 && Math.abs(i) < 6) && this.cells[Sand.index(i, j)] < 0; }
  put(n, i, j) { const g = this.grains[n]; this.cells[Sand.index(g.i, g.j)] = -1; g.i = i; g.j = j; this.cells[Sand.index(i, j)] = n; }
  advance(done, text) {   // How much of the wait is over, 0…1, and the time to show
    if (text !== this.shown) {
      this.shown = text; this.digits.clear();
      let x = -9;
      for (const ch of text) {
        const rows = Sand.GLYPHS[ch].split(' ');
        rows.forEach((r, y) => [...r].forEach((on, n) => { if (on === '1') this.digits.add(Sand.index(x + n, y - 5)); }));
        x += rows[0].length + 1;
      }
    }
    for (const goal = Math.min(1, done) * this.seconds; this.time + 1 / 60 <= goal; ) this.step();
  }
  step() {
    const dt = 1 / 60;
    this.time += dt;
    while (this.made < this.time / this.seconds * Sand.GRAINS) {
      const i = Math.round((Math.random() + Math.random() - 1) * 1.9);
      this.made++;
      if (!this.free(i, -11)) continue;
      this.cells[Sand.index(i, -11)] = this.grains.length;
      this.grains.push({ i, j: -11, y: 0, speed: 5, loose: 1, glow: 1, tone: .15 + Math.random() * .2, way: 0, pass: 0 });
    }
    this.pass = (this.pass || 0) + 1;
    for (let j = 11; j >= -11; j--) {   // From the bottom row up, so a column falls together
      const way = Math.random() < .5 ? 1 : -1;
      for (let n = -11; n < 12; n++) { const g = this.cells[Sand.index(n * way, j)]; if (g >= 0 && this.grains[g].pass !== this.pass) this.move(g); }
    }
    for (let k = 0; k < 625; k++) {   // On at once, off a little slower: that is a falling grain's tail
      const g = this.grains[this.cells[k]], want = this.digits.has(k) ? 1 : g ? g.tone + (1 - g.tone) * g.glow : 0, was = this.lamps[k];
      this.lamps[k] = want >= was ? want : Math.max(want, was - dt * (was > .5 ? 7 : 4));
    }
  }
  move(n) {
    const dt = 1 / 60, q = this.grains[n];
    q.pass = this.pass; q.glow = Math.max(0, q.glow - dt * 1.7);
    if (this.free(q.i, q.j + 1)) {
      q.speed = Math.min(30, q.speed + 48 * dt); q.y += q.speed * dt; q.glow = Math.max(q.glow, .8); q.loose = 1;
      while (q.y >= 1 && this.free(q.i, q.j + 1)) { this.put(n, q.i, q.j + 1); q.y--; }
      if (q.y >= 1) q.y = 0;
      return;
    }
    if (q.speed > 6) {   // It lands: a knock that loosens what lies around it
      for (let i = -2; i < 3; i++) for (let j = 0; j < 3; j++) if (Math.abs(q.i + i) < 12 && Math.abs(q.j + j) < 12) { const o = this.grains[this.cells[Sand.index(q.i + i, q.j + j)]]; if (o && o !== q) o.loose = Math.max(o.loose, .55 * Math.random() * q.speed / 25); }
      q.way ||= Math.random() < .5 ? -1 : 1;
    }
    q.speed = q.y = 0;
    const first = q.way || 1, way = [first, -first].find(w => this.free(q.i + w, q.j) && this.free(q.i + w, q.j + 1));
    if (way && Math.random() < (this.free(q.i + way, q.j + 2) ? 18 : 16 * q.loose * q.loose) * dt) { q.way = way; q.speed = 3; q.glow = Math.max(q.glow, .45); this.put(n, q.i + way, q.j); }
    q.loose = Math.max(0, q.loose - dt * 1.1);
    if (!q.loose) q.way = 0;
  }
  // `since`: seconds after the wait, as one slanted row of light rolls over the record and leaves the cover behind it
  draw(canvas, since) {
    const S = 148, c = sized(canvas, S, S, 3), pitch = S / 2 / Sand.R, front = since === undefined ? -1e9 : -15 + since * 31, back = front - 9;
    c.save(); c.beginPath(); c.arc(S / 2, S / 2, S / 2 - .4, 0, 7); c.clip();
    if (since !== undefined && lessMotion.matches) c.globalAlpha = Math.max(0, 1 - since / .4);
    const base = c.globalAlpha;
    for (const l of Sand.LAMPS) {
      const x = S / 2 + (l.i - .5) * pitch, y = S / 2 + (l.j - .5) * pitch, passed = !lessMotion.matches && l.along < back;
      let v = this.lamps[l.k];
      if (lessMotion.matches) { if (v > .4 && v < 1) v = .25; }   // The heap grows, and nothing falls
      else if (passed) v = Math.max(0, .62 - (back - l.along) * .17);
      else if (l.along < front) v = 1;
      else if (l.along < front + 1.6) v = Math.max(v, .5);
      if (!passed) { c.globalAlpha = base; c.fillStyle = '#050607'; c.fillRect(x, y, pitch + .3, pitch + .3); }
      if (passed && v < .03) continue;
      l.v = v;
    }
    for (const l of Sand.LAMPS) {
      const v = l.v; l.v = 0;
      if (v === undefined || !v && front > l.along) continue;
      const x = S / 2 + (l.i - .5) * pitch, y = S / 2 + (l.j - .5) * pitch;
      if (v > .18) { c.globalAlpha = base * v * v * .8; c.drawImage(HALO, x - pitch * .4, y - pitch * .4, pitch * 1.8, pitch * 1.8); }
      c.globalAlpha = base * Math.max(.035, v); c.fillStyle = '#f4fcfe';
      c.beginPath(); c.roundRect(x + pitch * .067, y + pitch * .067, pitch * .866, pitch * .866, pitch * .18); c.fill();
    }
    c.restore();
  }
  static GLYPHS = {
    0: '01110 10001 10011 10101 11001 10001 01110', 1: '00100 01100 00100 00100 00100 00100 01110', 2: '01110 10001 00001 00110 01000 10000 11111',
    3: '11110 00001 00001 01110 00001 00001 11110', 4: '00010 00110 01010 10010 11111 00010 00010', 5: '11111 10000 11110 00001 00001 10001 01110',
    6: '01110 10000 10000 11110 10001 10001 01110', 7: '11111 00001 00010 00100 01000 01000 01000', 8: '01110 10001 10001 01110 10001 10001 01110',
    9: '01110 10001 10001 01111 00001 00001 01110', ':': '0 1 0 0 0 1 0',
  };
  static LAMPS = Array.from({ length: 625 }, (_, k) => ({ i: k % 25 - 12, j: (k / 25 | 0) - 12, k })).filter(l => Math.hypot(l.i, l.j) < Sand.R + .6)
    .map(l => { const x = Math.sin(l.i * 127.1 + l.j * 311.7 + 17.3) * 43758.5453; return { ...l, v: 0, along: (l.i + l.j) * .7071 + (x - Math.floor(x)) * 2.4 }; });   // Uneven, so the light's edge is not a ruler's
}
Sand.SWEEP = 1.4;
