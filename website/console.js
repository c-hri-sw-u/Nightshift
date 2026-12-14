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
    ? `<clipPath id="${id}"><circle cx="7.3" cy="9" r="6.8"/></clipPath><g transform="rotate(${angle} 7.3 9)"><svg x=".5" y="2.2" width="13.6" height="13.6" viewBox="0 0 100 100"><clipPath id="${id}b"><circle cx="50" cy="50" r="50"/></clipPath><g clip-path="url(#${id}b)">${cover}</g></svg><path d="M7.3 2.05v2.2" stroke="#000" stroke-width="1.04"/></g><circle cx="7.3" cy="9" r="4.5" fill="none" stroke="#000" stroke-opacity=".5" stroke-width=".7"/><circle cx="7.3" cy="9" r="6.5" fill="none" stroke="${OFF}" stroke-opacity=".55" stroke-width=".6"/><circle cx="7.3" cy="9" r="1.4"/>`
    : `<path fill-rule="evenodd" fill="currentColor" d="${ring}"/>`;
  return `<svg width="${size}" height="${size}" viewBox="0 0 18 18" aria-hidden="true">${disc}<path d="M15.3 5.4Q17 9 15.3 12.6" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round"/></svg>`;
}

// What turns with the record: the song's cover over all of it, or plain vinyl
function recordFace(cover) {
  const id = 'f' + uid++;
  return cover
    ? `<svg x="8" y="8" width="160" height="160" viewBox="0 0 100 100"><clipPath id="${id}"><circle cx="50" cy="50" r="50"/></clipPath><g clip-path="url(#${id})">${cover}<rect width="100" height="100" opacity=".12"/></g></svg><circle cx="88" cy="88" r="8.8" fill="#0e0e0e"/>`
    : `<path d="M88 14.4V161.6" stroke="#fff" stroke-opacity=".13"/><circle cx="88" cy="88" r="28.8" fill="#1d1d1d"/>`;
}

function platter(k, deck) {
  const id = 'p' + uid++, D = 160;   // The record's diameter, in a 176 well
  let grooves = '';
  for (let r = D * 0.2; r < D / 2 - 2; r += 2.5) grooves += `<circle cx="88" cy="88" r="${r}"/>`;
  const face = recordFace(deck.cover);
  return `<svg class="platter" data-deck="${k}" viewBox="0 0 176 176" role="img" aria-label="Deck ${'AB'[k]}'s record">
    <defs><linearGradient id="${id}l" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".09"/><stop offset=".5" stop-color="#fff" stop-opacity="0"/></linearGradient>
    <linearGradient id="${id}w" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#000"/><stop offset="1" stop-color="#fff" stop-opacity=".08"/></linearGradient></defs>
    <circle cx="88" cy="88" r="87.5" fill="#0b0b0d" stroke="url(#${id}w)"/>
    <circle cx="88" cy="88" r="84.5" fill="none" stroke="#fff" stroke-opacity=".07" stroke-width="1.5"/>
    <path class="posarc" d="${arc(88, 84.5, 0, deck.arc)}" fill="none" stroke="${OFF}" stroke-opacity=".85" stroke-width="1.5" stroke-linecap="round"/>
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

// A knob: 0…1 over 270 degrees. `from` is where its lit arc starts (0.5 for one with a centre)
const ringPath = (a, b) => arc(10.5, 10.5, a * .75 + .625, b * .75 + .625);
function knob(id, label, from = .5, tint = OFF, kill = '') {
  return `<div class="knob"><svg data-knob="${id}" data-from="${from}" role="slider" tabindex="0" aria-label="${label}${/[AB]/.test(id) ? ', deck ' + id.match(/[AB]/)[0] : ''}" aria-valuemin="0" aria-valuemax="100" viewBox="0 0 21 21"><rect x="-3" y="-2" width="27" height="25" fill="transparent"/><path d="${ringPath(0, 1)}" fill="none" stroke="#fff" stroke-opacity=".09" stroke-width="1.5" stroke-linecap="round"/><path class="lit" fill="none" stroke="${tint}" stroke-width="1.5" stroke-linecap="round"/><path class="bent" fill="none" stroke="${OFF}" stroke-width="1.5" stroke-linecap="round"/><circle cx="10.5" cy="10.5" r="6.7" fill="#343438" stroke="#fff" stroke-opacity=".08" stroke-width=".7"/><path class="hand" d="M10.5 5.2v4" stroke="${OFF}" stroke-width="1.5" stroke-linecap="round"/></svg>${kill ? `<button class="kill" data-kill="${kill}" style="--t:${tint}" aria-label="Kill ${label}">${label}</button>` : `<span data-label="${id}">${label}</span>`}</div>`;
}
function setKnob(el, v, bend = 0) {
  const from = +el.dataset.from, b = Math.min(1, Math.max(0, v + bend));
  el.querySelector('.lit').setAttribute('d', Math.abs(v - from) < .002 ? '' : ringPath(from, v));
  el.querySelector('.bent').setAttribute('d', bend ? ringPath(v, b) : '');
  el.querySelector('.hand').setAttribute('transform', `rotate(${-135 + 270 * b} 10.5 10.5)`);
  el.setAttribute('aria-valuenow', Math.round(v * 100));
}

const cap = (x, y, w, h, vertical) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="3" fill="#dcd9d1"/><path d="${vertical ? `M${x + 2.5} ${y + h / 2}h${w - 5}` : `M${x + w / 2} ${y + 2.5}v${h - 5}`}" stroke="#000" stroke-opacity=".45"/>`;

const faderY = v => 94.5 - 60 * v;   // 0…1.5 up the track, unity at 1
function vfader(k, tint) {
  return `<div class="vf"><svg data-fader="${k}" role="slider" tabindex="0" aria-label="Volume, deck ${'AB'[k]}" aria-valuemin="0" aria-valuemax="150" viewBox="0 0 26 99"><rect width="26" height="99" fill="transparent"/><path d="M-2 ${faderY(1)}h5M23 ${faderY(1)}h5" stroke="#fff" stroke-opacity=".3"/><rect x="10" width="6" height="99" rx="3" fill="#0b0b0d"/><path class="fill" stroke="${tint}" stroke-width="2" stroke-linecap="round"/><g class="cap">${cap(4, -4.5, 18, 9, true)}</g></svg>VOL</div>`;
}
function setFader(el, v) {
  el.querySelector('.fill').setAttribute('d', v > .01 ? `M13 94.5V${faderY(v)}` : '');
  el.querySelector('.cap').setAttribute('transform', `translate(0 ${faderY(v)})`);
  el.setAttribute('aria-valuenow', Math.round(v * 100));
}

const loopIcon = '<svg width="8" height="8" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M2 8V6.5A2.5 2.5 0 0 1 4.5 4H13M10.5 1.5L13 4l-2.5 2.5M14 8v1.5a2.5 2.5 0 0 1-2.5 2.5H3M5.5 14.5L3 12l2.5-2.5"/></svg>';
const key = (id, k, t, tint, help, cls = '') => `<button class="k ${cls}" data-key="${id}" data-deck="${k}" style="--t:${tint}" title="${help}">${t}</button>`;

function deckUnit(k, d) {
  const t = TINT[k], g = 'var(--green)';
  return `<div class="plate deck" data-unit="${k}"><div>${platter(k, d)}
      <div class="read"><span class="out well" data-left="${k}"></span><button class="out well bpm" data-bpm="${k}" title="The song's tempo at this deck's pitch"><b></b><span>--.- BPM</span></button></div></div>
    <div class="col">
      <div class="title"><i class="led" style="background:${t};box-shadow:0 0 4px ${t}"></i>DECK ${'AB'[k]}</div>
      <div class="pads">${[0, 1, 2, 3].map(i => `<button class="pad" data-cue="${i}" data-deck="${k}" style="--c:${CUES[i]}" title="Hot cue ${i + 1 + k * 4}: click to set or jump, Shift-click to clear">${i + 1 + k * 4}<i class="led"></i></button>`).join('')}</div>
      <div class="r2">${key('play', k, 'PLAY', g, 'Start or stop this deck (M)')}${k ? key('next', k, 'NEXT', t, 'Put this deck at the start of the next song (N)') : key('live', k, 'LIVE', g, 'Jump to what the player is playing right now (L)')}</div>
      <div class="r2">${key('spin', k, 'SPIN', 'var(--orange)', 'Backspin: spin the record back fast and let it die out (B)')}${key('sync', k, 'SYNC', t, "Match this deck's tempo to the other deck's, and line up the beats (Y)")}</div>
      <div class="r2">${key('slip', k, 'SLIP', t, 'After a scratch, a reverse or a backspin, drop back in where the song would have been (E)')}${key('rev', k, 'REV', t, 'Hold to play backward (R)')}</div>
      <div class="r2 tight">${key('half', k, '÷2', t, 'Half the loop length ([)', 'sm')}${key('loop', k, loopIcon + '<span>4</span><i class="run"></i>', t, 'Loop from the nearest beat; again to let go (O)')}${key('double', k, '×2', t, 'Double the loop length (])', 'sm')}</div>
      <div class="r2 tight" style="padding-top:2px">${key('slower', k, '−', t, 'Hold to run 4% slower for a moment', 'sm')}<div style="flex:1">${knob('pitch' + 'AB'[k], 'PITCH', .5, t)}</div>${key('faster', k, '+', t, 'Hold to run 4% faster for a moment', 'sm')}</div>
    </div>
    <div class="strip" data-strip="${k}"></div></div>`;
}

function mixer() {
  const eq = (c, t) => `<div class="eq">${['HI', 'MID', 'LOW'].map((l, i) => knob(`eq${c}${2 - i}`, l, .5, t, `${c}${2 - i}`)).join('')}</div>`;
  const meter = i => `<span data-meter="${i}">${'<i></i>'.repeat(17)}</span>`;
  return `<div class="plate mixer"><div class="chan">${eq('A', TINT[0])}${vfader(0, TINT[0])}
      <div class="mt"><div class="well">${[0, 1, 2].map(meter).join('')}</div><em><span>A</span><span>M</span><span>B</span></em></div>
      ${vfader(1, TINT[1])}${eq('B', TINT[1])}</div>
    <div class="fx">${knob('filterA', 'FILTER', .5, TINT[0])}${knob('echo', 'ECHO', 0)}${knob('time', '½ BEAT', 0)}${knob('fdbk', 'FDBK', 0)}${knob('filterB', 'FILTER', .5, TINT[1])}</div>
    <canvas class="wave" width="680" height="104"></canvas>
    <div class="xf"><span style="color:${TINT[0]}">A</span><svg data-cross role="slider" tabindex="0" aria-label="Crossfader" aria-valuemin="0" aria-valuemax="100" viewBox="0 0 142 22"><rect width="142" height="22" fill="transparent"/><rect y="7" width="142" height="8" rx="4" fill="#0b0b0d"/><path d="M71 7v8" stroke="#fff" stroke-opacity=".25"/><g class="cap">${cap(0, 0, 18, 22, false)}</g></svg><span style="color:${TINT[1]}">B</span></div>
    <button class="curve" id="curve" title="Crossfader curve: a smooth blend, or a hard cut for scratching"><span>SMOOTH</span><i class="well"></i><span>CUT</span></button></div>`;
}

const chevron = '<svg width="7" height="5" viewBox="0 0 8 5" fill="none" stroke="#808080" stroke-width="1.5" stroke-linecap="round"><path d="M1 1l3 3 3-3"/></svg>';
const pin = '<svg width="11" height="13" viewBox="0 0 11 13" fill="none" stroke="#8c8c8c" stroke-linejoin="round" stroke-linecap="round"><path d="M3 .8h5M3.7.800v4L1.5 7.5h8L7.3 4.8v-4M5.5 7.5v4.5"/></svg>';

function consolePanel(decks) {
  return `<div class="panel">${notchShape(778, 286, 10, 24)}
    <div class="head"><div><button class="src" id="source" aria-haspopup="menu" title="The app to play with"><i></i><span></span> ${chevron}</button><span class="status" id="status"></span></div>
      <div><button class="out well" id="mode" aria-haspopup="menu" style="font-size:7.5px" title="MIX or SCRATCH, and settings">MIX ${chevron}</button><span class="out well" id="delay" title="How far the deck you hear is behind the player"></span><button class="stop" id="stop">Stop</button><button id="pin" class="pin" title="Keep the decks open when the pointer leaves" aria-label="Keep the decks open">${pin}</button></div></div>
    <div class="row3">${deckUnit(0, decks[0])}${mixer()}${deckUnit(1, decks[1])}<div class="card" id="card" hidden></div></div></div>`;
}

// While an app is captured the island has an ear either side of the notch (34 points each); otherwise it is the notch
const island = () => `<div class="island">${notchShape(222, 34, 6, 10)}<span class="ear" id="islandmark"></span><span class="ear meter3" id="islandmeter"><i></i><i></i><i></i><b id="islandtime"></b></span></div>`;

// Both decks' waveforms, as WaveformView draws them: 6 seconds across at the deck's speed, the playhead in the
// middle, what has been played dimmer than what is coming. A lane: { at, speed, beat, origin, loop, peak(t0, t1) }, in seconds
function drawWave(canvas, lanes) {
  const c = canvas.getContext('2d'), W = 170, H = 26, laneH = 11.5, RGB = ['#ff6b3d', '#9ebdff'];
  c.setTransform(4, 0, 0, 4, 0, 0);
  c.clearRect(0, 0, W, H);
  lanes.forEach((l, i) => {
    const top = i * (laneH + 3), mid = top + laneH / 2, rgb = RGB[i];
    if (!l) { c.fillStyle = '#80808066'; c.fillRect(4, mid - .25, W - 8, .5); return; }
    const perPx = 6 / W * l.speed, t = x => l.at + (x - W / 2) * perPx, x = s => (s - l.at) / perPx + W / 2;
    c.fillStyle = rgb + '2e'; c.fillRect(0, mid - .25, W, .5);
    if (l.loop) { c.fillStyle = rgb + '1f'; const a = Math.max(0, x(l.loop[0])), b = Math.min(W, x(l.loop[0] + l.loop[1])); if (b > a) c.fillRect(a, top, b - a, laneH); }
    for (let px = 1; px < W - 1; px += 1.5) {
      const h = Math.min(4.75, l.peak(t(px), t(px + 1.5)) * 4.6);
      if (h > .3) { c.fillStyle = rgb + (px < W / 2 ? '38' : '99'); c.fillRect(px, mid - h, .7, h * 2); }
    }
    c.fillStyle = OFF + '4d';
    for (let b = Math.ceil((t(0) - l.origin) / l.beat), bx; (bx = x(l.origin + b * l.beat)) < W; b++) { c.fillRect(bx - .3, top, .6, 2); c.fillRect(bx - .3, top + laneH - 2, .6, 2); }
  });
  c.fillStyle = OFF + '8c'; c.fillRect(W / 2 - .5, 0, 1, H);
}
