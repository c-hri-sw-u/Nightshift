# Changelog

## Unreleased

- The hourglass on Deck A's record has two halves now, over the song's cover as a mosaic: the sand running from one to the other shows how far the wait is, and the readout under the record counts down, in orange.
- The crackle and drums while Deck A waits come from a record now: a white-label **Warm-up** turns on Deck B until they have died away, then makes room for the next song.
- What you do to the sound shows on the covers, which turn into a mosaic of lights for it: scratching leaves a trail of light where your hand took the record, Spin throws two arms around, each repeat of the echo is a ring going out, and the filter covers the part of the cover it takes away: from the top for the highs, from the bottom for the lows.
- Three dots beside the pin open the menu bar icon's menu, right on the deck.
- The key that halves the loop reads **/2**, as ÷2 looked like a plus.
- The A and B beside the crossfader follow it: the letter of the deck it leaves dims.
- Scratching sounds more like a record. The record turns evenly under your fingers instead of lurching with every update from the trackpad, and slows down under your hand rather than stopping dead.
- The sound follows the speed the way a cartridge does: quieter when the record is slow, with more middle when it is fast. Fast scratches and backspins no longer pick up harsh digital noise.

## 0.4.0

- The first launch opens the deck and shows you around in four short tips, on the deck itself. Close them at any point; **Show Tips** on the settings' About page brings them back.
- Before macOS asks about recording audio, Nightshift says why. If no sound comes in, it says what to turn on and takes you there.
- The minute before Deck A starts is an hourglass on its record: the time in large cells of light, with sand heaping up under it.
- A settings window, with a page for the basics, one for every keyboard shortcut in a size you can read, and one about the app. The menu bar icon's menu is down to the deck, the sources, Settings and Quit.
- Show Deck and Pin Deck are two things in the menu now. A deck that is only shown closes when the pointer leaves it.
- Scratch sensitivity and direction are remembered.
- The deck's two menus open right under their buttons, with every item in view.
- Lit keys look right again: their light fills the key, with round corners, instead of sticking out at the bottom right.
- The black edge around the console is as wide at the corners as along the sides.
- The record has as much room above it as beside it, and the song names no longer float above an empty strip.
- A new app icon: a record and its tonearm in cells of light, on black metal.

## 0.3.0

- A new look: one sheet of blasted metal instead of three cards. Keys light up from behind when they are on, the level meter and the song names shine through the metal, and the record stands out from the panel, with its progress as a ring of light in the rim.
- Choose the metal under **Theme** in the menu bar icon's menu: black, silver, or black with a silver mixer. Black is the default.
- One color instead of many: everything is lit white, and orange is left for a song that is about to end.

## 0.2.5

- Nightshift can open by itself when you log in: turn on **Launch at Login** in the menu bar icon's menu. It is off until you do.
- MIX, DELAY and Stop at the top right are the same size, so MIX is easier to read.
- The panels are a little darker.

## 0.2.4

- The source picker and the MIX / SCRATCH menu look the way they do on the website. The source picker is a pill again, with the app's icon at the right size, and both menus open right under their button.

## 0.2.3

- Nightshift updates itself: it looks for a new version once a day, shows what is new, and installs it when you say so. Never while the decks are in use: the update then waits in the menu until you stop. **Check for Updates…** in the menu looks at once, and **Check Automatically** turns the daily look off.

## 0.2.2

- The record in the collapsed island is drawn exactly like the menu bar icon, scratch mark included.
- The song's cover fills the whole record there, as a picture disc, so it can be seen.
- Nightshift is open source, under the GPL, version 3.

## 0.2.1

- Nightshift has its own icon.
- The DMG opens on a proper install window: drag Nightshift onto Applications.

## 0.2.0

The first release: signed with a Developer ID and notarized, as a DMG and a zip.

### MIX mode (the default)
- Both decks play from the buffer, a minute behind the player, taking turns: A plays one song, B waits at the start of the next, and so on. Each deck stops at the end of its own song.
- **Auto hand-off** (on by default, in the mode menu): when a song ends without a mix, the deck waiting at the next one starts by itself, and the crossfader glides over.
- At the start, Deck A waits silently until the delay has built up, and starts exactly on time. LIVE skips the wait; PLAY starts at once with the delay there is.
- The wait: a needle drop and quiet vinyl crackle, "Listening for the beat" until the song's tempo is found (about 6 seconds), then a **warm-up beat** at that tempo, level-matched to how loud the song sounds where Deck A comes in, that carries on under the song for two bars after the drop.
- **BPM** for each deck, worked out in the background, shown at the deck's pitch; click it for ×2 or ÷2.
- **Loops** on the beat (O, with ÷2 and ×2), **SYNC** (Y) to match tempo and line up the beats, pitch bend keys (− / +), centre detents on the knobs.
- **Waveforms** of both decks in the mixer, with beat ticks and the loop shaded.
- Echo time in beats when the tempo is known.

### SCRATCH mode
- The keys beside each record sit in the same rows as in MIX.
- **Drum machine** on Deck B (DRUM): LOOP records a bar on the nearest sixteenth and plays it round, adding what you hit; ROLL repeats the last pad; BEAT plays a basic beat; TUNE sets the drums' pitch; the drum just hit can be scratched on the platter. It follows Deck A's tempo. The pads now go through Deck B's channel (fader, EQ, filter, crossfader).
- Deck A's BPM is shown here too, and its PITCH, turned up while behind live, catches up and then returns to 0.

### Everywhere
- Keyboard: W / S and ↑ / ↓ ride the channel faders (held: a step; twice: all the way; both: unity; Shift: move the fader); Slip moved to E. A **shortcuts card** (? or the mode menu) lists every key.
- The crossfader takes a two-finger scroll.
- The collapsed island shows the menu bar icon's record, with the song's cover, turning with the deck you hear, and on the right the level, the countdown while MIX waits, or ❚❚ while the player is paused.
- Many fixes: the song shown on each deck, the order decks take songs in, stopping at the end of a song, waveforms with a quiet player.

### Notes
- The bundle identifier is now `com.chriswu.nightshift`. macOS treats it as a new app: allow audio recording (and, for the artwork, Spotify / Music control) once more, and settings such as Auto hand-off start from their defaults.

## 0.1

The prototype: Deck A live, Deck B a sample deck, Grab, hot cues, slip, reverse, backspin, EQ with kills, filter, echo, the notch island.
