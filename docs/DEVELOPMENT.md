# Building and releasing Nightshift

## Building

You need macOS 14.2 or later and Xcode 15.2 or later (or the matching Command Line Tools): the code uses `CATapDescription` from the macOS 14.2 SDK.

```bash
git clone https://github.com/c-hri-sw-u/Nightshift.git
cd Nightshift
./build.sh
open .build/Nightshift.app
```

> Every `./build.sh` run produces a new ad-hoc signature, so macOS may ask for permission again, or you may need to remove the old Nightshift entry in Settings and add it back. Releases keep the same Developer ID signature, so their permissions carry over from one version to the next.

## Developer tools

Two command-line modes run without showing any UI, touching audio hardware or asking for permissions:

```bash
.build/Nightshift.app/Contents/MacOS/Nightshift --self-test          # offline checks of the audio engine
.build/Nightshift.app/Contents/MacOS/Nightshift --snapshot out.png   # render the console to a PNG
```

A third one does launch the real app, for about four seconds: it opens and closes the deck, prints where the panel ended up, and saves what the panel drew (its own content only, not the screen) to `out-collapsed.png` and `out-expanded.png`. It captures no audio.

```bash
.build/Nightshift.app/Contents/MacOS/Nightshift --debug-capture out.png
```

The README's pictures come from `docs/images/source`: `mac.js` photographs the website's pretend Mac in the middle of a mix, and `make.js` draws the others. `--snapshot-welcome out.png` draws the first launch's tips and the hourglass, `--snapshot-deck out.png <cover 1> <cover 2>` draws the app's own open deck at four times its size.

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
| `Sand.swift` | The hourglass on Deck A's record while it waits for the delay: the sand running from the upper half to the lower one, and the light at the end |
| `Welcome.swift` | The first launch's tips, and the way through the audio permission (kept in the preferences: `welcomeDone`, `askedToRecord`, `heardSource`) |
| `TapSession.swift` | Creates the process tap (`mutedWhenTapped`) and a private aggregate device (default output + tap), and registers the IOProc |
| `ScratchEngine.swift` | Real-time engine. `Deck` is one platter (playhead physics, hot cues, backspin, reverse, slip, filter, EQ with kills) over either the live ring buffer or a sample; `ScratchEngine` owns both decks, Grab, the drums, the crossfader, echo and the soft clipper |
| `DeckModel.swift` | UI state; forwards parameters and commands to the engine; keyboard map |
| `PlatterView.swift` | The turntable drawing, and trackpad / mouse events → scratch gestures |
| `ConsoleView.swift` | Deck A, mixer, Deck B and the header |
| `Skin.swift` | The look: matte bodies, recessed display windows, knobs, faders, keys, meters, crossfader |
| `Artwork.swift` | Asks Spotify or Apple Music for the current track's artwork over AppleScript, on a background queue |
| `NotchPanel.swift` | The island panel: measuring the notch or drawing one, placement, hover to open, collapse, keyboard |
| `NightshiftApp.swift` | Entry point, menu bar item, `--snapshot`, `--debug-capture` |
| `Settings.swift` | The settings window: general, shortcuts, about. `--snapshot-settings out.png` draws its pages |
| `LoginItem.swift` | Launch at Login, through `SMAppService` |
| `SelfTest.swift` | `--self-test` |

Signal path: the tap and the output device sit in the same aggregate device, and a single IOProc callback reads, processes and writes. There is no extra buffering, so the added latency is one IO buffer (128 frames ≈ 3 ms when the device accepts it). The render path allocates nothing and takes no locks; the UI talks to it through single-writer fields and request counters.
