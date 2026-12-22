import AppKit
import SwiftUI

/// A turntable: a raised record, its cover on a flat top, then a black rim that slopes down to the panel with a thin ring
/// of light in it for position, and a slim tonearm. Without artwork it is plain vinyl with one engraved line.
struct PlatterView: View {
    @EnvironmentObject var model: DeckModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.metal) private var metal
    let id: DeckID
    @State private var sand = Sand()
    @State private var mosaic = Mosaic()
    /// The hourglass is on the record: from the start of the wait until the light that ends it has passed
    @State private var hourglass = false
    @State private var ended: Date?
    @State private var effects = CoverEffects()
    /// The layer of the effects is on the record: while there is one, and until its light is out
    @State private var showsEffects = false

    /// Deck A, waiting for the delay to build: seconds to go
    private var waiting: Double? {
        guard id == .a, model.isRunning, model.mixMode, !model.status(.a).motorRunning else { return nil }
        return model.mix.building
    }

    private var warmUp: WarmUpRecord? { id == .b && model.isRunning && model.mixMode ? model.warmUp : nil }

    /// How much of the arc is drawn. Deck A: full at live, shrinking as the record falls behind in the buffer.
    /// Deck B: position inside the sample.
    private var arc: Double {
        let st = model.status(id)
        guard model.isRunning else { return 0 }
        // MIX: how far through its song the deck is, when the song's start and end are both known;
        // otherwise how far behind live it is
        if model.mixMode {
            if warmUp != nil { return 0 }   // The warm-up record has no song to be anywhere in
            // Waiting for the delay to build: the arc fills up as it does, and Deck A starts when it is full
            if let waiting { return min(1, max(0, 1 - waiting / DeckModel.mixLagSeconds)) }
            if hourglass { return 1 }
            if let p = model.mix.progress[id.rawValue] { return min(1, max(0, p)) }
            return st.following ? 1 : max(0, 1 - st.lag / max(model.heldSeconds, 1))
        }
        if id == .a { return st.following ? 1 : max(0, 1 - st.lag / max(model.heldSeconds, 1)) }
        return st.length > 0 ? min(1, st.position / st.length) : 0
    }

    /// How the arm goes where it is due. Deck A's comes down as the light that ends the wait passes under it; Deck B's
    /// hops onto the warm-up record in time with the sound of the needle
    private var armMove: Animation {
        if id == .a { return .easeInOut(duration: 0.5).delay(waiting != nil ? 0 : 0.4) }
        guard let warmUp, warmUp.ended == nil else { return .easeInOut(duration: 0.5) }
        return warmUp.armUp ? .easeOut(duration: 0.15) : .easeIn(duration: 0.35)
    }

    /// Light falls from the top left
    private static let from = UnitPoint(x: 0.2, y: 0.08), to = UnitPoint(x: 0.8, y: 0.92)

    private static func light(_ stops: [(Color, CGFloat)]) -> LinearGradient {
        LinearGradient(stops: stops.map { .init(color: $0.0, location: $0.1) }, startPoint: from, endPoint: to)
    }

    var body: some View {
        let touching = model.isTouching(id)
        let artwork = model.mixMode ? model.mixArtwork[id.rawValue] : (id == .a ? model.artwork : model.sampleArtwork)
        let waits = waiting != nil || (hourglass && model.isRunning && model.mixMode)
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let u = d / 176          // The record is drawn for 176 points
            let rim = 6.5 * u        // From the edge to the ring of light
            let inset = 14 * u       // From the edge to the cover
            ZStack {
                // Its shadow on the panel
                Circle().fill(RadialGradient(stops: [.init(color: .black.opacity(0.55), location: 0.9), .init(color: .black.opacity(0.2), location: 0.95),
                                                     .init(color: .clear, location: 1)],
                                             center: .center, startRadius: 0, endRadius: 93 * u))
                    .frame(width: 186 * u, height: 186 * u)
                    .offset(x: 2 * u, y: 3.5 * u)
                // The rim, sloping down and out
                Circle().fill(Self.light([(Color(hex: 0x5a5e61), 0), (Color(hex: 0x2b2d2f), 0.3), (Color(hex: 0x121314), 0.62), (Color(hex: 0x050606), 1)]))
                    .overlay(Circle().strokeBorder(Self.light([(Color(hex: 0x8d9396).opacity(0.7), 0), (.black.opacity(0.3), 0.5), (.black.opacity(0.9), 1)]),
                                                   lineWidth: 0.7))
                    .padding(0.5 * u)

                // The ring: how far the song is. Brighter while the record is being held
                Circle().stroke(Color(hex: 0x060707).opacity(0.6), lineWidth: 2.2).padding(rim)
                let ring = Circle().trim(from: 0, to: arc).rotation(.degrees(-90))
                ring.stroke(Skin.light, style: StrokeStyle(lineWidth: waits ? 5 : 3, lineCap: .round)).padding(rim)
                    .blur(radius: waits ? 3 : 1.5).opacity(waits ? 0.6 : touching ? 0.4 : 0.15)
                ring.stroke(Skin.light.opacity(touching || waits ? 1 : 0.6), style: StrokeStyle(lineWidth: waits ? 2.5 : 1.7, lineCap: .round)).padding(rim)

                // Vinyl
                Circle().fill(Color(hex: 0x0a0b0c)).padding(inset - u)

                // The part that turns
                TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : nil, paused: !model.isRunning)) { time in
                    let turns = model.turns(id)
                    // One record or the other, never one showing through the other
                    ZStack {
                        if let warmUp {
                            WarmUpFace(diameter: d - inset * 2, turns: warmUp.turns(at: time.date)).transition(.identity)
                        } else {
                            RecordFace(id: id, artwork: artwork, diameter: d - inset * 2,
                                       caption: id == .a ? "Live" : (model.mixMode ? "Mix" : "Sample"))
                                .rotationEffect(.degrees((turns - turns.rounded(.down)) * 360))
                                .transition(.identity)
                        }
                    }
                    .animation(nil, value: warmUp == nil)
                }
                .padding(inset)

                // Fine grooves, the light on the flat top and its lip, all fixed while the record turns
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    var r = size.width * 0.20
                    while r < size.width / 2 {
                        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                                   with: .color(.white.opacity(0.05)), lineWidth: 0.5)
                        r += 2.5
                    }
                }
                .padding(inset)
                .allowsHitTesting(false)
                Circle()
                    .fill(Self.light([(.white.opacity(0.1), 0), (.clear, 0.45), (.black.opacity(0.16), 1)]))
                    .overlay(Circle().stroke(Self.light([(.white.opacity(0.75), 0), (.white.opacity(0.12), 0.45), (.white.opacity(0.05), 1)]), lineWidth: 1))
                    .padding(inset)
                    .allowsHitTesting(false)

                // Spindle
                Circle().fill(Color(hex: 0xe6e9ea)).frame(width: 5, height: 5)
                    .opacity(warmUp == nil ? 1 : 0)
                    .animation(nil, value: warmUp == nil)

                // Under the light that ends the wait, which leaves it behind like the cover
                if waiting == nil && warmUp == nil && model.isRunning && (showsEffects || model.hasEffect(id)) {
                    EffectsRecord(effects: effects, artwork: artwork, scene: { model.effectScene(id) }).padding(inset + 0.4 * u)
                }
                if waits { WaitingRecord(sand: sand, mosaic: mosaic.image(of: artwork), building: waiting, ended: ended).padding(inset + 0.4 * u) }

                Tonearm(parked: waiting != nil || warmUp?.armUp == true, move: armMove).allowsHitTesting(false)

                if !isSnapshot {
                    ScratchPad(model: model, deck: id).clipShape(Circle())
                }
            }
            .frame(width: d, height: d)
            .anchorPreference(key: HintFrames.self, value: .bounds) { id == .a ? [.record: $0, .countdown: $0] : [:] }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .opacity(model.isRunning ? 1 : 0.6)
        .onChange(of: model.hasEffect(id), initial: true) { _, now in
            if now { showsEffects = true }
        }
        .task(id: model.hasEffect(id)) {
            guard !model.hasEffect(id), showsEffects else { return }
            // Long enough for the light to go out, and for the echo to die away
            let tail = model.echoMix > 0 ? CoverEffects.tail(time: model.effectScene(id).echoTime, feedback: model.echoFeedback) : 0
            try? await Task.sleep(for: .seconds(tail + 1.3))
            if !Task.isCancelled { showsEffects = false }
        }
        .onChange(of: waiting != nil, initial: true) { was, now in
            if now {
                hourglass = true
                ended = nil
            } else if was && hourglass {
                let start = Date()
                ended = start
                DispatchQueue.main.asyncAfter(deadline: .now() + WaitingRecord.sweepSeconds) {
                    guard ended == start else { return }
                    hourglass = false
                    ended = nil
                }
            }
        }
    }
}

/// Everything on the record that turns with it
struct RecordFace: View {
    let id: DeckID
    let artwork: NSImage?
    let diameter: CGFloat
    var caption = ""

    var body: some View {
        ZStack {
            if let artwork {
                // The cover fills the record: the song on this deck, or the song Deck B's clip was grabbed from
                Image(nsImage: artwork).resizable().interpolation(.high).scaledToFill()
                    .frame(width: diameter, height: diameter)
                    .overlay(Color.black.opacity(0.1))
                    .clipShape(Circle())
                // The hole in the middle
                Circle().fill(Color(white: 0.055)).frame(width: diameter * 0.11, height: diameter * 0.11)
            } else {
                // One engraved line across the record, so its rotation reads
                Capsule().fill(Color.white.opacity(0.13)).frame(width: 1, height: diameter * 0.92)
                // A small matte label
                Circle().fill(Color(white: 0.115)).frame(width: diameter * 0.36, height: diameter * 0.36)
                Circle().strokeBorder(Color.white.opacity(0.07), lineWidth: 1).frame(width: diameter * 0.36, height: diameter * 0.36)
                Text(id == .a ? "A" : "B")
                    .font(Skin.caption(11))
                    .foregroundStyle(Skin.offWhite.opacity(0.8))
                    .offset(y: -diameter * 0.10)
                Text(caption)
                    .font(Skin.caption(6))
                    .foregroundStyle(Skin.label)
                    .offset(y: diameter * 0.10)
                Circle().fill(Skin.offWhite.opacity(0.8)).frame(width: 3.5, height: 3.5).offset(x: diameter * 0.12)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

/// A slim tonearm resting on the record, or parked beside it until the record starts
struct Tonearm: View {
    var parked = false
    var move = Animation.easeInOut(duration: 0.5)

    @Environment(\.metal) private var metal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let u = geo.size.width / 176
            let pivot = CGPoint(x: 163.7 * u, y: 14.1 * u)
            let head = CGPoint(x: 132 * u, y: 70.4 * u)
            ZStack {
                ZStack {
                    Path { p in
                        p.move(to: pivot)
                        p.addLine(to: head)
                    }
                    .stroke(Color(hex: 0xc9cdce), style: StrokeStyle(lineWidth: 2.2 * u, lineCap: .round))
                    .shadow(color: .black.opacity(0.5), radius: 0.8, x: 1, y: 2.4)
                    // Headshell
                    RoundedRectangle(cornerRadius: 1.2)
                        .fill(LinearGradient(colors: Skin.cap, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 8.6 * u, height: 15 * u)
                        .rotationEffect(.degrees(30))
                        .shadow(color: .black.opacity(0.4), radius: 0.8, x: 0.8, y: 1.4)
                        .position(head)
                }
                .rotationEffect(.degrees(parked ? -38 : 0), anchor: UnitPoint(x: 163.7 / 176, y: 14.1 / 176))
                .animation(reduceMotion ? nil : move, value: parked)
                // Pivot
                Circle().fill(LinearGradient(colors: metal.knob, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 17.2 * u, height: 17.2 * u)
                    .shadow(color: .black.opacity(0.47), radius: 0.6, y: 1.5)
                    .position(pivot)
                Circle().fill(Color(hex: 0x4a4e50)).frame(width: 4 * u, height: 4 * u).position(pivot)
            }
        }
    }
}

/// Turns two-finger trackpad swipes and mouse drags over a platter into scratch gestures for that deck
struct ScratchPad: NSViewRepresentable {
    let model: DeckModel
    let deck: DeckID

    func makeNSView(context: Context) -> ScratchNSView {
        let v = ScratchNSView()
        v.model = model
        v.deck = deck
        return v
    }

    func updateNSView(_ nsView: ScratchNSView, context: Context) {
        nsView.model = model
        nsView.deck = deck
    }
}

final class ScratchNSView: NSView {
    weak var model: DeckModel?
    var deck: DeckID = .a
    private var tracking: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        model?.hoverDeck = deck
    }

    /// Touching a platter takes the keyboard, so the shortcuts work without a click
    private func takeKeyboard() {
        if let window, !window.isKeyWindow { window.makeKey() }
    }

    // Trackpad: fingers down (mayBegin) = hold the record; swipe = scratch; lift = release
    override func scrollWheel(with event: NSEvent) {
        guard let model else { return }
        if !event.momentumPhase.isEmpty { return }       // Ignore momentum scrolling
        model.hoverDeck = deck
        let phase = event.phase
        if phase.isEmpty {
            // Plain mouse wheel: no notion of touch, so treat it as a nudge
            model.scratch(deck, points: Double(event.scrollingDeltaY) * 4)
            return
        }
        if phase.contains(.mayBegin) || phase.contains(.began) {
            takeKeyboard()
            model.setTouch(deck, true)
        }
        if phase.contains(.changed) || phase.contains(.began) {
            var dx = Double(event.scrollingDeltaX)
            var dy = Double(event.scrollingDeltaY)
            if !event.hasPreciseScrollingDeltas { dx *= 8; dy *= 8 }
            // Normalize to the direction the fingers actually moved, regardless of the natural-scrolling setting
            if !event.isDirectionInvertedFromDevice { dx = -dx; dy = -dy }
            // Fingers right or up = record turns forward
            model.scratch(deck, points: dx - dy)
        }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            model.setTouch(deck, false)
        }
    }

    // Mouse: press = hold the record, drag sideways = scratch
    override func mouseDown(with event: NSEvent) {
        takeKeyboard()
        model?.hoverDeck = deck
        model?.setTouch(deck, true)
    }

    override func mouseDragged(with event: NSEvent) {
        model?.scratch(deck, points: Double(event.deltaX) - Double(event.deltaY))
    }

    override func mouseUp(with event: NSEvent) {
        model?.setTouch(deck, false)
    }
}
