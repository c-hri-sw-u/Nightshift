// The page around the console. A still for now: the decks don't turn yet.
const $ = id => document.getElementById(id);

// The demo's songs, with covers drawn here (100 x 100)
const SONGS = [
  { title: 'Vending Machine Glow', artist: 'Aisle Nine', bpm: 122, time: '2:48',
    cover: '<rect width="100" height="100" fill="#1f6f78"/><rect x="24" y="10" width="52" height="80" rx="5" fill="#f3e3c3"/><rect x="30" y="17" width="40" height="46" rx="2" fill="#123f4a"/><g fill="#ff8a5c"><circle cx="38" cy="27" r="4.5"/><circle cx="50" cy="41" r="4.5"/><circle cx="62" cy="55" r="4.5"/></g><g fill="#ffd27a"><circle cx="50" cy="27" r="4.5"/><circle cx="62" cy="41" r="4.5"/><circle cx="38" cy="55" r="4.5"/></g><g fill="#8fd6c8"><circle cx="62" cy="27" r="4.5"/><circle cx="38" cy="41" r="4.5"/><circle cx="50" cy="55" r="4.5"/></g><rect x="34" y="72" width="32" height="10" rx="2" fill="#123f4a"/>' },
  { title: 'Last Bus, Window Seat', artist: 'Mara Okafor', bpm: 124, time: '3:05',
    cover: '<rect width="100" height="100" fill="#d94f4f"/><path d="M0 62L100 34V100H0Z" fill="#7c2748"/><circle cx="68" cy="30" r="15" fill="#ffd9a0"/><path d="M0 78L100 52v7L0 85ZM0 92L100 68v4L0 96Z" fill="#ffb27a"/>' },
  { title: 'Rooftop Laundry', artist: 'Slow Elevator', bpm: 92, time: '2:36',
    cover: '<rect width="100" height="100" fill="#efc65b"/><path d="M0 24Q50 38 100 20" stroke="#3b2f5c" stroke-width="2" fill="none"/><path d="M12 28l24 3-2 38-22-2Z" fill="#f7f0e0"/><path d="M42 32l22-2 3 30-24 3Z" fill="#5a64c8"/><path d="M71 28l19-4 2 44-18 2Z" fill="#e8663f"/><path d="M0 88h100v12H0Z" fill="#3b2f5c"/>' },
];
const thumb = s => `<svg viewBox="0 0 100 100" aria-hidden="true">${s.cover}</svg>`;

// Wallpaper: the sun going down behind the hills, as a record
{
  let rings = '';
  for (let r = 96; r < 372; r += 9) rings += `<circle cx="800" cy="640" r="${r}"/>`;
  $('wallpaper').innerHTML = `<defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#34345e"/><stop offset=".45" stop-color="#8a5a86"/><stop offset=".8" stop-color="#f0936b"/></linearGradient>
    <linearGradient id="sun" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffd08a"/><stop offset="1" stop-color="#f4694b"/></linearGradient></defs>
    <rect width="1600" height="1000" fill="url(#sky)"/>
    <circle cx="800" cy="640" r="380" fill="url(#sun)"/><g fill="none" stroke="#b8423f" stroke-opacity=".28" stroke-width="2">${rings}</g>
    <circle cx="800" cy="640" r="84" fill="#8a3d5c"/><circle cx="800" cy="640" r="9" fill="#ffd9a0"/>
    <path d="M0 640Q190 560 420 640T860 690T1270 640T1600 660V1000H0Z" fill="#6d4372"/>
    <path d="M0 740Q260 620 560 726T1060 760T1600 700V1000H0Z" fill="#46315a"/>
    <path d="M0 800Q330 720 700 800T1300 830T1600 790V1000H0Z" fill="#2a2240"/>`;
}

$('menuright').innerHTML = `${mark(20)}<svg width="18" height="14" viewBox="0 0 18 14" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><path d="M1.5 5.2a11 11 0 0 1 15 0M4.2 8.2a7 7 0 0 1 9.6 0M7 11.2a3 3 0 0 1 4 0"/></svg><span>Mon 11:42 PM</span>`;

$('player').innerHTML = `<header><i></i><i></i><i></i><span>Jukebox</span></header>
  <div class="now">${thumb(SONGS[0])}<div><b>${SONGS[0].title}</b>${SONGS[0].artist}</div><button aria-label="Pause"><svg width="14" height="16" viewBox="0 0 14 16" fill="#1b1826"><rect width="5" height="16" rx="1.5"/><rect x="9" width="5" height="16" rx="1.5"/></svg></button></div>
  <ul class="list">${SONGS.map((s, i) => `<li class="${i ? '' : 'on'}">${thumb(s)}<span>${s.title}</span>${s.time}</li>`).join('')}</ul>`;

const [A, B] = SONGS;
const state = {
  delay: 60,
  a: { ...A, arc: .57, angle: 24, left: '1:12 LEFT', leftColor: 'var(--off)', cues: [1, 0, 1, 0], playing: true, pitch: 0 },
  b: { ...B, arc: 0, angle: -12, left: 'NEXT READY', leftColor: 'var(--green)', cues: [1, 0, 0, 0], next: true, sync: false, pitch: 0 },
  mix: { eqA: [.5, .5, .5], eqB: [.5, .5, .5], volA: 1, volB: 1, levels: [.74, .7, 0], filterA: .5, filterB: .5, echo: 0, cross: .12 },
};
// As big as fits, leaving room under it for the words
const fit = () => document.documentElement.style.setProperty('--s', innerWidth < 820 ? 1 : Math.max(1, Math.min((innerWidth - 80) / 798, (Math.min(innerHeight, 1028) - 70) / 620, 1.7)).toFixed(3));
addEventListener('resize', fit);
fit();
const collapsed = new URLSearchParams(location.search).has('collapsed');
$('notchbox').innerHTML = innerWidth < 820 || collapsed ? island(A.cover, 24) : consolePanel(state);
$('screen').insertAdjacentHTML('beforeend', `<div class="phone">${platter(0, state.a)}</div>`);
const wave = document.querySelector('.wave');
const song = beat => {   // A stand-in envelope: kick, off-beat hat, a little noise
  const f = beat % 1, n = Math.abs(Math.sin(beat * 91.7) * .25);
  return Math.max(Math.exp(-f * 5), f > .5 ? .5 * Math.exp(-(f - .5) * 9) : 0) * (.75 + n) + n * .3;
};
if (wave) drawWave(wave, [{ bpm: 122, t: 96.1, rgb: '#ff6b3d', peak: song }, { bpm: 124, t: 0, rgb: '#9ebdff', peak: song }]);

// What to try, each with the control it talks about
const pic = inner => `<svg viewBox="0 0 280 170" aria-hidden="true"><rect width="280" height="170" rx="20" fill="#2a2a2d"/>${inner}</svg>`;
$('moves').innerHTML = [
  ['Scratch it', 'Rest two fingers on a record to hold it, and swipe to scratch. With a mouse, drag.',
    `<circle cx="140" cy="150" r="118" fill="#0e0e0e"/><g fill="none" stroke="#fff" stroke-opacity=".07">${[52, 62, 72, 82, 92, 102, 112].map(r => `<circle cx="140" cy="150" r="${r}"/>`).join('')}</g><circle cx="140" cy="150" r="42" fill="#ff6b3d"/><circle cx="140" cy="150" r="5" fill="#0e0e0e"/><path d="M60 84A100 100 0 0 1 220 84" fill="none" stroke="#e6e3db" stroke-width="5" stroke-linecap="round"/><path d="M204 82l17 3 1-18" fill="none" stroke="#e6e3db" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>`],
  ['Mix into the next song', 'Deck B is already waiting at its first beat. Press <kbd>Y</kbd> to match the tempo, then slide the crossfader.',
    `<rect x="28" y="78" width="224" height="14" rx="7" fill="#0b0b0d"/><text x="28" y="58" fill="#ff6b3d" font-size="22" font-weight="600">A</text><text x="238" y="58" fill="#9ebdff" font-size="22" font-weight="600">B</text><rect x="150" y="54" width="34" height="62" rx="7" fill="#dcd9d1"/><path d="M167 62v46" stroke="#0b0b0d" stroke-opacity=".5" stroke-width="2"/>`],
  ['Loop four beats', 'Press <kbd>O</kbd> and four beats go round until you press it again. <kbd>[</kbd> and <kbd>]</kbd> halve and double it.',
    `<rect x="84" y="38" width="112" height="94" fill="#ff6b3d" opacity=".16"/><g fill="#ff6b3d">${Array.from({ length: 49 }, (_, i) => { const f = (i % 7) / 7, h = 34 * Math.exp(-f * 3) + 4; return `<rect x="${28 + i * 4.6}" y="${85 - h}" width="2.4" height="${h * 2}" opacity="${i > 11 && i < 37 ? 1 : .35}"/>`; }).join('')}</g><path d="M84 38v94M196 38v94" stroke="#e6e3db" stroke-width="2"/>`],
  ['Jump to a cue', 'Keys <kbd>1</kbd> to <kbd>8</kbd> mark a moment, then take you back to it. Good for stutters.',
    `${[0, 1, 2, 3].map(i => `<rect x="${52 + (i % 2) * 92}" y="${22 + (i >> 1) * 66}" width="84" height="58" rx="15" fill="#3c3c41"/><text x="${94 + (i % 2) * 92}" y="${59 + (i >> 1) * 66}" fill="${i % 3 ? '#8a8a8a' : '#e6e3db'}" font-size="22" font-weight="500" text-anchor="middle">${i + 1}</text><circle cx="${124 + (i % 2) * 92}" cy="${34 + (i >> 1) * 66}" r="5" fill="${['#ff6b3d', '#17171a', '#17171a', '#bd9efa'][i]}"/>`).join('')}`],
].map(([h, p, art]) => `<li>${pic(art)}<h3>${h}</h3><p>${p}</p></li>`).join('');
