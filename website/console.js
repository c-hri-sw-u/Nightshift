// Nightshift's console, redrawn for the web from the app's SwiftUI source (ConsoleView, Metal, Skin, PlatterView).
// One CSS pixel here is one point there; the page scales the whole panel.
// Its look is the app's black metal (Metal.swift): one light, white, and orange only for what is running out.
const OFF = '#f1efe6';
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

// What turns with the record: the song's cover on its flat top, or plain vinyl with one engraved line
function recordFace(cover, k) {
  const id = 'f' + uid++;
  return cover
    ? `<svg x="14" y="14" width="148" height="148" viewBox="0 0 100 100"><clipPath id="${id}"><circle cx="50" cy="50" r="50"/></clipPath><g clip-path="url(#${id})">${cover}<rect width="100" height="100" opacity=".1"/></g></svg><circle cx="88" cy="88" r="8.1" fill="#0e0e0e"/>`
    : `<path d="M88 20V156" stroke="#fff" stroke-opacity=".13"/><circle cx="88" cy="88" r="26.6" fill="#1d1d1d" stroke="#fff" stroke-opacity=".07"/><circle cx="105.8" cy="88" r="1.75" fill="${OFF}" fill-opacity=".8"/><g fill="${OFF}" font-family="-apple-system,BlinkMacSystemFont,Inter,sans-serif" font-weight="500" text-anchor="middle"><text x="88" y="77" font-size="11" fill-opacity=".8">${'AB'[k]}</text><text x="88" y="105" font-size="6" fill="#8f9497">${['Live', 'Mix'][k]}</text></g>`;
}

// Gradients the drawings share; light falls from the top left
const slant = (id, stops) => `<linearGradient id="${id}" x1=".2" y1=".08" x2=".8" y2=".92">${stops.map(([at, c, o = 1]) => `<stop offset="${at}" stop-color="${c}" stop-opacity="${o}"/>`).join('')}</linearGradient>`;
const across = (id, a, b) => `<linearGradient id="${id}" x1="0" y1="0" x2="1" y2="1"><stop stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient>`;
document.body.insertAdjacentHTML('afterbegin', `<svg width="0" height="0" style="position:absolute" aria-hidden="true"><defs>${[
  slant('slope', [[0, '#5a5e61'], [.3, '#2b2d2f'], [.62, '#121314'], [1, '#050606']]),
  slant('foot', [[0, '#8d9396', .7], [.5, '#000', .3], [1, '#000', .9]]),
  slant('lip', [[0, '#fff', .75], [.45, '#fff', .12], [1, '#fff', .05]]),
  slant('sheen', [[0, '#fff', .1], [.45, '#fff', 0], [1, '#000', .16]]),
  across('cap', '#f1f3f3', '#a3a7a9'), across('dial', '#56595c', '#2c2e30'),
].join('')}<radialGradient id="cast"><stop offset=".9" stop-opacity=".55"/><stop offset=".95" stop-opacity=".2"/><stop offset="1" stop-opacity="0"/></radialGradient></defs></svg>`);

// The ring of light in the rim: a thin line, with a little of its light on the metal beside it
const RING = 81.5, GLOW = [[7, .03], [5.4, .05], [3.8, .07]];
// A raised record: its cover on a flat top, then a black rim that slopes down to the panel. The sand of the wait lies on
// it, under the tonearm
function platter(k) {
  let grooves = '';
  for (let r = 29.6; r < 74; r += 2.5) grooves += `<circle cx="88" cy="88" r="${r}"/>`;
  return `<div class="turntable"><svg class="platter" data-deck="${k}" viewBox="0 0 176 176" role="img" aria-label="Deck ${'AB'[k]}'s record">
    <circle cx="90" cy="91.5" r="93" fill="url(#cast)"/>
    <circle cx="88" cy="88" r="87.5" fill="url(#slope)"/><circle cx="88" cy="88" r="87.1" fill="none" stroke="url(#foot)" stroke-width=".7"/>
    <circle cx="88" cy="88" r="${RING}" fill="none" stroke="#060707" stroke-opacity=".6" stroke-width="2.2"/>
    <g class="ringlight" fill="none" stroke="#f8fdff" stroke-linecap="round">${GLOW.map(([w, o]) => `<path class="posarc" stroke-width="${w}" stroke-opacity="${o}"/>`).join('')}<path class="posarc line" stroke-width="1.7"/></g>
    <circle cx="88" cy="88" r="75" fill="#0a0b0c"/>
    <g class="face"></g>
    <g fill="none" stroke="#fff" stroke-opacity=".05" stroke-width=".5">${grooves}</g>
    <circle cx="88" cy="88" r="74" fill="url(#sheen)"/><circle cx="88" cy="88" r="74" fill="none" stroke="url(#lip)"/>
    <circle class="spindle" cx="88" cy="88" r="2.5" fill="#e6e9ea"/>
  </svg><canvas class="effects" hidden></canvas><canvas class="sand" hidden></canvas><svg class="armature" viewBox="0 0 176 176" aria-hidden="true">
    <g class="arm"><path d="M164.7 16.5L133 72.8" stroke="#000" stroke-opacity=".5" stroke-width="3" stroke-linecap="round"/><path d="M163.7 14.1L132 70.4" stroke="#c9cdce" stroke-width="2.2" stroke-linecap="round"/><rect x="127.7" y="62.9" width="8.6" height="15" rx="1.2" fill="url(#cap)" transform="rotate(30 132 70.4)"/></g>
    <circle cx="163.7" cy="15.6" r="9" fill="#000" fill-opacity=".47"/><circle cx="163.7" cy="14.1" r="8.6" fill="url(#dial)"/><circle cx="163.7" cy="14.1" r="2" fill="#4a4e50"/>
  </svg></div>`;
}

// A knob: 0…1 over 270 degrees. `from` is where its lit arc starts (0.5 for one with a centre)
const ringPath = (a, b) => arc(10.5, 10.5, a * .75 + .625, b * .75 + .625);
function knob(id, label, from = .5, kill = '') {
  return `<div class="knob"><svg data-knob="${id}" data-from="${from}" role="slider" tabindex="0" aria-label="${label}${/[AB]/.test(id) ? ', deck ' + id.match(/[AB]/)[0] : ''}" aria-valuemin="0" aria-valuemax="100" viewBox="0 0 21 21"><rect x="-3" y="-2" width="27" height="25" fill="transparent"/><path d="${ringPath(0, 1)}" fill="none" stroke="#0c0d0e" stroke-width="1.4" stroke-linecap="round"/><path class="lit" fill="none" stroke="#f8fdff" stroke-opacity=".6" stroke-width="1.7" stroke-linecap="round"/><path class="bent" fill="none" stroke="#e6e9ea" stroke-width="1.7" stroke-linecap="round"/><circle cx="11.1" cy="11.8" r="7.3" fill="#000" fill-opacity=".45"/><circle cx="10.5" cy="10.5" r="7" fill="url(#dial)"/><circle cx="10.5" cy="10.5" r="6.7" fill="none" stroke="#fff" stroke-opacity=".14" stroke-width=".6"/><path class="hand" d="M10.5 4.7v3.9" stroke="#f8fdff" stroke-width="1.5" stroke-linecap="round"/></svg>${kill ? `<button class="kill" data-kill="${kill}" aria-label="Kill ${label}">${label}</button>` : `<span data-label="${id}">${label}</span>`}</div>`;
}
function setKnob(el, v, bend = 0) {
  const from = +el.dataset.from, b = Math.min(1, Math.max(0, v + bend));
  if (el.was === v + '/' + bend) return;
  el.was = v + '/' + bend;
  el.querySelector('.lit').setAttribute('d', Math.abs(v - from) < .002 ? '' : ringPath(from, v));
  el.querySelector('.bent').setAttribute('d', bend ? ringPath(v, b) : '');
  el.querySelector('.hand').setAttribute('transform', `rotate(${-135 + 270 * b} 10.5 10.5)`);
  el.setAttribute('aria-valuenow', Math.round(v * 100));
}

// A fader's cap: bright metal with one dark line across it
const cap = (w, h, vertical) => `<rect x=".8" y="1.6" width="${w}" height="${h}" rx="2" fill="#000" fill-opacity=".6"/><rect width="${w}" height="${h}" rx="2" fill="url(#cap)"/><path d="${vertical ? `M1.2 ${h / 2}h${w - 2.4}` : `M${w / 2} 1.2v${h - 2.4}`}" stroke="#0d0f10"/>`;

const faderY = v => 94.5 - 60 * v;   // 0…1.5 up the track, unity at 1
function vfader(k) {
  return `<div class="vf"><svg data-fader="${k}" role="slider" tabindex="0" aria-label="Volume, deck ${'AB'[k]}" aria-valuemin="0" aria-valuemax="150" viewBox="0 0 26 99"><rect width="26" height="99" fill="transparent"/><path d="M3 ${faderY(1)}h4M19 ${faderY(1)}h4" stroke="#b0b5b7"/><rect x="11.1" width="5" height="99" rx="2.5" fill="#434648"/><rect x="10.5" width="5" height="99" rx="2.5" fill="#0c0d0e"/><path class="fill" stroke="#f8fdff" stroke-opacity=".55" stroke-width="1.6" stroke-linecap="round"/><g class="cap">${cap(20, 10.5, true)}</g></svg>Vol</div>`;
}
function setFader(el, v) {
  if (el.was === v) return;
  el.was = v;
  el.querySelector('.fill').setAttribute('d', v > .01 ? `M13 94.5V${faderY(v)}` : '');
  el.querySelector('.cap').setAttribute('transform', `translate(3 ${faderY(v) - 5.25})`);
  el.setAttribute('aria-valuenow', Math.round(v * 100));
}

const loopIcon = '<svg width="8" height="8" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2 8V6.5A2.5 2.5 0 0 1 4.5 4H13M10.5 1.5L13 4l-2.5 2.5M14 8v1.5a2.5 2.5 0 0 1-2.5 2.5H3M5.5 14.5L3 12l2.5-2.5"/></svg>';
const key = (id, k, t, cls = '') => `<button class="k ${cls}" data-key="${id}" data-deck="${k}">${t}</button>`;
const screws = [[9, 10], [9, 178], [180, 178]].map(([x, y]) => `<i class="screw" style="left:${x}px;top:${y}px"></i>`).join('');

function deckUnit(k) {
  return `<div class="plate deck" data-unit="${k}">${screws}<div>${platter(k)}
      <div class="read"><span class="out" data-left="${k}"><canvas role="img"></canvas><em></em></span><button class="out bpm" data-bpm="${k}"><b></b><canvas role="img"></canvas><em>BPM</em></button></div></div>
    <div class="col">
      <div class="pads">${[0, 1, 2, 3].map(i => `<button class="pad" data-cue="${i}" data-deck="${k}">${i + 1 + k * 4}</button>`).join('')}</div>
      <div class="r2">${key('play', k, 'Play')}${k ? key('next', k, 'Next') : key('live', k, 'Live')}</div>
      <div class="r2">${key('spin', k, 'Spin')}${key('sync', k, 'Sync')}</div>
      <div class="r2">${key('slip', k, 'Slip')}${key('rev', k, 'Rev')}</div>
      <div class="r2">${key('half', k, '/2', 'sm')}${key('loop', k, loopIcon + '<span>4</span><i class="run"></i>')}${key('double', k, '×2', 'sm')}</div>
      <div class="r2 turn">${key('slower', k, '−', 'sm')}${knob('pitch' + 'AB'[k], 'Pitch')}${key('faster', k, '+', 'sm')}</div>
    </div>
    <div class="strip"><canvas data-strip="${k}" role="img"></canvas><canvas data-letter="${k}" role="img" aria-label="Deck ${'AB'[k]}"></canvas></div></div>`;
}

function mixer() {
  const eq = c => `<div class="eq">${['Hi', 'Mid', 'Low'].map((l, i) => knob(`eq${c}${2 - i}`, l, .5, `${c}${2 - i}`)).join('')}</div>`;
  return `<div class="plate mixer"><div class="chan">${eq('A')}${vfader(0)}
      <div class="mt"><canvas id="meter"></canvas><em><span>A</span><span>M</span><span>B</span></em></div>
      ${vfader(1)}${eq('B')}</div>
    <div class="fx">${knob('filterA', 'Filter')}${knob('echo', 'Echo', 0)}${knob('time', '½ beat', 0)}${knob('fdbk', 'Fdbk', 0)}${knob('filterB', 'Filter')}</div>
    <canvas class="wave" width="708" height="116"></canvas>
    <div class="xf"><span>A</span><svg data-cross role="slider" tabindex="0" aria-label="Crossfader" aria-valuemin="0" aria-valuemax="100" viewBox="0 0 142 20"><rect width="142" height="20" fill="transparent"/><rect y="7.6" width="142" height="6" rx="3" fill="#434648"/><rect y="7" width="142" height="6" rx="3" fill="#0c0d0e"/><g class="cap">${cap(20, 20, false)}</g></svg><span>B</span></div>
    <button class="curve" id="curve"><span class="k">Smooth</span><span class="k">Cut</span></button></div>`;
}

const chevron = '<svg width="7" height="5" viewBox="0 0 8 5" fill="none" stroke="#8f9497" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M1 1l3 3 3-3"/></svg>';
const dots = '<svg width="11" height="13" viewBox="0 0 11 13" fill="currentColor" aria-hidden="true"><circle cx="1.4" cy="6.5" r="1.15"/><circle cx="5.5" cy="6.5" r="1.15"/><circle cx="9.6" cy="6.5" r="1.15"/></svg>';
const pin = '<svg width="11" height="13" viewBox="0 0 11 13" fill="none" stroke="currentColor" stroke-linejoin="round" stroke-linecap="round" aria-hidden="true"><path d="M3 .8h5M3.7.800v4L1.5 7.5h8L7.3 4.8v-4M5.5 7.5v4.5"/></svg>';

// The app's own size: 275 + 201 + 275 points of metal, seams of 1.5 and a black edge of 5
const PANEL_W = 764, PANEL_H = 276;
function consolePanel() {
  return `<div class="panel">${notchShape(PANEL_W, PANEL_H, 10, 24)}
    <div class="head"><div><button class="pill src" id="source" aria-haspopup="menu"><i></i><span></span>${chevron}</button><span class="status" id="status"></span></div>
      <div><button class="pill" id="mode" aria-haspopup="menu">Mix ${chevron}</button><span class="delay" id="delay"></span><button class="pill" id="stop">Stop</button><button id="dots" class="pin" aria-haspopup="menu" aria-label="Menu">${dots}</button><button id="pin" class="pin" aria-label="Keep the decks open">${pin}</button></div></div>
    <div class="row3">${deckUnit(0)}${mixer()}${deckUnit(1)}<div class="card" id="card" hidden></div></div></div>`;
}

// While an app is captured the island has an ear either side of the notch (34 points each); otherwise it is the notch
const island = () => `<div class="island">${notchShape(222, 34, 6, 10)}<span class="ear" id="islandmark"></span><span class="ear meter3" id="islandmeter"><i></i><i></i><i></i><b id="islandtime"></b></span></div>`;

// Both decks' waveforms, as WaveformView draws them: 6 seconds across at the deck's speed, the playhead in the
// middle, what has been played dimmer than what is coming. A lane: { at, speed, beat, origin, loop, peak(t0, t1) }, in seconds
function drawWave(canvas, lanes) {
  const c = canvas.getContext('2d'), W = 171, H = 26, laneH = 11.5;
  c.setTransform(4, 0, 0, 4, 12, 6);
  c.clearRect(-3, -1.5, W + 6, H + 3);
  lanes.forEach((l, i) => {
    const top = i * (laneH + 3), mid = top + laneH / 2;
    if (!l) { c.fillStyle = '#8f949766'; c.fillRect(4, mid - .25, W - 8, .5); return; }
    const perPx = 6 / W * l.speed, t = x => l.at + (x - W / 2) * perPx, x = s => (s - l.at) / perPx + W / 2;
    c.fillStyle = LIGHT + '2e'; c.fillRect(0, mid - .25, W, .5);
    if (l.loop) { c.fillStyle = LIGHT + '24'; const a = Math.max(0, x(l.loop[0])), b = Math.min(W, x(l.loop[0] + l.loop[1])); if (b > a) c.fillRect(a, top, b - a, laneH); }
    for (let px = 1; px < W - 1; px += 1.5) {
      const h = Math.min(4.75, l.peak(t(px), t(px + 1.5)) * 4.3);
      if (h > .3) { c.fillStyle = LIGHT + (px < W / 2 ? '70' : ''); c.fillRect(px, mid - h, .6, h * 2); }
    }
    c.fillStyle = LIGHT + '80';
    for (let b = Math.ceil((t(0) - l.origin) / l.beat), bx; (bx = x(l.origin + b * l.beat)) < W; b++) { c.fillRect(bx - .3, top, .6, 2); c.fillRect(bx - .3, top + laneH - 2, .6, 2); }
  });
  c.fillStyle = '#fff'; c.fillRect(W / 2 - .5, 0, 1, H);
}
