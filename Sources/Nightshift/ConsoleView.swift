import AppKit
import SwiftUI

enum Layout {
    static let deckWidth: CGFloat = 274
    static let mixerWidth: CGFloat = 190
    static let bodyHeight: CGFloat = 240
    /// The song name strip at the top of each deck (part of `bodyHeight`)
    static let songStrip: CGFloat = 14
    static let gap: CGFloat = 8
    static let margin: CGFloat = 12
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
                MixerView()
                DeckUnit(id: .b)
            }
            .frame(height: Layout.bodyHeight)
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
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(Skin.offWhite.opacity(0.85))
                        Text(stage.detail)
                            .font(.system(size: 9)).foregroundStyle(Color(white: 0.5))
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(model.status)
                        .font(.system(size: 9)).foregroundStyle(Color(white: 0.5))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if notch.width > 0 {
                Color.clear.frame(width: notch.width + 16)
            } else {
                Text("NIGHTSHIFT")
                    .font(Skin.caption(9)).tracking(4)
                    .foregroundStyle(Color(white: 0.42))
                    .padding(.horizontal, 16)
            }

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ModeMenu(options: ["MIX", "SCRATCH"], selection: Binding(get: { model.mixMode ? 0 : 1 }, set: { model.mixMode = $0 == 0 }),
                         toggles: [("Auto hand-off", $model.autoHandoff, [0]), ("Warm-up beat", $model.warmUpBeat, [0])],
                         actions: [("Keyboard Shortcuts   ?", { model.showShortcuts = true })])
                    .help("MIX: both decks play songs from the buffer, a little behind the player, taking turns, so you can mix from one song into the next. SCRATCH: Deck A plays live, Deck B is a sample deck. Auto hand-off: when a song ends without a mix, the other deck starts the next one by itself.")
                if model.isRunning {
                    Readout(text: model.mixMode ? (model.mix.building.map { String(format: "BUILDING %d:%02d", Int($0.rounded(.up)) / 60, Int($0.rounded(.up)) % 60) } ?? String(format: "DELAY %.0fs", model.mix.delay))
                                                : String(format: "BUF %.0fs", model.buffered),
                            color: model.mixMode && model.mix.building == nil && model.mix.delay < 15 ? Skin.orange : Skin.label)
                        .help(model.mixMode ? "How far the deck you hear is behind the player: how long a mix can overlap before you catch up" : "Seconds of audio held for scratching")
                    Button("Stop") { model.stop() }
                        .buttonStyle(.plain)
                        .font(Skin.caption(9)).foregroundStyle(Skin.red)
                        .help("Stop capturing and give the app its own sound back")
                }
                Button { model.pinned.toggle() } label: {
                    Image(systemName: model.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(model.pinned ? Skin.orange : Color(white: 0.55))
                        .frame(width: 18, height: 18)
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
    @Environment(\.isSnapshot) private var isSnapshot

    var body: some View {
        if isSnapshot { label } else { menu }
    }

    private var menu: some View {
        Menu {
            if model.sources.isEmpty {
                Text("No apps are producing sound")
            }
            ForEach(model.sources) { src in
                Button {
                    if model.activeSourceID == src.id { model.stop() } else { model.start(src) }
                } label: {
                    Text((model.activeSourceID == src.id ? "✓ " : (src.isPlaying ? "♪ " : "   ")) + src.name)
                }
            }
            Divider()
            Button("Refresh") { model.refreshSources() }
        } label: {
            label
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .simultaneousGesture(TapGesture().onEnded { model.refreshSources() })
    }

    private var label: some View {
        HStack(spacing: 5) {
            Group {
                if let icon = model.activeIcon {
                    Image(nsImage: icon).resizable().frame(width: 14, height: 14)
                } else {
                    Circle().fill(model.isRunning ? Skin.red : Color(white: 0.3)).frame(width: 6, height: 6)
                }
                Text(model.isRunning ? model.activeName : "Choose source")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Skin.offWhite)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(Skin.label)
        }
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(Capsule().fill(Color(white: 0.16)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }
}

/// One deck: platter on the left, hot-cue pads and transport on the right
struct DeckUnit: View {
    @EnvironmentObject var model: DeckModel
    let id: DeckID

    var body: some View {
        let st = model.status(id)
        let tint = Skin.tint(id)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(spacing: 6) {
                    PlatterView(id: id)
                        .frame(width: 176, height: 176)
                    if model.mixMode { mixReadout } else { readout(st) }
                }
                if model.mixMode { mixColumn(st, tint: tint) } else { scratchColumn(st, tint: tint) }
            }
            songStrip
        }
        .padding(10)
        .frame(width: Layout.deckWidth, height: Layout.bodyHeight)
        .background(Plate())
        .onHover { inside in if inside { model.hoverDeck = id } }
        .disabled(!model.isRunning)
    }

    /// The song on this deck: in MIX the song at the deck's own position, in SCRATCH the player's song (Deck A)
    /// or the song the clip came from (Deck B). Title first, artist after it in gray.
    private var songStrip: some View {
        let name = model.mixMode ? model.mixTitles[id.rawValue] : (id == .a ? model.title : model.sampleTitle)
        let parts = name?.components(separatedBy: " — ") ?? []
        return HStack(spacing: 6) {
            if let title = parts.first, !title.isEmpty {
                Text(title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Skin.offWhite.opacity(0.9))
                    .lineLimit(1).layoutPriority(1)
                if parts.count > 1 {
                    Text(parts.dropFirst().joined(separator: " — "))
                        .font(.system(size: 10)).foregroundStyle(Skin.label)
                        .lineLimit(1)
                }
            } else {
                Text(placeholder).font(.system(size: 10)).foregroundStyle(Color(white: 0.36)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .truncationMode(.tail)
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

    private func title(_ tint: Color) -> some View {
        HStack(spacing: 4) {
            LED(color: tint, on: model.isRunning, size: 5)
            Text(id == .a ? "DECK A" : "DECK B")
                .font(Skin.caption(8)).tracking(0.2)
                .foregroundStyle(Skin.offWhite.opacity(0.85))
                .lineLimit(1).fixedSize()
            Spacer(minLength: 0)
            if id == .b && !model.mixMode {
                TitleKey(title: "DRUM", on: model.drumMode, tint: tint) { model.drumMode.toggle() }
                    .help("Drum machine: the four pads play kick, snare, hi-hat and clap, and the keys below become LOOP, ROLL, BEAT and TUNE (K)")
            }
        }
        .frame(height: 11)
    }

    /// MIX: hot cues on both decks, transport, and a pitch knob (±8%, snaps to 0)
    private func mixColumn(_ st: DeckStatus, tint: Color) -> some View {
        VStack(spacing: 4) {   // Tighter than SCRATCH's column: it has the loop row too
            title(tint)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 4) {
                ForEach(0..<Deck.cueCount, id: \.self) { i in
                    CuePad(number: id == .a ? i + 1 : i + 5, lit: st.cues[i], color: Skin.cueColors[i]) { clear in
                        model.cue(id, i, clear: clear)
                    }
                    .frame(height: 22)
                }
            }
            HStack(spacing: 5) {
                ChipKey(title: "PLAY", active: st.motorRunning, tint: Skin.green) { if $0 { model.toggleMotor(id) } }
                    .help("Start or stop this deck (M)")
                if id == .a {
                    ChipKey(title: "LIVE", active: st.following, tint: Skin.green) { if $0 { model.backToLive() } }
                        .help("Drop the delay and jump to what the player is playing right now (L)")
                } else {
                    ChipKey(title: "NEXT", active: model.mix.nextReady[1] || model.mix.nextReady[0], tint: tint) { if $0 { model.nextSong() } }
                        .help("Put this deck at the start of the next song in the buffer (N)")
                }
            }
            HStack(spacing: 5) {
                ChipKey(title: "SPIN", active: st.spinning, tint: Skin.orange) { if $0 { model.backspin(id) } }
                    .help("Backspin: spin the record back fast and let it die out (B)")
                ChipKey(title: "SYNC", active: model.syncLock[id.rawValue], tint: tint) { if $0 { model.sync(id) } }
                    .opacity(model.mix.syncReady[id.rawValue] || model.syncLock[id.rawValue] ? 1 : 0.4)
                    .help("Match this deck's tempo to the other deck's and hold it there (Y); if both are playing, line up the beats too. Turning PITCH lets go.")
            }
            HStack(spacing: 5) {
                ChipKey(title: "SLIP", active: model.isSlipOn(id), tint: tint) { if $0 { model.toggleSlip(id) } }
                    .help("Slip: after a scratch, a reverse or a backspin the record drops back in where it would have been (E)")
                ChipKey(title: "REV", active: model.isReversing(id), tint: tint) { model.setReverse(id, $0) }
                    .help("Hold to play backward (R)")
            }
            // Loop with its length either side, like PITCH below: ÷2 and ×2
            let k = id.rawValue
            let canLoop = model.mix.loopReady[k] || model.mix.looping[k]
            HStack(spacing: 4) {
                ChipKey(title: "÷2", active: false, tint: tint) { if $0 { model.changeLoop(id, by: -1) } }
                    .frame(width: 19)
                    .help("Half the loop length ([)")
                LoopKey(beats: model.loopBeats[k], active: model.mix.looping[k], enabled: model.mix.loopReady[k],
                        progress: model.mix.looping[k] ? model.mix.loopBeat[k] : nil, tint: tint,
                        onToggle: { model.toggleLoop(id) }, onChange: { model.changeLoop(id, by: $0) })
                    .help(canLoop
                          ? "Loop from the nearest beat (O); again to let go and carry on from the loop (with SLIP, from where the song would be)"
                          : "Loops need the song's beat: once its BPM shows clearly (not dim) you can loop")
                ChipKey(title: "×2", active: false, tint: tint) { if $0 { model.changeLoop(id, by: 1) } }
                    .frame(width: 19)
                    .help("Double the loop length (])")
            }
            // Pitch with bend keys either side: hold one to nudge the deck slower or faster while you line up the beats
            HStack(alignment: .top, spacing: 4) {
                ChipKey(title: "−", active: model.bendPercent[id.rawValue] < 0, tint: tint) { model.setBend(id, $0 ? -1 : 0) }
                    .frame(width: 19)
                    .padding(.top, 1)
                    .help("Hold to run 4% slower for a moment")
                Knob(label: "PITCH", value: id == .a ? $model.pitchA : $model.pitchB, range: -8...8, reset: 0, tint: tint,
                     offset: model.bendPercent[id.rawValue], centre: .tick)
                ChipKey(title: "+", active: model.bendPercent[id.rawValue] > 0, tint: tint) { model.setBend(id, $0 ? 1 : 0) }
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
                Readout(text: String(format: "STARTS %d:%02d", wait / 60, wait % 60), color: Skin.label)
                    .help("Deck A starts by itself once the delay has built up. PLAY starts it now, with less delay; LIVE plays the player as it is.")
            } else if model.mix.empty[id.rawValue] {
                Readout(text: "WAITING", color: Skin.label)
                    .help("This deck gets the next song as soon as the player starts it")
            } else if model.mix.nextReady[id.rawValue] {
                Readout(text: "NEXT READY", color: Skin.green)
                    .help("This deck is waiting at the start of the next song. Press PLAY to bring it in.")
            } else if let left = model.mix.remaining[id.rawValue] {
                Readout(text: String(format: "%d:%02d LEFT", Int(left) / 60, Int(left) % 60),
                        color: left < 30 ? Skin.orange : Skin.offWhite)
                    .help("Time until the song on this deck ends")
            } else if st.following {
                Readout(text: "● LIVE", color: Skin.green)
            } else {
                Readout(text: String(format: "−%d:%02d", Int(st.lag) / 60, Int(st.lag) % 60), color: Skin.label)
                    .help("How far this deck is behind the player")
            }
            Spacer(minLength: 0)
            bpmReadout(pitch: pitch)
        }
        .frame(width: 176)
    }

    /// The song's tempo at the deck's pitch (click for ×2, ÷2, back), with a tag above it showing the pitch while
    /// it is being turned or bent
    private func bpmReadout(pitch: Double) -> some View {
        let k = id.rawValue
        return Group {
            if let bpm = model.mix.bpm[k] {
                let sure = model.mix.bpmSure[k]
                Readout(text: String(format: "%.1f BPM", bpm) + (sure ? "" : "?"), color: sure ? Skin.offWhite : Skin.label)
                    .contentShape(Rectangle())
                    .onTapGesture { model.cycleTempoFactor(id) }
                    .help(sure ? "The song's tempo at this deck's pitch. Click if it reads double or half: ×2, then ÷2, then back."
                               : "Not sure of this tempo: the beat doesn't stand out clearly. Click for ×2, then ÷2, then back.")
            } else if model.mix.building != nil && id == .a && model.mixMode {
                TimelineView(.periodic(from: .now, by: 0.3)) { t in
                    let i = Int(t.date.timeIntervalSinceReferenceDate / 0.3) % 3
                    Readout(text: ["•··", "·•·", "··•"][i] + " BPM", color: Skin.label)
                }
                .help("Listening for the song's beat: it shows once about 6 seconds of the song are in")
            } else {
                Readout(text: "--.- BPM", color: Skin.label)
                    .help("The tempo is worked out once about 6 seconds of the song are in")
            }
        }
        // While the pitch is turned or bent, a tag above the BPM shows it, so both can be read at once
        .overlay(alignment: .top) {
            if model.mix.showPitch[k] {
                Text(String(format: "%+.1f%%", pitch))
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 5)
                    .frame(height: 14)
                    .background(Capsule().fill(Skin.tint(id)))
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
    private func scratchColumn(_ st: DeckStatus, tint: Color) -> some View {
        let drum = id == .b && model.drumMode
        let k = id.rawValue
        return VStack(spacing: 4) {
            title(tint)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 4) {
                ForEach(0..<Deck.cueCount, id: \.self) { i in
                    CuePad(number: id == .a ? i + 1 : i + 5, lit: st.cues[i] && !drum, color: Skin.cueColors[i],
                           bright: id == .a || drum || st.loadedSlot == i + 1,
                           hint: id == .a ? "" : drum
                               ? "\(DeckModel.drumNames[i]): click to hit it"
                               : "Clip \(i + 5): click to put it on the deck, or to grab into an empty pad. Shift-click to clear.",
                           title: drum ? DeckModel.drumNames[i] : nil,
                           flash: drum && model.drumFlash[i]) { clear in
                        model.cue(id, i, clear: clear)
                    }
                    .frame(height: 22)
                }
            }
            HStack(spacing: 5) {
                if drum {
                    let state = model.drumLoopState
                    ChipKey(title: ["LOOP", "ARMED", "REC", "LOOP"][state], active: state != 0,
                            tint: state == 3 ? tint : Skin.orange) { down in
                        guard down else { return }
                        let m = NSEvent.modifierFlags
                        model.drumLoop(clear: m.contains(.shift) || m.contains(.option))
                    }
                    .help(model.drumLoopFilled
                          ? "Play or stop the one-bar drum loop; hits while it plays are added. Shift-click to clear it."
                          : "Record a one-bar drum loop: it starts on the next bar, the pads you hit go in on the nearest sixteenth, then it plays round")
                    ChipKey(title: "ROLL", active: model.rollHeld, tint: tint) { model.setRoll($0) }
                        .help("Hold to repeat the last pad on the beat, at the rate below")
                } else {
                    ChipKey(title: "PLAY", active: st.motorRunning, tint: Skin.green) { if $0 { model.toggleMotor(id) } }
                        .help("Start or brake the turntable motor (M)")
                    if id == .a {
                        ChipKey(title: "LIVE", active: st.following, tint: Skin.green) { if $0 { model.backToLive() } }
                            .help("Jump back to what the app is playing right now (L)")
                    } else {
                        ChipKey(title: "GRAB", active: false, tint: tint) { if $0 { model.grab() } }
                            .help("Copy the last few seconds heard on Deck A into the next empty pad and onto this deck (G)")
                    }
                }
            }
            HStack(spacing: 5) {
                ChipKey(title: "SPIN", active: st.spinning, tint: Skin.orange) { if $0 { model.backspin(id) } }
                    .help("Backspin: spin the record back fast and let it die out (B)")
                if drum {
                    ChipKey(title: "BEAT", active: model.beatOn, tint: tint) { if $0 { model.beatOn.toggle() } }
                        .help("A basic beat on Deck A's tempo: kick, off-beat hi-hats, claps on 2 and 4")
                } else {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 19)
                }
            }
            HStack(spacing: 5) {
                ChipKey(title: "SLIP", active: model.isSlipOn(id), tint: tint) { if $0 { model.toggleSlip(id) } }
                    .help("Slip: after a scratch, a reverse or a backspin the record drops back in where it would have been (E)")
                ChipKey(title: "REV", active: model.isReversing(id), tint: tint) { model.setReverse(id, $0) }
                    .help("Hold to play backward (R). With Slip on this is Censor: let go and the track is back in time.")
            }
            Group {
                if drum { rollRates(tint) } else if id == .b { grabOptions } else { Color.clear }
            }
            .frame(height: 19)
            HStack(alignment: .top, spacing: 4) {
                if drum {
                    ChipKey(title: "−", active: false, tint: tint) { if $0 { model.drumTune = max(-12, (model.drumTune - 1).rounded()) } }
                        .frame(width: 19)
                        .padding(.top, 1)
                        .help("A semitone lower")
                    Knob(label: "TUNE", value: $model.drumTune, range: -12...12, reset: 0, tint: tint, centre: .snap)
                        .help("The drums' pitch, a semitone at a time with − and +")
                    ChipKey(title: "+", active: false, tint: tint) { if $0 { model.drumTune = min(12, (model.drumTune + 1).rounded()) } }
                        .frame(width: 19)
                        .padding(.top, 1)
                        .help("A semitone higher")
                } else {
                    ChipKey(title: "−", active: model.bendPercent[k] < 0, tint: tint) { model.setBend(id, $0 ? -1 : 0) }
                        .frame(width: 19)
                        .padding(.top, 1)
                        .help("Hold to run 4% slower for a moment")
                    Knob(label: "PITCH", value: $model.scratchPitch[k], range: -8...8, reset: 0, tint: tint,
                         offset: model.bendPercent[k], centre: .tick)
                        .help(id == .a
                              ? "Speed. Behind live, turn it up to catch up: back on live it returns to 0 by itself."
                              : "The clip's speed (and pitch)")
                    ChipKey(title: "+", active: model.bendPercent[k] > 0, tint: tint) { model.setBend(id, $0 ? 1 : 0) }
                        .frame(width: 19)
                        .padding(.top, 1)
                        .help("Hold to run 4% faster for a moment")
                }
            }
            .padding(.top, 2)
            Spacer(minLength: 0)
        }
    }

    private func rollRates(_ tint: Color) -> some View {
        HStack(spacing: 3) {
            ForEach(DeckModel.rollDivisions, id: \.sixteenths) { r in
                let on = model.rollDivision == r.sixteenths
                Text(r.label)
                    .font(Skin.caption(7))
                    .foregroundStyle(on ? Color.black.opacity(0.8) : Skin.label)
                    .frame(maxWidth: .infinity)
                    .frame(height: 13)
                    .background(Capsule().fill(on ? Skin.offWhite : Skin.recess))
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
                    Readout(text: "NO SOURCE", color: Skin.label)
                } else if st.sourcePaused {
                    // The app is paused, so the deck waits with it; the buffer is still there to scratch
                    Readout(text: st.following ? "❚❚ PAUSED" : String(format: "❚❚ −%.2f s", st.lag), color: Skin.label)
                        .help("\(model.activeName) is paused. The deck resumes when it does; you can still scratch what it played.")
                } else if st.following {
                    Readout(text: "● LIVE", color: Skin.green)
                } else {
                    Readout(text: String(format: "−%.2f s", st.lag), color: Skin.orange)
                }
            } else {
                Readout(text: st.hasContent ? String(format: "%.2f / %.2f s", st.position, st.length) : "EMPTY",
                        color: st.hasContent ? Skin.offWhite : Skin.label)
            }
            Spacer(minLength: 0)
            if id == .a && model.isRunning {
                bpmReadout(pitch: model.scratchPitch[0] + model.bendPercent[0])
            } else if model.isTouching(id) {
                Text("TOUCH").font(Skin.caption(7)).foregroundStyle(Skin.tint(id))
            } else if model.drumMode && model.isRunning {
                // The drum machine's tempo: Deck A's, or 120 until that is known
                let bpm = model.mix.bpm[0]
                Readout(text: String(format: "%.1f BPM", bpm ?? 120) + (bpm == nil ? "?" : ""), color: bpm == nil ? Skin.label : Skin.offWhite)
                    .help(bpm == nil ? "The drum machine's tempo: 120 until Deck A's is known" : "The drum machine's tempo: Deck A's")
            }
        }
        .frame(width: 176)
    }

    private var grabOptions: some View {
        HStack(spacing: 3) {
            ForEach([1.0, 2.0, 4.0], id: \.self) { s in
                let on = model.grabSeconds == s
                Text("\(Int(s))s")
                    .font(Skin.caption(7))
                    .foregroundStyle(on ? Color.black.opacity(0.8) : Skin.label)
                    .frame(maxWidth: .infinity)
                    .frame(height: 13)
                    .background(Capsule().fill(on ? Skin.offWhite : Skin.recess))
                    .contentShape(Rectangle())
                    .onTapGesture { model.grabSeconds = s }
            }
            Image(systemName: "repeat")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(model.loopB ? Skin.ice : Color(white: 0.35))
                .frame(width: 16, height: 13)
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

    private let inner = Layout.mixerWidth - 20
    private let knobColumn: CGFloat = 26
    private let faderColumn: CGFloat = 26
    private var meterColumn: CGFloat { inner - (knobColumn + faderColumn) * 2 - Grid.column * 4 }
    private let knobGap: CGFloat = 4
    /// Three knobs with their labels: the height of the channel block
    private let channelHeight: CGFloat = 110

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .top, spacing: Grid.column) {
                eq(low: $model.eqLowA, mid: $model.eqMidA, high: $model.eqHighA, kill: $model.killA, tint: Skin.orange)
                VFader(label: "VOL", value: $model.gainA, range: 0...1.5, reset: 1, tint: Skin.orange, held: model.gainOverride[0])
                    .frame(width: faderColumn)
                VStack(spacing: Grid.labelGap) {
                    HStack(spacing: 5) {
                        LEDMeter(peak: model.a.peak, segments: 17)
                        LEDMeter(peak: model.masterPeak, segments: 17)
                        LEDMeter(peak: model.b.peak, segments: 17)
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Well(corner: 6))
                    Text("A M B").font(Skin.caption(Grid.labelSize)).tracking(3).foregroundStyle(Skin.label).fixedSize()
                }
                .frame(width: meterColumn)
                VFader(label: "VOL", value: $model.gainB, range: 0...1.5, reset: 1, tint: Skin.ice, held: model.gainOverride[1])
                    .frame(width: faderColumn)
                eq(low: $model.eqLowB, mid: $model.eqMidB, high: $model.eqHighB, kill: $model.killB, tint: Skin.ice)
            }
            .frame(height: channelHeight)

            HStack(alignment: .top, spacing: 0) {
                Knob(label: "FILTER", value: $model.filterA, tint: Skin.orange)
                    .frame(width: knobColumn)
                Spacer(minLength: 0)
                Knob(label: "ECHO", value: $model.echoMix, range: 0...1, reset: 0, bipolar: false)
                    .frame(width: 34)
                Knob(label: model.echoBeatLabel.map { "\($0) BEAT" } ?? "TIME", value: $model.echoTimeMs, range: 60...1000, reset: 375, bipolar: false)
                    .frame(width: 34)
                Knob(label: "FDBK", value: $model.echoFeedback, range: 0...0.9, reset: 0.45, bipolar: false)
                    .frame(width: 34)
                Spacer(minLength: 0)
                Knob(label: "FILTER", value: $model.filterB, tint: Skin.ice)
                    .frame(width: knobColumn)
            }

            WaveformView()
                .frame(height: 26)

            HStack(spacing: Grid.column) {
                Text("A").font(Skin.caption(9)).foregroundStyle(Skin.orange).frame(width: 8)
                Crossfader(value: $model.crossfader, held: model.crossfaderOverride)
                Text("B").font(Skin.caption(9)).foregroundStyle(Skin.ice).frame(width: 8)
            }

            Spacer(minLength: 0)
            // Level with the decks' song strips
            MiniSwitch(left: "SMOOTH", right: "CUT", isRight: $model.scratchCurve)
                .help("Crossfader curve: smooth blend, or a hard cut for scratching")
        }
        .padding(10)
        .frame(width: Layout.mixerWidth, height: Layout.bodyHeight)
        .background(Plate())
    }

    /// One channel's EQ, top to bottom like a mixer's channel strip
    private func eq(low: Binding<Double>, mid: Binding<Double>, high: Binding<Double>,
                    kill: Binding<[Bool]>, tint: Color) -> some View {
        VStack(spacing: knobGap) {
            Knob(label: "HI", value: high, tint: tint, kill: kill[2])
            Knob(label: "MID", value: mid, tint: tint, kill: kill[1])
            Knob(label: "LOW", value: low, tint: tint, kill: kill[0])
        }
        .frame(width: knobColumn)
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
                ctx.fill(Path(CGRect(x: size.width / 2 - 0.5, y: 0, width: 1, height: size.height)), with: .color(Skin.offWhite.opacity(0.55)))
            }
        }
        .help("Deck A's waveform above Deck B's, the playhead in the middle, what is coming on the right. Ticks are beats.")
    }

    private func lane(_ ctx: GraphicsContext, _ rect: CGRect, _ id: DeckID) {
        let tint = Skin.tint(id)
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
                     with: .color(tint.opacity(0.1)))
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
        ctx.fill(played, with: .color(tint.opacity(0.22)))
        ctx.fill(coming, with: .color(tint.opacity(0.6)))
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
            ctx.fill(ticks, with: .color(Skin.offWhite.opacity(0.3)))
        }
    }
}

/// Every keyboard shortcut on one card over the console: ? or a menu opens it, ?, Esc or a click closes it
struct ShortcutsCard: View {
    @EnvironmentObject var model: DeckModel

    var body: some View {
        let groups = Shortcuts.groups
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(Color(white: 0.085))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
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
                    Text(group.title).font(Skin.caption(7)).tracking(1).foregroundStyle(Skin.label)
                    ForEach(Array(group.rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(row.keys).font(.system(size: 8, weight: .semibold, design: .monospaced))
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
