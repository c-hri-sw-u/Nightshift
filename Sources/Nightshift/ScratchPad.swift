import AppKit
import SwiftUI

/// Turns two-finger trackpad swipes, mouse drags and key presses into scratch gestures
struct ScratchPad: NSViewRepresentable {
    let model: DeckModel

    func makeNSView(context: Context) -> ScratchNSView {
        let v = ScratchNSView()
        v.model = model
        return v
    }

    func updateNSView(_ nsView: ScratchNSView, context: Context) {
        nsView.model = model
    }
}

final class ScratchNSView: NSView {
    weak var model: DeckModel?
    private var mouseDown = false

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    // Trackpad: fingers down (mayBegin) = hold the record; swipe = scratch; lift = release
    override func scrollWheel(with event: NSEvent) {
        guard let model else { return }
        if !event.momentumPhase.isEmpty { return }       // Ignore momentum scrolling
        let phase = event.phase
        if phase.isEmpty {
            // Plain mouse wheel: no notion of touch, so treat it as a nudge
            model.scratch(points: Double(event.scrollingDeltaY) * 4)
            return
        }
        if phase.contains(.mayBegin) || phase.contains(.began) {
            model.setTouch(true)
        }
        if phase.contains(.changed) || phase.contains(.began) {
            var dx = Double(event.scrollingDeltaX)
            var dy = Double(event.scrollingDeltaY)
            if !event.hasPreciseScrollingDeltas { dx *= 8; dy *= 8 }
            // Normalize to the direction the fingers actually moved, regardless of the natural-scrolling setting
            if !event.isDirectionInvertedFromDevice { dx = -dx; dy = -dy }
            // Fingers right or up = record turns forward
            model.scratch(points: dx - dy)
        }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            model.setTouch(false)
        }
    }

    // Mouse: press = hold the record, drag sideways = scratch
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        mouseDown = true
        model?.setTouch(true)
    }

    override func mouseDragged(with event: NSEvent) {
        model?.scratch(points: Double(event.deltaX) - Double(event.deltaY))
    }

    override func mouseUp(with event: NSEvent) {
        mouseDown = false
        model?.setTouch(false)
    }

    // Keyboard
    override func keyDown(with event: NSEvent) {
        guard let model else { return super.keyDown(with: event) }
        if event.isARepeat { return }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case " ": model.cut(true)
        case "l", "\r": model.backToLive()
        case "m": model.toggleMotor()
        case "c": model.setCue()
        case "v": model.jumpToCue()
        default: super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " { model?.cut(false); return }
        super.keyUp(with: event)
    }
}
