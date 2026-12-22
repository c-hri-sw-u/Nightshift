<p align="center"><img src="docs/images/icon.png" width="128" alt=""></p>
<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/name-dark.png">
    <img src="docs/images/name-light.png" height="34" alt="Nightshift">
  </picture>
</h1>
<p align="center"><b>DJ whatever’s playing.</b><br>Two decks in your Mac’s notch, for Spotify, Apple Music, YouTube in a browser, anything that makes sound.</p>
<p align="center">
  <a href="https://nightshift.gochris.work/"><b>Try it in your browser</b></a> &nbsp;·&nbsp;
  <a href="https://github.com/c-hri-sw-u/Nightshift/releases/latest"><b>Download for Mac</b></a> &nbsp;·&nbsp;
  <a href="docs/MANUAL.md"><b>Manual</b></a>
</p>
<p align="center">
  <a href="https://github.com/c-hri-sw-u/Nightshift/releases/latest"><img src="https://img.shields.io/github/v/release/c-hri-sw-u/Nightshift?style=flat-square&label=release&labelColor=1c1d1f&color=f8fdff" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14.2%2B-a4aaad?style=flat-square&labelColor=1c1d1f" alt="macOS 14.2 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-e6e9ea?style=flat-square&labelColor=1c1d1f" alt="License: GPL 3.0"></a>
</p>

![A Mac’s screen: the decks hang from the notch, mixing two songs, with a Notes window of shortcuts behind them and Spotify playing in the corner](docs/images/mac.png)

## How it works

<p><picture>
  <source media="(max-width: 600px)" srcset="docs/images/how-it-works-phone.png">
  <img src="docs/images/how-it-works.png" alt="Play a song in any app. macOS hands that app’s sound to Nightshift and mutes the original. The last four minutes stay in memory, and to mix you play a minute behind the player. Two decks, EQ, filter, echo and a crossfader, then out to your speakers.">
</picture></p>

<p><picture>
  <source media="(max-width: 600px)" srcset="docs/images/timeline-phone.png">
  <img src="docs/images/timeline.png" alt="A timeline: the player ends song 1 at 2:45 and goes on to song 2. Deck A, a minute behind, plays song 1 until 3:45. Deck B is ready with song 2 from 2:45 and comes in at 3:15, and the two overlap for half a minute: the mix.">
</picture></p>

There is no virtual sound card to install: Nightshift uses a Core Audio process tap, which is part of macOS. The sound stays in memory. It is never saved or sent anywhere.

## What you can do

- **Scratch.** Two fingers on the trackpad are your hand on the record.
- **Mix.** The next song waits on the other deck at its first beat. Sync matches the tempo, and the crossfader takes you over. If you don’t mix, the music carries on by itself.
- **Loop and cue.** Loops of ½ to 8 beats, and four hot cues a deck.
- **Shape the sound.** Three-band EQ with kills, filter, echo in beats, backspin, reverse, slip.
- **See it coming.** Both waveforms, with the next three seconds in view.
- **Sample and drum.** In Scratch mode, grab the last few seconds onto Deck B, or play its pads as a drum machine.
- **Pick the metal.** Black, silver, or black with a silver mixer, in the settings.

The [manual](docs/MANUAL.md) goes through every control.

## Install

[Download the DMG](https://github.com/c-hri-sw-u/Nightshift/releases/latest), open it and drag Nightshift into Applications. Or with [Homebrew](https://brew.sh):

```bash
brew install --cask c-hri-sw-u/nightshift/nightshift
```

Needs macOS 14.2 or later. No notch? Nightshift draws a small island at the top of the screen instead. Releases are signed and notarized, and from 0.2.3 on Nightshift updates itself, never while you are playing.

## Start

1. Play a song in any app.
2. Rest the pointer on the notch, and the decks drop down.
3. Click **Choose source** and pick the app.

The first time, four short tips show you around. Deck A then waits up to a minute while the delay builds, its record an hourglass that counts down. **Play** starts at once.

### Permissions

- **System audio recording**, asked when you first pick an app. Nothing is saved or sent. If no sound comes in, Nightshift says so and takes you to the setting. To get there yourself, open **System Settings → Privacy & Security → Screen & System Audio Recording → System Audio Recording Only**, turn Nightshift on, and pick the app again.
- **Control of Spotify or Apple Music**, only if you use them: it reads the song’s name and cover, and when the song changes. You can decline it.

## Keys

Click the decks once, then, with the pointer over a record:

| Key | |
|---|---|
| Two fingers | Hold and scratch the record |
| <kbd>M</kbd> | Start or stop |
| <kbd>Y</kbd> | Match the tempo (Sync) |
| <kbd>O</kbd> | Loop |
| <kbd>B</kbd> / hold <kbd>R</kbd> | Backspin / reverse |
| <kbd>1</kbd>–<kbd>4</kbd>, <kbd>5</kbd>–<kbd>8</kbd> | Cues on Deck A, on Deck B |
| Hold <kbd>←</kbd> <kbd>→</kbd> or <kbd>A</kbd> <kbd>D</kbd> | Cut with the crossfader |
| <kbd>?</kbd> | Show all the keys |

## Good to know

- Bluetooth headphones add a delay no app can remove. For tight scratching, use the speakers or a cable.
- Turn off the player’s own crossfade, or the songs arrive already mixed.
- Covers and song names come from Spotify and Apple Music only.
- No MIDI controllers yet.

More in the manual’s [known limitations](docs/MANUAL.md#known-limitations).

## Build it yourself

```bash
git clone https://github.com/c-hri-sw-u/Nightshift.git
cd Nightshift
./build.sh
open .build/Nightshift.app
```

Needs Xcode 15.2 or later. The code layout, developer tools and release steps are in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## The name

It comes from the film *Club Kid* (Jordan Firstman, 2026), where a ten-year-old picks it as his DJ name. Not DJ Nightshift, not The Nightshift. Just Nightshift.

## License

[GPL 3.0](LICENSE). Copyright © 2026 Chris Wu. Updates by [Sparkle](https://sparkle-project.org) (MIT). Song names in [Fusion Pixel](https://github.com/TakWolf/fusion-pixel-font) (SIL OFL 1.1). Nightshift is not affiliated with Apple, Spotify or YouTube.
