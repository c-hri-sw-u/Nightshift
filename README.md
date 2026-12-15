# Nightshift (v0.2.0)

A pair of turntables that drops out of the MacBook notch (or, on a Mac without one, out of a small island drawn at the top of the screen) and lets you scratch whatever is playing: Spotify, Apple Music, YouTube in a browser, anything.
No switching players and no virtual sound card: Nightshift uses a macOS Core Audio process tap to capture one app's audio directly, mutes the original, and plays it back itself.

![The island collapsed and open, on a Mac with a notch and on one without](docs/console.jpg)

*Rendered offscreen by the app itself with `--snapshot`.*

## What it does

Nightshift has two modes, picked from the menu at the top right: **MIX** (where it starts), for going from one song into the next, and **SCRATCH**, with Deck A live and Deck B a sample deck. SCRATCH first:

- **Deck A** is the app you capture. Left alone it plays live with no delay. Touch the record and you are scratching the last four minutes of what it played.
- **Deck B** is a sample deck. **Grab** copies the last 1, 2 or 4 seconds you heard on Deck A onto it, so you can scratch a phrase over the track while the track keeps playing. Its four pads keep the clips you grab, so you can switch between them; with **DRUM** on they play four built-in drums, through Deck B's channel like its clips (its fader, EQ, filter and the crossfader), and the mixer's Deck B lane shows what B has just played. It starts with a built-in synthesized "ahh" so there is something to scratch right away.
- **Crossfader** between A and B, with a hard-cut curve for scratching or a smooth blend.
- **Hot cues**: four on Deck A. Press an empty pad to mark the spot, press it again to jump back.
- **Clips**: Deck B's four pads. Each Grab goes into the next empty pad and onto the deck; once all four are full it replaces the clip that is on the deck. Press a filled pad to put its clip on the deck (press the one already on it to restart it), press an empty pad to grab into that pad. The pad on the deck glows brightly, the other filled ones dimly.
- **The keys beside each record** are in the same rows as in MIX, so a row does the same thing in both modes: the pads; **PLAY** and **LIVE** (Deck B: **PLAY** and **GRAB**); **SPIN**; **SLIP** and **REV**; Deck B's clip length (where MIX has the loop); **PITCH**.
- **Drum machine**: switch **DRUM** on (next to "DECK B") and the same four pads are a kick, a snare, a closed hi-hat and a clap, all synthesized. A hit sounds at once, layers with the others, and goes onto Deck B's record, standing still, so you can scratch the drum you just hit. The keys below become a drum machine on Deck A's beat (its tempo is worked out in SCRATCH too and shows under Deck A's record, as in MIX; until it is known, 120 BPM):
  - **LOOP** records one bar: press it, and from the next bar the pads you hit go in on the nearest sixteenth (**ARMED**, then **REC**); after a bar it plays round, and what you hit while it plays is added. Press to stop, again to play the same bar; Shift-click (or Option-click) clears it.
  - **ROLL**: hold it and the last pad you hit repeats every quarter, eighth or sixteenth note (the row below picks which).
  - **BEAT**: a basic beat to play over, kick on the beats, hi-hats between, claps on 2 and 4. BEAT and LOOP run together.
  - **TUNE**: the drums' pitch, a semitone at a time with − and +.
  The drum machine follows Deck A while it plays forward (its pitch included); while A is stopped or being scratched it keeps time by itself. Your clips stay where they are and are back when you switch DRUM off.
- **Pitch**: on Deck A, turn it up while you are behind live and the deck catches up; once it is back on live, PITCH goes back to 0 by itself. Turned down, the deck drops behind. On Deck B it is the clip's speed.
- **Backspin** (**SPIN**): the record whips backward and dies out, then waits for you to press PLAY (or LIVE).
- **Reverse**: hold **REV** and the record plays backward; let go and it carries on forward from there.
- **Slip**: with **SLIP** on, a shadow playhead keeps time underneath while you scratch, reverse or backspin, and the record drops back in where it would have been when you let go. On Deck A that usually means straight back to live. Slip plus Reverse is the classic **Censor**.
- **Follows the player**: pause the app and Deck A pauses with it. The buffer stops filling, so the last four minutes and your hot cues are still there, and you can scratch them while it is paused. Press play and the deck carries on.
- Per deck: a three-band EQ with a kill key on each band, a volume fader and a one-knob low-pass / high-pass filter. Master: echo.
- The EQ and filter knobs catch at their centre, like a mixer's centre click: turning through 0 holds them there until you turn a little further (hold Shift to turn finely straight through), with a tick on a Force Touch trackpad. PITCH only ticks as it passes 0. Faders and the crossfader stay smooth.
- **Album artwork** fills the record, and each deck names its song (title, then artist) in a strip under the record, when the source is Spotify or Apple Music. Deck B's clips keep the cover and name of the song they were grabbed from.
- A thin arc around each record shows position: on Deck A how far behind live you are within the buffer, on Deck B where you are in the sample.

## MIX: from one song into the next

In **MIX** (the mode Nightshift starts in) both decks play from Deck A's buffer, a little behind the player, so the end of one song and the start of the next are in your hands at the same time:

1. Deck A plays 60 seconds behind the player. Right after you start capturing there isn't that much yet, so Deck A waits, silent, at the start of what has been heard: the top shows **BUILDING 0:42** and the deck **STARTS 0:42**. Once a minute is there it starts by itself, from the beginning, so nothing is skipped or heard twice. Can't wait? **LIVE** plays the player as it is (no delay), and **PLAY** starts at once with the delay built so far. While it waits, the **warm-up beat** keeps you company: the needle goes down (a soft thump and a scrape) and you hear quiet vinyl crackle while it listens for the beat; the crackle drops to a whisper once the drums start and is gone when Deck A comes in (at once with LIVE or PLAY). Then, once the song's tempo is known (about six seconds in; until then the top line says it is listening for the beat, and the BPM readout moves), a drum machine plays along at that tempo, hi-hats first, then the kick, then claps, with a snare roll in the last bar, and Deck A drops in on the next beat exactly as it ends. Its level is automatic: about 4 dB under how loud the song sounds where Deck A comes in (its first eight bars there, already in the buffer, measured the way loudness meters do, so a kick drum's deep low end doesn't count for more than you hear), so the song comes in as a lift whether it opens quietly or Deck A starts in a loud stretch, and it doesn't stop dead: the hi-hats carry on under the song for two bars, fading, and the kick for one, unless the song opens with a low end of its own. It stops the moment you press LIVE or PLAY, goes through the echo and master like everything else, and can be switched off in the mode menu (it's remembered). From then on **DELAY** shows how far behind the player you are; it turns orange under 15 seconds. (Switching to MIX later, with a minute already heard, drops Deck A back straight away.)
2. When the player moves on to the next song, Nightshift marks where it starts. The deck that is not playing waits there (**NEXT READY**), and the playing deck counts down the time left of its song (**0:24 LEFT**). Until then the waiting deck is empty (**WAITING**) and won't start.
3. Press **PLAY** on the waiting deck and bring it in with the crossfader, the EQ and the filter. The deck you mixed out of stops at the end of its own song (it never runs on into the next one) and then waits for the song after. So the decks take turns: songs 1, 3, 5 on Deck A, 2, 4, 6 on Deck B.

If you don't mix, **Auto hand-off** keeps the music going: the moment the playing deck reaches the end of its song, the deck waiting at the next one starts by itself, and if the crossfader is on the old deck's side it glides over in under half a second. Turn it off in the mode menu (a check mark under MIX and SCRATCH, remembered) and a deck at the end of its song just stops, like a real turntable, until you press PLAY on the other one.

Each overlap uses up as much delay as it lasts: mix for 16 seconds and the deck you end on is 16 seconds closer to the player. Quick changes (a backspin out, an echo out, a cut) use almost none; scratching back, a backspin and a slower pitch give some back. **LIVE** drops the delay altogether and jumps to what the player is doing now.

In MIX each deck has hot cues, **PLAY**, **LIVE** (Deck A) or **NEXT** (Deck B; the N key puts whichever deck is not playing at the start of the next song), **SPIN** (backspin), **SYNC**, **LOOP**, **SLIP**, **REV**, and **PITCH** (±8%, vinyl-style: faster is also higher), with **−** / **+** either side to run 4% slower or faster while held, for nudging the beats into line. A deck can go faster than the player only until it catches up; then it plays along at normal speed. Each deck shows the cover of the song at its own position, and names it in the strip under the record.

**BPM**: under each record, next to the time left, is the tempo of the song on that deck at the deck's pitch (124.0 BPM at +2% reads 126.5). Nightshift works it out in the background from the song's audio in the buffer, once about 6 seconds of it are in, and again as more arrives, up to its first minute and a half. While you turn PITCH or hold − / +, a small tag above it shows the pitch, and the BPM keeps changing with it, so you can match two decks by reading them. A dim reading with a **?** means the beat didn't stand out clearly (a quiet intro, a song without drums); **--.- BPM** means it hasn't been worked out yet. Tempo detectors sometimes read half or double time (drum and bass as 87 instead of 174): click the BPM for ×2, again for ÷2, again to go back. Nightshift also notes where the beats fall, which the loops and the echo use.

**Loops**: the row above PITCH is the loop: the middle key (a loop sign and a number) loops that many beats of the deck's song, starting on the nearest beat: ½, 1, 2, 4 or 8. Press it (or O) to loop, press again to let go. **÷2** and **×2** either side (or [ and ], or dragging up and down on the loop key) halve or double the length, also while it loops. Letting go carries on from the loop, as on a CDJ, so the time spent looping is added to the delay: a loop at the end of a song buys time for the next one. With SLIP on, letting go drops back to where the song would have been instead. A loop never runs past the end of the deck's song, the seam is crossfaded so it doesn't click, and the thin line along the key shows where in the loop the deck is. Loops need a clear beat: the key is dim until the BPM shows without a "?".

**Waveforms**: in the mixer, above the crossfader, Deck A's waveform runs above Deck B's past a fixed playhead in the middle, three seconds either side. The right half is what is still to come: thanks to the delay the buffer already holds it, so you see a drop or a break coming before you hear it. Ticks mark the beats, a loop is shaded, and each lane runs at its deck's pitch, so two decks at the same tempo scroll at the same speed and in sync their ticks line up. A deck without a song shows a flat line.

**SYNC**: sets the deck's pitch so its tempo matches the other deck's, and holds it there (the key stays lit) as the other deck's pitch changes, until you turn PITCH yourself or press SYNC again. A half- or double-time reading counts as a match (87 syncs to 174). If both decks are playing it also moves the deck by less than half a beat so the beats fall together; press it again after starting a deck to line up the beats. More than ±8% apart is too far, and the status line says so. It needs both songs' tempos (the key is dim until then).

**Echo in beats**: while the playing deck's tempo is known, the echo's TIME knob picks ⅛, ¼, ½, ¾, 1 or 2 beats (its label shows which) instead of milliseconds, so the repeats land on the beat and follow the pitch.

Song changes come from Spotify and Apple Music themselves (snapped to the gap between songs when there is one). For other players a second or more of silence counts as a song change, so pausing a browser for a while also leaves a mark. Turn off the player's own crossfade, or the songs arrive already mixed.

Switching back to SCRATCH puts Deck B's clip back.

## Requirements

- macOS 14.2 or later
- Xcode 15.2 or later (or the matching Command Line Tools); the code uses `CATapDescription` from the macOS 14.2 SDK

## Installing

With [Homebrew](https://brew.sh):

```bash
brew install --cask c-hri-sw-u/nightshift/nightshift
```

Or download `Nightshift-<version>.dmg` (or the `.zip`) from the repository's **Releases**, open it and drag Nightshift into Applications. Releases are signed with a Developer ID and notarized by Apple, so they open without warnings.

## Running

From a release: open Nightshift from Applications. From source:

```bash
cd ~/Documents/GitHub/Nightshift
./build.sh
open build/Nightshift.app
```

1. Start a song in Spotify / Apple Music / Chrome first.
2. Open the deck: move the pointer onto the notch, or onto the black island at the top center of the screen if your Mac has no notch, and rest it there for a moment. **Show Deck** in the disc icon's menu does the same.
3. Click **Choose source** at the top left and pick the app. (The disc icon's menu has the same list.)
4. The first time, macOS asks for permission to record system audio. Click Allow. If no prompt appears or there is no sound, go to **System Settings → Privacy & Security → Screen & System Audio Recording → System Audio Recording Only**, turn Nightshift on, then pick the app again.
5. If the source is Spotify or Apple Music, macOS also asks once whether Nightshift may control that app. That is only used to read the current track's artwork for the record label; decline it and everything else still works, with a plain label.

> Every `./build.sh` run produces a new ad-hoc signature, so macOS may ask for permission again, or you may need to remove the old Nightshift entry in Settings and add it back. Releases keep the same Developer ID signature, so their permissions carry over from one version to the next.

### Updates

Nightshift looks for a new version once a day, on GitHub, and shows what is new before it installs anything. While an app is captured nothing pops up: the update waits in the menu bar menu until you stop. **Check for Updates…** there looks at once, and **Check Automatically** turns the daily look off. The updater is [Sparkle](https://sparkle-project.org) (MIT).

## The island

On a MacBook with a notch, the island is the notch. On any other screen Nightshift draws one: a black tab the height of the menu bar, at the top center of the primary display. Both behave the same way.

- **Idle**, a real notch shows nothing extra; a drawn island shows a dim record.
- **While capturing**, the island grows a little on each side: on the left the menu bar icon itself, its record turning exactly as the deck you hear does, with the song's cover on the label; on the right a level meter (white on live, orange behind it), the time until Deck A comes in while MIX waits, or ❚❚ while the player is paused.
- **Hover** the island to drop the console down. It closes shortly after the pointer leaves, but never while you are touching a record or dragging a control.
- **Pin** (top right) keeps it open. **Esc** closes it.
- While open, the console covers the middle of the menu bar.
- A drawn island stays out of other apps' full-screen spaces.

The disc icon in the menu bar has **Show Deck / Hide Deck**, the source list, **Scratch Sensitivity** (how far the record moves per point of finger travel), **Reverse Scratch Direction**, **Quit Nightshift**, and **Island**:

- **Always Show** (default): the island is always there to hover.
- **Only When a Source Is Active**: it disappears while nothing is captured; open the deck with **Show Deck** instead.

## Controls

With the pointer over a record:

| Action | Effect |
|---|---|
| Rest two fingers on the trackpad | Hold the record; it goes silent |
| Swipe two fingers left/right or up/down | Scratch (right or up = forward) |
| Lift your fingers | Release; the motor pulls the record back to normal speed |
| Click and drag with the mouse | Same as above (for use without a trackpad) |

Keyboard shortcuts work once the panel has the keyboard, which happens when you click it or touch a record. **?** shows them all on a card over the console (also **Keyboard Shortcuts** in the mode menu and the menu-bar menu); ?, Esc or a click closes it.

They work once the panel has the keyboard, which happens when you click it or touch a record:

| Key | Effect |
|---|---|
| 1 2 3 4 | Deck A hot cues: set if empty, otherwise jump |
| 5 6 7 8 | Deck B pads: put the clip on the deck, or grab into an empty pad. With DRUM on: kick, snare, hi-hat, clap |
| Shift + number | Clear that hot cue or clip (or Shift-click / Option-click the pad) |
| Hold Space | Cut the deck under the pointer (transformer) |
| Hold W / S | Deck A's volume fader one step up / down while held; twice quickly: the top / silent; both: unity; with Shift, move the fader itself |
| Hold ↑ / ↓ | The same for Deck B |
| Hold ← or A | Crossfader one step left while held (see below); press twice quickly for the left end |
| Hold → or D | Crossfader one step right while held; press twice quickly for the right end |
| Hold both | Crossfader in the middle: both decks open |
| Shift + ← / A, Shift + → / D | Move the crossfader itself one step (left end, middle, right end) |
| B | Backspin the deck under the pointer |
| Hold R | Play the deck under the pointer backward (Censor when Slip is on) |
| E | Slip on / off for the deck under the pointer |
| M | Start / stop the motor of the deck under the pointer |
| L or Return | Deck A back to live |
| G | Grab into Deck B's next empty pad |
| K | DRUM on / off |
| ? | Show or hide all the shortcuts |
| N | MIX: put the deck that isn't playing at the start of the next song |
| O | MIX: loop on / off for the deck under the pointer |
| Y | MIX: SYNC the deck under the pointer to the other one |
| [ and ] | MIX: half or double the loop length of the deck under the pointer |
| Esc | Close the panel |

### Cutting with the keyboard

The cut keys are the fader hand: one hand scratches on the trackpad, the other works the keys. While a key is held the crossfader jumps to one end (the cap on screen jumps with it); let go and it is back where the slider was. If two are held, the latest one wins.

**←** / **A** move the crossfader left, **→** / **D** move it right, whichever deck the pointer is on. A step is counted in sound, not distance: with the CUT curve only the last bit of travel at each end changes anything, so one step is "just past the next cut-in", like a real fader flick:

- From the left end, → opens Deck B and Deck A keeps playing.
- From the middle, → cuts Deck A; ← cuts Deck B.
- From the right end, ← opens Deck A and Deck B keeps playing.
- Press twice quickly (and hold) to go all the way to that end. Hold both directions for the middle.

The examples put the beat on Deck A and scratch Deck B; mirror the keys for the other way round.

- **Stab / chirp**: crossfader at the left end. Scratch Deck B and hold **D** only for the part you want heard; the beat never stops.
- **Flare**: Shift + **D** to rest the crossfader in the middle. Scratch Deck B and tap **A** to click it off for an instant.
- **Fast cuts**: from the left end, tap **D** repeatedly.

Mixer:

- **Crossfader**: left is Deck A, right is Deck B. On **CUT** both decks are at full volume across most of the travel and cut off sharply at the ends; **SMOOTH** is an equal-power blend. Double-click to center.
- The mixer is laid out like a hardware one: each channel is a strip of **HI / MID / LOW** knobs beside its **VOL** fader, Deck A on the left of the meters and Deck B on the right. As on real mixers, only the volume faders and the crossfader are faders; everything else is a knob.
- **Knobs**: drag up or right to turn, or two-finger scroll over the knob; hold Shift for fine steps; Option-click or double-click returns to the default.
- **VOL**: click or drag anywhere on the track, or two-finger scroll over it. The mark is unity; Option-click or double-click returns to it.
- **HI / MID / LOW**: a three-band EQ. Straight up is flat, fully right is +6 dB, fully left cuts the band (about -40 dB).
- **Kill keys**: the label under each EQ knob is a key. Click it to take that band out completely (it lights up), click again to bring it back; the knob keeps its position. Option-click kills only while the button is held.
- **FILTER** (one per deck, at the outer ends of the knob row): left of center is low-pass, right is high-pass; it snaps to the center, which is off.
- **ECHO / TIME / FDBK**: echo amount, delay time (in beats while the tempo is known) and feedback.

Deck B's small buttons under **GRAB** choose how many seconds to grab, and whether the sample loops or stops at its end.

## Developer tools

Two command-line modes run without showing any UI, touching audio hardware or asking for permissions:

```bash
build/Nightshift.app/Contents/MacOS/Nightshift --self-test          # offline checks of the audio engine
build/Nightshift.app/Contents/MacOS/Nightshift --snapshot out.png   # render the console to a PNG
```

A third one does launch the real app, for about four seconds: it opens and closes the deck, prints where the panel ended up, and saves what the panel drew (its own content only, not the screen) to `out-collapsed.png` and `out-expanded.png`. It captures no audio.

```bash
build/Nightshift.app/Contents/MacOS/Nightshift --debug-capture out.png
```

## Localization

The interface is English only for now. `Sources/Nightshift/Resources/Localizable.xcstrings` is an empty Xcode String Catalog kept as a placeholder: it ships in the app's resource bundle, but no strings are read from it yet.

**Work in progress:** following the system language, starting with Simplified Chinese.

## Releasing

`scripts/release.sh` builds a release: it signs the app with your Developer ID (hardened runtime, with the entitlements in `Resources/Nightshift.entitlements`), has Apple notarize it, staples the ticket, and makes `build/release/Nightshift-<version>.zip` and `.dmg`, printing their SHA-256 (for a Homebrew cask). The version comes from `Resources/Info.plist`. `--no-notarize` stops after signing. Notarizing needs credentials saved once in the keychain:

```bash
xcrun notarytool store-credentials nightshift-notary --apple-id <your Apple ID> --team-id <your team ID>
```

It also signs the update and writes `build/release/appcast.xml`, the feed that installed copies read, with the version's notes from `CHANGELOG.md`. **Publish it with the release, next to the zip and the DMG**: Nightshift looks for it in the latest release. Raise both `CFBundleShortVersionString` and `CFBundleVersion` for each release; the second is the one that decides what is newer. The signing key is in the login keychain (account `nightshift`, made by [Sparkle](https://sparkle-project.org)'s `generate_keys`). Without it, installed copies can't be updated any more, so keep a copy somewhere safe:

```bash
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account nightshift -x nightshift-sparkle.key
```

Once the release is published on GitHub with its zip, DMG and `appcast.xml`, `scripts/bump-cask.sh` points the Homebrew cask in [c-hri-sw-u/homebrew-nightshift](https://github.com/c-hri-sw-u/homebrew-nightshift) at it (version and SHA-256) and pushes the tap.

## Code layout

| File | Purpose |
|---|---|
| `CoreAudioUtils.swift` | Core Audio property access; lists apps that are producing audio (groups Chrome helpers and Safari's WebKit processes under their main app) |
| `TapSession.swift` | Creates the process tap (`mutedWhenTapped`) and a private aggregate device (default output + tap), and registers the IOProc |
| `ScratchEngine.swift` | Real-time engine. `Deck` is one platter (playhead physics, hot cues, backspin, reverse, slip, filter, EQ with kills) over either the live ring buffer or a sample; `ScratchEngine` owns both decks, Grab, the drums, the crossfader, echo and the soft clipper |
| `DeckModel.swift` | UI state; forwards parameters and commands to the engine; keyboard map |
| `PlatterView.swift` | The turntable drawing, and trackpad / mouse events → scratch gestures |
| `ConsoleView.swift` | Deck A, mixer, Deck B and the header |
| `Skin.swift` | The look: matte bodies, recessed display windows, knobs, faders, keys, meters, crossfader |
| `Artwork.swift` | Asks Spotify or Apple Music for the current track's artwork over AppleScript, on a background queue |
| `NotchPanel.swift` | The island panel: measuring the notch or drawing one, placement, hover to open, collapse, keyboard |
| `NightshiftApp.swift` | Entry point, menu bar item, `--snapshot`, `--debug-capture` |
| `SelfTest.swift` | `--self-test` |

Signal path: the tap and the output device sit in the same aggregate device, and a single IOProc callback reads, processes and writes. There is no extra buffering, so the added latency is one IO buffer (128 frames ≈ 3 ms when the device accepts it). The render path allocates nothing and takes no locks; the UI talks to it through single-writer fields and request counters.

## Known limitations

- You can only scratch audio that has already played (four-minute buffer); there is no access to "future" audio.
- Both decks need a captured app: Deck B's sound goes out through the same capture session, so nothing plays until you choose a source.
- Deck B takes samples only from Deck A (or the built-in one). Putting a second app on Deck B is not supported yet.
- Hot cues on Deck A disappear once their audio is more than four minutes old.
- Deck B has no hot cues; its pads hold clips. Clearing the clip that is on the deck brings back the built-in sample.
- Nothing is quantized. Drum hits land when you press, a few milliseconds late: Nightshift asks the audio device for a 128-frame buffer (256 if that is refused), and the status line shows what it got and roughly how long a press takes to reach the output. Bluetooth headphones add far more than that (often 150 ms or more) and nothing in the app can remove it; use the built-in speakers or wired headphones for drumming and tight scratching.
- Tap to Click on the trackpad is delayed by macOS itself, which waits to see whether a tap is a double tap or a drag. A physical click or the keyboard is immediate.
- Slip does not cover hot cues or stopping the motor: a cue jump is a new position, and a stopped record has no place to return to.
- The kill keys use the EQ's own shelves and mid band at -60 dB, not a steep crossover, so a kill also thins the edges of the neighbouring band.
- The island lives on the display with the notch, or on the primary display if there is none; it does not follow the pointer to other displays.
- A drawn island sits over the middle of the menu bar, so it can cover the last menus of an app with a very long menu bar.
- When the default output device changes (headphones plugged in), Nightshift rebuilds the capture on the new device and keeps the buffer, unless the new device runs at a different sample rate, in which case the buffer and sample are reset. This path has not been exercised on real hardware yet.
- Everything grouped under Safari is every WebKit process, so audio from other WebKit-based apps gets captured too.
- Album artwork is available for Spotify and Apple Music only; browsers and other players get the plain label.
- A pause is detected from the audio going digitally silent for a fifth of a second. A player that keeps sending a noise floor while paused will not be seen as paused.
- If the captured app quits, capturing stops.
- When the captured app starts playing through a new process (a new Safari tab, a restarted browser audio helper), Nightshift notices and adds it to the running capture, normally within half a second. Until then the new process plays straight to the speakers.
- No MIDI controller support yet.

## License

Nightshift is free software under the GNU General Public License, version 3 (see [LICENSE](LICENSE)). Copyright © 2026 Chris Wu.
