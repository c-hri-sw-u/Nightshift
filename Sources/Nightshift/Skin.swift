import AppKit
import SwiftUI

/// Colors and small hardware-style controls shared by the console. Everything is drawn in SwiftUI; there are no image assets.
enum Skin {
    static let amber = Color(red: 1.0, green: 0.62, blue: 0.16)
    static let cyan = Color(red: 0.25, green: 0.86, blue: 0.96)
    static let green = Color(red: 0.35, green: 0.95, blue: 0.45)
    static let red = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let label = Color(white: 0.62)
    static let cueColors: [Color] = [red, amber, green, cyan]

    static func tint(_ id: DeckID) -> Color { id == .a ? amber : cyan }

    static func caption(_ size: CGFloat = 8) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }
}

private struct SnapshotKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True while rendering an offscreen snapshot, where AppKit-backed views can't be drawn
    var isSnapshot: Bool {
        get { self[SnapshotKey.self] }
        set { self[SnapshotKey.self] = newValue }
    }
}

/// A brushed, anodized metal plate with a beveled edge
struct MetalPlate: View {
    var corner: CGFloat = 12

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(white: 0.23), Color(white: 0.13)],
                                      startPoint: .top, endPoint: .bottom))
            // Brushed grain: fine horizontal lines
            Canvas { ctx, size in
                var y: CGFloat = 0.5
                var seed: UInt32 = 7
                while y < size.height {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let a = Double(seed >> 24) / 255 * 0.05
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(.white.opacity(a)), lineWidth: 0.5)
                    y += 1
                }
            }
            .clipShape(shape)
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.04),
                                                       Color.black.opacity(0.5)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
    }
}

/// A recessed well, for displays and fader tracks
struct Well: View {
    var corner: CGFloat = 4

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        shape.fill(Color.black.opacity(0.75))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.black, Color.white.opacity(0.16)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// Rotary knob: drag up/right to turn clockwise, double-click to reset
struct Knob: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var reset: Double
    var size: CGFloat = 26
    var tint: Color = .white
    var bipolar = false

    @State private var dragStart: Double?

    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                // Value arc
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(Color.black.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle()
                    .trim(from: bipolar ? min(fraction, 0.5) * 0.75 : 0, to: (bipolar ? max(fraction, 0.5) : fraction) * 0.75)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .shadow(color: tint.opacity(0.7), radius: 2)
                // Cap
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.42), Color(white: 0.12)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.8), lineWidth: 1))
                    .overlay(Circle().inset(by: 2.5).fill(
                        LinearGradient(colors: [Color(white: 0.30), Color(white: 0.17)],
                                       startPoint: .top, endPoint: .bottom)))
                    .padding(4)
                    .shadow(color: .black.opacity(0.7), radius: 2, y: 2)
                // Indicator
                Capsule().fill(Color.white.opacity(0.95))
                    .frame(width: 2, height: size * 0.26)
                    .offset(y: -size * 0.22)
                    .rotationEffect(.degrees(-135 + 270 * fraction))
            }
            .frame(width: size + 8, height: size + 8)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { g in
                        if dragStart == nil { dragStart = value }
                        let span = range.upperBound - range.lowerBound
                        let delta = Double(g.translation.width - g.translation.height) / 110 * span
                        value = min(range.upperBound, max(range.lowerBound, (dragStart ?? value) + delta))
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = reset })
            Text(label).font(Skin.caption(7)).foregroundStyle(Skin.label).fixedSize()
        }
        .help("\(label): drag to turn, double-click to reset")
    }
}

/// A rubber hot-cue pad that glows when its cue is set
struct CuePad: View {
    let number: Int
    let lit: Bool
    let color: Color
    /// `clear` is true when Shift or Option is held
    let action: (_ clear: Bool) -> Void

    var body: some View {
        Button {
            let m = NSEvent.modifierFlags
            action(m.contains(.shift) || m.contains(.option))
        } label: {
            let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
            ZStack {
                shape.fill(lit
                    ? LinearGradient(colors: [color.opacity(0.95), color.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    : LinearGradient(colors: [Color(white: 0.20), Color(white: 0.11)], startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(lit ? 0.6 : 0.18), Color.black.opacity(0.6)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
                Text("\(number)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(lit ? Color.black.opacity(0.75) : color.opacity(0.55))
            }
            .shadow(color: lit ? color.opacity(0.75) : .black.opacity(0.5), radius: lit ? 5 : 1, y: lit ? 0 : 1)
        }
        .buttonStyle(.plain)
        .help("Hot cue \(number): click to set or jump, Shift-click to clear")
    }
}

/// A small transport button with an LED
struct DeckButton: View {
    let title: String
    var led: Color = Skin.green
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
            HStack(spacing: 4) {
                Circle()
                    .fill(active ? led : Color(white: 0.08))
                    .frame(width: 5, height: 5)
                    .shadow(color: active ? led : .clear, radius: 3)
                Text(title).font(Skin.caption(8)).foregroundStyle(Color(white: active ? 0.95 : 0.72))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: 19)
            .background(shape.fill(LinearGradient(colors: [Color(white: 0.27), Color(white: 0.15)],
                                                  startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.25), Color.black.opacity(0.6)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 1, y: 1)
        }
        .buttonStyle(.plain)
    }
}

/// Vertical LED level meter
struct LEDMeter: View {
    let peak: Float
    var segments = 9

    var body: some View {
        let db = peak > 0.000_01 ? 20 * log10(Double(peak)) : -90
        let level = max(0, min(1, (db + 36) / 36))
        VStack(spacing: 1.5) {
            ForEach((0..<segments).reversed(), id: \.self) { i in
                let on = level * Double(segments) > Double(i) + 0.01
                let color = i >= segments - 1 ? Skin.red : (i >= segments - 3 ? Skin.amber : Skin.green)
                RoundedRectangle(cornerRadius: 1)
                    .fill(on ? color : color.opacity(0.13))
                    .shadow(color: on ? color.opacity(0.8) : .clear, radius: 1.5)
            }
        }
        .frame(width: 7)
    }
}

/// Horizontal crossfader with a metal cap. 0 = Deck A, 1 = Deck B. Double-click to center.
struct Crossfader: View {
    @Binding var value: Double

    var body: some View {
        GeometryReader { geo in
            let capW: CGFloat = 20
            let travel = geo.size.width - capW
            ZStack(alignment: .leading) {
                // Scale marks
                HStack(spacing: 0) {
                    ForEach(0..<11, id: \.self) { i in
                        Rectangle().fill(Color.white.opacity(i == 5 ? 0.5 : 0.2))
                            .frame(width: 1, height: i % 5 == 0 ? 7 : 4)
                        if i < 10 { Spacer(minLength: 0) }
                    }
                }
                .padding(.horizontal, capW / 2)
                .frame(maxHeight: .infinity, alignment: .top)
                // Slot
                Well(corner: 2).frame(height: 5).padding(.horizontal, 4).offset(y: 3)
                // Cap
                let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
                shape.fill(LinearGradient(colors: [Color(white: 0.78), Color(white: 0.36)],
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(shape.strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
                    .overlay(Rectangle().fill(Color.black.opacity(0.75)).frame(width: 2))
                    .frame(width: capW, height: 22)
                    .shadow(color: .black.opacity(0.7), radius: 2, y: 2)
                    .offset(x: travel * value, y: 3)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        value = min(1, max(0, Double((g.location.x - capW / 2) / travel)))
                    }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = 0.5 })
        }
        .frame(height: 30)
        .help("Crossfader: A on the left, B on the right. Double-click to center.")
    }
}

/// A tiny two-position switch
struct MiniSwitch: View {
    let left: String
    let right: String
    @Binding var isRight: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(left).foregroundStyle(isRight ? Skin.label.opacity(0.6) : Color.white)
            ZStack(alignment: isRight ? .trailing : .leading) {
                Well(corner: 5).frame(width: 20, height: 10)
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.8), Color(white: 0.4)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 8, height: 8)
                    .padding(1)
            }
            Text(right).foregroundStyle(isRight ? Color.white : Skin.label.opacity(0.6))
        }
        .font(Skin.caption(7))
        .contentShape(Rectangle())
        .onTapGesture { isRight.toggle() }
    }
}

/// LCD-style readout
struct Readout: View {
    let text: String
    var color: Color = Skin.green

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.7), radius: 2)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(Well(corner: 3))
    }
}
