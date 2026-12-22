// The page around the console, and the model that runs it: which song each deck has, hand-offs, sync, loops, keys.
// Ported from the app's DeckModel.swift; the sound itself is made in engine.js.
const $ = id => document.getElementById(id), $$ = (s, el = document) => [...el.querySelectorAll(s)];
const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
const SR = 48000, DELAY = 60 * SR, TURN = 1.8 * SR;   // A minute behind the player; 33⅓ rpm
// Where the music can be playing: each has a window of its own shape and starts with its own song (the one with
// the same number below). Marks from Simple Icons (CC0), unaltered; the names and marks are their owners'.
const APPS = [
  { name: 'Spotify', menu: 'Spotify', color: '#1ed760', icon: 'M12 0C5.4 0 0 5.4 0 12s5.4 12 12 12 12-5.4 12-12S18.66 0 12 0zm5.521 17.34c-.24.359-.66.48-1.021.24-2.82-1.74-6.36-2.101-10.561-1.141-.418.122-.779-.179-.899-.539-.12-.421.18-.78.54-.9 4.56-1.021 8.52-.6 11.64 1.32.42.18.479.659.301 1.02zm1.44-3.3c-.301.42-.841.6-1.262.3-3.239-1.98-8.159-2.58-11.939-1.38-.479.12-1.02-.12-1.14-.6-.12-.48.12-1.021.6-1.141C9.6 9.9 15 10.561 18.72 12.84c.361.181.54.78.241 1.2zm.12-3.36C15.24 8.4 8.82 8.16 5.16 9.301c-.6.179-1.2-.181-1.38-.721-.18-.601.18-1.2.72-1.381 4.26-1.26 11.28-1.02 15.721 1.621.539.3.719 1.02.419 1.56-.299.421-1.02.599-1.559.3z' },
  { name: 'Apple Music', menu: 'Music', color: '#fa243c', icon: 'M23.994 6.124a9.23 9.23 0 00-.24-2.19c-.317-1.31-1.062-2.31-2.18-3.043a5.022 5.022 0 00-1.877-.726 10.496 10.496 0 00-1.564-.15c-.04-.003-.083-.01-.124-.013H5.986c-.152.01-.303.017-.455.026-.747.043-1.49.123-2.193.4-1.336.53-2.3 1.452-2.865 2.78-.192.448-.292.925-.363 1.408-.056.392-.088.785-.1 1.18 0 .032-.007.062-.01.093v12.223c.01.14.017.283.027.424.05.815.154 1.624.497 2.373.65 1.42 1.738 2.353 3.234 2.801.42.127.856.187 1.293.228.555.053 1.11.06 1.667.06h11.03a12.5 12.5 0 001.57-.1c.822-.106 1.596-.35 2.295-.81a5.046 5.046 0 001.88-2.207c.186-.42.293-.87.37-1.324.113-.675.138-1.358.137-2.04-.002-3.8 0-7.595-.003-11.393zm-6.423 3.99v5.712c0 .417-.058.827-.244 1.206-.29.59-.76.962-1.388 1.14-.35.1-.706.157-1.07.173-.95.045-1.773-.6-1.943-1.536a1.88 1.88 0 011.038-2.022c.323-.16.67-.25 1.018-.324.378-.082.758-.153 1.134-.24.274-.063.457-.23.51-.516a.904.904 0 00.02-.193c0-1.815 0-3.63-.002-5.443a.725.725 0 00-.026-.185c-.04-.15-.15-.243-.304-.234-.16.01-.318.035-.475.066-.76.15-1.52.303-2.28.456l-2.325.47-1.374.278c-.016.003-.032.01-.048.013-.277.077-.377.203-.39.49-.002.042 0 .086 0 .13-.002 2.602 0 5.204-.003 7.805 0 .42-.047.836-.215 1.227-.278.64-.77 1.04-1.434 1.233-.35.1-.71.16-1.075.172-.96.036-1.755-.6-1.92-1.544-.14-.812.23-1.685 1.154-2.075.357-.15.73-.232 1.108-.31.287-.06.575-.116.86-.177.383-.083.583-.323.6-.714v-.15c0-2.96 0-5.922.002-8.882 0-.123.013-.25.042-.37.07-.285.273-.448.546-.518.255-.066.515-.112.774-.165.733-.15 1.466-.296 2.2-.444l2.27-.46c.67-.134 1.34-.27 2.01-.403.22-.043.442-.088.663-.106.31-.025.523.17.554.482.008.073.012.148.012.223.002 1.91.002 3.822 0 5.732z' },
  { name: 'YouTube', menu: 'Safari', color: '#ff0000', icon: 'M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.377.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.377-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814zM9.545 15.568V8.432L15.818 12l-6.273 3.568z' },
];
const logo = a => `<svg class="logo" viewBox="0 0 24 24" fill="${a.color}" aria-hidden="true"><path d="${a.icon}"/></svg>`;
// A phone, or a window as narrow: the same decks, on their side where it is narrower than they are, and only the records turn
const isPhone = matchMedia('(max-width:819px),(pointer:coarse) and (max-height:500px)'), onSide = matchMedia('(max-width:600px)');

// The demo's songs (tools/make-songs.mjs), with their sleeves (tools/covers.html). Each starts on its first beat and
// is a whole number of bars; `from` is the bar the demo starts it at, in full
// swing, with under 80 seconds to go: the player, a minute ahead, is soon on the next one; `cues` are the bars of the two cues a deck gets with it.
const SONGS = [
  { file: 'vending', title: 'Vending Machine Glow', artist: 'Aisle Nine', bpm: 122, bars: 64, from: 24, cues: [8, 40],
    cover: '<image href="img/covers/0.jpg" width="100" height="100"/>' },
  { file: 'bus', title: 'Last Bus, Window Seat', artist: 'Mara Okafor', bpm: 126, bars: 68, from: 28, cues: [0, 20],
    cover: '<image href="img/covers/1.jpg" width="100" height="100"/>' },
  { file: 'laundry', title: 'Rooftop Laundry', artist: 'Slow Elevator', bpm: 118, bars: 62, from: 24, cues: [0, 16],
    cover: '<image href="img/covers/2.jpg" width="100" height="100"/>' },
];
SONGS.forEach((s, i) => Object.assign(s, { id: i, beat: 60 / s.bpm * SR, factor: 1, len: Math.round(s.bars * 4 * 60 / s.bpm * SR) }));
const artOf = s => `img/covers/${s.id}.jpg`;
const thumb = s => `<svg viewBox="0 0 100 100" aria-hidden="true">${s.cover}</svg>`;
const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;

// ── The playlist: songs one after another, round and round, as the engine sees it ──
let order = SONGS.slice();
const total = SONGS.reduce((t, s) => t + s.len, 0);
function songAt(pos) {   // { song, start, end }
  let at = Math.floor(Math.max(0, pos) / total) * total;
  for (const song of order) { if (pos < at + song.len) return { song, start: at, end: at + song.len }; at += song.len; }
  return { song: order[0], start: at, end: at + order[0].len };
}

// ── State ──
const deck = k => ({ k, pos: 0, vel: 0, running: false, following: false, spinning: false, ends: 0, handoffs: 0, cues: [-1, -1, -1, -1],
  has: true, at: null, parked: null, pitch: 0, bend: 0, lock: false, shown: 0, touching: false, slip: false, rev: false, loop: 4, loopOn: false, loopStart: 0, loopLen: 0,
  vol: 1, volKeys: [], volHold: null, volPress: null, filter: .5, eq: [.5, .5, .5], kill: [false, false, false], level: 0, peak: 0 });
const decks = [deck(0), deck(1)];
const mix = { cross: .5, keys: [], hold: null, press: null, cut: true, echo: 0, time: 315 / 940, fdbk: .5, level: 0 };
let live = 0, leader = 0, hover = 0, seenEnds = [0, 0], seenHandoffs = [0, 0], app = 0;
let ctx, node, started = false, playing = false, captured = false, direct = false, wait = null, tailing = false, seq = 0, moved = 0;   // moved: points of scratching, for the tour

const send = (...m) => node?.port.postMessage(m);
// For what moves a deck: states the engine sent before it got this are old news
const act = (...m) => { send(...m); send('seq', ++seq); };
const say = text => { $('status').textContent = text; };
const other = k => decks[1 - k];
const tempo = d => d.at ? d.at.song.bpm * d.at.song.factor : 0;
const period = d => SR * 60 / tempo(d);

// ── Songs: fetched and decoded ahead, so the first press plays at once ──
const loading = SONGS.map(() => null);
const load = i => loading[i] ??= (async () => {
  const s = SONGS[i], res = await fetch(`songs/${s.file}.m4a`);
  if (!res.ok) throw new Error(`songs/${s.file}.m4a: ${res.status}`);
  const buf = await new OfflineAudioContext(2, 1, SR).decodeAudioData(await res.arrayBuffer());
  // Decoders differ in how much silence they leave in front: the first beat's click says where the song begins
  const l = buf.getChannelData(0), r = buf.getChannelData(buf.numberOfChannels - 1);
  let from = 0;
  while (from < 9600 && Math.abs(l[from]) < .03) from++;
  from = from < 9600 ? Math.max(0, from - 8) : 0;
  s.L = new Float32Array(s.len); s.R = new Float32Array(s.len);
  s.L.set(l.subarray(from, from + s.len)); s.R.set(r.subarray(from, from + s.len));
  const bins = s.peaks = new Float32Array(Math.ceil(s.len / 240));   // For the waveform: 5 ms each
  let top = .01;
  for (let b = 0; b < bins.length; b++) { let p = 0; for (let j = b * 240, e = Math.min(s.len, j + 240); j < e; j++) p = Math.max(p, Math.abs(s.L[j])); bins[b] = p; top = Math.max(top, p); }
  for (let b = 0; b < bins.length; b++) bins[b] /= top;
})().catch(e => { loading[i] = null; throw e; });
const hand = i => { const { L, R } = SONGS[i]; if (L) { send('song', i, L, R); } };

// The music itself is the visitor's to start, in the player's own window (`play` false), where there is one to press
const playerShown = () => $('player').getClientRects().length > 0;
const toMac = () => $('try').scrollIntoView({ block: 'center', behavior: matchMedia('(prefers-reduced-motion:reduce)').matches ? 'auto' : 'smooth' });
async function start(i = 0, how = isPhone.matches ? 'play' : 'direct', play = how !== 'direct' || !playerShown()) {
  if (started) return;
  started = true;
  $('screen').classList.add('on');   // The player's window opens
  toMac();
  const button = $('start');
  button.disabled = true;
  button.querySelector('span').textContent = 'Loading…';
  try {
    ctx = new AudioContext({ sampleRate: SR, latencyHint: 'interactive' });
    const resumed = ctx.resume();   // Inside the click, as browsers ask
    await Promise.all([load(i), ctx.audioWorklet.addModule('engine.js'), resumed]);
    node = new AudioWorkletNode(ctx, 'nightshift', { numberOfInputs: 0, outputChannelCount: [2] });
    node.port.onmessage = e => heard(e.data);
    node.connect(ctx.destination);
    hand(i);
    pushMix(); decks.forEach(d => { pushTone(d); pushVol(d); });
    begin(i, how);
    setPlaying(play);
    open(true); setPinned(true);
    button.disabled = false;
    button.querySelector('span').textContent = 'Try it';
    tip('');
    startTour();
    for (const { id } of SONGS) if (id !== i) load(id).then(() => hand(id)).catch(() => say(`Couldn't load ${SONGS[id].title}`));
  } catch (e) {
    console.error(e);
    started = false; button.disabled = false; $('screen').classList.remove('on');
    button.querySelector('span').textContent = 'That didn’t load. Try again';
  }
}

// Play from a song. As in real use, the player plays by itself first ('direct': not captured yet); then it is
// captured, and Deck A waits while a minute of it builds up ('wait'). 'play' is when all that has been done: the
// player is a minute into the tape past the decks, as if it had been going a while
const LISTEN = 4, WARMUP = 16;   // Beats of the wait: about ten seconds for the app's sixty
function begin(i, how = 'play') {
  direct = how === 'direct'; wait = how === 'wait' ? { left: 1, heard: false } : null;
  order = SONGS.map((_, j) => SONGS[(i + j) % SONGS.length]);
  const a = Math.round(order[0].from * 4 * order[0].beat), [A, B] = decks;
  for (const d of decks) Object.assign(d, { vel: 0, running: false, following: false, spinning: false, parked: null, loopOn: false, lock: false, at: null, has: d === A && how !== 'direct' });
  leader = 0; A.pos = a; live = how === 'play' ? a + DELAY : a;
  if (isPhone.matches) live = Math.max(live, order[0].len + SR * .1);   // Both records there to scratch from the start
  A.running = how === 'play';
  setPitch(A, 0); setPitch(B, 0); A.shown = B.shown = 0; setCross(.5);
  act('load', { songs: order.map(s => ({ id: s.id, len: s.len })), pos: [a, order[0].len], live, run: A.running, direct, wait: wait && { beat: order[0].beat, listen: LISTEN, warm: WARMUP, minute: DELAY } });
  if (how !== 'direct') { A.at = songAt(a); presetCues(A); }   // Nothing is captured yet: both decks are empty
  refresh();
}
// The player pauses and plays; Stop is the app letting go of the player altogether
// Nightshift takes the player's sound, and the wait begins
function capture(i = app, how = 'wait') {
  const other = i !== app;
  app = i;
  load(i).then(() => { hand(i); begin(i, how); setPlaying(true); }).catch(() => say('That song didn’t load'));
  if (other) showPlayer();
}
function endWait() { if (!wait) return; wait = null; decks[0].running = true; act('unwait'); keepAhead(decks[0]); refresh(); say(LATE()); }
// Something was pressed with nothing on the decks yet
const wake = () => !started ? start(app) : direct ? capture() : captured ? setPlaying(true) : capture(app, 'play');
function setPlaying(on) {
  playing = on;
  if (on) toPlayer();
  if (on) ctx?.resume();
  if (on && !direct) captured = true;
  document.body.classList.toggle('playing', captured || direct);
  send('pause', !on);
  if (captured || direct) say(direct ? '' : on ? LATE() : `${APPS[app].name} is paused`);
  drawPlayer();
}
const LATE = () => 'Mixing one minute behind';
function stopCapture() {
  for (const d of decks) Object.assign(d, { has: false, at: null, parked: null, running: false, cues: [-1, -1, -1, -1] });   // The decks let go too
  if (node) decks.forEach(d => { act('motor', d.k, false); [0, 1, 2, 3].forEach(i => act('setcue', d.k, i, -1)); });
  captured = direct = false; setPlaying(false); tip(''); say(''); }

// ── News from the engine, about 75 times a second ──
let lastRefresh = 0;
function heard(m) {
  for (const k of [0, 1]) { decks[k].level = Math.max(decks[k].level, m.peaks[k]); decks[k].peak = Math.max(decks[k].peak, m.peaks[k]); }
  mix.level = Math.max(mix.level, m.peak);
  if (m.seq < seq || m.loading) return;
  live = m.live;
  if (wait && !m.wait) say(LATE());
  wait = m.wait; tailing = m.tail;
  m.decks.forEach((d, k) => Object.assign(decks[k], d));
  const now = performance.now();
  if (now - lastRefresh > 45) { lastRefresh = now; refresh(); }
}

// Which deck has which song, where each stops, and who waits for whom (DeckModel.refreshMix)
function refresh() {
  if (!captured && !wait && !decks.some(d => d.has)) return;
  for (const d of decks) {
    if (d.ends !== seenEnds[d.k]) { seenEnds[d.k] = d.ends; d.has = false; d.ended = d.at; d.at = d.parked = null; if (d.loopOn) loopOff(d); }
    if (d.running) { d.has = true; d.parked = null; }
    if (d.has) {
      d.ended = null;
      if (d.parked !== null) d.at = songAt(d.parked + 100);
      else if (!d.at || d.following || d.pos < d.at.start - SR * .1 || d.pos > d.at.end) d.at = songAt(d.pos);
    }
    if (d.handoffs !== seenHandoffs[d.k]) {
      seenHandoffs[d.k] = d.handoffs;
      if (d.k ? mix.cross < .5 : mix.cross > .5) glide(1 - mix.cross);
      say(`Deck ${'AB'[d.k]} took over: ${d.at.song.title}`);
    }
  }
  const on = decks.filter(d => d.running);
  if (on.length === 1) leader = on[0].k;
  if (on.length === 2) leader = decks[0].pos >= decks[1].pos ? 0 : 1;
  const lead = decks[leader], idle = other(leader), from = (lead.at || lead.ended || songAt(lead.pos)).start;
  if (!idle.running && !idle.touching && !idle.spinning) {
    if (idle.parked !== null && idle.parked <= from || idle.has && idle.parked === null && idle.at && idle.at.start < from) { idle.has = false; idle.parked = null; idle.at = null; }
    // The next song is there once the player has got to it. Until then the deck is empty
    const next = songAt(from).end;
    if (!idle.has && live > next + SR * .05) park(idle, next);
    else if (!idle.has) idle.at = null;
  }
  for (const d of decks) {
    const stop = d.has && d.at ? d.at.end : Infinity, ready = autoHandoff && isReady(d);
    if (d.sentStop !== stop || d.sentReady !== ready) { d.sentStop = stop; d.sentReady = ready; send('deck', d.k, { stopAt: stop, handoff: ready }); }
    if (d.lock) { const p = syncPitch(d); if (p === null) d.lock = false; else if (p !== d.pitch) setPitch(d, p, true); }
  }
  pushEcho();
}
const isEmpty = d => !d.at && !d.running, sayEmpty = d => say(`Deck ${'AB'[d.k]} gets the next song as soon as the player starts it`);
const isReady = d => !d.running && d.parked !== null && Math.abs(d.pos - d.parked) < SR / 2;
function park(d, at) {
  if (d.loopOn) loopOff(d);
  d.has = true; d.parked = at; d.at = songAt(at + 100); d.pos = at - .02 * SR;
  act('motor', d.k, false);
  act('seek', d.k, d.pos);
  presetCues(d);
}
// A deck that gets a new song gets two cues to play with; those of its last song go
function presetCues(d) {
  const { song, start } = d.at;
  [0, 1, 2, 3].forEach(i => { d.cues[i] = i < 2 ? start + Math.round(song.cues[i] * 4 * song.beat) : -1; act('setcue', d.k, i, d.cues[i]); });
}

// ── What the controls do ──
const pushMix = () => send('mix', { cross: mix.cross, hold: mix.hold ?? -1, curve: mix.cut ? 1 : 0, echo: mix.echo, fdbk: mix.fdbk * .9 });
const pushVol = d => send('deck', d.k, { gain: d.volHold ?? d.vol });
const pushTone = d => send('deck', d.k, { filter: d.filter * 2 - 1, eq: d.eq.map(v => v * 2 - 1), kill: d.kill.map(Number) });
const BEATS = [[.125, '⅛'], [.25, '¼'], [.5, '½'], [.75, '¾'], [1, '1'], [2, '2']];
function pushEcho() {
  const d = decks[leader], bpm = d.at ? tempo(d) * (1 + d.pitch / 100 + d.bend) : SONGS[0].bpm, [beats, name] = BEATS[clamp(Math.floor(mix.time * 6), 0, 5)], t = beats * 60 / bpm;
  mix.beats = name + ' beat';
  if (Math.abs(t - (mix.sentTime || 0)) > 1e-5) { mix.sentTime = t; send('mix', { time: t }); }
}
function setPitch(d, p, fromSync) {
  d.pitch = Math.round(p * 100) / 100;
  if (!fromSync) d.lock = false;
  d.shown = performance.now() + 1200;
  send('deck', d.k, { pitch: d.pitch / 100 });
}
function setBend(d, dir) { d.bend = dir * .04; d.shown = performance.now() + 1200; send('deck', d.k, { bend: d.bend }); }
function setCross(x) { mix.cross = clamp(x, 0, 1); pushMix(); }
let gliding = 0, autoHandoff = true;
function glide(to) {
  const from = mix.cross, began = performance.now(), me = ++gliding;
  const step = () => { if (me !== gliding) return; const t = Math.min(1, (performance.now() - began) / 400); setCross(from + (to - from) * t); if (t < 1) setTimeout(step, 16); };
  step();
}
// Nobody has to wait for the web's pretend player: if a deck gets too close to it, it skips ahead
const keepAhead = d => { if (d.running && !d.following && live - d.pos < DELAY) { live = d.pos + DELAY; act('player', live); } };
const toggleMotor = d => {
  if (wait && !d.k) return endWait();
  if (isEmpty(d)) return sayEmpty(d);
  d.running = !d.running; if (d.running) d.parked = null; act('motor', d.k, d.running); keepAhead(d); refresh();
};
const backspin = d => isEmpty(d) ? sayEmpty(d) : act('spin', d.k);
const toggleSlip = d => { d.slip = !d.slip; send('deck', d.k, { slip: d.slip }); };
const setReverse = (d, on) => { d.rev = on; send('deck', d.k, { reverse: on }); };
const setCut = (d, on) => send('deck', d.k, { cut: on });
function goLive() { const d = decks[0]; wait = null; if (d.loopOn) loopOff(d); d.parked = null; d.has = true; d.pos = live; d.running = d.following = true; d.at = songAt(live); act('live', 0); refresh(); say('Deck A is live: what the player plays, as it plays it'); }
function nextSong() {
  const idle = other(leader);
  if (idle.running) return say('Both decks are playing: stop one, and it can take the next song');
  const next = (decks[leader].at || songAt(decks[leader].pos)).end;
  if (live <= next) return sayEmpty(idle);
  park(idle, next);
  refresh();
}
function cue(d, i, clear) {
  if (isEmpty(d)) return sayEmpty(d);
  if (clear) { d.cues[i] = -1; return act('setcue', d.k, i, -1); }
  act('cue', d.k, i);
  if (d.cues[i] < 0) d.cues[i] = d.pos;
  else { d.pos = d.cues[i]; if (!d.running && d.parked !== null && !isReady(d)) d.parked = null; d.following = false; d.at = songAt(d.pos); keepAhead(d); refresh(); }
}
function loopOff(d) { d.loopOn = false; act('deck', d.k, { loopOn: false }); }
function toggleLoop(d) {
  if (d.loopOn) return loopOff(d);
  if (!d.at) return;
  const T = period(d), len = d.loop * T, step = Math.min(1, d.loop) * T, o = d.at.start;
  let s = o + Math.round((d.pos - o) / step) * step;
  if (s + len > d.at.end) s = o + Math.floor((d.at.end - len - o) / step) * step;
  Object.assign(d, { loopOn: true, loopStart: s, loopLen: len });
  act('deck', d.k, { loopOn: true, loopStart: s, loopLen: len });
}
const SIZES = [.5, 1, 2, 4, 8];
function changeLoop(d, by) {
  d.loop = SIZES[clamp(SIZES.indexOf(d.loop) + by, 0, 4)];
  if (d.loopOn) { d.loopLen = Math.min(d.loop * period(d), d.at.end - d.loopStart); act('deck', d.k, { loopLen: d.loopLen }); }
}
// The pitch that brings this deck to the other's tempo, taking it, half or double: whichever needs least. Null past ±8%
function syncPitch(d) {
  const o = other(d.k);
  if (!d.at || !o.at) return null;
  const own = tempo(d), t = tempo(o) * (1 + o.pitch / 100), gap = x => Math.abs(Math.log(x / own));
  const p = ([t, t / 2, t * 2].sort((a, b) => gap(a) - gap(b))[0] / own - 1) * 100;
  return Math.abs(p) <= 8.0001 ? Math.round(p * 100) / 100 : null;
}
function sync(d) {
  if (d.lock) { d.lock = false; return; }
  const o = other(d.k), p = syncPitch(d);
  if (isEmpty(d)) return sayEmpty(d);
  if (isEmpty(o)) return sayEmpty(o);
  if (p === null) return say('Too far apart to sync: that would take more than ±8%');
  o.lock = false;
  setPitch(d, p, true);
  d.lock = true;
  if (d.running && o.running) {   // Beats on beats: a move of less than half of one
    const phase = x => { const v = (x.pos - x.at.start) / period(x); return v - Math.floor(v); };
    let shift = phase(o) - phase(d);
    if (shift >= .5) shift--;
    if (shift < -.5) shift++;
    if (Math.abs(shift) > .01) { d.pos += shift * period(d); act('nudge', d.k, shift * period(d)); }
  }
}
const FACTORS = [1, 2, .5];
const cycleTempo = d => { if (d.at) { const s = d.at.song; s.factor = FACTORS[(FACTORS.indexOf(s.factor) + 1) % 3]; } };

// Scratching. 1000 points of hand is 3 seconds of record, as in the app; a finger on glass turns it exactly
function touch(d, on) {
  if (on && isEmpty(d)) return;
  if (d.touching === on) return;
  d.touching = on;
  act('touch', d.k, on);
}
const scratch = (d, points) => { if (!d.touching) return; moved += Math.abs(points); send('move', d.k, points * 3 / 1000 * SR); };

// ── The screen ──
$('menuright').innerHTML = `<button id="tray" aria-haspopup="menu" aria-label="Nightshift" title="Nightshift">${mark(20)}</button><svg width="26" height="13" viewBox="0 0 26 13" aria-hidden="true"><rect x=".5" y=".5" width="22" height="12" rx="3.8" fill="none" stroke="currentColor" stroke-opacity=".45"/><rect x="2" y="2" width="15.5" height="9" rx="2.4" fill="currentColor"/><path d="M24 4.4v4.2a2.3 2.3 0 0 0 0-4.2Z" fill="currentColor" fill-opacity=".5"/></svg><svg width="18" height="13" viewBox="0 0 18 13" fill="none" stroke="currentColor" stroke-width="2.1" aria-hidden="true"><path d="M1.22 5.02A11 11 0 0 1 16.78 5.02M4.12 7.92A6.9 6.9 0 0 1 13.88 7.92"/><path d="M9 12.8L6.45 10.25A3.6 3.6 0 0 1 11.55 10.25Z" fill="currentColor" stroke="none"/></svg><span aria-hidden="true"><i>${new Date().toLocaleString('en-US', { weekday: 'short' })} </i>${new Date().toLocaleString('en-US', { hour: 'numeric', minute: '2-digit' })}</span>`;

const box = $('notchbox');
box.innerHTML = island() + consolePanel();
const deckOf = el => decks[+el.dataset.deck];
const PLAYS = '<svg width="18" height="20" viewBox="0 0 14 16" aria-hidden="true"><path d="M2 1v14l11-7Z" fill="currentColor"/></svg>', PAUSED = '<svg width="18" height="20" viewBox="0 0 14 16" fill="currentColor" aria-hidden="true"><rect x="1" width="4.2" height="16" rx="1.2"/><rect x="8.8" width="4.2" height="16" rx="1.2"/></svg>';
// On a phone the decks are as large as the screen takes, and everything on them but the records is only there to be seen
function fitPhone() {
  const on = isPhone.matches, s = $('screen'), W = s.clientWidth, H = document.documentElement.clientHeight - 16;
  for (const el of $$('button,[role=slider]', box)) el.inert = on;
  if (!on) return s.style.setProperty('--s', '');
  s.style.setProperty('--s', onSide.matches ? Math.min((W - 66) / PANEL_H, (s.clientHeight - 10) / PANEL_W) : Math.min((W - 8) / PANEL_W, Math.max(.6, (H - 76) / PANEL_H)));
}
new ResizeObserver(fitPhone).observe($('screen'));
for (const q of [isPhone, onSide]) q.addEventListener('change', fitPhone);
fitPhone();

// The player's window: what it plays, a minute ahead of what you hear
const nowPlaying = () => songAt(live);
// As on a Mac, the menu bar names the app in front: the player once it is clicked, Finder after a click on the desktop.
// Never Nightshift, which takes nobody's place
let front = 'Finder';   // Or 'player', or 'Notes'
const nameFront = () => { $('front').textContent = front === 'player' ? APPS[app].menu : front; $('notes').classList.toggle('front', front === 'Notes'); if (front !== 'Finder') $('screen').dataset.top = front; };
const bringUp = to => { front = to; nameFront(); };
const toPlayer = () => { front = playerShown() ? 'player' : 'Finder'; };
$('screen').addEventListener('pointerdown', e => { const to = e.target.closest('.player') ? 'player' : e.target.closest('.notes') ? 'Notes' : e.target === $('screen') && 'Finder'; if (to) bringUp(to); });
function drawPlayer() {
  const { song: now } = nowPlaying(), next = order[(order.indexOf(now) + 1) % order.length], a = APPS[app];
  const pp = `<button id="pp" aria-label="${playing ? 'Pause' : 'Play'}"><svg width="14" height="16" viewBox="0 0 14 16" fill="#131314">${playing ? '<rect width="5" height="16" rx="1.5"/><rect x="9" width="5" height="16" rx="1.5"/>' : '<path d="M2 1v14l11-7Z"/>'}</svg></button>`;
  const words = `<div><b>${now.title}</b>${now.artist}</div>`, bar = '<div class="bar"><i></i></div>';
  const row = s => `<li><button data-song="${s.id}" class="${s === now ? 'on' : ''}">${thumb(s)}<span>${s.title}</span>${clock(s.len / SR)}</button></li>`;
  const lights = '<i></i><i></i><i></i>';
  $('player').className = 'player w' + app;
  $('player').innerHTML = [
    // A list, with what is playing on top
    () => `<header>${lights}<span>${logo(a)}</span></header><div class="now">${thumb(now)}${words}${pp}</div>${bar}<ul class="list">${order.map(row).join('')}</ul>`,
    // A big sleeve
    () => `<header>${lights}<span>${logo(a)}</span></header><div class="sleeve">${thumb(now)}</div><div class="now">${words}${pp}</div>${bar}<ul class="list">${row(next)}</ul>`,
    // A video in a browser
    () => `<header>${lights}<span class="url">${logo(a)}</span></header><div class="video"><svg viewBox="0 0 160 90" preserveAspectRatio="xMidYMid slice" aria-hidden="true"><svg y="-35" width="160" height="160" viewBox="0 0 100 100">${now.cover}</svg></svg>${bar}</div><div class="now">${words}${pp}</div><ul class="list">${row(next)}</ul>`,
  ][app]();
  // Where the sound comes from: the player itself, until Nightshift silences it and plays it on the decks
  const at = captured ? 'Muted here' : direct && playing ? 'Playing here' : '';
  if (at) $('sound').textContent = at;
  $('sound').className = `sound w${app}${at ? ' show' : ''}`;
  drawPlayer.now = now;
  $$('[data-app]').forEach((b, i) => b.classList.toggle('on', i === app));
  nameFront();
  $('source').firstElementChild.innerHTML = captured ? logo(a) : '';
  $('source').querySelector('span').textContent = captured ? a.name : 'Choose source';
  $('stop').hidden = $('delay').hidden = !captured;
  $('pause').innerHTML = playing ? PAUSED : PLAYS; $('pause').setAttribute('aria-label', playing ? 'Pause' : 'Play');
}
const playSong = (i, play = true) => load(i).then(() => { hand(i); begin(i, direct ? 'direct' : 'play'); setPlaying(play); }).catch(() => say('That song didn’t load'));
// Another app: its window comes to the front, and the decks have what it plays
function setApp(i) {
  if (i === app && started) { if (!playing && !direct) setPlaying(true); return; }
  app = i;
  if (started) { drawPlayer(); playSong(i, playing || !direct); } else { set(i); drawPlayer(); start(i); }
  showPlayer();
}
function showPlayer() {
  toPlayer(); nameFront();
  $('player').animate?.([{ opacity: 0, transform: 'translateY(14px) scale(.97)' }, { opacity: 1, transform: 'none' }], { duration: 260, easing: 'cubic-bezier(.2,.9,.3,1)' });
}
// The Dock, with the apps' own icons (CREDITS.md). Nightshift isn't in it: it lives in the menu bar. A click brings an app
// to the front; a player also becomes the one on the decks, as when picked there
$('dock').innerHTML = [['Finder', 'class="open" data-front="Finder"'], ['Spotify', 'data-app="0"'], ['Music', 'data-app="1"'], ['Safari', 'data-app="2"'], null, ['Notes', 'data-front="Notes"']].map(i => i
  ? `<button ${i[1]} aria-label="Open ${i[0]}"><img src="img/apps/${i[0].toLowerCase()}.webp" width="256" height="256" alt="" draggable="false"><span>${i[0]}</span></button>` : '<hr>').join('');
// A Notes window, opened from the Dock once the tour is over: it can be dragged, closed and covered, and is always behind the decks
const NOTES = [
  ['Cheat sheet', 'Keys to press', `<table><tr><th scope="col">Key</th><th scope="col">Action</th></tr>${[['A or ←', 'Crossfader toward A while held'], ['D or →', 'Crossfader toward B while held'], ['Shift A or Shift ←', 'Move it toward A, and it stays'], ['Shift D or Shift →', 'Move it toward B, and it stays'], ['W S', 'Deck A louder, quieter'], ['↑ ↓', 'Deck B louder, quieter'], ['M', 'Start or stop the record'], ['Y', 'Match the beats'], ['O', 'Loop four beats'], ['B', 'Backspin'], ['?', 'All the shortcuts']].map(([k, t]) => `<tr><td>${k.split(' ').map(x => x === 'or' ? x : `<kbd>${x}</kbd>`).join(' ')}</td><td>${t}</td></tr>`).join('')}</table>`],
  ['How it works', 'A minute behind', '<p>1. Play music anywhere, as always.</p><p>2. Nightshift mutes the player and keeps its sound. The decks play it a minute later.</p><p>3. When the player gets to its next song, that song is ready on Deck B.</p><p>4. So there’s a minute to mix the two.</p>'],
  ['Tonight', 'One more song', ''],
];
const TODO = [['Finish the slides', true], ['Reply to Mara', true], ['One more song', false], ['Go to bed', false]];
const WRITTEN = new Date().toLocaleString('en-US', { dateStyle: 'long', timeStyle: 'short' });
let note = 0;
const notes = $('notes'), notesIcon = $('dock').querySelector('[data-front=Notes]');
function drawNotes() {
  const todo = () => TODO.map(([t, on], i) => `<button class="todo" data-todo="${i}" role="checkbox" aria-checked="${on}"><i></i>${t}</button>`).join('');
  notes.innerHTML = `<nav><div class="lights"><button data-win="close" aria-label="Close"></button><button data-win="hide" aria-label="Minimize"></button><i></i></div>${NOTES.map(([t, s], i) => `<button data-note="${i}" class="${i === note ? 'on' : ''}"><b>${t}</b>${s}</button>`).join('')}</nav><article><time>${WRITTEN}</time><h3>${NOTES[note][0]}</h3>${NOTES[note][2] || todo()}</article>`;
}
// Redrawn: the keyboard goes on from where it was; the pointer leaves nothing focused
const refocus = (s, keys) => { if (keys) notes.querySelector(s).focus({ preventScroll: true }); };
function tick(i, keys) { TODO[i][1] = !TODO[i][1]; drawNotes(); refocus(`[data-todo="${i}"]`, keys); }
let early;
function openNotes() {
  if (!tour.over && tour.n < LAST || tour.n < 0) {   // One thing at a time
    const label = notesIcon.querySelector('span');
    label.textContent = started ? 'Finish the tour first' : 'Pick a player on the left to start the tour'; clearTimeout(early); early = setTimeout(() => label.textContent = 'Notes', 2800);
    return;
  }
  const was = !notes.hidden;
  notes.hidden = false; notesIcon.classList.add('open');
  // Left with its buttons under the decks, where nobody could close it: back to where it opens
  const p = box.querySelector('.panel').getBoundingClientRect(), r = notes.getBoundingClientRect();
  if (spot && r.left + 60 > p.left && r.left < p.right && r.top + 12 < p.bottom) { spot = null; notes.style.left = notes.style.top = ''; }
  keepIn(); bringUp('Notes');
  if (!was) notes.animate?.([{ opacity: 0, transform: 'translateY(14px) scale(.97)' }, { opacity: 1, transform: 'none' }], { duration: 260, easing: 'cubic-bezier(.2,.9,.3,1)' });
}
// Minimized, it is still open: the dot stays
function closeNotes(quit) { notes.hidden = true; if (quit) notesIcon.classList.remove('open'); toPlayer(); nameFront(); }
// Where it has been dragged to: between the menu bar and the Dock, and between the sides. Not dragged yet, it is where the styles put it
let spot = null;
function keepIn() {
  if (!spot || notes.hidden) return;
  spot = { x: clamp(spot.x, 0, $('screen').clientWidth - notes.offsetWidth), y: clamp(spot.y, document.querySelector('.menubar').offsetHeight, $('dock').offsetTop - 1 - notes.offsetHeight) };
  Object.assign(notes.style, { left: spot.x + 'px', top: spot.y + 'px' });
}
new ResizeObserver(keepIn).observe($('screen'));
// The bubble about the sound, level with the player's icon
new ResizeObserver(() => $('sound').style.setProperty('--up', $('player').offsetHeight - 17 + 'px')).observe($('player'));
notes.addEventListener('pointerdown', e => {
  if (e.button || dragging || e.target.closest('button')) return;   // By anything that isn't a button: the decks can cover its title bar
  const x = e.clientX - notes.offsetLeft, y = e.clientY - notes.offsetTop;
  dragging = { id: e.pointerId, move: m => { spot = { x: m.clientX - x, y: m.clientY - y }; keepIn(); } };
  try { notes.setPointerCapture(e.pointerId); } catch {}
});
drawNotes();
const fromDock = i => i === app && started ? showPlayer() : setApp(i);
let tipTimer;
function tip(text, ms) { clearTimeout(tipTimer); const t = $('tip'); if (text) t.textContent = text; t.classList.toggle('show', !!text); if (ms) tipTimer = setTimeout(() => t.classList.remove('show'), ms); }

$('card').innerHTML = `<button aria-label="Close" id="cardclose">×</button>` + [
  ['On a record', [['Drag', 'Hold the record, and scratch'], ['Two fingers', 'Swipe to scratch']]],
  ['Decks: the one under the pointer', [['1 2 3 4', 'Deck A hot cues: set, or jump'], ['5 6 7 8', 'Deck B hot cues'], ['⇧ + number', 'Clear that cue'], ['M', 'Start / stop'], ['B', 'Backspin'], ['Hold R', 'Play backward (censor with Slip)'], ['E', 'Slip on / off'], ['L · Return', 'Deck A to live']]],
  ['Crossfader', [['Hold ← or A', 'A step left; twice: left end'], ['Hold → or D', 'A step right; twice: right end'], ['Hold both', 'The middle: both decks open'], ['⇧ + ← →', 'Move the slider itself'], ['Hold Space', 'Cut the deck under the pointer']]],
  ['Volume: W S for A, ↑ ↓ for B', [['Hold W or ↑', 'A step up; twice: the top'], ['Hold S or ↓', 'A step down; twice: silent'], ['⇧ + key', 'Move the fader itself']]],
  ['Mix', [['Y', 'Sync to the other deck'], ['N', 'The waiting deck to the next song'], ['O', 'Loop on / off'], ['[ ]', 'Loop length /2 or ×2']]],
  ['Knobs and faders', [['Drag, scroll', 'Turn or slide (⇧ for fine steps)'], ['Double-click', 'Back to the default']]],
  ['Panel', [['?', 'This card'], ['Esc', 'Close the card, or the panel']]],
].map(([h, rows]) => `<section><h3>${h}</h3>${rows.map(([a, b]) => `<div><b>${a}</b>${b}</div>`).join('')}</section>`).join('');
// A Mac menu under a button. Items: { label, icon, on, mark, off, hint, run }, or null for a line between them
let menu = null;
function closeMenu(refocus) {
  if (!menu) return;
  const { el, from } = menu;
  menu = null;
  el.remove();
  from.setAttribute('aria-expanded', 'false');
  if (refocus) from.focus();
}
function openMenu(from, items, byKey) {
  if (menu?.from === from) return closeMenu();
  closeMenu();
  const el = document.createElement('div'), ticks = items.some(i => i && 'on' in i);
  el.className = 'menu';
  el.setAttribute('role', 'menu');
  el.innerHTML = items.map((i, n) => i ? `<button role="menuitem${'on' in i ? 'checkbox' : ''}" ${'on' in i ? `aria-checked="${i.on}"` : ''} data-item="${n}" tabindex="-1" ${i.off ? 'disabled' : ''}>${ticks ? `<b>${i.on ? '✓' : i.mark || ''}</b>` : ''}${i.icon || ''}<span>${i.label}</span>${i.hint ? `<em>${i.hint}</em>` : ''}</button>` : '<hr>').join('');
  const r = from.getBoundingClientRect(), box = $('screen').getBoundingClientRect();
  $('screen').append(el);
  const edge = $('screen').clientLeft;   // the screen's border: 9, or 6 on a phone
  el.style.left = clamp((from.id === 'dots' ? r.right - el.offsetWidth : r.left) - box.left - edge, 6, box.width - el.offsetWidth - 24) + 'px';
  el.style.top = r.bottom - box.top - edge + 5 + 'px';
  from.setAttribute('aria-expanded', 'true');
  menu = { el, from };
  const all = $$('button:not(:disabled)', el);
  el.onpointermove = e => e.target.closest('button:not(:disabled)')?.focus({ preventScroll: true });
  el.onpointerleave = () => { if (el.contains(document.activeElement)) document.activeElement.blur(); };
  el.onclick = e => { e.stopPropagation(); const b = e.target.closest('button'); if (b) { const { run } = items[b.dataset.item]; closeMenu(); run(); } };
  el.move = by => { const at = all.indexOf(document.activeElement); all[at < 0 ? (by > 0 ? 0 : all.length - 1) : (at + by + all.length) % all.length].focus({ preventScroll: true }); };
  if (byKey) all[0].focus();
}
addEventListener('pointerdown', e => { if (menu && !e.target.closest('.menu') && !menu.from.contains(e.target)) closeMenu(); }, true);
addEventListener('resize', () => closeMenu());
addEventListener('keydown', e => {   // An open menu has the keyboard
  if (!menu) return;
  e.stopImmediatePropagation();
  const c = e.code;
  if (/^(Enter|Space)$/.test(c)) return;   // The focused item's own click
  e.preventDefault();
  if (c === 'Escape') closeMenu(true);
  else if (c === 'ArrowDown') menu.el.move(1);
  else if (c === 'ArrowUp') menu.el.move(-1);
  else if (c === 'Tab') closeMenu();
});
// As the app's: a tick on the source, which lets go of it when picked again, and a note on what is making sound
const sourceMenu = () => [
  ...APPS.map((a, i) => ({ label: a.name, icon: logo(a), on: i === app && captured, mark: i === app && playing ? '♪' : '', run: () => i === app && captured ? stopCapture() : direct ? capture(i) : started ? captured ? setApp(i) : capture(i, 'play') : (app = i, set(i), drawPlayer(), showPlayer(), start(i, isPhone.matches ? 'play' : 'wait')) })),
  null, { label: 'Refresh', run() {} },
];
// The menu bar icon's own menu, as in the app; what only makes sense there is dimmed
const trayMenu = () => {
  const shown = box.classList.contains('open');
  return [
    ...isPhone.matches ? [] : [{ label: shown ? 'Hide Deck' : 'Show Deck', run() { setPinned(false); open(!shown); } }, { label: shown && pinned ? 'Unpin Deck' : 'Pin Deck', run() { const on = !(shown && pinned); setPinned(on); if (on) open(true); } }, null],
    { label: 'Source', off: true }, ...sourceMenu().slice(0, APPS.length).map(i => ({ ...i, mark: '' })),
    ...captured ? [{ label: 'Stop Capturing', run: stopCapture }] : [],
    null, { label: 'Settings…', off: true }, { label: 'Quit Nightshift', off: true },
  ];
};
const modeMenu = () => [
  { label: 'Mix', on: true, run() {} }, { label: 'Scratch', on: false, off: true, hint: 'in the app' },
  null, { label: 'Auto hand-off', on: autoHandoff, run() { autoHandoff = !autoHandoff; if (started) refresh(); } },
  null, { label: 'Keyboard Shortcuts', hint: '?', run: () => card(true) }, { label: 'Settings…', off: true },
];
const card = on => { $('card').hidden = !(on ?? $('card').hidden); };

// The island: opens on a short hover, closes a moment after the pointer leaves, unless pinned
let pinned = true, dwell;
const open = on => { if (!on) closeMenu(); box.classList.toggle('open', on); if (!on) card(false); };
const setPinned = on => { pinned = on; $('pin').classList.toggle('on', on); };
// Out from the start, with the button to press lying across it
setPinned(true); open(true);
box.addEventListener('pointerenter', () => { clearTimeout(dwell); dwell = setTimeout(() => open(true), 200); }, true);
$('notchbox').addEventListener('pointerleave', () => { clearTimeout(dwell); if (!pinned) dwell = setTimeout(() => { if (!decks.some(d => d.touching) && !dragging && !menu) open(false); }, 450); });

// ── Drawing, once a frame ──
const ui = [0, 1].map(k => { const u = document.querySelector(`[data-unit="${k}"]`); return { u, plat: u.querySelector('.platter'), left: u.querySelector('[data-left]'), bpm: u.querySelector('[data-bpm]'), strip: u.querySelector('[data-strip]'), sand: u.querySelector('.sand'), fx: u.querySelector('.effects'), effects: new CoverEffects(), spindle: u.querySelector('.spindle'), table: u.querySelector('.turntable'), arcs: $$('.posarc', u), pads: $$('.pad', u), keys: Object.fromEntries($$('[data-key]', u).map(b => [b.dataset.key, b])), vol: document.querySelector(`[data-fader="${k}"]`) }; });
const knobs = $$('[data-knob]'), ears = $$('i', $('islandmeter')), cross = document.querySelector('[data-cross]');
const text = (el, t) => { if (el.textContent !== t) el.textContent = t; };
const minute = () => { const s = Math.ceil(wait.left * 60); return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`; };   // The wait, as the app counts it
ui.forEach((w, k) => drawLetter(w.u.querySelector('[data-letter]'), k));
function drawPlatter(w, d, song) {
  if (d.k && warm) song = 'warm';
  const face = w.plat.querySelector('.face');
  if (w.face !== song || !face.firstChild) { w.face = song; face.innerHTML = song === 'warm' ? warmUpFace() : recordFace(song?.cover, d.k); w.table.classList.toggle('warm', song === 'warm'); }
  if (song === 'warm') { face.removeAttribute('transform'); face.querySelector('.label').setAttribute('transform', `rotate(${warm.turns % 1 * 360})`); }
  else face.setAttribute('transform', `rotate(${(d.pos % TURN) / TURN * 360} 88 88)`);
  const far = song === 'warm' ? 0 : wait ? d.k ? 0 : 1 - wait.left : hour && !d.k ? 1 : d.at ? clamp((d.pos - d.at.start) / (d.at.end - d.at.start), 0, 1) : 0;   // Waiting: the ring fills up, and the deck starts
  const path = arc(88, RING, 0, far);
  if (w.arc !== path) { w.arc = path; for (const p of w.arcs) p.setAttribute('d', path); }
  w.table.classList.toggle('held', d.touching);
}
// Deck A's wait on its record, as in the app: an hourglass on its cover, then the light that uncovers the cover
let hour = null;   // { sand, ended }
function drawHour(now) {
  if (wait && (!hour || hour.ended)) hour = { sand: new Sand((LISTEN + WARMUP) * 60 / order[0].bpm) };
  if (!wait && hour && !captured) hour = null;
  if (hour) {
    if (wait) hour.sand.advance(1 - wait.left); else hour.ended ??= now;
    const since = hour.ended && (now - hour.ended) / 1000;
    if (since > Sand.SWEEP) hour = null; else hour.sand.draw(ui[0].sand, mosaicOf(artOf(order[0])).glass, since);
  }
  ui[0].sand.hidden = !hour;
  ui[0].table.classList.toggle('waits', !!hour); ui[0].table.classList.toggle('parked', !!wait);
}
// The record on Deck B that the crackle and drums of the wait come from; it goes at once when the deck is wanted for its song
let warm = null, warmTaken = false, warmAt = 0;
function drawWarmUp(now) {
  const b = decks[1], dt = playing ? Math.min(.1, (now - warmAt) / 1000) : 0;
  warmAt = now;
  if (!wait && !warm) warmTaken = false;
  if (b.running || b.has && (b.touching || b.spinning)) warmTaken = true;
  if (!captured || warmTaken) warm = null;
  else { if (wait && (!warm || warm.ended)) warm = new WarmUp(); if (warm && !warm.advance(dt, wait || tailing)) warm = null; }
  ui[1].table.classList.toggle('armup', !!warm?.up); ui[1].table.classList.toggle('ended', !!warm?.ended);
}
// What is being done to a deck's sound, on its cover
function drawEffects(w, d, song, now) {
  const fx = w.effects, off = !captured || !!(d.k ? warm : wait);
  if (now - (w.fxAt || 0) < 30) return;   // 30 pictures a second, as in the app
  w.fxAt = now;
  const s = { turned: d.pos / TURN, speed: d.vel, touching: d.touching, spinning: d.spinning, peak: playing ? d.peak : 0, filter: d.filter * 2 - 1, beat: song ? (d.pos - d.at.start) / period(d) % 1 : 1, echoMix: mix.echo, echoFeedback: mix.fdbk * .9, echoTime: mix.sentTime || .25 };
  d.peak = 0;
  if (off || !CoverEffects.doing(s) && (fx.last === null || fx.over)) { fx.last = null; w.fx.hidden = true; return; }
  fx.advance(now / 1000, s);
  w.fx.hidden = fx.dark;
  if (!fx.dark) fx.draw(w.fx, mosaicOf(song && artOf(song)).copy, s.turned);
}
const peakOf = at => (t0, t1) => {
  const p = at.song.peaks, a = (t0 * SR - at.start) / 240, b = (t1 * SR - at.start) / 240;
  if (!p || b <= 0 || a >= p.length) return 0;
  let m = 0;
  for (let i = Math.max(0, Math.floor(a)), e = Math.min(p.length, Math.max(i + 1, Math.ceil(b))); i < e; i++) m = Math.max(m, p[i]);
  return m;
};
const lit = level => level > 1e-4 ? clamp((20 * Math.log10(level) + 36) / 36, 0, 1) : 0;   // 36 dB from the bottom cell to the top
const KNOB = {
  pitch: { get: d => d.pitch / 16 + .5, set: (d, v) => setPitch(d, (v - .5) * 16), rest: .5 },
  filter: { get: d => d.filter, set: (d, v) => { d.filter = v; pushTone(d); }, rest: .5 },
  echo: { get: () => mix.echo, set: (_, v) => { mix.echo = v; pushMix(); }, rest: 0 },
  time: { get: () => mix.time, set: (_, v) => { mix.time = v; pushEcho(); }, rest: 315 / 940 },
  fdbk: { get: () => mix.fdbk, set: (_, v) => { mix.fdbk = v; pushMix(); }, rest: .5 },
};
function knobOf(el) {
  const [, name, c, band] = el.dataset.knob.match(/^([a-z]+)([AB]?)(\d?)$/), d = decks[c === 'B' ? 1 : 0];
  const spec = name === 'eq' ? { get: () => d.eq[band], set: (_, v) => { d.eq[band] = v; pushTone(d); }, rest: .5 } : KNOB[name];
  return { get: () => spec.get(d), set: v => spec.set(d, v), rest: spec.rest, centre: spec.rest === .5 && name !== 'fdbk', bend: () => name === 'pitch' ? d.bend * 100 / 16 : 0 };
}
for (const el of knobs) el.knob = knobOf(el);

// The collapsed island (CollapsedIsland, IslandMeter): the record you hear, and a level meter, orange behind the
// player and white on live, or two bars while the player is paused. With nothing captured, only the notch is left
const isle = box.querySelector('.island'), shape = isle.querySelector('.shape'), EARS = 222, BARE = 148;
let isleW = BARE;
function drawIsland() {
  const lead = decks[leader], m = $('islandmark'), song = lead.at?.song, want = captured ? EARS : BARE;
  if (isleW !== want || !isle.style.width) {
    isleW = Math.abs(want - isleW) < .5 ? want : isleW + (want - isleW) * .22;
    isle.style.width = isleW + 'px';
    shape.setAttribute('viewBox', `0 0 ${isleW} 34`);
    shape.innerHTML = notchShape(isleW, 34, 6, 10).match(/<path.*?>/)[0];
  }
  isle.classList.toggle('bare', !captured);
  if (m.song !== song) { m.song = song; m.innerHTML = mark(20.7, song?.cover); }
  m.querySelector('g')?.setAttribute('transform', `rotate(${(lead.pos % TURN) / TURN * 360} 7.3 9)`);
  const counting = wait && playing;
  text($('islandtime'), counting ? minute() : '');
  $('islandmeter').className = `ear meter3${counting ? ' counting' : playing ? '' : ' paused'}${decks[0].following ? ' live' : ''}`;
  ears.forEach((e, i) => { e.style.height = playing ? 3 + 10 * Math.min(1, mix.level * [1, 1.4, .8][i]) + 'px' : ''; });
}

function readout(el, value, unit, tone) {
  const c = el.querySelector('canvas');
  if (el.dataset.value !== value) { el.dataset.value = value; c.setAttribute('aria-label', value); }
  drawReadout(c, value, tone); text(el.querySelector('em'), unit);
}
function draw(now) {
  requestAnimationFrame(draw);
  drawHour(now); drawWarmUp(now);
  for (const d of decks) {
    const w = ui[d.k], song = d.at?.song, left = d.at ? (d.at.end - d.pos) / SR : 0, ready = isReady(d);
    drawPlatter(w, d, song); drawEffects(w, d, song, now);
    const waits = wait && !d.k;
    const [value, unit = '', tone = 'dim'] = !captured ? ['No source'] : waits ? [minute(), 'to start', 'warn'] : !d.at || wait ? ['Waiting'] : ready ? ['Next ready', '', ''] : d.following ? ['Live', '', ''] : [clock(Math.max(0, left)), 'left', left < 30 ? 'warn' : ''];
    readout(w.left, value, unit, tone);
    const p = d.pitch + d.bend * 100;
    const known = d.at && !(waits && !wait.heard);
    readout(w.bpm, known ? (tempo(d) * (1 + p / 100)).toFixed(1) : '−−.−', 'BPM', known ? '' : 'dim');
    text(w.bpm.children[0], (p < 0 ? '−' : '+') + Math.abs(p).toFixed(1) + '%');
    w.bpm.classList.toggle('show', !!d.bend || now < d.shown);
    drawName(w.strip, song ? song.title : captured ? 'Waiting for the next song' : 'No source', song?.artist || '', !song);
    w.pads.forEach((b, i) => b.classList.toggle('lit', d.cues[i] >= 0));
    const on = { play: d.running, live: d.following, next: !wait && (ready || isReady(other(d.k))), spin: d.spinning, sync: d.lock, slip: d.slip, rev: d.rev, loop: d.loopOn, slower: d.bend < 0, faster: d.bend > 0 };
    for (const n in on) w.keys[n]?.classList.toggle('on', on[n]);
    text(w.keys.loop.children[1], d.loop === .5 ? '½' : String(d.loop));
    w.keys.loop.children[2].style.width = d.loopOn ? `calc((100% - 8px) * ${clamp((d.pos - d.loopStart) / d.loopLen, 0, 1).toFixed(3)})` : 0;   // 4 in from either end, as in the app
    setFader(w.vol, d.volHold ?? d.vol);
    $$('[data-kill]', ui[0].u.parentNode).forEach(b => { if ('AB'[d.k] === b.dataset.kill[0]) b.classList.toggle('on', d.kill[b.dataset.kill[1]]); });
  }
  const lead = decks[leader];
  for (const el of knobs) setKnob(el, el.knob.get(), el.knob.bend());
  text(document.querySelector('[data-label="time"]'), mix.beats || '½ beat');
  const x = mix.hold ?? mix.cross;
  cross.querySelector('.cap').setAttribute('transform', `translate(${x * 122} 0)`);
  cross.setAttribute('aria-valuenow', Math.round(x * 100));
  cross.previousElementSibling.style.opacity = 1 - .75 * Math.max(0, x * 2 - 1); cross.nextElementSibling.style.opacity = 1 - .75 * Math.max(0, 1 - x * 2);   // The deck the fader leaves dims
  $('curve').children[0].classList.toggle('on', !mix.cut); $('curve').children[1].classList.toggle('on', mix.cut);
  drawMeter($('meter'), [decks[0].level, mix.level, decks[1].level].map(lit), captured, 60 / (tempo(lead) || 122), now);
  drawIsland();
  for (const d of decks) d.level *= .88;
  mix.level *= .88;
  const heardDecks = decks.filter(d => d.running), delay = Math.max(0, Math.min(...(heardDecks.length ? heardDecks : [decks[0]]).map(d => live - d.pos)) / SR);
  text($('delay'), wait ? '' : `Delay ${delay.toFixed(0)}s`);
  $('status').classList.toggle('wait', !!wait && playing);
  if (wait && playing) text($('status'), wait.heard ? `Warm-up beat · ${SONGS[order[0].id].bpm} BPM\nDeck A comes in on the beat` : 'Listening for the beat\nDrums start once it’s found');
  if (box.classList.contains('open')) drawWave(document.querySelector('.wave'), decks.map(d => d.at && { at: d.pos / SR, speed: Math.max(.5, 1 + d.pitch / 100 + d.bend), beat: period(d) / SR, origin: d.at.start / SR, loop: d.loopOn && [d.loopStart / SR, d.loopLen / SR], peak: peakOf(d.at) }));
  const p = nowPlaying();
  if (p.song !== drawPlayer.now) drawPlayer();
  document.querySelector('.bar i').style.width = clamp((live - p.start) / (p.end - p.start), 0, 1) * 100 + '%';
}

// ── Pointer ──
const hold = { rev: setReverse, slower: (d, on) => setBend(d, on ? -1 : 0), faster: (d, on) => setBend(d, on ? 1 : 0) };
const press = {
  play: toggleMotor, live: goLive, next: nextSong, spin: backspin, sync, slip: toggleSlip, loop: toggleLoop,
  half: d => changeLoop(d, -1), double: d => changeLoop(d, 1),
};
let dragging = null;   // { move(event), up() }
const killOf = b => [decks['AB'.indexOf(b.dataset.kill[0])], +b.dataset.kill[1]];
const setKill = (b, on) => { const [d, i] = killOf(b); d.kill[i] = on; pushTone(d); };
const lastDown = { el: null, t: 0 };
function grab(e) {
  const el = e.target.closest('.platter,[data-knob],[data-fader],[data-cross],[data-key],[data-cue],[data-kill],[data-bpm]');
  if (!el || e.button || isPhone.matches && (!captured || !el.matches('.platter'))) return;
  e.preventDefault();   // Keeps the focus, and so Space and the arrows, off the buttons
  document.activeElement?.blur();
  if (!captured) { wake(); if (!el.matches('[data-knob],[data-fader],[data-cross],.platter')) return; }
  const again = lastDown.el === el && performance.now() - lastDown.t < 350 || e.altKey;
  lastDown.el = el; lastDown.t = performance.now();
  const s = box.getBoundingClientRect().width / box.offsetWidth || 1, by = ev => { const d = [(ev.clientX - at[0]) / s, (ev.clientY - at[1]) / s]; at = [ev.clientX, ev.clientY]; return d; };
  let at = [e.clientX, e.clientY];
  if (el.matches('.platter')) {
    const d = deckOf(el);
    touch(d, true);
    const r = el.getBoundingClientRect(), cx = r.left + r.width / 2, cy = r.top + r.height / 2, angle = ev => Math.atan2(ev.clientY - cy, ev.clientX - cx);
    let a = angle(e);
    dragging = { up: () => touch(d, false), move: ev => {
      if (e.pointerType === 'mouse' && !isPhone.matches) { const [x, y] = by(ev); return scratch(d, x - y); }
      const b = angle(ev); let t = b - a; a = b;
      if (t > Math.PI) t -= 2 * Math.PI; else if (t < -Math.PI) t += 2 * Math.PI;
      if (!d.touching) return;
      moved += Math.abs(t) * 80;
      send('move', d.k, t / (2 * Math.PI) * TURN);
    } };
  } else if (el.matches('[data-knob]')) {
    const k = el.knob;
    if (again) return k.set(k.rest);
    let raw = k.get();
    dragging = { move: ev => { const [x, y] = by(ev); raw = clamp(raw + (x - y) / 110 * (ev.shiftKey ? .25 : 1), 0, 1); k.set(k.centre && Math.abs(raw - .5) < .03 ? .5 : raw); } };
  } else if (el.matches('[data-fader]')) {
    const d = decks[+el.dataset.fader], r = el.getBoundingClientRect(), set = ev => { d.vol = clamp((94.5 - (ev.clientY - r.top) / r.height * 99) / 60, 0, 1.5); if (Math.abs(d.vol - 1) < .04) d.vol = 1; pushVol(d); };
    if (again) { d.vol = 1; return pushVol(d); }
    set(e); dragging = { move: set };
  } else if (el.matches('[data-cross]')) {
    const r = el.getBoundingClientRect(), set = ev => { const x = clamp(((ev.clientX - r.left) / r.width * 142 - 10) / 122, 0, 1); setCross(Math.abs(x - .5) < .03 ? .5 : x); };
    gliding++;
    if (again) return setCross(.5);
    set(e); dragging = { move: set };
  } else if (el.dataset.key) {
    const d = deckOf(el), f = el.dataset.key;
    if (hold[f]) { hold[f](d, true); dragging = { up: () => hold[f](d, false) }; } else press[f](d);
  } else if (el.dataset.cue) cue(deckOf(el), +el.dataset.cue, e.shiftKey || e.altKey);
  else if (el.dataset.kill) {
    const [d, i] = killOf(el), was = d.kill[i];
    setKill(el, !was);
    if (e.altKey) dragging = { up: () => setKill(el, was) };
  } else if (el.dataset.bpm) cycleTempo(decks[+el.dataset.bpm]);
  if (dragging) { dragging.id = e.pointerId; try { el.setPointerCapture(e.pointerId); } catch {} }
}
const drop = e => { if (dragging && dragging.id === e.pointerId) { dragging.up?.(); dragging = null; } };
$('screen').addEventListener('pointerdown', e => { if (!dragging) grab(e); });
$('screen').addEventListener('mousedown', e => { if (e.target.closest('.panel,.menubar,.dock,.notes,.player,.start,.down,.coach')) e.preventDefault(); });   // Or Space would press the last button again
addEventListener('pointermove', e => { if (dragging?.id === e.pointerId) for (const ev of e.getCoalescedEvents?.().length ? e.getCoalescedEvents() : [e]) dragging.move?.(ev); });
addEventListener('pointerup', drop);
addEventListener('pointercancel', drop);
box.addEventListener('pointermove', e => { const r = box.getBoundingClientRect(); hover = e.clientX < r.left + r.width / 2 ? 0 : 1; });

// Two fingers. Browsers don't say when fingers rest or lift, so the record is let go when the swipe has died down
const wheelTimer = [0, 0];
box.addEventListener('wheel', e => {
  const el = e.target.closest('.platter,[data-knob],[data-fader],[data-cross],[data-key="loop"]');
  if (!el || e.ctrlKey || isPhone.matches && !el.matches('.platter')) return;
  if (!captured) return;   // Nothing to turn yet: the page scrolls
  e.preventDefault();
  const unit = e.deltaMode ? 16 : 1, dx = -e.deltaX * unit, dy = -e.deltaY * unit, points = dx - dy;   // Where the fingers went
  if (el.matches('.platter')) {
    const d = deckOf(el);
    if (Math.abs(points) < 3 && !d.touching) return;
    touch(d, true); scratch(d, points);
    if (Math.abs(points) >= 3 || !wheelTimer[d.k]) { clearTimeout(wheelTimer[d.k]); wheelTimer[d.k] = setTimeout(() => { wheelTimer[d.k] = 0; touch(d, false); }, 110); }
  } else if (el.matches('[data-knob]')) el.knob.set(clamp(el.knob.get() + points / 110, 0, 1));
  else if (el.matches('[data-fader]')) { const d = decks[+el.dataset.fader]; d.vol = clamp(d.vol - dy / 90 * 1.5, 0, 1.5); pushVol(d); }
  else if (el.matches('[data-cross]')) { gliding++; setCross(mix.cross + (Math.abs(dx) >= Math.abs(dy) ? dx : -dy) / 122); }
  else if (Math.abs(points) > 12 && performance.now() - (el.last || 0) > 180) { el.last = performance.now(); changeLoop(deckOf(el), Math.sign(points)); }
}, { passive: false });

// Buttons reached with the keyboard or a screen reader come as clicks without a pointer
$('screen').addEventListener('click', e => {
  const el = e.target.closest('button');
  if (isPhone.matches && started && e.target.closest('.panel')) { if (!e.target.closest('.platter')) tip('Try more features\non your Mac', 2200); return; }
  if (!el) { if (e.target.closest('.island')) open(true); return; }
  const d = el.dataset;
  if (el.id === 'start') wake();
  else if (el.id === 'pause') setPlaying(!playing);
  else if (d.app) fromDock(+d.app);
  else if (d.front) d.front === 'Notes' ? openNotes() : bringUp('Finder');
  else if (d.win) closeNotes(d.win === 'close');
  else if (d.note) { note = +d.note; bringUp('Notes'); drawNotes(); refocus('.on', !e.detail); }
  else if (d.todo) tick(+d.todo, !e.detail);
  else if (el.id === 'pp') started ? setPlaying(!playing) : start(app, undefined, true);
  else if (d.song) { if (started) playSong(+d.song); else { set(+d.song); start(+d.song, undefined, true); } }
  else if (el.id === 'stop') stopCapture();
  else if (el.id === 'pin') { setPinned(!pinned); }
  else if (el.id === 'curve') { mix.cut = !mix.cut; pushMix(); }
  else if (el.id === 'source') openMenu(el, sourceMenu(), !e.detail);
  else if (el.id === 'tray' || el.id === 'dots') openMenu(el, trayMenu(), !e.detail);
  else if (el.id === 'mode') openMenu(el, modeMenu(), !e.detail);
  else if (el.id === 'cardclose') card(false);
  else if (!e.detail) {
    if (!captured) wake();
    else if (d.key) { const k = deckOf(el); if (hold[d.key]) { hold[d.key](k, true); setTimeout(() => hold[d.key](k, false), 500); } else press[d.key](k); }
    else if (d.cue) cue(deckOf(el), +d.cue, e.shiftKey);
    else if (d.kill) { const [k, i] = killOf(el); setKill(el, !k.kill[i]); }
    else if (d.bpm) cycleTempo(decks[+d.bpm]);
  }
});

// To the Mac: the phone's own ways of sending a link, AirDrop among them, or else a copy of it
$('send').onclick = async () => {
  const url = location.origin + location.pathname, b = $('send');
  if (navigator.share) return navigator.share({ title: 'Nightshift', url }).catch(() => {});
  try { await navigator.clipboard.writeText(url); b.textContent = 'Link copied'; } catch { b.textContent = url.replace(/^https?:\/\//, ''); }
};

// The records behind the Mac: the one picked is the one the player puts on
for (const s of SONGS) $('rack').querySelector(`[data-play="${s.id}"]`).setAttribute('aria-label', `Play ${s.title}`);
$('rack').addEventListener('click', e => {
  const b = e.target.closest('[data-play]');
  if (!b) return;
  const i = +b.dataset.play;
  // Before the decks have the music, a record is only put on: pressing play is the tour's first step
  if (started) { playSong(i, playing || !direct); toMac(); } else { set(i); drawPlayer(); start(i); }
});

// Scrolling towards the Mac catches on it, and stays caught while the swipe dies down. Then it lets go, and does not
// catch again until the visitor has been well away from it or back at the top
let catchable = true, lastY = scrollY, calm;
const offMac = () => { const r = $('try').getBoundingClientRect(); return (r.top + r.bottom - innerHeight) / 2; };   // Below the middle: more than 0
function settled() {
  const off = Math.abs(offMac());
  if (off < 4) { catchable = false; document.documentElement.classList.remove('snap'); }
  else if (off > innerHeight * .42 || scrollY < 2) { catchable = true; document.documentElement.classList.remove('snap'); }
}
const stir = () => { clearTimeout(calm); calm = setTimeout(settled, 180); };
addEventListener('scroll', () => {
  const towards = (scrollY - lastY) * offMac() > 0;
  lastY = scrollY;
  if (catchable && towards) document.documentElement.classList.add('snap');
  stir();
}, { passive: true });
addEventListener('wheel', stir, { passive: true });

// ── Keys (DeckModel.handleKey), by their place on the keyboard ──
const LEVELS = [0, .25, .5, .75, 1, 1.25, 1.5];
const VOL = { KeyW: [0, 1], KeyS: [0, -1], ArrowUp: [1, 1], ArrowDown: [1, -1] }, CUT = { ArrowLeft: -1, KeyA: -1, ArrowRight: 1, KeyD: 1 };
const volStep = (v, dir) => dir > 0 ? LEVELS.find(l => l > v + .01) ?? 1.5 : LEVELS.findLast(l => l < v - .01) ?? 0;
function pressed(list, code, dir, value, down, both) {   // Held keys: the last one counts, both directions meet in the middle
  const i = list.findIndex(k => k.code === code);
  if (i >= 0) list.splice(i, 1);
  if (down) list.push({ code, dir, value });
  return list.some(k => k.dir > 0) && list.some(k => k.dir < 0) ? both : list.at(-1)?.value ?? null;
}
const twice = (o, dir) => { const now = performance.now(), yes = o.press?.dir === dir && now - o.press.t < 250; o.press = { dir, t: now }; return yes; };
const held = {};   // Which deck R and Space took hold of
function onKey(e, down) {
  if (e.metaKey || e.ctrlKey || e.altKey) return false;
  const c = e.code;
  if (c in VOL) {
    const [k, dir] = VOL[c], d = decks[k];
    if (!e.repeat) {
      if (down && e.shiftKey) d.vol = volStep(d.vol, dir);
      else { const top = down && twice(d.volTap ??= {}, dir); d.volHold = pressed(d.volKeys, c, dir, top ? dir > 0 ? 1.5 : 0 : volStep(d.vol, dir), down, 1); }
      pushVol(d);
    }
    return true;
  }
  if (c in CUT) {
    const dir = CUT[c], x = mix.cross;
    if (!e.repeat) {
      if (down && e.shiftKey) setCross(dir > 0 ? x < .1 ? .5 : 1 : x > .9 ? .5 : 0);
      else { const end = down && twice(mix, dir); mix.hold = pressed(mix.keys, c, dir, dir > 0 ? !end && x < .1 ? .12 : 1 : !end && x > .9 ? .88 : 0, down, .5); pushMix(); }
    }
    return true;
  }
  if (c === 'Space' || c === 'KeyR') {
    const f = c === 'Space' ? setCut : setReverse;
    if (down) { if (!e.repeat) f(held[c] = decks[hover], true); } else if (held[c]) { f(held[c], false); held[c] = null; }
    return true;
  }
  if (!down) return false;
  if (c === 'Slash' && e.shiftKey) { if (!e.repeat) card(); return true; }
  if (c === 'Escape') { if (!$('card').hidden) card(false); else { setPinned(false); open(false); } return true; }
  const n = /^Digit([1-8])$/.exec(c), d = decks[hover];
  if (n) { if (!e.repeat) cue(decks[n[1] > 4 ? 1 : 0], (n[1] - 1) % 4, e.shiftKey); return true; }
  const f = { KeyB: backspin, KeyM: toggleMotor, KeyL: goLive, Enter: goLive, KeyE: toggleSlip, KeyN: nextSong, KeyO: toggleLoop, KeyY: sync, BracketLeft: d => changeLoop(d, -1), BracketRight: d => changeLoop(d, 1) }[c];
  if (!f || e.shiftKey) return false;
  if (!e.repeat) f(d);
  return true;
}
// The keys belong to the decks while they are open, playing and on screen; a control focused with Tab keeps its own
const ours = () => captured && node && box.classList.contains('open') && !isPhone.matches && $('screen').getBoundingClientRect().bottom > innerHeight * .4;
addEventListener('keydown', e => {
  const f = document.activeElement;
  if (f?.matches('[role=slider]') && /^(Arrow|Home|End)/.test(e.code)) {
    const step = /Up|Right/.test(e.code) ? .05 : /Down|Left/.test(e.code) ? -.05 : 0, rest = !step;
    if (f.knob) f.knob.set(rest ? f.knob.rest : clamp(f.knob.get() + step, 0, 1));
    else if (f.dataset.fader) { const d = decks[+f.dataset.fader]; d.vol = rest ? 1 : clamp(d.vol + step, 0, 1.5); pushVol(d); } else setCross(rest ? .5 : mix.cross + step);
    return e.preventDefault();
  }
  if (f?.matches('button,a') && /^(Space|Enter)$/.test(e.code)) return;
  if (ours() && onKey(e, true)) e.preventDefault();
});
addEventListener('keyup', e => { onKey(e, false); });
addEventListener('blur', () => {   // Nothing stays held when the window loses the keyboard
  for (const d of decks) { d.volKeys = []; d.volHold = null; pushVol(d); }
  mix.keys = []; mix.hold = null; pushMix();
  for (const c in held) if (held[c]) { (c === 'Space' ? setCut : setReverse)(held[c], false); held[c] = null; }
});

// ── Before the first press: the decks as they will be, waveforms and all ──
function set(i) {
  const [A, B] = decks;
  order = SONGS.map((_, j) => SONGS[(i + j) % SONGS.length]);
  A.pos = order[0].from * 4 * order[0].beat; live = A.pos; A.at = null;
  B.parked = null; B.at = null; B.pos = order[0].len - .02 * SR;
  A.cues = [-1, -1, -1, -1]; B.cues = [-1, -1, -1, -1];
}
set(0);
drawPlayer();
say('');
load(0).then(() => load(1)).catch(() => {});
requestAnimationFrame(draw);

// What to try, each with the control it talks about, as it looks in the panel: on the bare metal, or a waveform in its window
const pic = inner => `<svg viewBox="0 0 280 170" aria-hidden="true">${inner}</svg>`;
const litKey = (x, y, r, label, on) => (on ? `<circle cx="${x}" cy="${y}" r="${r + 7}" fill="#eaf6fa" opacity=".4" filter="url(#soft)"/>` : '')
  + `<circle cx="${x + 1.5}" cy="${y + 3}" r="${r}" fill="#000" opacity=".6"/><circle cx="${x}" cy="${y}" r="${r}" fill="url(#dial)"/><circle cx="${x}" cy="${y}" r="${r - .7}" fill="none" stroke="url(#lip)" stroke-opacity=".7" stroke-width="1.4"/>`
  + (on ? `<circle cx="${x}" cy="${y}" r="${r - 3}" fill="#f8fdff"/>` : '') + `<text x="${x}" y="${y + 8}" fill="${on ? '#15191b' : '#e6e9ea'}" font-size="22" font-weight="500" text-anchor="middle">${label}</text>`;
// Words and digits in cells of light, `p` apart
const cells = (cols, x0, y0, p, rows, fill = '#f8fdff') => `<path fill="${fill}" d="${cols.map((c, x) => Array.from({ length: rows }, (_, y) => c >> y & 1 ? `M${(x0 + x * p).toFixed(1)} ${(y0 + y * p).toFixed(1)}h${(p * .84).toFixed(1)}v${(p * .84).toFixed(1)}h-${(p * .84).toFixed(1)}z` : '').join('')).join('')}"/>`;
document.body.insertAdjacentHTML('afterbegin', '<svg width="0" height="0" style="position:absolute" aria-hidden="true"><filter id="soft" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="7"/></filter></svg>');
$('moves').innerHTML = [
  ['Scratch', 'Swipe up and down on a record with two fingers, or drag it. Hold <kbd>←</kbd> or <kbd>→</kbd> to cut the sound while you do.',
    `<clipPath id="top"><rect width="280" height="170"/></clipPath><clipPath id="flat"><circle cx="140" cy="152" r="101"/></clipPath><g clip-path="url(#top)"><circle cx="144" cy="158" r="126" fill="url(#cast)"/><circle cx="140" cy="152" r="120" fill="url(#slope)"/><circle cx="140" cy="152" r="119.5" fill="none" stroke="url(#foot)"/>`
    + `<circle cx="140" cy="152" r="111" fill="none" stroke="#060707" stroke-width="3"/><path d="${arc(140, 111, 0, .19)}" transform="translate(0 12)" fill="none" stroke="#f8fdff" stroke-width="2.4" stroke-linecap="round" opacity=".9"/>`
    + `<image href="img/covers/1.jpg" x="39" y="51" width="202" height="202" clip-path="url(#flat)" transform="rotate(-14 140 152)"/><g fill="none" stroke="#fff" stroke-opacity=".06">${[40, 50, 60, 70, 80, 90].map(r => `<circle cx="140" cy="152" r="${r}"/>`).join('')}</g><circle cx="140" cy="152" r="101" fill="url(#sheen)"/><circle cx="140" cy="152" r="101" fill="none" stroke="url(#lip)" stroke-width="1.4"/><circle cx="140" cy="152" r="4" fill="#e6e9ea"/>`
    + `<g fill="#f8fdff"><g opacity=".22"><circle cx="98" cy="136" r="10"/><circle cx="123" cy="130" r="10"/></g><g opacity=".45"><circle cx="98" cy="119" r="10"/><circle cx="123" cy="113" r="10"/></g><circle cx="98" cy="101" r="10"/><circle cx="123" cy="95" r="10"/></g></g>`],
  ['Mix', 'Deck B is waiting at its first beat. Point at it, press <kbd>Y</kbd> to match the tempo and <kbd>M</kbd> to start it, then slide the crossfader.',
    `${cells(LETTERS[0], 28, 38, 4, 7)}${cells(LETTERS[1], 229, 38, 4, 7, '#8b9397')}<rect x="28" y="106" width="224" height="13" rx="6.5" fill="#434648"/><rect x="28" y="104.5" width="224" height="13" rx="6.5" fill="#0a0b0c"/><g transform="translate(140 90) scale(2.1)">${cap(20, 20, false)}</g>`],
  ['Loop', 'Press <kbd>O</kbd> and four beats go round until you press it again. <kbd>[</kbd> and <kbd>]</kbd> halve and double it.',
    `<rect x="14" y="25" width="252" height="122" rx="7" fill="#434648"/><rect x="14" y="24" width="252" height="122" rx="7" fill="#0b0c0d"/><rect x="84" y="36" width="112" height="98" fill="#f8fdff" opacity=".14"/><g fill="#f8fdff">${Array.from({ length: 80 }, (_, i) => { const f = (i % 10) / 10, h = 38 * Math.exp(-f * 2.6) * (.72 + .28 * Math.cos(i * 2.3)) + 2; return `<rect x="${(20 + i * 3).toFixed(1)}" y="${(85 - h).toFixed(1)}" width="1.3" height="${(h * 2).toFixed(1)}" opacity="${i > 21 && i < 59 ? 1 : .38}"/>`; }).join('')}</g><path d="M84 36v98M196 36v98" stroke="#fff" stroke-width="1.5"/>`],
  ['Cue', 'Keys <kbd>1</kbd> to <kbd>8</kbd> mark a moment, then take you back to it. Two on each deck are set already.',
    [0, 1, 2, 3].map(i => litKey(104 + (i % 2) * 72, 49 + (i >> 1) * 72, 28, i + 1, i < 2)).join('')],
].map(([h, p, art]) => `<li>${pic(art)}<h3>${h}</h3><p>${p}</p></li>`).join('');

// The rest of what is on the decks: [name, text, picture, class]
const dial = (x, v) => `<path d="${ringPath(0, 1)}" transform="translate(${x - 38} 2) scale(3.6)" fill="none" stroke="#0a0b0c" stroke-width="1.4" stroke-linecap="round"/>${v === .5 ? '' : `<path d="${ringPath(.5, v)}" transform="translate(${x - 38} 2) scale(3.6)" fill="none" stroke="#f8fdff" stroke-opacity=".8" stroke-width="1.5" stroke-linecap="round"/>`}<circle cx="${x + 2}" cy="44" r="25" fill="#000" opacity=".5"/><circle cx="${x}" cy="40" r="25" fill="url(#dial)"/><circle cx="${x}" cy="40" r="24.3" fill="none" stroke="#fff" stroke-opacity=".16"/><path d="M${x} 31V19" stroke="#f8fdff" stroke-width="4" stroke-linecap="round" transform="rotate(${v * 270 - 135} ${x} 40)"/>`;
const tile = (w, inner) => `<svg viewBox="0 0 ${w} 84" aria-hidden="true">${inner}</svg>`;
const peaks = (y, color, amp) => Array.from({ length: 141 }, (_, i) => { const h = amp * Math.exp(-(i % 17) / 6) * (.75 + .25 * Math.cos(i * 1.9)) + 1; return `<rect x="${(i * 3).toFixed(1)}" y="${(y - h).toFixed(1)}" width="1.4" height="${(h * 2).toFixed(1)}" fill="${color}" opacity="${i < 71 ? .4 : 1}"/>`; }).join('');
const digits = cols => tile(cols.length * 12 + 4, cells(cols, 2, 12, 12, 5));
const sheet = (x, a, b, light) => `<rect x="${x}" width="118" height="84" rx="12" fill="${a}"/><rect x="${x + .7}" y=".7" width="116.6" height="82.6" rx="11.3" fill="none" stroke="url(#lip)" stroke-opacity=".6"/><rect x="${x + 42}" y="1" width="34" height="82" fill="${b}"/><path d="M${x + 42} 0v84M${x + 76} 0v84" stroke="#050606" stroke-width="1.5"/>${[21, 97].map(c => `<circle cx="${x + c}" cy="38" r="15" fill="#0c0d0e"/><circle cx="${x + c}" cy="38" r="12.5" fill="none" stroke="#f8fdff" stroke-width="1.2" stroke-dasharray="46 99" transform="rotate(-90 ${x + c} 38)"/>`).join('')}`;
// The hourglass, small: the sand bright, the lamps beside it faint
const hourglass = (sand, x) => { const lamp = l => `M${(x + 42 + (l.i - .43) * 3.36).toFixed(1)} ${(42 + (l.j - .43) * 3.36).toFixed(1)}h2.9v2.9h-2.9z`, on = l => sand.cells[l.k] >= 0; return `<path d="${LAMPS.filter(on).map(lamp).join('')}" fill="#f8fdff" opacity=".85"/><path d="${LAMPS.filter(l => l.around && !on(l)).map(lamp).join('')}" fill="#f8fdff" opacity=".14"/>`; };
$('wall').innerHTML = [
  ['See it coming', 'Both songs as waveforms, three seconds either side of now. A drop shows before you hear it.', tile(425, peaks(20, '#f8fdff', 17) + peaks(62, '#a9b1b5', 17) + '<path d="M212 0v84" stroke="#fff" stroke-width="2"/>'), 'two'],
  ['EQ', 'High, mid and low on each deck, with a key to kill each one.', tile(226, dial(38, .3) + dial(113, .5) + dial(188, .72))],
  ['Filter', 'One knob. Left takes away the highs, right the lows.', tile(190, '<path d="M3 22H88C120 22 122 78 160 80H3Z" fill="#f8fdff" opacity=".12"/><path d="M3 22H88C120 22 122 78 160 80H187" fill="none" stroke="#f8fdff" stroke-width="3" stroke-linecap="round"/>')],
  ['Pitch', 'Faster is higher, slower is lower, as on vinyl. Up to 8% either way.', digits([18, 23, 18, 0, ...digitColumns('8.0')])],
  ['Tempo', 'Worked out from the sound itself, in a few seconds.', digits(digitColumns('124.0'))],
  ['Echo', 'Repeats that land on the beat, from an eighth of one to two.', tile(425, [1, .62, .4, .25, .15, .09].map((o, i) => `<circle cx="${42 + i * 68}" cy="42" r="${38 - i * 5}" fill="#f8fdff" opacity="${o}"/>`).join(''))],
  ['Sync', 'Matches the tempo and lines up the beats.', tile(190, [0, 1].map(r => [0, 1, 2, 3, 4].map(i => `<rect x="${8 + i * 42}" y="${4 + r * 42}" width="4" height="34" fill="${r ? '#8b9397' : '#f8fdff'}"/>`).join('')).join(''))],
  ['Every key', 'Cut, cue, loop and spin from the keyboard, with one hand on the record. Press ? to see them all.', `<span class="keys">${[...'12345678', '←', '→', ...'BRELNOY', '[', ']', '?'].map(k => `<kbd>${k}</kbd>`).join('')}</span>`, 'two'],
  ['Slip', 'Scratch all you like. The song comes back where it would have been.', tile(190, '<path d="M3 66H187" stroke="#8b9397" stroke-width="3" stroke-linecap="round" stroke-dasharray="1 9"/><path d="M3 66H52C70 66 66 14 84 14S98 50 110 50 122 24 132 24 136 66 150 66H187" fill="none" stroke="#f8fdff" stroke-width="3" stroke-linecap="round"/>')],
  ['Backspin', 'Throw the record backward and let it run out.', tile(81, '<g transform="translate(0 6) scale(.92)"><path d="M44 8A34 34 0 1 0 78 42" fill="none" stroke="#f8fdff" stroke-width="4" stroke-linecap="round"/><path d="M56 0 43 8l11 11" fill="none" stroke="#f8fdff" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/><circle cx="44" cy="42" r="5" fill="#8b9397"/></g>')],
  ['Reverse', 'Hold a key and the song runs backward.', tile(106, '<path d="M50 8 6 42l44 34ZM100 8 56 42l44 34Z" fill="#f8fdff"/>')],
  ['Hands off', 'Leave it alone, and the next song comes in by itself when this one ends.', tile(425, '<path d="M4 14H190C230 14 226 70 270 70" fill="none" stroke="#f8fdff" stroke-width="6" stroke-linecap="round"/><path d="M170 70C214 70 210 14 250 14H421" fill="none" stroke="#8b9397" stroke-width="6" stroke-linecap="round"/>')],
  ['Grab a sound', 'In Scratch mode, deck B takes the last few seconds you heard, to scratch over the song.', tile(425, peaks(42, '#f8fdff', 30) + '<rect x="214" y="2" width="120" height="80" rx="4" fill="#f8fdff" fill-opacity=".14" stroke="#f8fdff" stroke-width="2"/>')],
  ['Drum machine', 'Kick, snare, hat and clap on four pads. Play a bar, and it loops on the song’s beat.', tile(340, ['x...x...x...x...', '....x.......x..x', 'x.x.x.x.x.x.x.x.', '............x...'].map((row, r) => [...row].map((c, i) => `<rect x="${i * 21.4}" y="${r * 22}" width="17" height="17" fill="#f8fdff" opacity="${c === 'x' ? 1 : .08}"/>`).join('')).join(''))],
  ['The first minute', 'Nightshift listens for a minute before it plays. An hourglass on the record counts it down, and then the song drops.', tile(508, [.04, .27, .5, .73, .97].map((done, n) => { const sand = new Sand(10); sand.advance(done); return hourglass(sand, n * 106); }).join('')).replace('<svg', '<svg class="tall"'), 'two'],
  ['Multiple themes', 'Black, silver, or black with a silver mixer. Change the metal whenever you like.', tile(394, sheet(1, '#202123', '#202123') + sheet(138, '#b4b8b9', '#b4b8b9') + sheet(275, '#202123', '#b4b8b9')), 'two'],
  ['Light on the record', 'What you do shows on the cover, in its own colors: a scratch, a backspin, each repeat of the echo, the filter from either side.', '<span class="onrecord"></span>', 'two all'],
].map(([h, p, pic, cls = '']) => `<li class="${cls}"><div class="art">${pic}</div><h3>${h}</h3><p>${p}</p></li>`).join('');

// Drawn by the decks' own code, from a second or so of each
[[0, .36, t => ({ turned: .5 - 1.3 * t, speed: -2.3, touching: true, peak: .5 })], [1, .5, t => ({ turned: -2 * t, speed: -3.6, spinning: true, peak: .5 })], [2, 1.7, t => ({ turned: .3, speed: 1, peak: t % .5 < .05 ? .5 : 0, echoMix: .6, echoFeedback: .6, echoTime: .5 })], [0, .3, () => ({ turned: .62, speed: 1, peak: .5, filter: -.62, beat: 0 })], [1, .3, () => ({ turned: .1, speed: 1, peak: .5, filter: .5, beat: 0 })]].forEach(([song, seconds, scene]) => {
  const canvas = document.createElement('canvas'), cover = mosaicOf(artOf(SONGS[song]));
  document.querySelector('.onrecord').append(canvas);
  cover.ready.then(() => {
    const fx = new CoverEffects(), full = t => ({ still: false, touching: false, spinning: false, filter: 0, beat: 1, echoMix: 0, echoFeedback: 0, echoTime: .5, ...scene(t) }), c = canvas.getContext('2d'), over = document.createElement('canvas');
    let t = 0;
    for (; t < seconds; t += 1 / 30) fx.advance(100 + t, full(t));
    fx.draw(over, cover.copy, full(t).turned);
    canvas.width = canvas.height = 444;
    c.arc(222, 222, 222, 0, 7); c.clip();
    c.translate(222, 222); c.rotate(full(t).turned * TAU); c.drawImage(cover.image, -222, -222, 444, 444);
    c.setTransform(1, 0, 0, 1, 0, 0); c.drawImage(over, 0, 0);
  }).catch(() => {});
});

$('copy').onclick = async () => {
  const b = $('copy'), code = $('brew');
  let done = true;
  try { await navigator.clipboard.writeText(code.textContent); } catch { getSelection().selectAllChildren(code); done = document.execCommand('copy'); }
  b.textContent = done ? 'Copied' : 'Press ⌘C';
  clearTimeout(b.timer); b.timer = setTimeout(() => { b.textContent = 'Copy'; }, 1800);
};
// How many stars there are, once there are enough to say so; without an answer the button stands alone
new IntersectionObserver(async (seen, watch) => {
  if (!seen[0].isIntersecting) return;
  watch.disconnect();
  try {
    const { stargazers_count: n } = await (await fetch('https://api.github.com/repos/c-hri-sw-u/Nightshift')).json();
    if (n >= 10) { $('stars').textContent = n.toLocaleString('en-US'); $('stars').hidden = false; }
  } catch {}
}, { rootMargin: '300px' }).observe($('star'));
