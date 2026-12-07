# Nightshift (prototype v0.1)

A scratch deck layered on top of any app that is playing music (Spotify, Apple Music, YouTube in a browser, …).
No switching players and no virtual sound card: Nightshift uses a macOS Core Audio process tap to capture that app's audio directly, mutes the original, and plays it back itself.

## What this prototype validates

1. **Capturing a single app's audio** and taking over its output (the original app is muted, and restored when you stop).
2. **Low-latency scratching**: the last 60 seconds of audio live in a ring buffer, and the playhead follows your fingers. Forward, reverse and variable-speed playback all have to track the hand without clicks.

## Requirements

- macOS 14.2 or later
- Xcode 15.2 or later (or the matching Command Line Tools); the code uses `CATapDescription` from the macOS 14.2 SDK

## Running

```bash
cd ~/Documents/GitHub/Nightshift
./build.sh
open build/Nightshift.app
```

1. Start a song in Spotify / Apple Music / Chrome first.
2. Click the 💿 icon in the menu bar and pick that app from the list (apps currently producing sound are listed first, marked 🔊).
3. The first time, macOS asks for permission to record system audio. Click Allow. If no prompt appears or there is no sound, go to **System Settings → Privacy & Security → Screen & System Audio Recording → System Audio Recording Only**, turn Nightshift on, then pick the app again from the menu.
4. Click **Open Deck**.

> Every `./build.sh` run produces a new ad-hoc signature, so macOS may ask for permission again, or you may need to remove the old Nightshift entry in Settings and add it back.

## Controls

With the pointer over the record:

| Action | Effect |
|---|---|
| Rest two fingers on the trackpad | Hold the record; the sound stops |
| Swipe two fingers left/right or up/down | Scratch (right or up = forward) |
| Lift your fingers | Release; the motor pulls the record back to normal speed |
| Click and drag with the mouse | Same as above (for use without a trackpad) |
| Hold Space | Cut the Deck (transformer) |
| L or Return | Back to live (after scratching the record is a few seconds behind; this catches up) |
| M | Brake / restart the turntable |
| C / V | Set cue / jump to cue |

Crossfader: all the way right is Deck only (the default). Move it toward the middle and the Live channel keeps playing the original track, so scratching the Deck becomes scratching over the beat.
If the direction feels backwards, tick **Reverse**. If it is too sensitive or too sluggish, adjust **Sensitivity** (milliseconds of audio per point of finger travel).

## Localization

The interface is English only for now. `Sources/Nightshift/Resources/Localizable.xcstrings` is an empty Xcode String Catalog kept as a placeholder: it ships in the app's resource bundle, but no strings are read from it yet.

**Work in progress:** following the system language, starting with Simplified Chinese.

## Code layout

| File | Purpose |
|---|---|
| `CoreAudioUtils.swift` | Core Audio property access; lists apps that are producing audio (groups Chrome helpers and Safari's WebKit processes under their main app) |
| `TapSession.swift` | Creates the process tap (`mutedWhenTapped`) and a private aggregate device (default output + tap), and registers the IOProc |
| `ScratchEngine.swift` | Real-time engine: ring buffer, playhead physics (gesture following / motor / brake), Hermite interpolation, crossfader, filter, echo, soft clipper |
| `DeckModel.swift` | UI state; forwards parameters to the engine |
| `ScratchPad.swift` | Trackpad / mouse / keyboard events → scratch gestures |
| `DeckView.swift`, `NightshiftApp.swift` | Menu bar and deck interface |

Signal path: the tap and the output device sit in the same aggregate device, and a single IOProc callback reads, processes and writes. There is no extra buffering, so the added latency is one IO buffer (typically 512 frames ≈ 10 ms).

## Known limitations

- You can only scratch audio that has already played (60-second buffer); there is no access to "future" audio.
- Changing the system output device while capturing (e.g. plugging in headphones) is not followed; stop and capture again.
- If a browser spawns a new audio-producing tab process after capture starts, it may not be captured; capture again.
- Everything grouped under Safari is every WebKit process, so audio from other WebKit-based apps gets captured too.
- No BPM, waveform or MIDI yet; those are left for the next version.
