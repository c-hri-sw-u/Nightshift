// Two pictures for the questions: a minute behind, as a timeline to play, pause and drag; and where the sound goes,
// without Nightshift and with it. Made for the work page on gochris.work and brought here as they are, by a script
// (tools/figures.py: their markup, their style in the dark, their script); a [data-fig] box gets the picture of its name.
(() => {
  const style = document.createElement('style'); style.textContent = "\n  .lab-ctl { display: flex; align-items: center; gap: 10px; max-width: 360px; margin: 8px auto 0 }\n  .lab-play { flex: none; width: 28px; height: 28px; border: 0; border-radius: 50%; background: var(--chip); cursor: pointer; position: relative }\n  .lab-play::before, .lab-play::after { content: ''; position: absolute; top: 9px; width: 3px; height: 10px; border-radius: 1px; background: var(--fg) }\n  .lab-play::before { left: 10px } .lab-play::after { left: 15px }\n  .lab-play.paused::after { display: none }\n  .lab-play.paused::before { left: 11px; top: 8px; width: 0; height: 0; border-radius: 0; background: none; border-left: 9px solid var(--fg); border-top: 6px solid transparent; border-bottom: 6px solid transparent }\n  .lab-bar { flex: 1; height: 18px; display: flex; align-items: center; cursor: pointer; touch-action: none; position: relative }\n  .lab-bar::before { content: ''; position: absolute; left: 0; right: 0; height: 4px; border-radius: 2px; background: var(--dim); opacity: .3 }\n  .lab-bar i { position: relative; height: 4px; width: 0; border-radius: 2px; background: var(--fg) }\n\n  .nsminute { margin: 0 auto; --fg: #f0efeb; --dim: #a9a9a6; --bg: #000; --chip: #1d1d1f; --a: #ff6b3d; --b: #9ebdff; --ink: var(--fg); --soft: var(--dim); --rule: #2a2a2a }\n  .nsminute .nm-shot { position: relative; aspect-ratio: 1080 / 330 }\n  .nsminute.tall .nm-shot { aspect-ratio: 600 / 330 }\n  .nsminute .nm-stage { position: absolute; inset: 0; width: 100%; height: 100%; overflow: visible; font: 500 14px Inter, system-ui, sans-serif }\n  .nsminute .nm-name { font-size: 14px; font-weight: 600; fill: var(--soft) } .nsminute .nm-brace { stroke: var(--soft); stroke-width: 2; stroke-linecap: round; opacity: .5 }\n  .nsminute .nm-sub { font: 500 11px ui-monospace, Menlo, monospace; fill: var(--soft); letter-spacing: .04em }\n  .nsminute .nm-a { fill: var(--a) } .nsminute .nm-b { fill: var(--b) }\n  /* Music app A is muted while Nightshift has its sound: its waveform faint, as on the figure above */\n  .nsminute .nm-row-p :is(.nm-a, .nm-b) { opacity: .35 }\n  .nsminute .nm-base { stroke: var(--rule); stroke-width: 2; stroke-linecap: round }\n  .nsminute .nm-wait { stroke: var(--soft); stroke-width: 2; stroke-dasharray: 1 7; stroke-linecap: round; fill: none }\n  .nsminute .nm-row { transition: opacity .4s } .nsminute .nm-row.off { opacity: .25 }\n  .nsminute .nm-tick { fill: var(--soft); font: 500 11px ui-monospace, Menlo, monospace; text-anchor: middle; opacity: .8 }\n  .nsminute .nm-tie { fill: none; stroke: var(--soft); stroke-width: 1.5; stroke-dasharray: 3 4; transition: opacity .4s }\n  .nsminute .nm-tiel { fill: var(--soft); font: 500 11px ui-monospace, Menlo, monospace; text-anchor: middle }\n  .nsminute .nm-tier { fill: var(--bg); stroke: var(--soft); stroke-width: 1.5; transition: opacity .4s }   /* the chip is the line's own colour */\n  .nsminute .nm-shot { cursor: ew-resize; touch-action: pan-y } .nsminute .nm-shot.held { cursor: grabbing }\n  .nsminute .nm-now line { stroke: var(--ink); stroke-width: 2 } .nsminute .nm-nowt { fill: var(--ink); font: 600 12px ui-monospace, Menlo, monospace; text-anchor: middle }\n  .nsminute .nm-twor { stroke: var(--ink); stroke-width: 2; stroke-linecap: round } .nsminute .nm-twot { fill: var(--ink); font-size: 13px; font-weight: 600 }\n  .nsminute .nm-mixr { fill: var(--ink); opacity: .08 } .nsminute .nm-mixt { fill: var(--ink); font-size: 13px; font-weight: 600; text-anchor: middle }\n  .nsminute :is(.nm-two, .nm-mix, .nm-pitch, .nm-tie, .nm-tiel) { transition: opacity .4s }\n  .nsminute .nm-say { min-height: 2.8em; max-width: 560px; margin: 22px auto 0; font-size: 14px; line-height: 1.4; color: var(--dim); text-align: center; transition: opacity .25s }   /* the controls belong to the drawing; the words stand apart under both */\n  @media (max-width: 640px) { .nsminute .nm-name { font-size: 20px } .nsminute .nm-sub, .nsminute .nm-tick { font-size: 15px }\n    .nsminute :is(.nm-twot, .nm-mixt) { font-size: 17px } .nsminute .nm-tiel { font-size: 15px } .nsminute .nm-nowt { font-size: 16px } .nsminute .nm-say { font-size: 13px } }\n\n  .nstap { margin: 0 auto; --fg: #f0efeb; --dim: #a9a9a6; --bg: #000; --chip: #1d1d1f; --a: #ff6b3d; --b: #9ebdff; --ink: var(--fg); --soft: var(--dim); --card: #161616; --cardline: #2a2a2a }\n  .nstap .nk-shot { position: relative; aspect-ratio: 1080 / 300 } .nstap.tall .nk-shot { aspect-ratio: 520 / 716 }\n  .nstap .nk-stage { position: absolute; inset: 0; width: 100%; height: 100%; overflow: visible; font: 500 17px Inter, system-ui, sans-serif }\n  /* The panel is the app's own, dark in both styles */\n  /* Nightshift sits on the line itself, between the app and the speakers */\n  .nstap .nk-panel { transition: opacity .5s }\n  .nstap:not(.via) .nk-panel { opacity: .16 } /* Nightshift is always there, in the notch; faint while the sound goes past it */\n  .nstap:not(.via) :is(.nk-memg, .nk-trk) { opacity: 0 } .nstap .nk-trk { transition: opacity .5s }   /* no source, no memory and no track */\n  .nstap .nk-box { fill: #1b1b1d; stroke: #2c2c2f }\n  .nstap .nk-mem, .nstap .nk-trk { fill: var(--a) } .nstap .nk-slot { stroke: #3a3a3e; stroke-width: 3; stroke-linecap: round } .nstap .nk-wh { stroke: #e9e7e1; stroke-width: 2; stroke-linecap: round }\n  .nstap .nk-tick { fill: #8a8a8a; font: 500 11px ui-monospace, Menlo, monospace }\n  .nstap .nk-lbl { fill: #8a8a8a; font-size: 12px; font-weight: 500 }\n  .nstap .nk-rec { fill: #0e0e0e; stroke: #2c2c2f } .nstap .nk-ra { fill: var(--a) } .nstap .nk-rb { fill: var(--b) } .nstap .nk-hole { fill: #0e0e0e }\n  .nstap .nk-groove { fill: none; stroke: #fff; stroke-opacity: .18; stroke-width: 2; stroke-linecap: round }\n  .nstap .nk-route { fill: none; stroke: var(--soft); stroke-width: 2; stroke-dasharray: 1 9; stroke-linecap: round; transition: opacity .5s }\n  .nstap .nk-run { fill: none; stroke: none }\n  .nstap.via .nk-direct { opacity: 0 } .nstap:not(.via) .nk-via { opacity: 0 }\n  .nstap .nk-step { fill: var(--soft); font-size: 14px; font-weight: 500; transition: opacity .5s } .nstap:not(.via) .nk-step { opacity: 0 }\n  .nstap .nk-dots text { fill: var(--ink); font: 400 22px Inter, system-ui, sans-serif; text-anchor: middle; dominant-baseline: central }\n  .nstap .nk-card { fill: var(--card); stroke: var(--cardline) }\n  .nstap .nk-title { fill: var(--ink); font-size: 17px; font-weight: 600 }\n  .nstap .nk-name { fill: var(--soft); font-size: 14px; font-weight: 600 }\n  .nstap .nk-eq rect { fill: var(--a) } .nstap .nk-eq { transition: opacity .4s } .nstap.via .nk-eq { opacity: .35 } /* muted: still moving, faint */ .nstap .nk-bar { fill: var(--cardline) } .nstap .nk-done { fill: var(--ink) }\n  .nstap .nk-time { fill: var(--soft); font: 500 11px ui-monospace, Menlo, monospace } .nstap .nk-artist { fill: var(--soft); font-size: 15px }\n  .nstap .nk-mute { transition: opacity .4s, transform .4s } .nstap:not(.via) .nk-mute { opacity: 0; transform: translate(352px, 222px) scale(.4) } .nstap .nk-mute { transform-box: view-box }\n  .nstap .nk-mute circle { fill: var(--ink) } .nstap .nk-mute path { fill: none; stroke: var(--bg); stroke-width: 2; stroke-linejoin: round; stroke-linecap: round }\n  .nstap .nk-cab { fill: var(--card); stroke: var(--cardline) } .nstap .nk-cone { fill: var(--cardline); stroke: var(--soft); stroke-width: 2.5 } .nstap .nk-ring { fill: none; stroke: var(--soft); stroke-width: 1; opacity: .6 } .nstap .nk-dust { fill: var(--soft) }\n  .nstap .nk-top { fill: var(--cardline) } .nstap .nk-side { fill: var(--cardline); filter: brightness(.85) }\n  .nstap .nk-wave { fill: none; stroke: var(--ink); stroke-width: 3; stroke-linecap: round; animation: nk-beat 1s infinite ease-out } .nstap .nk-w2 { animation-delay: .15s }\n  @keyframes nk-beat { 0% { opacity: .9 } 70%, 100% { opacity: .15 } }\n \n  /* Choose source, as the app's pill: a soft dark capsule, the app's icon, a plain font, a thin arrow */\n  .nstap .nk-pill { position: absolute; left: calc(100% * 513 / 1080); top: calc(100% * 60 / 300); display: flex; align-items: center; gap: 6px; padding: 3px 10px 3px 8px; border: 0; border-radius: 99px; background: #2a2a2d; color: #e9e7e1; font: 500 12px Inter, system-ui, sans-serif; cursor: pointer; white-space: nowrap; transition: background .2s, opacity .4s }\n  /* The source is picked in Nightshift: the pill is its panel's, faint with it; a click anywhere switches */\n  .nstap:not(.via) .nk-pill { opacity: .45 } .nstap .nk-shot { cursor: pointer }\n  .nstap .nk-pill:hover { background: #3a3a3e } .nstap .nk-pill b { font-weight: 400; color: #8a8a8a; translate: 0 -3px }\n  .nstap .nk-ico { font-style: normal; font-size: 12px; color: #8a8a8a; display: none } .nstap .nk-ico::before { content: '\u266a' } .nstap.via .nk-ico { display: block }\n  .nstap .nk-tabs { display: flex; justify-content: center; gap: 4px; margin-top: 10px }\n  .nstap .nk-tabs button { position: relative; overflow: hidden; padding: 5px 12px 6px; border: 0; border-radius: 99px; background: none; color: var(--dim); font: 500 13px Inter, system-ui, sans-serif; cursor: pointer; transition: background .2s, color .2s }\n  .nstap .nk-tabs button.on { background: var(--chip); color: var(--fg) }\n  .nstap .nk-tabs i { position: absolute; left: 12px; right: 12px; bottom: 2px; height: 2px; border-radius: 1px; background: currentColor; opacity: .35; transform-origin: 0 50%; transform: scaleX(0) }\n  .nstap .nk-say { min-height: 2.8em; max-width: 560px; margin: 22px auto 0; font-size: 14px; line-height: 1.4; color: var(--dim); text-align: center; transition: opacity .25s }\n  /* On a phone the drawing is a third of its size: the pill with it, the words a size up, the small notes left out */\n  @media (max-width: 640px) { .nstap .nk-pill { font-size: 11px }\n    .nstap .nk-name { font-size: 18px } .nstap .nk-dots text { font-size: 28px } .nstap .nk-tick, .nstap .nk-time { font-size: 13px } .nstap .nk-say { font-size: 13px } .nstap .nk-shot { margin-inline: -8px }\n    .nstap .nk-title { font-size: 17px } .nstap .nk-artist { font-size: 16px } .nstap .nk-lbl, .nstap .nk-step { display: none } }\n  @media (prefers-reduced-motion: reduce) { .nstap .nk-wave { animation: none } }\n"; document.head.append(style);
  const FIGS = {
    minute: { html: "<figure class=\"nsminute\" aria-label=\"A timeline. Spotify plays song 1, and Deck A plays it a minute later. Deck A\u2019s pitch goes up, and it catches up a little. When Spotify moves on to song 2, Deck A still has 46 seconds of song 1 left. Deck B starts song 2 under it: the mix. Song 1 ends, and Deck B plays on, 20 seconds behind.\">\n  <div class=\"nm-shot\"><svg class=\"nm-stage\" viewBox=\"0 0 1080 330\" aria-hidden=\"true\">\n    <g class=\"nm-axis\"></g>\n    <g class=\"nm-mix\"><rect class=\"nm-mixr\" /><text class=\"nm-mixt\">the mix</text></g>\n    <g class=\"nm-pitch\"><rect class=\"nm-mixr nm-pitr\" /><text class=\"nm-mixt nm-pitt\">Pitch \u25b2</text></g>\n    <g class=\"nm-rows\"></g>\n    <g class=\"nm-ties\"></g>\n    <g class=\"nm-two\"><line class=\"nm-twor\" /><text class=\"nm-twot\">next song</text></g>\n    <g class=\"nm-now\"><line /><text class=\"nm-nowt\"></text></g>\n  </svg></div>\n  <div class=\"lab-ctl\"><button class=\"lab-play\" type=\"button\" aria-label=\"Pause\"></button><div class=\"lab-bar\" aria-hidden=\"true\"><i></i></div></div>\n  <figcaption class=\"nm-say\"></figcaption>\n</figure>", run() {
(() => {
    const fig = document.querySelector('figure.nsminute'), $ = s => fig.querySelector(s), NS = 'http://www.w3.org/2000/svg';
    const el = (tag, at, parent) => { const e = document.createElementNS(NS, tag); for (const k in at) e.setAttribute(k, at[k]); parent && parent.appendChild(e); return e; };
    const L1 = 165, LAG = 60, T_END = 300;   // song 1's length; the lag Deck A starts with; the clock's end
    // Deck A: from a minute behind, its Pitch goes up and it catches up (MANUAL: a deck can go faster than the player
    // only until it catches up). The app goes to +8%, which would squeeze the waveform too little to see; drawn here at
    // +40% for 35 seconds, so the squeeze shows: 14 seconds gained, 46 behind
    const UP0 = 90, UP1 = 125, RATE = 1.4;
    const cA = t => t < LAG ? 0 : t < UP0 ? t - LAG : t < UP1 ? UP0 - LAG + (t - UP0) * RATE : UP0 - LAG + (UP1 - UP0) * RATE + (t - UP1);
    const tA = c => c <= UP0 - LAG ? c + LAG : c <= cA(UP1) ? UP0 + (c - (UP0 - LAG)) / RATE : UP1 + (c - cA(UP1));
    const A_END = tA(L1);                    // song 1 ends on Deck A (3:31)
    const B_IN = 185, cB = t => L1 + (t - B_IN);   // Deck B starts song 2 at 3:05: 20 seconds behind
    // The steps: the stretch of time each plays, its words, and how long it stays at the end (ms)
    const STEPS = [
      { from: 0, to: LAG, wait: 1400, say: 'Spotify plays song 1. Nightshift keeps it in memory, and waits a minute.' },
      { from: LAG, to: UP0, wait: 900, say: 'Deck A plays it a minute later: the same music, a minute behind Spotify.' },
      { from: UP0, to: L1 - 5, wait: 900, say: 'Deck A’s Pitch goes up. The music is already in memory, so it can play faster than it comes in, and catch up.' },
      { from: L1, to: L1 + 10, wait: 4200, say: 'Spotify moves on to song 2, while Deck A still has 46 seconds of song 1 to play.' },
      { from: L1 + 10, to: B_IN, wait: 1400, say: 'Song 2 is already in memory, so Deck B can start it any time before song 1 ends.' },
      { from: B_IN, to: T_END, wait: 3200, say: 'Deck B comes in under Deck A: the mix. Song 1 ends, and Deck B plays on, 20 seconds behind.' },
    ];
    const ROW = { p: 96, a: 180, b: 262 };
    let W, X0, X1, tall;
    const X = s => X0 + (X1 - X0) * s / T_END;
    const amp = s => { const k = Math.round(s / 3); return 22 * Math.exp(-(k % 8) / 2.4) + 3 + (k * 7 % 4); };
    // A row's sound from wall time t0 to t1, its song started at wall time 'start'; a bar every three seconds
    // A row's sound: its song's seconds c0 to c1, each drawn where it plays (at) and shaped by what it is (amp of its
    // place in the song, from songStart); a bar every three seconds of music, so music played fast packs closer
    const bars = (c0, c1, at, songStart) => { let d = ''; const w = tall ? 3.4 : 3; for (let c = Math.ceil(c0 / 3) * 3; c < c1; c += 3) { const h = amp(c - songStart); d += `M${X(at(c)).toFixed(1)} ${-h}h${w}v${2 * h}h-${w}z`; } return d; };
    const clock = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, '0')}`;

    const rows = $('.nm-rows'), axis = $('.nm-axis'), R = {};
    const build = () => {
      tall = matchMedia('(max-width: 640px)').matches; fig.classList.toggle('tall', tall);
      W = tall ? 600 : 1080; X0 = tall ? 150 : 150; X1 = W - 24;
      $('.nm-stage').setAttribute('viewBox', `0 0 ${W} 330`);
      rows.innerHTML = ''; axis.innerHTML = '';
      for (const m of [0, 60, 120, 180, 240, 300]) el('text', { class: 'nm-tick', x: X(m), y: 318 }, axis).textContent = `${m / 60}:00`;
      // The two decks are Nightshift's: its name over them, a rule down their side
      el('text', { class: 'nm-name nm-own', x: 0, y: ROW.a - 30 }, rows).textContent = 'Nightshift';
      el('line', { class: 'nm-brace', x1: 1, x2: 1, y1: ROW.a - 18, y2: ROW.b + 12 }, rows);
      for (const [k, name] of [['p', 'Spotify'], ['a', 'Deck A'], ['b', 'Deck B']]) {
        const g = el('g', { class: `nm-row nm-row-${k}`, transform: `translate(0 ${ROW[k]})` }, rows);
        el('text', { class: 'nm-name', x: k === 'p' ? 0 : 12, y: 5 }, g).textContent = name;
        el('line', { class: 'nm-base', x1: X0, x2: X1, y1: 0, y2: 0 }, g);
        R[k] = { g, wait: el('path', { class: 'nm-wait' }, g), a: el('path', { class: 'nm-a' }, g), b: el('path', { class: 'nm-b' }, g), sub: el('text', { class: 'nm-sub', y: 38 }, g) };
      }
      const tg = $('.nm-ties'); tg.innerHTML = '';
      TIES.forEach(k => { k.e = el('path', { class: 'nm-tie' }, tg); k.r = el('rect', { class: 'nm-tier', rx: 9 }, tg); k.l = el('text', { class: 'nm-tiel' }, tg); });
      draw();
    };
    const TIES = [{ c: 0, row: 'a', say: 1 }, { c: cA(UP1), row: 'a', say: 1 }, { c: L1, row: 'b', say: 1 }];

    let t = 0, si = 0, waited = 0, visible = false, last = null;
    const draw = () => {
      if (!R.p) return;
      const { p, a, b } = R;
      // The player: song 1, then song 2, up to now
      const same = c => c;
      p.a.setAttribute('d', bars(0, Math.min(t, L1), same, 0)); p.b.setAttribute('d', bars(L1, t, same, L1));
      // Deck A: waits a minute, then song 1 a minute late, till it ends
      a.wait.setAttribute('d', `M${X0} 0H${X(Math.min(t, LAG))}`);
      a.a.setAttribute('d', bars(0, Math.min(cA(t), L1), tA, 0));
      const fast = t > UP0 && t < UP1;
      a.sub.setAttribute('x', fast ? X(t) : X(30)); a.sub.setAttribute('text-anchor', 'middle'); a.sub.textContent = t < LAG ? `STARTS IN ${clock(LAG - t)}` : '';
      // Deck B: ready at song 2's start, then playing it
      b.wait.setAttribute('d', t > L1 ? `M${X(L1)} 0H${X(Math.min(t, B_IN))}` : '');
      b.b.setAttribute('d', t > B_IN ? bars(L1, cB(t), c => c - L1 + B_IN, L1) : '');
      b.sub.setAttribute('x', X(L1)); b.sub.textContent = t >= L1 && t < B_IN ? 'Next ready' : '';
      a.g.classList.toggle('off', t < LAG); b.g.classList.toggle('off', t < L1);
      // The tie: what Deck A plays now is what the player played a minute ago
      // The ties: a moment of the music on Spotify's row, and the same moment where a deck plays it. Each is drawn
      // when the deck gets there, and stays: at Deck A's start, where it has caught up, and at Deck B's start
      TIES.forEach(k => { const at = k.row === 'a' ? tA(k.c) : k.c - L1 + B_IN, on = t >= at + 1;
        k.e.style.opacity = k.l.style.opacity = k.r.style.opacity = on ? 1 : 0; if (!on) return;   // line, chip and time together
        const y1 = ROW.p, y2 = ROW[k.row];   // from one row's line to the other's
        k.e.setAttribute('d', `M${X(k.c)} ${y1}L${X(at)} ${y2}`);
        // Deck A's labels sit mid-line, between the two rows; Deck B's line crosses Deck A's row, so its label sits by
        // its foot, between Deck A and Deck B
        // A tag on the line, unlike the other labels: a small time on a chip, where the line crosses between the rows
        const b = k.row === 'b', yy = b ? (ROW.a + ROW.b) / 2 : (y1 + y2) / 2, f = (yy - y1) / (y2 - y1), xx = X(k.c) + (X(at) - X(k.c)) * f;
        k.l.setAttribute('x', xx); k.l.setAttribute('y', yy + 4); k.l.textContent = k.say ? `${clock(at - k.c)} later` : '';
        const bb = k.l.getBBox(); k.r.setAttribute('x', bb.x - 7); k.r.setAttribute('y', bb.y - 3); k.r.setAttribute('width', bb.width + 14); k.r.setAttribute('height', bb.height + 6); });

      // Two songs at once: the moment the player moves on
      $('.nm-two').style.opacity = t >= L1 ? 1 : 0;   // where the source moved on; kept, as the others are
      const r = $('.nm-twor'); r.setAttribute('x1', X(L1)); r.setAttribute('x2', X(L1)); r.setAttribute('y1', ROW.p - 34); r.setAttribute('y2', ROW.p + 30);   // a line where song 1 gives way to song 2
      const tt = $('.nm-twot'); tt.setAttribute('x', X(L1)); tt.setAttribute('y', ROW.p - 42); tt.setAttribute('text-anchor', 'middle');
      // Where Deck A ran fast: marked once it starts, and kept, as the mix is
      $('.nm-pitch').style.opacity = t >= UP0 + 2 ? 1 : 0;
      const pr = $('.nm-pitr'); pr.setAttribute('x', X(UP0)); pr.setAttribute('y', ROW.a - 30); pr.setAttribute('width', X(Math.min(UP1, Math.max(t, UP0))) - X(UP0)); pr.setAttribute('height', 60); pr.setAttribute('rx', 8);
      const pt = $('.nm-pitt'); pt.setAttribute('x', (X(UP0) + X(UP1)) / 2); pt.setAttribute('y', ROW.a + 48);   // under it: the ties pass above
      // The mix: while both decks play
      $('.nm-mix').style.opacity = t >= B_IN + 3 ? 1 : 0;
      const mr = $('.nm-mixr'); mr.setAttribute('x', X(B_IN)); mr.setAttribute('y', ROW.a - 30); mr.setAttribute('width', X(A_END) - X(B_IN)); mr.setAttribute('height', ROW.b - ROW.a + 60); mr.setAttribute('rx', 8);
      const mt = $('.nm-mixt'); mt.setAttribute('x', (X(B_IN) + X(A_END)) / 2); mt.setAttribute('y', ROW.a - 38);
      // Now
      const now = $('.nm-now'); now.setAttribute('transform', `translate(${X(t).toFixed(1)} 0)`);
      const ln = now.querySelector('line'); ln.setAttribute('y1', 46); ln.setAttribute('y2', 296);
      const nt = $('.nm-nowt'); nt.setAttribute('y', 36); nt.setAttribute('x', Math.min(0, X1 - 30 - X(t))); nt.textContent = `now ${clock(t)}`;
    };

    // One run of the clock, no stops: the words follow where it is; a button pauses it, the bar under it jumps
    const say = $('.nm-say'), play = $('.lab-play'), bar = $('.lab-bar'), fill = $('.lab-bar i');
    const sayAt = () => { let i = 0; STEPS.forEach((S, j) => { if (t >= S.from) i = j; }); if (i === si && say.textContent) return; si = i;
      say.style.opacity = 0; setTimeout(() => { say.textContent = STEPS[si].say; say.style.opacity = 1; }, 150); };
    let playing = true, hold = 0;
    const setPlay = on => { playing = on; play.classList.toggle('paused', !on); play.setAttribute('aria-label', on ? 'Pause' : 'Play'); };
    play.addEventListener('click', () => { if (t >= T_END) { t = 0; hold = 0; } setPlay(!playing); });
    // Drag the now line, or anywhere on the drawing, to move the clock by hand; it stays where it is let go
    const stage = $('.nm-stage'), shot = $('.nm-shot');
    const drag = e => { const m = stage.getScreenCTM(); if (!m) return; const x = new DOMPoint(e.clientX, e.clientY).matrixTransform(m.inverse()).x;
      t = Math.max(0, Math.min(T_END, (x - X0) / (X1 - X0) * T_END)); hold = 0; draw(); sayAt(); fill.style.width = `${t / T_END * 100}%`; };
    shot.addEventListener('pointerdown', e => { shot.setPointerCapture(e.pointerId); shot.classList.add('held'); setPlay(false); drag(e); shot.onpointermove = drag; });
    shot.addEventListener('pointerup', () => { shot.onpointermove = null; shot.classList.remove('held'); });
    const seek = e => { const r = bar.getBoundingClientRect(); t = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)) * T_END; hold = 0; draw(); sayAt(); fill.style.width = `${t / T_END * 100}%`; };
    bar.addEventListener('pointerdown', e => { bar.setPointerCapture(e.pointerId); seek(e); bar.onpointermove = seek; });
    bar.addEventListener('pointerup', () => { bar.onpointermove = null; });

    build(); matchMedia('(max-width: 640px)').addEventListener('change', build);
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) { t = L1 + 10; draw(); sayAt(); setPlay(false); fill.style.width = `${t / T_END * 100}%`; return; }
    sayAt();
    new IntersectionObserver(e => { visible = e[0].isIntersecting; }, { threshold: .3 }).observe(fig);
    const SPEED = 20;   // song seconds a second: the five minutes in fifteen seconds
    const frame = now => {
      requestAnimationFrame(frame);
      const dt = last == null ? 0 : Math.min(100, now - last); last = now;
      if (!visible || !playing) return;
      if (t < T_END) t = Math.min(T_END, t + dt / 1000 * SPEED);
      else if ((hold += dt) > 2500) { t = 0; hold = 0; }   // a moment on the end, then again
      draw(); sayAt(); fill.style.width = `${t / T_END * 100}%`;
    };
    requestAnimationFrame(frame);
  })();
    } },
    tap: { html: "<figure class=\"nstap\" aria-label=\"Spotify sends its sound straight to the speakers. Choose it as Nightshift's source, and the sound goes instead into Nightshift: four minutes of memory, through two decks, and on to the same speakers, while the player itself is muted.\">\n  <div class=\"nk-shot\"><svg class=\"nk-stage\" viewBox=\"0 150 1080 300\" aria-hidden=\"true\">\n    <defs><clipPath id=\"nk-cover\"><rect x=\"70\" y=\"232\" width=\"76\" height=\"76\" rx=\"10\" /></clipPath></defs>\n    <!-- the routes: straight to the speakers; or, once Nightshift has the sound, down into memory, back up, through it -->\n    <path class=\"nk-route nk-direct\" d=\"M356 270H868\" />\n    <path class=\"nk-route nk-via\" d=\"M356 270H380q12 0 12 12V350M472 350V282q0-12 12-12H868\" />\n    <path class=\"nk-run nk-run-direct\" d=\"M356 270H868\" />\n    <path class=\"nk-run nk-run-via\" d=\"M356 270H380q12 0 12 12V382H472V282q0-12 12-12H868\" />\n    <g class=\"nk-dots\"></g>\n    <!-- the memory, below the line: four minutes of tape, written at the right (now), filling leftwards. It is made when\n         a source is picked (TapSession makes its ScratchEngine), so before that it is not there at all -->\n    <g class=\"nk-panel nk-memg\">\n      <rect class=\"nk-box\" x=\"372\" y=\"350\" width=\"120\" height=\"64\" rx=\"14\" />\n      <path class=\"nk-slot\" d=\"M384 375.5H478\" /><path class=\"nk-mem\" /><path class=\"nk-wh\" d=\"M482 363V388\" />\n      <text class=\"nk-tick\" x=\"384\" y=\"405\">\u22124:00</text><text class=\"nk-tick\" x=\"482\" y=\"405\" text-anchor=\"end\">now</text>\n      <text class=\"nk-name\" x=\"376\" y=\"434\">Memory</text>\n    </g>\n    <!-- Nightshift, large, in the middle: it plays from the memory on two decks -->\n    <g class=\"nk-panel nk-Ln\">\n      <text class=\"nk-name\" x=\"505\" y=\"188\">Nightshift</text>\n      <rect class=\"nk-box\" x=\"501\" y=\"200\" width=\"240\" height=\"156\" rx=\"18\" />\n      <path class=\"nk-trk\" />   <!-- the track it is playing, going by -->\n      <g transform=\"translate(561 312)\"><circle class=\"nk-rec\" r=\"32\" /><circle class=\"nk-ra\" r=\"10\" /><circle class=\"nk-hole\" r=\"2.6\" /><path class=\"nk-groove nk-spin\" d=\"M0-26a26 26 0 0 1 21 15\" /></g>\n      <g transform=\"translate(681 312)\"><circle class=\"nk-rec\" r=\"32\" /><circle class=\"nk-rb\" r=\"10\" /><circle class=\"nk-hole\" r=\"2.6\" /><path class=\"nk-groove nk-spin\" d=\"M0-26a26 26 0 0 1 21 15\" /></g>\n    </g>\n    <!-- the player -->\n    <g class=\"nk-Lp\"><text class=\"nk-name\" x=\"60\" y=\"206\">Spotify</text>\n    <g class=\"nk-player\">\n      <rect class=\"nk-card\" x=\"56\" y=\"218\" width=\"300\" height=\"104\" rx=\"18\" />\n      <image href=\"img/covers/2.jpg\" x=\"70\" y=\"232\" width=\"76\" height=\"76\" clip-path=\"url(#nk-cover)\" preserveAspectRatio=\"xMidYMid slice\" />\n      <text class=\"nk-title\" x=\"162\" y=\"258\">Rooftop Laundry</text><text class=\"nk-artist\" x=\"162\" y=\"280\">Slow Elevator</text>\n      <!-- it keeps playing, muted or not: a level that moves, and time that runs -->\n      <g class=\"nk-eq\" transform=\"translate(318 252)\"><rect x=\"0\" width=\"4\" rx=\"1\" /><rect x=\"7\" width=\"4\" rx=\"1\" /><rect x=\"14\" width=\"4\" rx=\"1\" /></g>\n      <rect class=\"nk-bar\" x=\"162\" y=\"296\" width=\"178\" height=\"4\" rx=\"2\" /><rect class=\"nk-done\" x=\"162\" y=\"296\" width=\"0\" height=\"4\" rx=\"2\" />\n      <text class=\"nk-time\" x=\"340\" y=\"314\" text-anchor=\"end\"></text>\n      <g class=\"nk-mute\" transform=\"translate(352 222)\"><circle r=\"19\" /><path d=\"M-8-3h4l5-5v16l-5-5h-4zM4-4l7 8M11-4l-7 8\" /></g>\n    </g></g>\n    <!-- the speakers -->\n    <g class=\"nk-Ls\"><text class=\"nk-name nk-sname\" x=\"882\" y=\"198\">Speakers</text>\n    <g class=\"nk-spk\" transform=\"translate(912 270)\">\n      <!-- a box seen a little from the side and above: its top and right side, then the front with two drivers -->\n      <path class=\"nk-cab nk-top\" d=\"M-30-52L-18-62H42L30-52z\" /><path class=\"nk-cab nk-side\" d=\"M30-52L42-62V42L30 52z\" />\n      <rect x=\"-30\" y=\"-52\" width=\"60\" height=\"104\" rx=\"4\" class=\"nk-cab\" />\n      <circle cy=\"-26\" r=\"9\" class=\"nk-cone\" /><circle cy=\"-26\" r=\"3\" class=\"nk-dust\" />\n      <circle cy=\"18\" r=\"21\" class=\"nk-cone\" /><circle cy=\"18\" r=\"13\" class=\"nk-ring\" /><circle cy=\"18\" r=\"5\" class=\"nk-dust\" />\n      <path class=\"nk-wave\" d=\"M56-18a32 32 0 0 1 0 44\" /><path class=\"nk-wave nk-w2\" d=\"M70-30a50 50 0 0 1 0 68\" />\n    </g></g>\n  </svg>\n  <button class=\"nk-pill\" type=\"button\"><i class=\"nk-ico\"></i><span>Choose source</span><b>\u2304</b></button></div>\n  <!-- which of the two it shows; a line under it fills till it switches; either can be picked -->\n  <div class=\"nk-tabs\" role=\"group\" aria-label=\"Show\"><button type=\"button\" data-v=\"0\">Without Nightshift<i></i></button><button type=\"button\" data-v=\"1\">With Nightshift<i></i></button></div>\n  <figcaption class=\"nk-say\"></figcaption>\n</figure>", run() {
(() => {
    const fig = document.querySelector('figure.nstap'), $ = s => fig.querySelector(s);
    const pill = $('.nk-pill'), say = $('.nk-say'), dots = $('.nk-dots'), mem = $('.nk-mem'), trk = $('.nk-trk');
    const runs = { direct: $('.nk-run-direct'), via: $('.nk-run-via') };   // with Nightshift on, the notes pass under the memory and the panel
    const TEXT = {
      direct: 'Spotify sends its sound straight to the speakers.',
      via: 'Nightshift hijacks Spotify’s sound, keeps the last four minutes in memory, and plays from there on two decks.',
    };
    let busy = 0, full = 0, via = false, flip = 0, visible = false, last = null, t = 0, auto = true;
    // A phone gets the same drawing stood on end: the app at the top, Nightshift below with the memory beside the way
    // down, the speakers at the bottom; each piece near its own size instead of a third of it
    const LAY = {
      wide: { box: '0 150 1080 300', p: '', m: '', n: '', s: '', sn: [882, 198, 'start'], pill: ['', ''],
        direct: 'M356 270H868', via: 'M356 270H380q12 0 12 12V350M472 350V282q0-12 12-12H868', runVia: 'M356 270H380q12 0 12 12V382H472V282q0-12 12-12H868' },
      tall: { box: '0 10 520 716', p: 'translate(54 -178)', m: 'translate(-32 -120)', n: 'translate(-361 180)', s: 'translate(-652 390)', sn: [856, 276, 'end'],
        pill: [`calc(100% * 152 / 520)`, `calc(100% * 380 / 716)`],
        direct: 'M260 144V598', via: 'M260 144V200q0 12 12 12H348q12 0 12 12V230M440 294V330q0 12-12 12H272q-12 0-12 12V598',
        runVia: 'M260 144V200q0 12 12 12H348q12 0 12 12V262H440V330q0 12-12 12H272q-12 0-12 12V598' },
    };
    const lay = () => { const L = LAY[matchMedia('(max-width: 640px)').matches ? 'tall' : 'wide']; fig.classList.toggle('tall', L === LAY.tall);
      $('.nk-stage').setAttribute('viewBox', L.box);
      [['.nk-Lp', L.p], ['.nk-memg', L.m], ['.nk-Ln', L.n], ['.nk-Ls', L.s]].forEach(([q, t]) => t ? $(q).setAttribute('transform', t) : $(q).removeAttribute('transform'));
      const sn = $('.nk-sname'); sn.setAttribute('x', L.sn[0]); sn.setAttribute('y', L.sn[1]); sn.setAttribute('text-anchor', L.sn[2]);
      pill.style.left = L.pill[0]; pill.style.top = L.pill[1];
      $('.nk-direct').setAttribute('d', L.direct); $('.nk-run-direct').setAttribute('d', L.direct); $('.nk-via').setAttribute('d', L.via); $('.nk-run-via').setAttribute('d', L.runVia); };
    lay(); matchMedia('(max-width: 640px)').addEventListener('change', lay);
    const tabs = [...fig.querySelectorAll('.nk-tabs button')];
    const set = on => { via = on; fig.classList.toggle('via', on); tabs.forEach((b, i) => { b.classList.toggle('on', !!i === on); b.setAttribute('aria-pressed', !!i === on); }); pill.querySelector('span').textContent = on ? 'Spotify' : 'Choose source';
      say.style.opacity = 0; setTimeout(() => { say.textContent = TEXT[on ? 'via' : 'direct']; say.style.opacity = 1; }, 160); };
    // The marks of sound: eight along the route, moving at one speed whichever way it goes
    const N = 9, SPEED = 170;   // marks; pixels a second
    dots.innerHTML = Array.from({ length: N }, (_, i) => i % 2 ? '<text>♫</text>' : '<text style="font-size:30px">♪</text>').join('');   // the sound, as notes
    const marks = [...dots.children];
    // The memory fills as it plays: bars that die away, scrolling left
    const trkBars = off => { let d = ''; for (let i = 0; i < 34; i++) { const k = i + Math.floor(off), h = 10 * Math.exp(-(k % 8) / 2.4) + 2; d += `M${519 + i * 6} ${258 - h}h3v${2 * h}h-3z`; } return d; };
    const memBars = (off, full) => { let d = ''; for (let i = Math.ceil(16 * (1 - full)); i < 16; i++) { const k = i + Math.floor(off), h = 8 * Math.exp(-(k % 8) / 2.4) + 2; d += `M${384 + i * 6} ${375 - h}h3v${2 * h}h-3z`; } return d; };
    const spins = [...fig.querySelectorAll('.nk-spin')], done = $('.nk-done'), time = $('.nk-time'), eq = [...fig.querySelectorAll('.nk-eq rect')];
    const draw = dt => {
      t += dt;
      const path = runs[via ? 'via' : 'direct'], len = path.getTotalLength(), gap = len / N;
      marks.forEach((m, i) => { const at = (t * SPEED + i * gap) % len, p = path.getPointAtLength(at);
        m.setAttribute('x', p.x.toFixed(1)); m.setAttribute('y', (p.y - 2 + 5 * Math.sin(at / 28 + i)).toFixed(1)); m.setAttribute('opacity', Math.min(1, at / 30, (len - at) / 30).toFixed(2)); });
      if (via) busy += dt;   // Nightshift only records and turns while it has the sound
      full = via ? Math.min(1, full + dt / 4) : 0;   // four minutes fill in four seconds; picking another source starts afresh
      mem.setAttribute('d', memBars(busy * 3, full));
      trk.setAttribute('d', trkBars(busy * 3));
      // The player: 3:12 long, going round; its level bouncing on the beat
      const pos = (40 + t * 1) % 192; done.setAttribute('width', (178 * pos / 192).toFixed(1));
      const tt = `${Math.floor(pos / 60)}:${String(Math.floor(pos % 60)).padStart(2, '0')}`; if (time.textContent !== tt) time.textContent = tt;
      eq.forEach((r, i) => { const h = 5 + 13 * Math.abs(Math.sin(t * (5.1 + i * 1.7) + i * 1.3)); r.setAttribute('y', (-h).toFixed(1)); r.setAttribute('height', h.toFixed(1)); });
      spins.forEach(s => s.setAttribute('transform', `rotate(${(busy * 200) % 360})`));
      if (auto) { flip += dt; if (flip > (via ? 7 : 3.6)) { flip = 0; set(!via); } }
      tabs.forEach((b, i) => { b.querySelector('i').style.transform = `scaleX(${!!i === via && auto ? Math.min(1, flip / (via ? 7 : 3.6)).toFixed(3) : 0})`; });
    };
    set(false);
    let resume; const pick = on => { auto = false; set(on); clearTimeout(resume); resume = setTimeout(() => { auto = true; flip = 0; }, 8000); };
    $('.nk-shot').addEventListener('click', () => pick(!via));
    tabs.forEach((b, i) => b.addEventListener('click', () => pick(!!i)));
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) { set(true); draw(0); return; }
    new IntersectionObserver(e => { visible = e[0].isIntersecting; }, { threshold: .3 }).observe(fig);
    const frame = now => { requestAnimationFrame(frame); const dt = last == null ? 0 : Math.min(.1, (now - last) / 1000); last = now; if (visible) draw(dt); };
    draw(0); requestAnimationFrame(frame);
  })();
    } },
  };
  for (const box of document.querySelectorAll('[data-fig]')) { const f = FIGS[box.dataset.fig]; if (!f) continue; box.innerHTML = f.html; f.run(); }
})();
