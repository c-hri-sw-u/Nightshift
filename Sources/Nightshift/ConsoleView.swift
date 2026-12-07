import AppKit
import SwiftUI

enum Layout {
    static let deckWidth: CGFloat = 274
    static let mixerWidth: CGFloat = 190
    static let bodyHeight: CGFloat = 220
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
        }
        .padding(.horizontal, Layout.margin)
        .padding(.bottom, Layout.margin)
        .frame(width: Layout.width, height: Layout.height(header: notch.height))
        .onAppear { model.refreshSources() }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                SourceMenu()
                Text(model.status)
                    .font(.system(size: 9)).foregroundStyle(Color(white: 0.5))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if notch.width > 0 {
                Color.clear.frame(width: notch.width + 16)
            } else {
                Text("NIGHTSHIFT")
                    .font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(3)
                    .foregroundStyle(Color(white: 0.45))
                    .padding(.horizontal, 16)
            }

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if model.isRunning {
                    Readout(text: String(format: "BUF %.0fs", model.buffered), color: Skin.label)
                    Button("Stop") { model.stop() }
                        .buttonStyle(.plain)
                        .font(Skin.caption(9)).foregroundStyle(Skin.red)
                        .help("Stop capturing and give the app its own sound back")
                }
                Button { model.pinned.toggle() } label: {
                    Image(systemName: model.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(model.pinned ? Skin.amber : Color(white: 0.55))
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
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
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
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 6) {
                PlatterView(id: id)
                    .frame(width: 176, height: 176)
                readout(st)
            }
            VStack(spacing: 5) {
                HStack {
                    Text(id == .a ? "DECK A" : "DECK B")
                        .font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(1)
                        .foregroundStyle(tint)
                    Spacer(minLength: 0)
                    LEDMeter(peak: st.peak, segments: 5).frame(height: 14)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                    ForEach(0..<Deck.cueCount, id: \.self) { i in
                        CuePad(number: id == .a ? i + 1 : i + 5, lit: st.cues[i], color: Skin.cueColors[i]) { clear in
                            model.cue(id, i, clear: clear)
                        }
                        .frame(height: 24)
                    }
                }
                DeckButton(title: st.motorRunning ? "STOP" : "START", led: Skin.green, active: st.motorRunning) {
                    model.toggleMotor(id)
                }
                .help("Start or brake the turntable motor (M)")
                DeckButton(title: "BACKSPIN", led: Skin.amber, active: st.spinning) { model.backspin(id) }
                    .help("Spin the record back fast and let it die out (B)")
                if id == .a {
                    DeckButton(title: "LIVE", led: Skin.green, active: st.following) { model.backToLive() }
                        .help("Jump back to what the app is playing right now (L)")
                } else {
                    DeckButton(title: "GRAB", led: Skin.cyan, active: false) { model.grab() }
                        .help("Copy the last few seconds heard on Deck A onto this deck (G)")
                    grabOptions
                }
                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .frame(width: Layout.deckWidth, height: Layout.bodyHeight)
        .background(MetalPlate())
        .overlay(alignment: .topLeading) { screws }
        .onHover { inside in if inside { model.hoverDeck = id } }
        .disabled(!model.isRunning)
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
                    Readout(text: String(format: "−%.2f s", st.lag), color: Skin.amber)
                }
            } else {
                Readout(text: st.hasContent ? String(format: "%.2f / %.2f s", st.position, st.length) : "EMPTY",
                        color: st.hasContent ? Skin.cyan : Skin.label)
            }
            Spacer(minLength: 0)
            Text(model.isTouching(id) ? "TOUCH" : "")
                .font(Skin.caption(7)).foregroundStyle(Skin.tint(id))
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
                    .background(RoundedRectangle(cornerRadius: 3).fill(on ? Skin.cyan : Color.black.opacity(0.45)))
                    .contentShape(Rectangle())
                    .onTapGesture { model.grabSeconds = s }
            }
            Image(systemName: "repeat")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(model.loopB ? Skin.cyan : Color(white: 0.35))
                .frame(width: 16, height: 13)
                .contentShape(Rectangle())
                .onTapGesture { model.loopB.toggle() }
                .help("Loop the sample, or stop at its end")
        }
        .help("How many seconds Grab copies")
    }

    private var screws: some View {
        GeometryReader { geo in
            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.5), Color(white: 0.15)], startPoint: .top, endPoint: .bottom))
                    .overlay(Rectangle().fill(Color.black.opacity(0.6)).frame(width: 3, height: 0.7).rotationEffect(.degrees(Double(i) * 40 + 20)))
                    .frame(width: 4, height: 4)
                    .position(x: i % 2 == 0 ? 6 : geo.size.width - 6, y: i < 2 ? 6 : geo.size.height - 6)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Center section, on a three-column grid: a channel (filter above gain fader) on each side of the level
/// meters, then echo, then the crossfader
struct MixerView: View {
    @EnvironmentObject var model: DeckModel

    private let inner = Layout.mixerWidth - 20
    private let center: CGFloat = 46
    private var side: CGFloat { (inner - center - Grid.column * 2) / 2 }
    private let channelHeight: CGFloat = 52

    var body: some View {
        VStack(spacing: Grid.row) {
            Text("MIXER")
                .font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(1)
                .foregroundStyle(Color(white: 0.7))

            HStack(alignment: .top, spacing: Grid.column) {
                HSlider(label: "FILTER", value: $model.filterA, range: -1...1, reset: 0, tint: Skin.amber, bipolar: true)
                    .frame(width: side)
                VStack(spacing: Grid.labelGap) {
                    Text("LP ◂ ▸ HP").font(Skin.caption(6)).foregroundStyle(Skin.label.opacity(0.7))
                        .frame(height: Grid.sliderHeight)
                    Text(" ").font(Skin.caption(Grid.labelSize))
                }
                .frame(width: center)
                HSlider(label: "FILTER", value: $model.filterB, range: -1...1, reset: 0, tint: Skin.cyan, bipolar: true)
                    .frame(width: side)
            }

            HStack(alignment: .top, spacing: Grid.column) {
                VFader(label: "GAIN", value: $model.gainA, range: 0...1.5, reset: 1, tint: Skin.amber)
                    .frame(width: side)
                VStack(spacing: Grid.labelGap) {
                    HStack(spacing: 5) {
                        LEDMeter(peak: model.a.peak, segments: 11)
                        LEDMeter(peak: model.masterPeak, segments: 11)
                        LEDMeter(peak: model.b.peak, segments: 11)
                    }
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Well(corner: 5))
                    Text("A  M  B").font(Skin.caption(Grid.labelSize)).foregroundStyle(Skin.label).fixedSize()
                }
                .frame(width: center)
                VFader(label: "GAIN", value: $model.gainB, range: 0...1.5, reset: 1, tint: Skin.cyan)
                    .frame(width: side)
            }
            .frame(height: channelHeight + Grid.labelGap + 9)

            HStack(alignment: .top, spacing: Grid.column) {
                HSlider(label: "ECHO", value: $model.echoMix, range: 0...1, reset: 0)
                HSlider(label: "TIME", value: $model.echoTimeMs, range: 60...1000, reset: 375)
                HSlider(label: "FDBK", value: $model.echoFeedback, range: 0...0.9, reset: 0.45)
            }

            HStack(spacing: Grid.column) {
                Text("A").font(Skin.caption(9)).foregroundStyle(Skin.amber).frame(width: 8)
                Crossfader(value: $model.crossfader)
                Text("B").font(Skin.caption(9)).foregroundStyle(Skin.cyan).frame(width: 8)
            }

            MiniSwitch(left: "SMOOTH", right: "CUT", isRight: $model.scratchCurve)
                .help("Crossfader curve: smooth blend, or a hard cut for scratching")

            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(width: Layout.mixerWidth, height: Layout.bodyHeight)
        .background(MetalPlate())
    }
}
