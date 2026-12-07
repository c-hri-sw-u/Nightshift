import AppKit
import SwiftUI

/// 接收触控板双指滑动 / 鼠标拖拽 / 键盘，转成搓碟手势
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

    // 触控板：手指放上去（mayBegin）= 按住唱片；滑动 = 搓；抬起 = 松手
    override func scrollWheel(with event: NSEvent) {
        guard let model else { return }
        if !event.momentumPhase.isEmpty { return }       // 忽略惯性滚动
        let phase = event.phase
        if phase.isEmpty {
            // 普通鼠标滚轮：没有触摸概念，当作轻推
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
            // 统一成「手指实际移动方向」，不受系统自然滚动设置影响
            if !event.isDirectionInvertedFromDevice { dx = -dx; dy = -dy }
            // 手指往右或往上 = 唱片往前转
            model.scratch(points: dx - dy)
        }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            model.setTouch(false)
        }
    }

    // 鼠标：按下 = 按住唱片，左右拖 = 搓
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

    // 键盘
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
