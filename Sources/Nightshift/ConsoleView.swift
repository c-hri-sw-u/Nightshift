import AppKit
import SwiftUI

enum Layout {
    static let deckWidth: CGFloat = 275
    static let mixerWidth: CGFloat = 201
    static let bodyHeight: CGFloat = 237
    /// The song name's row at the foot of each deck (part of `bodyHeight`)
    static let songStrip: CGFloat = 16
    static let gap: CGFloat = 1.5      // The seams between the three parts of the sheet
    static let margin: CGFloat = 5     // The black edge left, right and below
    static let corner: CGFloat = 24    // The panel's bottom corners
    static let plateCorner = corner - margin     // The sheet's: around the same centre, so the black edge stays as wide
    static let platter: CGFloat = 176
    static let minHeaderHeight: CGFloat = 32

    static var width: CGFloat { deckWidth * 2 + mixerWidth + gap * 2 + margin * 2 }
    static func height(header: CGFloat) -> CGFloat { max(header, minHeaderHeight) + bodyHeight + margin }
}

/// The whole console: a header strip (split around the notch) above Deck A | mixer | Deck B
struct ConsoleView: View {
    @EnvironmentObject var model: DeckModel
    /// Size of the gap to leave in the header for the physical notch (zero width when there is none)
    let notch: CGSize

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: max(notch.height, Layout.minHeaderHeight))
            HStack(spacing: Layout.gap) {
                DeckUnit(id: .a)
                MixerView().environment(\.metal, model.theme.mixer)
                DeckUnit(id: .b)
            }
            .frame(height: Layout.bodyHeight)
            .environment(\.metal, model.theme.deck)
            .overlay { if model.showShortcuts { ShortcutsCard() } }
        }
        .padding(.horizontal, Layout.margin)
        .padding(.bottom, Layout.margin)
        .frame(width: Layout.width, height: Layout.height(header: notch.height))
        .onAppear { model.refreshSources() }
    }

    /// MIX, while Deck A waits for the delay to build: first listening for the song's beat, then (with the
    /// warm-up beat on) playing along until Deck A comes in
    private var waitStage: (title: String, detail: String, listening: Bool)? {
        guard model.isRunning, model.mixMode, let building = model.mix.building, !model.a.motorRunning else { return nil }
        let wait = Int(building.rounded(.up))
        let when = String(format: "%d:%02d", wait / 60, wait % 60)
        guard let bpm = model.mix.bpm[0], model.mix.bpmSure[0] else {
            return ("Listening for the beat",
                    model.warmUpBeat ? "The warm-up beat starts once it's found" : "Deck A comes in at \(when)", true)
        }
        return (model.warmUpBeat ? String(format: "Warm-up beat · %.0f BPM", bpm) : String(format: "%.0f BPM", bpm),
                "Deck A comes in on the beat in \(when)", false)
    }

    /// What the decks are doing. While all is well that is one short line; the full one says what to check when there is
    /// no sound, so it stays for as long as there is none.
    private var status: String {
        guard model.isRunning, model.status.hasPrefix("Capturing"), !model.a.sourcePaused else { return model.status }
        guard model.mixMode else { return "Scratching \(model.activeName)" }
        let delay = Int(model.mix.delay.rounded())
        return delay >= 55 && delay <= 65 ? "Mixing one minute behind" : delay > 0 ? "Mixing \(delay)s behind" : "Mixing live"
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                SourceMenu()
                if let stage = waitStage {
                    // MIX, while Deck A waits for the delay: what is happening, so the wait doesn't feel dead
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 0) {
                            Text(stage.title)
                            if stage.listening { WorkingDots() }
                        }
                        .font(Skin.caption(10)).foregroundStyle(Skin.offWhite)
                        Text(stage.detail)
                            .font(Skin.caption(10)).foregroundStyle(Skin.label)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(status)
                        .font(Skin.caption(10)).foregroundStyle(Skin.label)
                        .lineLimit(2).minimumScaleFactor(0.85)
                        .help(model.status)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if notch.width > 0 {
                Color.clear.frame(width: notch.width + 16)
            } else {
                Text("Nightshift")
                    .font(Skin.caption(10))
                    .foregroundStyle(Skin.label)
                    .padding(.horizontal, 16)
            }

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ModeMenu(options: ["Mix", "Scratch"], selection: Binding(get: { model.mixMode ? 0 : 1 }, set: { model.mixMode = $0 == 0 }),
                         toggles: [("Auto hand-off", $model.autoHandoff, [0]), ("Warm-up beat", $model.warmUpBeat, [0])],
                         actions: [("Keyboard Shortcuts   ?", { model.showShortcuts = true })])
                    .help("MIX: both decks play songs from the buffer, a little behind the player, taking turns, so you can mix from one song into the next. SCRATCH: Deck A plays live, Deck B is a sample deck. Auto hand-off: when a song ends without a mix, the other deck starts the next one by itself.")
                if model.isRunning {
                    Text(model.mixMode ? (model.mix.building.map { String(format: "Starts in %d:%02d", Int($0.rounded(.up)) / 60, Int($0.rounded(.up)) % 60) } ?? String(format: "Delay %.0fs", model.mix.delay))
                                       : String(format: "Buffer %.0fs", model.buffered))
                        .font(Skin.caption(10)).monospacedDigit()
                        .foregroundStyle(model.mixMode && model.mix.building == nil && model.mix.delay < 15 ? Skin.orange : Skin.label)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 2)
                        .help(model.mixMode ? "How far the deck you hear is behind the player: how long a mix can overlap before you catch up" : "Seconds of audio held for scratching")
                    Button { model.stop() } label: { Text("Stop").modifier(Pill()) }
                        .buttonStyle(.plain)
                        .help("Stop capturing and give the app its own sound back")
                }
                Button { model.pinned.toggle() } label: {
                    Image(systemName: model.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(model.pinned ? Skin.light : Color(hex: 0x7d8285))
                        .shadow(color: model.pinned ? Color(hex: 0xdcebf0).opacity(0.63) : .clear, radius: 2.5)
                        .frame(width: 18, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Keep the deck open when the pointer leaves")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// Picks the app to capture
struct SourceMenu: View {
    @EnvironmentObject var model: DeckModel

    var body: some View {
        Dropdown(title: model.isRunning ? model.activeName : "Choose source", build: fill) {
            if let icon = model.activeIcon {
                // App icons have a clear margin around them: this one shows about 13 points across
                Image(nsImage: icon).resizable().frame(width: 16, height: 16).padding(.horizontal, -1.5)
            } else {
                Circle().fill(model.isRunning ? Skin.light : Color(white: 0.3)).frame(width: 6, height: 6)
            }
        }
    }

    /// The apps making sound, each with its icon: ✓ the one on the decks, ♪ those playing
    private func fill(_ menu: NSMenu) {
        model.refreshSources()
        if model.sources.isEmpty {
            let none = NSMenuItem(title: "No apps are producing sound", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        for source in model.sources {
            let active = model.activeSourceID == source.id
            let item = ActionItem(source.name) { if active { model.stop() } else { model.start(source) } }
            item.state = active || source.isPlaying ? .on : .off
            if !active { item.onStateImage = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Playing") }
            if let icon = source.icon?.copy() as? NSImage {
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem("Refresh") { model.refreshSources() })
    }
}

/// One deck: platter on the left, hot-cue pads and transport on the right
struct DeckUnit: View {
    @EnvironmentObject var model: DeckModel
    @Environment(\.metal) private var metal
    let id: DeckID

    var body: some View {
        let st = model.status(id)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 9) {
                VStack(spacing: 5) {
                    PlatterView(id: id)
                        .frame(width: Layout.platter, height: Layout.platter)
                    Group { if model.mixMode { mixReadout } else { readout(st) } }
                        .frame(width: Layout.platter, height: 17)
                }
                if model.mixMode { mixColumn(st) } else { scratchColumn(st) }
            }
            .frame(height: Layout.platter + 5 + 17, alignment: .top)   // The keys end where the readouts do
            songStrip
        }
        .padding([.horizontal, .top], 11)
        .frame(width: Layout.deckWidth, height: Layout.bodyHeight, alignment: .top)
        .background(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Plate(part: id == .a ? .left : .right)
                Screw().offset(x: 9, y: 10)
                Screw().offset(x: 9, y: 178)
                Screw().offset(x: 180, y: 178)
            }
        }
        .onHover { inside in if inside { model.hoverDeck = id } }
        .disabled(!model.isRunning)
    }

    /// The song on this deck: in MIX the song at the deck's own position, in SCRATCH the player's song (Deck A)
    /// or the song the clip came from (Deck B). Title first, artist after it in gray.
    private var songStrip: some View {
        let name = model.mixMode ? model.mixTitles[id.rawValue] : (id == .a ? model.title : model.sampleTitle)
        let parts = name?.components(separatedBy: " — ") ?? []
        return HStack(spacing: 8) {
            if let title = parts.first, !title.isEmpty {
                SongName(title: title, artist: parts.dropFirst().joined(separator: " — "))
            } else {
                SongName(title: placeholder, quiet: true)
            }
            if id == .b && !model.mixMode {
                SwitchKey(title: "Drum", on: model.drumMode) { model.drumMode.toggle() }
                    .help("Drum machine: the four pads play kick, snare, hi-hat and clap, and the keys below become Loop, Roll, Beat and Tune (K)")
            }
            DeckLetter(id: id)
        }
        .frame(height: Layout.songStrip)
        .help(name ?? "")
    }

    /// Shown in the song strip when the player hasn't named a song
    private var placeholder: String {
        if !model.isRunning { return "No source" }
        if id == .a && !(model.mixMode && model.mix.empty[0]) { return model.activeName }
        if model.mixMode { return model.mix.nextReady[id.rawValue] ? "Next song" : "Waiting for the next song" }
        return model.b.loadedSlot == 0 ? "Built-in sample" : "Clip from \(model.activeName)"
    }

    /// The four round pads, two by two
    private func pads(_ pad: @escaping (Int) -> CuePad) -> some View {
        VStack(spacing: 5) {
            ForEach(0..<Deck.cueCount / 2, id: \.self) { row in
                HStack(spacing: 0) {
                    pad(row * 2).frame(maxWidth: .infinity)
                    pad(row * 2 + 1).frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.bottom, 2)
    }

    /// MIX: hot cues on both decks, transport, and a pitch knob (±8%, snaps to 0)
    private func mixColumn(_ st: DeckStatus) -> some View {
        VStack(spacing: 5) {
            pads { i in
                CuePad(number: id == .a ? i + 1 : i + 5, lit: st.cues[i]) { clear in model.cue(id, i, clear: clear) }
            }
            HStack(spacing: 4) {
                ChipKey(title: "Play", active: st.motorRunning) { if $0 { model.toggleMotor(id) } }
                    .help("Start or stop this deck (M)")
                if id == .a {
                    ChipKey(title: "Live", active: st.following) { if $0 { model.backToLive() } }
                        .help("Drop the delay and jump to what the player is playing right now (L)")
                } else {
                    ChipKey(title: "Next", active: model.mix.nextReady[1] || model.mix.nextReady[0]) { if $0 { model.nextSong() } }
                        .help("Put this deck at the start of the next song in the buffer (N)")
                }
            }
            HStack(spacing: 4) {
                ChipKey(title: "Spin", active: st.spinning) { if $0 { model.backspin(id) } }
                    .help("Backspin: spin the record back fast and let it die out (B)")
                ChipKey(title: "Sync", active: model.syncLock[id.rawValue]) { if $0 { model.sync(id) } }
                    .opacity(model.mix.syncReady[id.rawValue] || model.syncLock[id.rawValue] ? 1 : 0.4)
                    .help("Match this deck's tempo to the other deck's and hold it there (Y); if both are playing, line up the beats too. Turning PITCH lets go.")
            }
            HStack(spacing: 4) {
                ChipKey(title: "Slip", active: model.isSlipOn(id)) { if $0 { model.toggleSlip(id) } }
                    .help("Slip: after a scratch, a reverse or a backspin the record drops back in where it would have been (E)")
                ChipKey(title: "Rev", active: model.isReversing(id)) { model.setReverse(id, $0) }
                    .help("Hold to play backward (R)")
            }
            // Loop with its length either side, like PITCH below: ÷2 and ×2
            let k = id.rawValue
            let canLoop = model.mix.loopReady[k] || model.mix.looping[k]
            HStack(spacing: 4) {
                ChipKey(title: "÷2", active: false) { if $0 { model.changeLoop(id, by: -1) } }
                    .frame(width: 19)
                    .help("Half the loop length ([)")
                LoopKey(beats: model.loopBeats[k], active: model.mix.looping[k], enabled: model.mix.loopReady[k],
                        progress: model.mix.looping[k] ? model.mix.loopBeat[k] : nil,
                        onToggle: { model.toggleLoop(id) }, onChange: { model.changeLoop(id, by: $0) })
                    .help(canLoop
                          ? "Loop from the nearest beat (O); again to let go and carry on from the loop (with SLIP, from where the song would be)"
                          : "Loops need the song's beat: once its BPM shows clearly (not dim) you can loop")
                ChipKey(title: "×2", active: false) { if $0 { model.changeLoop(id, by: 1) } }
                    .frame(width: 19)
                    .help("Double the loop length (])")
            }
            // Pitch with bend keys either side: hold one to nudge the deck slower or faster while you line up the beats
            HStack(alignment: .top, spacing: 4) {
                ChipKey(title: "−", active: model.bendPercent[id.rawValue] < 0) { model.setBend(id, $0 ? -1 : 0) }
                    .frame(width: 19)
                    .padding(.top, 1)
                    .help("Hold to run 4% slower for a moment")
                Knob(label: "Pitch", value: id == .a ? $model.pitchA : $model.pitchB, range: -8...8, reset: 0,
                     offset: model.bendPercent[id.rawValue], centre: .tick)
                ChipKey(title: "+", active: model.bendPercent[id.rawValue] > 0) { model.setBend(id, $0 ? 1 : 0) }
                    .frame(width: 19)
                    .padding(.top, 1)
                    .help("Hold to run 4% faster for a moment")
            }
            .padding(.top, 2)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var mixReadout: some View {
        let pitch = (id == .a ? model.pitchA : model.pitchB) + model.bendPercent[id.rawValue]   // With a held bend
        let st = model.status(id)
        HStack(spacing: 6) {
            if id == .a, let building = model.mix.building, !st.motorRunning {
                let wait = Int(building.rounded(.up))
                Readout(value: String(format: "%d:%02d", wait / 60, wait % 60), unit: "to start", tone: .dim)
                    .help("Deck A starts by itself once the delay has built up. PLAY starts it now, with less delay; LIVE plays the player as it is.")
            } else if model.mix.empty[id.rawValue] {
                Readout(value: "Waiting", tone: .dim)
                    .help("This deck gets the next song as soon as the player starts it")
            } else if model.mix.nextReady[id.rawValue] {
                Readout(value: "Next ready")
                    .help("This deck is waiting at the start of the next song. Press PLAY to bring it in.")
            } else if let left = model.mix.remaining[id.rawValue] {
                Readout(value: String(format: "%d:%02d", Int(left) / 60, Int(left) % 60), unit: "left", tone: left < 30 ? .warning : .lit)
                    .help("Time until the song on this deck ends")
            } else if st.following {
                Readout(value: "Live")
            } else {
                Readout(value: String(format: "−%d:%02d", Int(st.lag) / 60, Int(st.lag) % 60), tone: .dim)
                    .help("How far this deck is behind the player")
            }
            Spacer(minLength: 0)
            bpmReadout(pitch: pitch)
        }
    }

    /// The song's tempo at the deck's pitch (click for ×2, ÷2, back), with a tag above it showing the pitch while
    /// it is being turned or bent
    private func bpmReadout(pitch: Double) -> some View {
        let k = id.rawValue
        return Group {
            if let bpm = model.mix.bpm[k] {
                let sure = model.mix.bpmSure[k]
                Readout(value: String(format: "%.1f", bpm), unit: sure ? "BPM" : "BPM?", tone: sure ? .lit : .dim)
                    .contentShape(Rectangle())
                    .onTapGesture { model.cycleTempoFactor(id) }
                    .help(sure ? "The song's tempo at this deck's pitch. Click if it reads double or half: ×2, then ÷2, then back."
                               : "Not sure of this tempo: the beat doesn't stand out clearly. Click for ×2, then ÷2, then back.")
            } else if model.mix.building != nil && id == .a && model.mixMode {
                TimelineView(.periodic(from: .now, by: 0.3)) { t in
                    let i = Int(t.date.timeIntervalSinceReferenceDate / 0.3) % 3
                    Readout(value: ["−  ", " − ", "  −"][i], unit: "BPM", tone: .dim)
                }
                .help("Listening for the song's beat: it shows once about 6 seconds of the song are in")
            } else {
                Readout(value: "−−.−", unit: "BPM", tone: .dim)
                    .help("The tempo is worked out once about 6 seconds of the song are in")
            }
        }
        // While the pitch is turned or bent, a tag above the BPM shows it, so both can be read at once
        .overlay(alignment: .top) {
            if model.mix.showPitch[k] {
                Text(String(format: "%+.1f%%", pitch))
                    .font(.system(size: 9, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Color(hex: 0x15191b))
                    .padding(.horizontal, 5)
                    .frame(height: 14)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Skin.light))
                    .fixedSize()
                    .offset(y: -17)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.mix.showPitch[k])
    }

    /// SCRATCH: the same rows as MIX, so each row means the same thing in both modes: the pads, PLAY and
    /// LIVE (or GRAB), SPIN, SLIP and REV, the clip length (where MIX has the loop), PITCH. With DRUM on,
    /// Deck B's column is a drum machine: LOOP and ROLL, BEAT, the roll rate, TUNE.
    private func scratchColumn(_ st: DeckStatus) -> some View {
        let drum = id == .b && model.drumMode
        let k = id.rawValue
        return VStack(spacing: 5) {
            pads { i in
                CuePad(number: id == .a ? i + 1 : i + 5, lit: st.cues[i] && !drum,
                       bright: id == .a || drum || st.loadedSlot == i + 1,
                       hint: id == .a ? "" : drum
                           ? "\(DeckModel.drumNames[i]): click to hit it"
                           : "Clip \(i + 5): click to put it on the deck, or to grab into an empty pad. Shift-click to clear.",
                       title: drum ? DeckModel.drumNames[i].capitalized : nil,
                       flash: drum && model.drumFlash[i]) { clear in
                    model.cue(id, i, clear: clear)
                }
            }
            HStack(spacing: 4) {
                if drum {
                    let state = model.drumLoopState
                    ChipKey(title: ["Loop", "Armed", "Rec", "Loop"][state], active: state != 0) { down in
                        guard down else { return }
                        let m = NSEvent.modifierFlags
                        model.drumLoop(clear: m.contains(.shift) || m.contains(.option))
                    }
                    .help(model.drumLoopFilled
                          ? "Play or stop the one-bar drum loop; hits while it plays are added. Shift-click to clear it."
                          : "Record a one-bar drum loop: it starts on the next bar, the pads you hit go in on the nearest sixteenth, then it plays round")
                    ChipKey(title: "Roll", active: model.rollHeld) { model.setRoll($0) }
                        .help("Hold to repeat the last pad on the beat, at the rate below")
                } else {
                    ChipKey(title: "Play", active: st.motorRunning) { if $0 { model.toggleMotor(id) } }
                        .help("Start or brake the turntable motor (M)")
                    if id == .a {
                        ChipKey(title: "Live", active: st.following) { if $0 { model.backToLive() } }
                            .help("Jump back to what the app is playing right now (L)")
                    } else {
                        ChipKey(title: "Grab", active: false) { if $0 { model.grab() } }
                            .help("Copy the last few seconds heard on Deck A into the next empty pad and onto this deck (G)")
                    }
                }
            }
            HStack(spacing: 4) {
                ChipKey(title: "Spin", active: st.spinning) { if $0 { model.backspin(id) } }
                    .help("Backspin: spin the record back fast and let it die out (B)")
                if drum {
                    ChipKey(title: "Beat", active: model.beatOn) { if $0 { model.beatOn.toggle() } }
                        .help("A basic beat on Deck A's tempo: kick, off-beat hi-hats, claps on 2 and 4")
                } else {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 19)
                }
            }
            HStack(spacing: 4) {
                ChipKey(title: "Slip", active: model.isSlipOn(id)) { if $0 { model.toggleSlip(id) } }
                    .help("Slip: after a scratch, a reverse or a backspin the record drops back in where it would have been (E)")
                ChipKey(title: "Rev", active: model.isReversing(id)) { model.setReverse(id, $0) }
                    .help("Hold to play backward (R). With Slip on this is Censor: let go and the track is back in time.")
            }
            Group {
                if drum { rollRates } else if id == .b { grabOptions } else { Color.clear }
            }
            .frame(height: 19)
            HStack(alignment: .top, spacing: 4) {
                if drum {
                    ChipKey(title: "−", active: false) { if $0 { model.drumTune = max(-12, (model.drumTune - 1).rounded()) } }
                        .frame(width: 19)
                        .padding(.top, 1)
                        .help("A semitone lower")
                    Knob(label: "Tune", value: $model.drumTune, range: -12...12, reset: 0, centre: .snap)
                        .help("The drums' pitch, a semitone at a time with − and +")
                    ChipKey(title: "+", active: false) { if $0 { model.drumTune = min(12, (model.drumTune + 1).rounded()) } }
                        .frame(width: 19)
                        .padding(.top, 1)
                        .help("A semitone higher")
                } else {
                    ChipKey(title: "−", active: model.bendPercent[k] < 0) { model.setBend(id, $0 ? -1 : 0) }
                        .frame(width: 19)
                        .padding(.top, 1)
                        .help("Hold to run 4% slower for a moment")
                    Knob(label: "Pitch", value: $model.scratchPitch[k], range: -8...8, reset: 0,
                         offset: model.bendPercent[k], centre: .tick)
                        .help(id == .a
                              ? "Speed. Behind live, turn it up to catch up: back on live it returns to 0 by itself."
                              : "The clip's speed (and pitch)")
                    ChipKey(title: "+", active: model.bendPercent[k] > 0) { model.setBend(id, $0 ? 1 : 0) }
                        .frame(width: 19)
                        .padding(.top, 1)
                        .help("Hold to run 4% faster for a moment")
                }
            }
            .padding(.top, 2)
            Spacer(minLength: 0)
        }
    }

    private var rollRates: some View {
        HStack(spacing: 3) {
            ForEach(DeckModel.rollDivisions, id: \.sixteenths) { r in
                let on = model.rollDivision == r.sixteenths
                Text(r.label)
                    .font(Skin.caption(7))
                    .keyPrint(metal, lit: on)
                    .frame(maxWidth: .infinity)
                    .frame(height: 13)
                    .background(KeyFace(corner: 3, lit: on ? 1 : 0))
                    .contentShape(Rectangle())
                    .onTapGesture { model.rollDivision = r.sixteenths }
            }
        }
        .help("How often ROLL repeats: quarter, eighth or sixteenth notes")
    }

    @ViewBuilder
    private func readout(_ st: DeckStatus) -> some View {
        HStack(spacing: 6) {
            if id == .a {
                if !model.isRunning {
                    Readout(value: "No source", tone: .dim)
                } else if st.sourcePaused {
                    // The app is paused, so the deck waits with it; the buffer is still there to scratch
                    Readout(value: st.following ? "Paused" : String(format: "−%.2f", st.lag), unit: st.following ? "" : "s, paused", tone: .dim)
                        .help("\(model.activeName) is paused. The deck resumes when it does; you can still scratch what it played.")
                } else if st.following {
                    Readout(value: "Live")
                } else {
                    Readout(value: String(format: "−%.2f", st.lag), unit: "s")
                }
            } else {
                Readout(value: st.hasContent ? String(format: "%.2f/%.2f", st.position, st.length) : "Empty",
                        unit: st.hasContent ? "s" : "", tone: st.hasContent ? .lit : .dim)
            }
            Spacer(minLength: 0)
            if id == .a && model.isRunning {
                bpmReadout(pitch: model.scratchPitch[0] + model.bendPercent[0])
            } else if model.isTouching(id) {
                Text("Touch").font(Skin.caption(8.5)).foregroundStyle(metal.soft)
            } else if model.drumMode && model.isRunning {
                // The drum machine's tempo: Deck A's, or 120 until that is known
                let bpm = model.mix.bpm[0]
                Readout(value: String(format: "%.1f", bpm ?? 120), unit: bpm == nil ? "BPM?" : "BPM", tone: bpm == nil ? .dim : .lit)
                    .help(bpm == nil ? "The drum machine's tempo: 120 until Deck A's is known" : "The drum machine's tempo: Deck A's")
            }
        }
    }

    private var grabOptions: some View {
        HStack(spacing: 3) {
            ForEach([1.0, 2.0, 4.0], id: \.self) { s in
                let on = model.grabSeconds == s
                Text("\(Int(s))s")
                    .font(Skin.caption(7))
                    .keyPrint(metal, lit: on)
                    .frame(maxWidth: .infinity)
                    .frame(height: 13)
                    .background(KeyFace(corner: 3, lit: on ? 1 : 0))
                    .contentShape(Rectangle())
                    .onTapGesture { model.grabSeconds = s }
            }
            Image(systemName: "repeat")
                .font(.system(size: 7, weight: .bold))
                .keyPrint(metal, lit: model.loopB)
                .frame(width: 16, height: 13)
                .background(KeyFace(corner: 3, lit: model.loopB ? 1 : 0))
                .contentShape(Rectangle())
                .onTapGesture { model.loopB.toggle() }
                .help("Loop the sample, or stop at its end")
        }
        .help("How many seconds Grab copies")
    }
}

/// Center section, laid out like a mixer: each channel is a column of HI / MID / LOW knobs beside its volume
/// fader, on either side of the level meters. Below them a row of knobs (each channel's filter at the outer
/// ends, the echo in the middle), then the crossfader.
struct MixerView: View {
    @EnvironmentObject var model: DeckModel

    @Environment(\.metal) private var metal
    private let column: CGFloat = 26

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                eq(low: $model.eqLowA, mid: $model.eqMidA, high: $model.eqHighA, kill: $model.killA)
                Spacer(minLength: 0)
                VFader(label: "Vol", value: $model.gainA, range: 0...1.5, reset: 1, held: model.gainOverride[0])
                    .frame(width: column)
                Spacer(minLength: 0)
                VStack(spacing: 0) {
                    LevelMeter()
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        ForEach(["A", "M", "B"], id: \.self) { Text($0).frame(width: 15) }
                    }
                    .font(Skin.caption(Grid.labelSize)).foregroundStyle(metal.soft)
                    .frame(height: 10)
                }
                Spacer(minLength: 0)
                VFader(label: "Vol", value: $model.gainB, range: 0...1.5, reset: 1, held: model.gainOverride[1])
                    .frame(width: column)
                Spacer(minLength: 0)
                eq(low: $model.eqLowB, mid: $model.eqMidB, high: $model.eqHighB, kill: $model.killB)
            }
            .frame(height: 112)
            Spacer(minLength: 0)
            HStack(alignment: .top, spacing: 0) {
                Group {
                    Knob(label: "Filter", value: $model.filterA)
                    Knob(label: "Echo", value: $model.echoMix, range: 0...1, reset: 0, bipolar: false)
                    Knob(label: model.echoBeatLabel.map { "\($0) beat" } ?? "Time", value: $model.echoTimeMs, range: 60...1000, reset: 375, bipolar: false)
                    Knob(label: "Fdbk", value: $model.echoFeedback, range: 0...0.9, reset: 0.45, bipolar: false)
                    Knob(label: "Filter", value: $model.filterB)
                }
                .frame(maxWidth: .infinity)
            }
            Spacer(minLength: 0)
            WaveformView()
                .padding(.horizontal, 3)
                .padding(.vertical, 1.5)
                .frame(height: 29)
                .background(Well())
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                Text("A")
                Crossfader(value: $model.crossfader, held: model.crossfaderOverride)
                Text("B")
            }
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(metal.ink)
            Spacer(minLength: 0)
            // Level with the decks' song names
            HStack(spacing: 4) {
                SwitchKey(title: "Smooth", on: !model.scratchCurve, width: 40) { model.scratchCurve = false }
                SwitchKey(title: "Cut", on: model.scratchCurve, width: 40) { model.scratchCurve = true }
            }
            .help("Crossfader curve: smooth blend, or a hard cut for scratching")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(width: Layout.mixerWidth, height: Layout.bodyHeight)
        .background(Plate(part: .middle))
    }

    /// One channel's EQ, top to bottom like a mixer's channel strip
    private func eq(low: Binding<Double>, mid: Binding<Double>, high: Binding<Double>,
                    kill: Binding<[Bool]>) -> some View {
        VStack(spacing: 5) {
            Knob(label: "Hi", value: high, kill: kill[2])
            Knob(label: "Mid", value: mid, kill: kill[1])
            Knob(label: "Low", value: low, kill: kill[0])
        }
        .frame(width: column)
    }
}

/// Both decks' waveforms, A above B, scrolling past a fixed playhead in the middle: a few seconds either side,
/// with what is still to come on the right (the delay means the buffer already holds it). Time runs at each
/// deck's pitch, so two decks at the same tempo scroll alike and their beat ticks line up.
struct WaveformView: View {
    @EnvironmentObject var model: DeckModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Seconds shown across the whole width
    private let span = 6.0

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : nil, paused: !model.isRunning)) { _ in
            Canvas { ctx, size in
                let laneH = (size.height - 3) / 2
                for (i, id) in [DeckID.a, .b].enumerated() {
                    let rect = CGRect(x: 0, y: CGFloat(i) * (laneH + 3), width: size.width, height: laneH)
                    lane(ctx, rect, id)
                }
                // The playhead
                ctx.fill(Path(CGRect(x: size.width / 2 - 0.5, y: 0, width: 1, height: size.height)), with: .color(.white))
            }
        }
        .help("Deck A's waveform above Deck B's, the playhead in the middle, what is coming on the right. Ticks are beats.")
    }

    private func lane(_ ctx: GraphicsContext, _ rect: CGRect, _ id: DeckID) {
        let tint = Skin.light
        let mid = rect.midY
        guard let lane = model.waveLane(id), lane.hasSong else {
            ctx.fill(Path(CGRect(x: rect.minX + 4, y: mid - 0.25, width: rect.width - 8, height: 0.5)), with: .color(Skin.label.opacity(0.4)))
            return
        }
        // A faint centre line, so the lane reads as a lane without a box around it
        ctx.fill(Path(CGRect(x: rect.minX, y: mid - 0.25, width: rect.width, height: 0.5)), with: .color(tint.opacity(0.18)))
        let (peaks, bin) = model.wavePeaks(for: lane)
        guard !peaks.isEmpty else { return }
        let reference = Double(model.waveReference(lane))
        let sr = model.sampleRate
        let pxPerSec = Double(rect.width) / span
        let framesPerPx = sr * lane.speed / pxPerSec
        let centre = Double(rect.midX)
        func frame(atX x: Double) -> Double { lane.position + (x - centre) * framesPerPx }
        func x(ofFrame f: Double) -> Double { centre + (f - lane.position) / framesPerPx }

        // The loop, shaded
        if let loop = lane.loop {
            let x0 = x(ofFrame: loop.start), x1 = x(ofFrame: loop.start + loop.length)
            ctx.fill(Path(CGRect(x: x0, y: Double(rect.minY), width: x1 - x0, height: Double(rect.height)).intersection(rect)),
                     with: .color(tint.opacity(0.14)))
        }
        // Peaks, one line per point: dimmer where the deck has been
        var played = Path(), coming = Path()
        let half = Double(rect.height) / 2 - 1
        var px = Double(rect.minX) + 1
        while px < Double(rect.maxX) - 1 {
            let f0 = frame(atX: px), f1 = frame(atX: px + 1.5)
            if f1 > lane.oldest && f0 < lane.newest {
                var b0 = Int(max(f0, lane.oldest) / bin), b1 = Int(min(f1, lane.newest) / bin)
                if b1 < b0 { swap(&b0, &b1) }
                var peak: Float = 0
                var b = b0
                while b <= b1 { peak = max(peak, peaks[b % peaks.count]); b += 1 }
                let h = min(half, Double(peak) / reference * half * 0.9)
                if h > 0.3 {
                    let r = CGRect(x: px, y: Double(mid) - h, width: 0.6, height: h * 2)
                    if px < centre { played.addRect(r) } else { coming.addRect(r) }
                }
            }
            px += 1.5
        }
        ctx.fill(played, with: .color(tint.opacity(0.44)))
        ctx.fill(coming, with: .color(tint))
        // Beat ticks along the top and bottom edges
        if let grid = lane.grid, grid.period > 0 {
            var ticks = Path()
            let first = ((frame(atX: Double(rect.minX)) - grid.origin) / grid.period).rounded(.up)
            var k = first
            while true {
                let bx = x(ofFrame: grid.origin + k * grid.period)
                if bx > Double(rect.maxX) { break }
                ticks.addRect(CGRect(x: bx - 0.3, y: Double(rect.minY), width: 0.6, height: 2))
                ticks.addRect(CGRect(x: bx - 0.3, y: Double(rect.maxY) - 2, width: 0.6, height: 2))
                k += 1
            }
            ctx.fill(ticks, with: .color(tint.opacity(0.5)))
        }
    }
}

/// Every keyboard shortcut on one card over the console: ? or a menu opens it, ?, Esc or a click closes it
struct ShortcutsCard: View {
    @EnvironmentObject var model: DeckModel

    var body: some View {
        let groups = Shortcuts.groups
        ZStack {
            RoundedRectangle(cornerRadius: Layout.plateCorner, style: .circular).fill(Color(white: 0.085))
                .overlay(RoundedRectangle(cornerRadius: Layout.plateCorner, style: .circular).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            HStack(alignment: .top, spacing: 18) {
                column([groups[0], groups[1], groups[7]])   // Record, decks, panel
                column([groups[2], groups[3]])              // Crossfader, volume faders
                column([groups[4], groups[5], groups[6]])   // MIX, SCRATCH, knobs and faders
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.showShortcuts = false }
        .help("Click, ? or Esc to close")
    }

    private func column(_ part: [Shortcuts.Group]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(part.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 3) {
                    Text(group.title).font(Skin.caption(7)).tracking(0.6).foregroundStyle(Skin.label)
                    ForEach(Array(group.rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(row.keys).font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(Skin.offWhite)
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .frame(width: 76, alignment: .leading)
                            Text(row.effect).font(.system(size: 8.5)).foregroundStyle(Color(white: 0.62))
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "…" that keeps moving: something is being worked on
struct WorkingDots: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.35)) { t in
            let n = Int(t.date.timeIntervalSinceReferenceDate / 0.35) % 4
            Text(String(repeating: ".", count: n))
                .frame(width: 12, alignment: .leading)
        }
    }
}
