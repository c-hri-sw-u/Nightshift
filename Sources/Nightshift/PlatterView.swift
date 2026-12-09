import AppKit
import SwiftUI

/// A turntable: a record in a recessed well, a thin arc around it for position, and a slim tonearm.
/// With album artwork the cover fills the whole record; without, it is plain matte vinyl with one engraved line.
struct PlatterView: View {
    @EnvironmentObject var model: DeckModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    let id: DeckID

    /// How much of the arc is drawn. Deck A: full at live, shrinking as the record falls behind in the buffer.
    /// Deck B: position inside the sample.
    private var arc: Double {
        let st = model.status(id)
        guard model.isRunning else { return 0 }
        // MIX: how far through its song the deck is, when the song's start and end are both known;
        // otherwise how far behind live it is
        if model.mixMode {
            // Waiting for the delay to build: the arc fills up as it does, and Deck A starts when it is full
            if id == .a, let wait = model.mix.building, !st.motorRunning {
                return min(1, max(0, 1 - wait / DeckModel.mixLagSeconds))
            }
            if let p = model.mix.progress[id.rawValue] { return min(1, max(0, p)) }
            return st.following ? 1 : max(0, 1 - st.lag / max(model.heldSeconds, 1))
        }
        if id == .a { return st.following ? 1 : max(0, 1 - st.lag / max(model.heldSeconds, 1)) }
        return st.length > 0 ? min(1, st.position / st.length) : 0
    }

    var body: some View {
        let tint = Skin.tint(id)
        let touching = model.isTouching(id)
        let artwork = model.mixMode ? model.mixArtwork[id.rawValue] : (id == .a ? model.artwork : model.sampleArtwork)
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let inset: CGFloat = 8
            ZStack {
                // The well the record sits in
                Circle().fill(Skin.recess)
                    .overlay(Circle().strokeBorder(LinearGradient(colors: [Color.black.opacity(0.9), Color.white.opacity(0.08)],
                                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1))

                // Position arc; it takes the deck's color while the record is being held
                Circle().stroke(Color.white.opacity(0.07), lineWidth: 1.5).padding(3.5)
                Circle().trim(from: 0, to: arc)
                    .stroke(touching ? tint : Skin.offWhite.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(3.5)

                // Vinyl
                Circle().fill(Color(white: 0.055)).padding(inset)

                // The part that turns
                TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : nil, paused: !model.isRunning)) { _ in
                    let turns = model.rotationFrames(id) / (model.sampleRate * 1.8)   // 33⅓ rpm: one turn = 1.8 s
                    RecordFace(id: id, artwork: artwork, diameter: d - inset * 2,
                               caption: id == .a ? "LIVE" : (model.mixMode ? "MIX" : "SAMPLE"))
                        .rotationEffect(.degrees((turns - turns.rounded(.down)) * 360))
                }
                .padding(inset)

                // Fine grooves and a soft top light, both fixed while the record turns
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    var r = size.width * 0.20
                    while r < size.width / 2 - 2 {
                        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                                   with: .color(.white.opacity(0.035)), lineWidth: 0.5)
                        r += 2.5
                    }
                }
                .padding(inset)
                .allowsHitTesting(false)
                Circle()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.09), .clear], startPoint: .top, endPoint: .center))
                    .padding(inset)
                    .allowsHitTesting(false)

                // Spindle
                Circle().fill(Skin.offWhite).frame(width: 5, height: 5)
                    .shadow(color: .black.opacity(0.6), radius: 1, y: 0.5)

                Tonearm().allowsHitTesting(false)

                if !isSnapshot {
                    ScratchPad(model: model, deck: id).clipShape(Circle())
                }
            }
            .frame(width: d, height: d)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .opacity(model.isRunning ? 1 : 0.6)
    }
}

/// Everything on the record that turns with it
struct RecordFace: View {
    let id: DeckID
    let artwork: NSImage?
    let diameter: CGFloat
    var caption = ""

    var body: some View {
        let tint = Skin.tint(id)
        ZStack {
            if let artwork {
                // The cover fills the record: the song on this deck, or the song Deck B's clip was grabbed from
                Image(nsImage: artwork).resizable().interpolation(.high).scaledToFill()
                    .frame(width: diameter, height: diameter)
                    .saturation(0.95)
                    .overlay(Color.black.opacity(0.12))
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
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Skin.offWhite.opacity(0.8))
                    .offset(y: -diameter * 0.10)
                Text(caption)
                    .font(Skin.caption(5.5)).tracking(0.8)
                    .foregroundStyle(Skin.label)
                    .offset(y: diameter * 0.10)
                Circle().fill(tint).frame(width: 3.5, height: 3.5).offset(x: diameter * 0.12)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

/// A slim tonearm resting on the record
struct Tonearm: View {
    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width
            let pivot = CGPoint(x: s * 0.93, y: s * 0.08)
            let head = CGPoint(x: s * 0.75, y: s * 0.40)
            ZStack {
                Path { p in
                    p.move(to: pivot)
                    p.addLine(to: head)
                }
                .stroke(Color(white: 0.62), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                .shadow(color: .black.opacity(0.6), radius: 1.5, x: -1, y: 1.5)
                // Pivot
                Circle().fill(Skin.key)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    .frame(width: s * 0.095, height: s * 0.095)
                    .position(pivot)
                    .shadow(color: .black.opacity(0.5), radius: 1.5, y: 1)
                Circle().fill(Color(white: 0.62)).frame(width: 3, height: 3).position(pivot)
                // Headshell
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Skin.key)
                    .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                    .frame(width: s * 0.045, height: s * 0.085)
                    .rotationEffect(.degrees(30))
                    .position(head)
                    .shadow(color: .black.opacity(0.6), radius: 1, y: 1)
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
