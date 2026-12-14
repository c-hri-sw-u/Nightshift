// Nightshift's console, redrawn for the web from the app's SwiftUI source (ConsoleView, Skin, PlatterView).
// One CSS pixel here is one point there; the page scales the whole panel.
const OFF = '#e6e3db', TINT = ['var(--orange)', 'var(--ice)'];
const CUES = ['var(--orange)', '#f5cc6b', '#85e0b3', '#bd9efa'];
let uid = 0;

// An arc of a circle, `from` to `to` in turns, clockwise from the top
function arc(c, r, from, to) {
  const a = Math.min(from, to), b = Math.min(Math.max(from, to), a + 0.9999);
  const p = t => `${(c + r * Math.sin(t * 2 * Math.PI)).toFixed(2)} ${(c - r * Math.cos(t * 2 * Math.PI)).toFixed(2)}`;
  return b - a < 0.001 ? '' : `M${p(a)}A${r} ${r} 0 ${b - a > 0.5 ? 1 : 0} 1 ${p(b)}`;
}

// The island's black shape: flared top corners that meet the screen's edge, rounded bottom ones (NotchShape)
function notchShape(w, h, t, b) {
  return `<svg class="shape" viewBox="0 0 ${w} ${h}" aria-hidden="true"><path d="M${-t} 0Q0 0 0 ${t}V${h - b}Q0 ${h} ${b} ${h}H${w - b}Q${w} ${h} ${w} ${h - b}V${t}Q${w} 0 ${w + t} 0Z"/></svg>`;
}

// The menu bar icon (MenuBarIcon.swift); with a cover, the record is a picture disc, as in the collapsed island
function mark(size, cover, angle = 0) {
  const ring = [6.8, 4.9, 4.2, 1.4].map(r => `M${7.3 - r} 9a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0`).join('');
  const id = 'm' + uid++;
  const disc = cover
    ? `<clipPath id="${id}"><circle cx="7.3" cy="9" r="6.8"/></clipPath><g transform="rotate(${angle} 7.3 9)"><svg x=".5" y="2.2" width="13.6" height="13.6" viewBox="0 0 100 100"><clipPath id="${id}b"><circle cx="50" cy="50" r="50"/></clipPath><g clip-path="url(#${id}b)">${cover}</g></svg></g><circle cx="7.3" cy="9" r="4.5" fill="none" stroke="#000" stroke-opacity=".5" stroke-width=".7"/><circle cx="7.3" cy="9" r="6.5" fill="none" stroke="${OFF}" stroke-opacity=".55" stroke-width=".6"/><circle cx="7.3" cy="9" r="1.4"/>`
    : `<path fill-rule="evenodd" fill="currentColor" d="${ring}"/>`;
  return `<svg width="${size}" height="${size}" viewBox="0 0 18 18" aria-hidden="true">${disc}<path d="M15.3 5.4Q17 9 15.3 12.6" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round"/></svg>`;
}

function platter(k, deck) {
  const id = 'p' + uid++, D = 160;   // The record's diameter, in a 176 well
  let grooves = '';
  for (let r = D * 0.2; r < D / 2 - 2; r += 2.5) grooves += `<circle cx="88" cy="88" r="${r}"/>`;
  const face = deck.cover
    ? `<svg x="8" y="8" width="160" height="160" viewBox="0 0 100 100"><clipPath id="${id}c"><circle cx="50" cy="50" r="50"/></clipPath><g clip-path="url(#${id}c)">${deck.cover}<rect width="100" height="100" opacity=".12"/></g></svg><circle cx="88" cy="88" r="8.8" fill="#0e0e0e"/>`
    : `<path d="M88 14.4V161.6" stroke="#fff" stroke-opacity=".13"/><circle cx="88" cy="88" r="28.8" fill="#1d1d1d"/>`;
  return `<svg class="platter" viewBox="0 0 176 176" role="img" aria-label="Deck ${'AB'[k]}'s record: ${deck.title}">
    <defs><linearGradient id="${id}l" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".09"/><stop offset=".5" stop-color="#fff" stop-opacity="0"/></linearGradient>
    <linearGradient id="${id}w" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#000"/><stop offset="1" stop-color="#fff" stop-opacity=".08"/></linearGradient></defs>
    <circle cx="88" cy="88" r="87.5" fill="#0b0b0d" stroke="url(#${id}w)"/>
    <circle cx="88" cy="88" r="84.5" fill="none" stroke="#fff" stroke-opacity=".07" stroke-width="1.5"/>
    <path d="${arc(88, 84.5, 0, deck.arc)}" fill="none" stroke="${OFF}" stroke-opacity=".85" stroke-width="1.5" stroke-linecap="round"/>
    <circle cx="88" cy="88" r="80" fill="#0e0e0e"/>
    <g class="face" transform="rotate(${deck.angle} 88 88)">${face}</g>
    <g fill="none" stroke="#fff" stroke-opacity=".035" stroke-width=".5">${grooves}</g>
    <circle cx="88" cy="88" r="80" fill="url(#${id}l)"/>
    <circle cx="88" cy="88" r="2.5" fill="${OFF}"/>
    <path d="M163.7 14.1L132 70.4" stroke="#9e9e9e" stroke-width="1.5" stroke-linecap="round"/>
    <circle cx="163.7" cy="14.1" r="8.1" fill="#343438" stroke="#fff" stroke-opacity=".12"/><circle cx="163.7" cy="14.1" r="1.5" fill="#9e9e9e"/>
    <rect x="128" y="62.9" width="8" height="15" rx="1.5" fill="#343438" stroke="#fff" stroke-opacity=".18" stroke-width=".5" transform="rotate(30 132 70.4)"/>
  </svg>`;
}

// value 0…1 over 270 degrees; `from` is where the lit arc starts (0.5 for a knob with a centre)
function knob(label, value, { from = 0.5, tint = OFF, kill = false } = {}) {
  const turn = v => v * 0.75 - 0.375;
  const ring = (a, b, c, o = 1) => `<path d="${arc(10.5, 10.5, turn(a) + 1, turn(b) + 1)}" fill="none" stroke="${c}" stroke-opacity="${o}" stroke-width="1.5" stroke-linecap="round"/>`;
  return `<div class="knob"><svg viewBox="0 0 21 21">${ring(0, 1, '#fff', .09)}${value === from ? '' : ring(from, value, tint)}<circle cx="10.5" cy="10.5" r="6.7" fill="#343438" stroke="#fff" stroke-opacity=".08" stroke-width=".7"/><path d="M10.5 5.2v4" stroke="${OFF}" stroke-width="1.5" stroke-linecap="round" transform="rotate(${-135 + 270 * value} 10.5 10.5)"/></svg><span class="${kill ? 'kill' : ''}">${label}</span></div>`;
}

const cap = (x, y, w, h, vertical) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="3" fill="#dcd9d1"/><path d="${vertical ? `M${x + 2.5} ${y + h / 2}h${w - 5}` : `M${x + w / 2} ${y + 2.5}v${h - 5}`}" stroke="#000" stroke-opacity=".45"/>`;

function vfader(value, tint) {   // 0…1.5, unity at 1
  const travel = 90, f = value / 1.5, y = v => 94.5 - travel * v;
  return `<div class="vf"><svg viewBox="0 0 26 99"><path d="M-2 ${y(2 / 3)}h5M23 ${y(2 / 3)}h5" stroke="#fff" stroke-opacity=".3"/><rect x="10" width="6" height="99" rx="3" fill="#0b0b0d"/><path d="M13 94.5V${y(f)}" stroke="${tint}" stroke-width="2" stroke-linecap="round"/>${cap(4, y(f) - 4.5, 18, 9, true)}</svg>VOL</div>`;
}

const loopIcon = '<svg width="8" height="8" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M2 8V6.5A2.5 2.5 0 0 1 4.5 4H13M10.5 1.5L13 4l-2.5 2.5M14 8v1.5a2.5 2.5 0 0 1-2.5 2.5H3M5.5 14.5L3 12l2.5-2.5"/></svg>';
const key = (t, on, tint, cls = '') => `<div class="k ${cls} ${on ? 'on' : ''}" style="--t:${tint}">${t}</div>`;

function deckUnit(k, d) {
  const t = TINT[k];
  return `<div class="plate deck"><div>${platter(k, d)}
      <div class="read"><span class="out well" style="color:${d.leftColor}">${d.left}</span><span class="out well">${d.bpm.toFixed(1)} BPM</span></div></div>
    <div class="col">
      <div class="title"><i class="led" style="background:${t};box-shadow:0 0 4px ${t}"></i>DECK ${'AB'[k]}</div>
      <div class="pads">${[0, 1, 2, 3].map(i => `<div class="pad ${d.cues[i] ? 'lit' : ''}">${i + 1 + k * 4}<i class="led" ${d.cues[i] ? `style="background:${CUES[i]};box-shadow:0 0 3px ${CUES[i]}"` : ''}></i></div>`).join('')}</div>
      <div class="r2">${key('PLAY', d.playing, 'var(--green)')}${k ? key('NEXT', d.next, t) : key('LIVE', false, 'var(--green)')}</div>
      <div class="r2">${key('SPIN', false, t)}${key('SYNC', d.sync, t)}</div>
      <div class="r2">${key('SLIP', d.slip, t)}${key('REV', false, t)}</div>
      <div class="r2 tight">${key('÷2', false, t, 'sm')}${key(loopIcon + '4', d.loop, t)}${key('×2', false, t, 'sm')}</div>
      <div class="r2 tight" style="padding-top:2px">${key('−', false, t, 'sm')}<div style="flex:1">${knob('PITCH', 0.5 + d.pitch / 16, { tint: t })}</div>${key('+', false, t, 'sm')}</div>
    </div>
    <div class="strip">${d.title}<span>${d.artist}</span></div></div>`;
}

function mixer(m) {
  const eq = (v, t) => `<div class="eq">${['HI', 'MID', 'LOW'].map((l, i) => knob(l, v[i], { tint: t, kill: true })).join('')}</div>`;
  const meter = l => `<span>${Array.from({ length: 17 }, (_, i) => `<i class="${l * 17 > i ? (i > 14 ? 'hot' : 'on') : ''}"></i>`).join('')}</span>`;
  const cx = 9 + 124 * m.cross;
  return `<div class="plate mixer"><div class="chan">${eq(m.eqA, TINT[0])}${vfader(m.volA, TINT[0])}
      <div class="mt"><div class="well">${m.levels.map(meter).join('')}</div><em><span>A</span><span>M</span><span>B</span></em></div>
      ${vfader(m.volB, TINT[1])}${eq(m.eqB, TINT[1])}</div>
    <div class="fx">${knob('FILTER', m.filterA, { tint: TINT[0] })}${knob('ECHO', m.echo, { from: 0 })}${knob('½ BEAT', .34, { from: 0 })}${knob('FDBK', .5, { from: 0 })}${knob('FILTER', m.filterB, { tint: TINT[1] })}</div>
    <canvas class="wave" width="680" height="104"></canvas>
    <div class="xf"><span style="color:${TINT[0]}">A</span><svg viewBox="0 0 142 22"><rect y="7" width="142" height="8" rx="4" fill="#0b0b0d"/><path d="M71 7v8" stroke="#fff" stroke-opacity=".25"/>${cap(cx - 9, 0, 18, 22, false)}</svg><span style="color:${TINT[1]}">B</span></div>
    <div class="curve"><span style="color:#808080b3">SMOOTH</span><i class="well"></i>CUT</div></div>`;
}

const chevron = '<svg width="7" height="5" viewBox="0 0 8 5" fill="none" stroke="#808080" stroke-width="1.5" stroke-linecap="round"><path d="M1 1l3 3 3-3"/></svg>';
const pin = '<svg width="11" height="13" viewBox="0 0 11 13" fill="none" stroke="#8c8c8c" stroke-linejoin="round" stroke-linecap="round"><path d="M3 .8h5M3.7.800v4L1.5 7.5h8L7.3 4.8v-4M5.5 7.5v4.5"/></svg>';

function consolePanel(s) {
  return `<div class="panel">${notchShape(778, 286, 10, 24)}
    <div class="head"><div><span class="src"><i></i>Jukebox ${chevron}</span><span class="status">Capturing Jukebox (48000 Hz).</span></div>
      <div><span class="out well" style="font-size:7.5px">MIX ${chevron}</span><span class="out well" style="color:#808080">DELAY ${s.delay}s</span><span style="font:500 9px var(--mono);color:var(--red)">Stop</span>${pin}</div></div>
    <div class="row3">${deckUnit(0, s.a)}${mixer(s.mix)}${deckUnit(1, s.b)}</div></div>`;
}

const island = (cover, angle) => `<div class="island">${notchShape(258, 34, 6, 10)}<span class="ear" style="position:relative">${mark(20.7, cover, angle)}</span><span class="ear meter3" style="position:relative"><i style="height:9px"></i><i style="height:12px"></i><i style="height:7px"></i></span></div>`;

// Both decks' waveforms, as WaveformView draws them: 6 seconds across, played dimmer than what is coming
function drawWave(canvas, lanes) {
  const c = canvas.getContext('2d'), W = 170, H = 26, laneH = 11.5;
  c.setTransform(4, 0, 0, 4, 0, 0);
  c.clearRect(0, 0, W, H);
  lanes.forEach((l, i) => {
    const top = i * (laneH + 3), mid = top + laneH / 2, beat = 60 / l.bpm, at = x => l.t + (x - W / 2) / W * 6;
    c.fillStyle = l.rgb + '2e'; c.fillRect(0, mid - .25, W, .5);
    for (let x = 1; x < W - 1; x += 1.5) {
      const t = at(x);
      if (t < 0) continue;
      const h = Math.min(4.75, l.peak(t / beat) * 4.5);
      c.fillStyle = l.rgb + (x < W / 2 ? '38' : '99');
      if (h > .3) c.fillRect(x, mid - h, .7, h * 2);
    }
    c.fillStyle = OFF + '4d';
    for (let b = Math.ceil(at(0) / beat); b * beat < at(W); b++) {
      const x = (b * beat - l.t) / 6 * W + W / 2;
      if (b >= 0) { c.fillRect(x - .3, top, .6, 2); c.fillRect(x - .3, top + laneH - 2, .6, 2); }
    }
  });
  c.fillStyle = OFF + '8c'; c.fillRect(W / 2 - .5, 0, 1, H);
}
