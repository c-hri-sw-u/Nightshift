import AppKit
import SwiftUI

/// A turntable platter: metal rim, vinyl with grooves, a rotating label, a fixed specular highlight and a tonearm.
struct PlatterView: View {
    @EnvironmentObject var model: DeckModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSnapshot) private var isSnapshot
    let id: DeckID

    var body: some View {
        let tint = Skin.tint(id)
        let touching = model.isTouching(id)
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            ZStack {
                // Rim with strobe dots
                Circle()
                    .fill(AngularGradient(colors: [Color(white: 0.55), Color(white: 0.22), Color(white: 0.5),
                                                   Color(white: 0.2), Color(white: 0.55)], center: .center))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
                    .shadow(color: .black.opacity(0.7), radius: 4, y: 3)
                Circle()
                    .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [1.5, 3]))
                    .padding(3.5)
                // Slipmat edge
                Circle().fill(Color(white: 0.07)).padding(7)

                // Vinyl
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.13), Color(white: 0.03)],
                                         center: .center, startRadius: d * 0.1, endRadius: d * 0.5))
                    .padding(9)
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    let outer = size.width / 2 - 11
                    let inner = size.width * 0.21
                    var r = inner
                    var k = 0
                    while r < outer {
                        let gap = k % 9 == 8   // The silent band between tracks
                        let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                        ctx.stroke(Path(ellipseIn: rect),
                                   with: .color(.white.opacity(gap ? 0.10 : 0.045)), lineWidth: gap ? 1 : 0.5)
                        r += 2
                        k += 1
                    }
                }

                // The part that turns: label and a marker line across the grooves
                TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : nil, paused: !model.isRunning)) { _ in
                    let turns = model.rotationFrames(id) / (model.sampleRate * 1.8)   // 33⅓ rpm: one turn = 1.8 s
                    ZStack {
                        Capsule().fill(Color.white.opacity(0.55))
                            .frame(width: 1.5, height: d * 0.24)
                            .offset(y: -d * 0.30)
                        RecordLabel(id: id, artwork: id == .a ? model.artwork : model.sampleArtwork)
                            .frame(width: d * 0.38, height: d * 0.38)
                    }
                    .rotationEffect(.degrees((turns - turns.rounded(.down)) * 360))
                }

                // Specular highlight: stays put while the record turns
                Circle()
                    .fill(AngularGradient(stops: [
                        .init(color: .clear, location: 0.00),
                        .init(color: .white.opacity(0.16), location: 0.07),
                        .init(color: .clear, location: 0.15),
                        .init(color: .clear, location: 0.50),
                        .init(color: .white.opacity(0.11), location: 0.57),
                        .init(color: .clear, location: 0.65),
                        .init(color: .clear, location: 1.00),
                    ], center: .center, angle: .degrees(-70)))
                    .padding(9)
                    .mask(Circle().strokeBorder(lineWidth: d * 0.29).padding(9))
                    .blendMode(.screen)

                // Spindle
                Circle().fill(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.5)],
                                             startPoint: .top, endPoint: .bottom))
                    .frame(width: 6, height: 6)

                // Touch glow
                Circle().strokeBorder(tint.opacity(touching ? 0.9 : 0), lineWidth: 2)
                    .shadow(color: tint.opacity(touching ? 0.9 : 0), radius: 6)
                    .padding(8)

                Tonearm().allowsHitTesting(false)

                if !isSnapshot {
                    ScratchPad(model: model, deck: id).clipShape(Circle())
                }
            }
            .frame(width: d, height: d)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .opacity(model.isRunning ? 1 : 0.55)
    }
}

/// The paper label in the middle of the record: album artwork when there is some, otherwise plain color
struct RecordLabel: View {
    let id: DeckID
    let artwork: NSImage?

    var body: some View {
        let tint = Skin.tint(id)
        ZStack {
            if let artwork {
                Image(nsImage: artwork).resizable().interpolation(.high).scaledToFill()
                    // Deck B's sample wears the cover it was grabbed from, washed in the deck's color
                    .saturation(id == .a ? 1 : 0)
                    .colorMultiply(id == .a ? .white : tint)
                // The paper around the spindle hole
                Circle().fill(Color(white: 0.92)).frame(width: 11, height: 11)
                Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 0.5).frame(width: 11, height: 11)
            } else {
                Circle().fill(RadialGradient(colors: [tint, tint.opacity(0.62)],
                                             center: .center, startRadius: 2, endRadius: 30))
                Circle().strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5).padding(4)
                Text(id == .a ? "A" : "B")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.black.opacity(0.7))
                    .offset(y: -12)
                Text(id == .a ? "LIVE" : "SAMPLE")
                    .font(.system(size: 5.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.black.opacity(0.6))
                    .offset(y: 13)
            }
            Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 1)
        }
        .clipShape(Circle())
    }
}

/// A small static tonearm resting on the record
struct Tonearm: View {
    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width
            let pivot = CGPoint(x: s * 0.93, y: s * 0.08)
            let head = CGPoint(x: s * 0.74, y: s * 0.41)
            ZStack {
                Path { p in
                    p.move(to: pivot)
                    p.addLine(to: head)
                }
                .stroke(LinearGradient(colors: [Color(white: 0.9), Color(white: 0.5)], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .shadow(color: .black.opacity(0.8), radius: 2, x: -1, y: 2)
                // Counterweight and pivot
                Circle().fill(LinearGradient(colors: [Color(white: 0.75), Color(white: 0.3)], startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
                    .frame(width: s * 0.11, height: s * 0.11)
                    .position(pivot)
                // Headshell
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(white: 0.16))
                    .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
                    .frame(width: s * 0.055, height: s * 0.10)
                    .rotationEffect(.degrees(30))
                    .position(head)
                    .shadow(color: .black.opacity(0.8), radius: 1.5, y: 1)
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
