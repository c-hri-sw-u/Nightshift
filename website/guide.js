// For someone who has never seen a DJ deck: a short tour once the music starts, and a word on every control
// when the pointer rests on it. Uses the state and helpers of page.js.

// ── The tour ──
// Each step waits for the visitor to do the thing itself. at: what to ring; say: what to do; done: whether they did;
// begin: what to note as it starts; when: false to pass it over
const part = (d, name) => ui[d.k].u.querySelector(`[data-key="${name}"]`);
const letter = d => 'AB'[d.k];
const tour = { steps: [], n: -1, over: true, doneAt: 0 };
const DESK_TOUR = [
  { at: () => $('pp'), sides: ['above', 'left', 'below'], say: () => `First, some music. <b>Press play in the player</b>, as you would any day.${APPS[app].name === 'Spotify' ? ' <em>On your Mac, turn off Mix, Automix and Crossfade in Spotify, so it doesn’t blend songs by itself.</em>' : ''}`,
    when: () => direct && !playing && playerShown(), done: () => playing, next: () => setPlaying(true), quick: true },
  { at: () => $('source'), say: () => `It’s playing, the way it always does. <b>Click Choose source and pick ♪&nbsp;${APPS[app].name}</b> to put it on the decks.`,
    when: () => direct, done: () => captured, next: () => { closeMenu(); capture(); }, quick: true, item: () => menu?.from.id === 'source' && menu.el.querySelector(`[data-item="${app}"]`) },
  { at: () => ui[0].u.querySelector('.read').parentNode, sides: ['below', 'right'], say: () => 'Deck A waits while a minute of music builds up. <b>Being a minute behind the player gives you time to mix.</b> Play starts it early. <em>Sped up here. On your Mac it takes the full minute.</em>',
    when: () => !!wait, done: () => !wait, next: () => endWait(), label: 'Skip waiting', roomy: true, quick: true },
  { at: () => ui[leader].plat, say: () => 'This record is the song you hear. <b>Swipe up and down on it with two fingers</b> to scratch, or drag it.', fingers: 2,
    begin: () => { moved = 0; }, done: () => moved > 160 && !decks.some(d => d.touching) },
  { at: () => cross, say: () => '<b>Hold <kbd>D</kbd> or <kbd>→</kbd></b> to cut the sound, and let go to bring it back. Try it while you scratch.',
    begin: () => { tour.held = false; tour.from = mix.cross; }, done: () => { if (mix.hold !== null) tour.held = true; return tour.held && mix.hold === null || Math.abs(mix.cross - tour.from) > .3; } },
  // The player is never far from its next song here; if it is, it gets there sooner
  { at: () => ui[tour.next.k].left, say: () => `Deck ${letter(tour.next)} is empty. <b>It gets the next song when the player moves on to it</b>, any second now.`,
    begin: () => { const soon = songAt(decks[leader].pos).end - 5 * SR; if (live < soon) { live = soon; act('player', live); } },
    when: () => { tour.next = other(leader); return isEmpty(tour.next) && !decks[leader].following; }, done: () => !isEmpty(tour.next), next: () => { const end = songAt(decks[leader].pos).end + SR * .1; if (live < end) { live = end; act('player', live); } }, quick: true },
  { at: () => part(tour.next, 'play'), sides: ['right', 'below', 'left'], say: () => `The next song is waiting on deck ${letter(tour.next)}. <b>Press its Play</b> to bring it in on top.`,
    begin: () => { if (Math.abs(mix.cross - .5) > .05) glide(.5); }, when: () => { tour.next = other(leader); return !decks.every(d => d.running); }, done: () => tour.next.running, next: () => press.play(tour.next) },
  { at: () => part(tour.next, 'sync'), sides: ['right', 'below', 'left'], say: () => 'Two songs, two tempos. <b>Press Sync</b> and the beats fall into line.',
    when: () => decks.every(d => d.running), done: () => decks.some(d => d.lock), next: () => press.sync(tour.next) },
  { at: () => cross, say: () => `Now <b>slide the crossfader to ${letter(tour.next)}</b>, or press <kbd>Shift</kbd> <kbd>${tour.next.k ? 'D' : 'A'}</kbd> or <kbd>Shift</kbd> <kbd>${tour.next.k ? '→' : '←'}</kbd>, and the first song is gone.`,
    when: () => decks.every(d => d.running), done: () => (tour.next.k ? mix.cross : 1 - mix.cross) > .9 && !dragging, next: () => glide(tour.next.k) },
  { say: () => '<strong>That’s your first mix!</strong>Two songs, one beat, no gap. There’s more to play with: <b>hover over any control</b> to see what it does.', last: true },
  // Two things to know about the real app, after the fireworks
  { at: () => $('pp'), sides: ['above', 'left', 'below'], say: () => `<b>Pause ${APPS[app].name} and the decks pause too.</b> Press play, and they carry on from there.`, tip: true,
    begin: () => { tour.paused = !playing; }, when: playerShown, done: () => { if (!playing) tour.paused = true; return tour.paused && playing; } },
  { at: () => $('pin'), say: () => '<b>Click the pin</b>, and the deck tucks into the notch when you move away. Point at the notch to bring it back.', tip: true, label: 'Done',
    when: () => pinned, done: () => !pinned, quick: true },
];
const LAST = DESK_TOUR.findIndex(s => s.last);

$('screen').insertAdjacentHTML('beforeend', '<div class="ring" id="ring"></div><div class="coach" id="coach" role="status"><small></small><p></p><button id="skip">Skip all</button><button id="next">Next</button></div><div class="nudge" id="nudge" role="status">This one’s playing. Click it</div><svg class="fingers" id="fingers" viewBox="0 0 100 100" aria-hidden="true"></svg><div class="hint" id="hint" role="tooltip"></div>');
const coach = $('coach'), ring = $('ring'), hint = $('hint'), nudge = $('nudge'), fingers = $('fingers');
// Fingertips going up and down on the record, where it moves that way too, each with two fainter ones a moment behind it
const fingertips = n => { fingers.innerHTML = '<path d="M13 30V70M8.5 35 13 30l4.5 5M8.5 65 13 70l4.5-5"/>' + [2, 1, 0].map(i => `<g style="--late:${i}">${n > 1 ? '<circle cx="24.5" cy="51.5" r="5.6"/><circle cx="38" cy="48.5" r="5.6"/>' : '<circle cx="29" cy="50" r="6"/>'}</g>`).join(''); };

// On a phone there is one thing to do, so one line says it, until it is done
function showScratch() {
  moved = 0; fingertips(1); tip('Spin a record\nwith your finger');
  requestAnimationFrame(function look() {
    const done = moved > 120 || !isPhone.matches, s = $('screen').getBoundingClientRect(), r = ui[leader].plat.getBoundingClientRect();
    fingers.classList.toggle('show', !done && playing && moved < 12);
    if (done) return tip('');
    Object.assign(fingers.style, { left: r.left - s.left - 6 + 'px', top: r.top - s.top - 6 + 'px', width: r.width + 'px' });
    requestAnimationFrame(look);
  });
}
function startTour() { if (isPhone.matches) return showScratch(); tour.steps = DESK_TOUR; tour.n = -1; tour.over = false; nextStep(); }
function nextStep() {
  do tour.n++; while (tour.steps[tour.n]?.when?.() === false);
  const step = tour.steps[tour.n];
  if (!step) return endTour();
  tour.doneAt = 0; tour.hurry = false;
  step.begin?.();
  if (step.fingers) fingertips(step.fingers);
  coach.classList.remove('did');
  coach.classList.toggle('roomy', !!step.roomy);
  coach.classList.toggle('won', !!step.last);
  coach.children[0].innerHTML = step.last ? `<svg viewBox="0 0 20 20" aria-hidden="true"><circle cx="10" cy="10" r="10"/><path d="m5.6 10.4 3 3 5.8-6.4"/></svg>${LAST} of ${LAST}. Tour complete` : step.tip ? 'Good to know' : `${tour.n + 1} of ${LAST}`;
  coach.children[1].innerHTML = step.say();
  $('skip').hidden = !!step.last || !!step.tip;
  if (step.tip) $('down').classList.add('show');
  $('next').textContent = step.label || 'Next';
  if (step.last) tour.doneAt = performance.now() + 12000;
  if (step.last) cheer();
}
// Paper streamers from the card's two top corners: curled ribbons and short strips, up, then fluttering down
function cheer() {
  if (matchMedia('(prefers-reduced-motion:reduce)').matches) return;
  const any = (a, b) => a + Math.random() * (b - a), N = 44;
  for (let i = 0; i < N; i++) {
    const bit = document.createElement('i'), side = i % 2 ? 1 : -1, curl = i % 4 < 2, color = ['#f8fdff', '#c3c9cc', '#f8fdff', '#8b9296', '#dfe6e9'][i % 5];
    bit.className = 'bit';
    bit.style.cssText = `left:${side < 0 ? 6 : 94}%;color:${color}`;
    bit.innerHTML = curl ? '<svg width="15" height="58" viewBox="-1 0 14 46"><path d="M6 2C13 7 13 10 6 13S-1 20 6 24 13 31 6 35 2 41 6 44" fill="none" stroke="currentColor" stroke-width="3.2" stroke-linecap="round"/></svg>' : '<svg width="8" height="20"><rect width="8" height="20" rx="1" fill="currentColor"/></svg>';
    coach.append(bit);
    const x = side * any(-150, 130), up = any(90, 230), turn = any(-260, 260), flip = any(360, 900);
    const at = (dx, dy, t) => `translate(-50%,-50%) translate(${x * dx}px,${dy}px) rotate(${turn * t}deg) rotateY(${flip * t}deg)`;
    bit.animate([
      { transform: at(0, 12, 0) + ' scale(.3)', opacity: 1, easing: 'cubic-bezier(.1,.75,.35,1)' },
      { transform: at(.8, -up, .35) + ' scale(1)', opacity: 1, offset: .32, easing: 'cubic-bezier(.4,0,.8,.7)' },
      { transform: at(.95, 60 - up * .3, .8) + ' scale(1)', opacity: 1, offset: .8 },
      { transform: at(1, 130 - up * .2, 1) + ' scale(1)', opacity: 0 },
    ], { duration: any(1900, 2700), delay: 200 + any(0, 160), fill: 'both' }).onfinish = () => bit.remove();
  }
}
// Down to the download, slowly enough to see what is on the way. The visitor's own scrolling takes over at once
let ride = 0;
$('down').onclick = e => {
  e.stopPropagation();
  const r = $('install').getBoundingClientRect(), page = document.documentElement, from = scrollY;
  const to = Math.min(page.scrollHeight - innerHeight, from + r.top - Math.max(0, (innerHeight - r.height) / 2)), far = to - from;
  const time = clamp(Math.abs(far) * 2.2, 1800, 4400), mine = ++ride;
  let t0;
  catchable = false; page.classList.remove('snap');
  if (matchMedia('(prefers-reduced-motion:reduce)').matches) return scrollTo({ top: to, behavior: 'instant' });
  requestAnimationFrame(function go(now) {
    if (mine !== ride) return;
    const t = Math.min(1, (now - (t0 ??= now)) / time);
    scrollTo({ top: from + far * (.5 - Math.cos(Math.PI * t) / 2), behavior: 'instant' });
    if (t < 1) requestAnimationFrame(go);
  });
};
for (const own of ['wheel', 'touchstart', 'pointerdown', 'keydown']) addEventListener(own, () => ride++, { passive: true, capture: true });
function endTour() {
  if (direct) capture(app, 'play');   // Skipped, or the window got too small for it: straight to the decks
  $('down').classList.add('show');
  tour.over = true; for (const el of [coach, ring, nudge, fingers]) el.classList.remove('show');
}
$('skip').onclick = e => { e.stopPropagation(); endTour(); };
// Next does the step for the visitor where the ones after it need it done, and goes on once it is; pressed again, it goes on regardless
$('next').onclick = e => {
  e.stopPropagation();
  const step = tour.steps[tour.n];
  if (!step.next || tour.hurry || tour.doneAt || step.done()) return nextStep();
  tour.hurry = true; step.next();
};

function runTour(now) {
  requestAnimationFrame(runTour);
  if (tour.over) return;
  if (isPhone.matches) return endTour();
  // Out of the way while the decks are closed, stopped, or under a menu or the shortcuts
  const visible = (captured || direct) && !menu && $('card').hidden && box.classList.contains('open');
  const step = tour.steps[tour.n], at = step.at?.();
  if (direct && tour.app !== app) { tour.app = app; coach.children[1].innerHTML = step.say(); }
  coach.classList.toggle('show', visible);
  ring.classList.toggle('show', visible && !!at && !tour.doneAt);
  // In the open source menu: which one to pick
  const item = step.item?.();
  nudge.classList.toggle('show', !!item);
  if (item) {
    item.classList.add('cue');
    const s = $('screen').getBoundingClientRect(), r = item.getBoundingClientRect();
    Object.assign(nudge.style, { left: r.right - s.left - 9 + 18 + 'px', top: (r.top + r.bottom) / 2 - s.top - 9 + 'px' });
  }
  const swipe = visible && step.fingers && !tour.doneAt && moved < 12 && !decks.some(d => d.touching);
  fingers.classList.toggle('show', !!swipe);
  if (!visible) return;
  if (step.done && !tour.doneAt && step.done()) { if (step.quick || tour.hurry) return nextStep(); tour.doneAt = now + 900; coach.classList.add('did'); }
  if (tour.doneAt && now > tour.doneAt) return nextStep();
  const s = $('screen').getBoundingClientRect(), edge = 9, X = s.left + edge, Y = s.top + edge, W = s.width - 2 * edge;
  const r = at?.getBoundingClientRect(), pad = 5, middle = r ? r.left + r.width / 2 - X : W / 2;
  if (r) Object.assign(ring.style, { left: r.left - X - pad + 'px', top: r.top - Y - pad + 'px', width: r.width + 2 * pad + 'px', height: r.height + 2 * pad + 'px', borderRadius: at.matches('.platter,#pp') ? '50%' : at.matches('.pill') ? '99px' : '8px' });
  if (step.fingers) Object.assign(fingers.style, { left: r.left - X + 'px', top: r.top - Y + 'px', width: r.width + 'px' });
  const w = coach.offsetWidth, h = coach.offsetHeight;
  if (!r) {   // About nothing in particular
    const under = box.querySelector('.panel').getBoundingClientRect().bottom - Y + 16;
    Object.assign(coach.style, { left: clamp(middle - w / 2, 12, W - w - 12) + 'px', top: under + 'px' });
    coach.dataset.side = '';
    return;
  }
  // Right beside the control, its point touching the ring: on the first side with room for it
  const a = { l: r.left - X, t: r.top - Y, r: r.right - X, b: r.bottom - Y }, gap = pad + 11, floor = Math.min(s.bottom, innerHeight) - Y - 8;
  const room = { below: a.b + gap + h < floor, above: a.t - gap - h > 40, right: a.r + gap + w < W - 4, left: a.l - gap - w > 4 };
  const sides = step.sides || ['below', 'above', 'right', 'left'], side = sides.find(x => room[x]) || 'below', beside = side === 'left' || side === 'right';
  const cy = (a.t + a.b) / 2;
  const left = side === 'right' ? a.r + gap : side === 'left' ? a.l - gap - w : clamp(middle - w / 2, 6, W - w - 6);
  const top = side === 'below' ? a.b + gap : side === 'above' ? a.t - gap - h : Math.max(44, Math.min(cy - h / 2, floor - h));
  Object.assign(coach.style, { left: left + 'px', top: top + 'px' });
  coach.style.setProperty('--point', (beside ? clamp(cy - top, 18, h - 18) : clamp(middle - left, 20, w - 20)) + 'px');
  coach.dataset.side = side;
}
requestAnimationFrame(runTour);

// ── A word on every control ──
const KNOBS = {
  eq: (c, b) => [['Low', 'Mid', 'High'][b], 'Turns this band down or up. Drag up or down; double-click to reset.'],
  filter: c => [`Filter, deck ${c}`, 'Left takes away the highs, right takes away the lows. Double-click to reset.'],
  pitch: c => ['Pitch', 'Runs this deck up to 8% slower or faster. Double-click for the song’s own speed.'],
  echo: () => ['Echo', 'How much echo you hear, on both decks.'],
  time: () => ['Echo time', 'How far apart the echoes are, in beats of the song.'],
  fdbk: () => ['Feedback', 'How many times the echo comes back.'],
};
const HINTS = [   // [what, name, text, key]
  ['.platter', el => ['Record', `Swipe up and down with two fingers to scratch, or drag it. Press and hold to stop it.`]],
  ['[data-knob]', el => { const [, n, c, b] = el.dataset.knob.match(/^([a-z]+)([AB]?)(\d?)$/); return KNOBS[n](c, b); }],
  ['[data-fader]', el => +el.dataset.fader ? ['Volume, deck B', 'Double-click to reset.', '↑ ↓'] : ['Volume, deck A', 'Double-click to reset.', 'W S']],
  ['[data-cross]', () => ['Crossfader', 'Left is deck A, right is deck B, the middle is both. Hold a key to cut, let go to come back.', '← →']],
  ['[data-kill]', el => [`Kill ${el.textContent}`, 'Takes this band out completely. Click again to bring it back.']],
  ['[data-cue]', el => { const i = +el.dataset.cue, set = decks[+el.dataset.deck].cues[i] >= 0, n = i + 1 + el.dataset.deck * 4; return [`Hot cue ${n}`, set ? 'Jumps to the moment marked here. Shift-click to clear it.' : 'Marks this moment, so you can jump back to it.', n]; }],
  ['[data-bpm]', () => ['Tempo', 'Beats per minute, at this deck’s pitch. Click if it reads double or half.']],
  ['[data-left]', el => wait ? +el.closest('[data-unit]').dataset.unit ? ['Waiting', 'This deck gets the next song as soon as the player starts it.'] : ['Starts in', 'Deck A starts by itself once a minute of music has built up. Play starts it now; Live plays the player as it is.'] : [{ 'No source': 'No source', Waiting: 'Waiting', 'Next ready': 'Next song', Live: 'Live' }[el.dataset.value] || 'Time left', /^(No source|Waiting)$/.test(el.dataset.value) ? captured ? 'This deck gets the next song as soon as the player starts it.' : 'Choose a source, and this deck gets what it plays.' : el.dataset.value === 'Next ready' ? 'Waiting at its first beat. Press Play to bring it in, or it starts by itself when the other song ends.' : el.dataset.value === 'Live' ? 'This deck plays what the player plays, as it plays it.' : 'Until the song on this deck ends.']],
  ['.wave', () => ['Waveforms', 'Deck A above deck B. The line in the middle is now, and what is coming is on the right. Ticks are beats.']],
  ['.mt', () => ['Levels', 'How loud deck A, the mix (M) and deck B are.']],
  ['#curve', () => ['Crossfader curve', 'Smooth blends the two songs. Cut switches sharply, for scratching.']],
  ['#delay', () => wait ? ['Building', 'A minute of music is building up, so you have room to mix.'] : ['Delay', 'How far what you hear is behind the player. That is the room you have to mix in.']],
  ['#sound', () => captured ? ['Muted here', `You hear it through Nightshift${wait || decks[leader].following ? '' : ', a minute late'}.`] : ['Playing here', 'You hear the player itself. Put it on the decks, and the sound moves there.']],
  ['#stop', () => ['Stop', 'Lets go of the player.']],
  ['#pin', () => ['Pin', pinned ? 'On: the decks stay open. Click, and they tuck into the notch when the pointer leaves.' : 'Keeps the decks open when the pointer leaves.']],
  ['#source', () => ['Source', 'The app whose music is on the decks.']],
  ['#mode', () => ['Mode', 'Mix or Scratch, and settings.']],
  ['#tray,#dots', () => ['Nightshift', 'The app’s menu.']],
];
const KEYS = {
  play: ['Play', 'Starts or stops this deck.', 'M'],
  live: ['Live', 'Jumps to what the player is playing right now.', 'L'],
  next: ['Next', 'Puts the waiting deck at the start of the next song.', 'N'],
  spin: ['Backspin', 'Throws the record backward and lets it run out.', 'B'],
  sync: ['Sync', 'Matches this deck’s tempo to the other’s, and lines up the beats.', 'Y'],
  slip: ['Slip', 'After a scratch, the song carries on from where it would have been.', 'E'],
  rev: ['Reverse', 'Plays backward while you hold it.', 'R'],
  half: ['Shorter loop', 'Half the length.', '['],
  loop: ['Loop', 'Repeats this many beats until you press it again.', 'O'],
  double: ['Longer loop', 'Twice the length.', ']'],
  slower: ['Slower', 'Runs 4% slower while you hold it, to line up beats by ear.'],
  faster: ['Faster', 'Runs 4% faster while you hold it, to line up beats by ear.'],
};
HINTS.push(['[data-key]', el => KEYS[el.dataset.key]]);
$('tray').removeAttribute('title');   // These say it better, and sooner
const HINTED = HINTS.map(h => h[0]).join(',');

let hintOn = null, hintTimer, hintGone = 0;
function hideHint() { clearTimeout(hintTimer); if (hint.classList.contains('show')) hintGone = performance.now(); hint.classList.remove('show'); hintOn = null; }
function showHint(el) {
  const found = HINTS.find(([what]) => el.matches(what))?.[1](el);
  if (!found || menu || dragging || !el.isConnected) return;
  const [name, text, k] = found;
  hint.innerHTML = `<b>${name}</b>${k ? String(k).split(' ').map(c => `<kbd>${c}</kbd>`).join('') : ''}<p>${text}</p>`;
  const s = $('screen').getBoundingClientRect(), r = el.getBoundingClientRect(), W = s.width - 18, H = s.height - 18;
  const w = hint.offsetWidth, h = hint.offsetHeight, below = r.bottom - s.top - 9 + 9;
  hint.style.left = clamp(r.left - s.left - 9 + r.width / 2 - w / 2, 8, W - w - 8) + 'px';
  hint.style.top = (below + h > H ? r.top - s.top - 9 - h - 9 : below) + 'px';
  hint.classList.add('show');
}
// A rest of half a second; moving on to the next control while one shows needs no wait
$('screen').addEventListener('pointermove', e => {
  if (e.pointerType === 'touch') return;
  const el = e.buttons ? null : e.target.closest(HINTED);
  if (el === hintOn) return;
  const quick = hint.classList.contains('show') || performance.now() - hintGone < 250;
  hideHint();
  hintOn = el;
  if (el) hintTimer = setTimeout(() => showHint(el), quick ? 80 : 550);
});
$('screen').addEventListener('pointerleave', hideHint);
for (const t of ['pointerdown', 'wheel', 'keydown', 'scroll', 'blur']) addEventListener(t, () => { const el = hintOn; hideHint(); hintOn = el; }, { capture: true, passive: true });   // Not again until the pointer moves on
$('screen').addEventListener('focusin', e => { const el = e.target.closest(HINTED); if (el && e.target.matches(':focus-visible') && !e.target.closest('.menu')) { hideHint(); hintOn = el; hintTimer = setTimeout(() => showHint(el), 300); } });
$('screen').addEventListener('focusout', hideHint);
