import SwiftUI

struct DeckView: View {
    @EnvironmentObject var model: DeckModel

    var body: some View {
        VStack(spacing: 14) {
            header
            ZStack {
                Platter()
                ScratchPad(model: model)
            }
            .frame(width: 320, height: 320)
            statusRow
            transport
            Divider()
            mixer
            Divider()
            keyHelp
        }
        .padding(18)
        .frame(width: 420)
        .onAppear { model.refreshSources() }
    }

    private var header: some View {
        HStack {
            if model.isRunning {
                Image(systemName: "record.circle.fill").foregroundStyle(.red)
                Text("Capturing: \(model.activeName)").font(.headline)
            } else {
                Text("No app captured yet").font(.headline)
                Spacer()
                Menu("Choose source") {
                    ForEach(model.sources) { src in
                        Button(src.isPlaying ? "🔊 \(src.name)" : src.name) { model.start(src) }
                    }
                    Divider()
                    Button("Refresh") { model.refreshSources() }
                }
                .frame(width: 120)
            }
            Spacer()
            if model.isRunning {
                Button("Stop") { model.stop() }
            }
        }
    }

    private var statusRow: some View {
        HStack {
            Label(model.following ? "LIVE" : String(format: "%.2fs behind", model.lag),
                  systemImage: model.following ? "dot.radiowaves.left.and.right" : "clock.arrow.circlepath")
                .foregroundStyle(model.following ? .green : .orange)
            Spacer()
            Text(String(format: "Buffer %.0fs", model.buffered)).foregroundStyle(.secondary)
            ProgressView(value: Double(min(model.peak, 1)))
                .frame(width: 60)
        }
        .font(.callout.monospacedDigit())
    }

    private var transport: some View {
        HStack {
            Button { model.backToLive() } label: { Label("Back to live (L)", systemImage: "forward.end") }
            Button { model.toggleMotor() } label: {
                Label(model.motorOn ? "Brake (M)" : "Start (M)", systemImage: model.motorOn ? "stop.circle" : "play.circle")
            }
            Button("Set cue (C)") { model.setCue() }
            Button("Jump to cue (V)") { model.jumpToCue() }.disabled(!model.hasCue)
        }
        .disabled(!model.isRunning)
    }

    private var mixer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Live").frame(width: 72, alignment: .leading)
                Slider(value: $model.crossfader, in: 0...1)
                Text("Deck").frame(width: 44, alignment: .trailing)
            }
            Toggle("Scratch crossfader curve (hard cut)", isOn: $model.scratchCurve)
            HStack {
                Text("LPF").frame(width: 72, alignment: .leading)
                Slider(value: $model.filter, in: -1...1)
                Text("HPF").frame(width: 44, alignment: .trailing)
            }
            .onTapGesture(count: 2) { model.filter = 0 }
            HStack {
                Text("Echo").frame(width: 72, alignment: .leading)
                Slider(value: $model.echoMix, in: 0...1)
                Text(String(format: "%.0f%%", model.echoMix * 100)).frame(width: 44, alignment: .trailing)
            }
            HStack {
                Text("Feedback").frame(width: 72, alignment: .leading)
                Slider(value: $model.echoFeedback, in: 0...0.9)
                Text("Time").frame(width: 36)
                Slider(value: $model.echoTimeMs, in: 60...1000)
                Text("\(Int(model.echoTimeMs))ms").frame(width: 56, alignment: .trailing)
            }
            HStack {
                Text("Sensitivity").frame(width: 72, alignment: .leading)
                Slider(value: $model.sensitivity, in: 0.5...10)
                Toggle("Reverse", isOn: $model.reverseDirection).frame(width: 84)
            }
        }
        .font(.callout)
    }

    private var keyHelp: some View {
        Text("Pointer over the record: rest two fingers = hold the record, swipe left/right or up/down = scratch, lift = release.\nHold Space = cut the Deck (transformer) · L back to live · M brake/start · C set cue · V jump to cue")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A spinning vinyl record
struct Platter: View {
    @EnvironmentObject var model: DeckModel

    var body: some View {
        TimelineView(.animation) { _ in
            // 33⅓ rpm: one revolution = 1.8 seconds
            let rotations = model.platterFrames / (model.sampleRate * 1.8)
            let degrees = (rotations - rotations.rounded(.down)) * 360
            ZStack {
                Circle().fill(
                    RadialGradient(colors: [Color(white: 0.18), Color(white: 0.05)],
                                   center: .center, startRadius: 10, endRadius: 160))
                ForEach(0..<14) { i in
                    Circle().stroke(Color.white.opacity(0.04), lineWidth: 1)
                        .padding(CGFloat(18 + i * 8))
                }
                Circle().fill(model.touching ? Color.orange : Color.red.opacity(0.85))
                    .frame(width: 110, height: 110)
                Rectangle().fill(Color.white.opacity(0.9))
                    .frame(width: 4, height: 52)
                    .offset(y: -26)
                Circle().fill(Color(white: 0.85)).frame(width: 10, height: 10)
            }
            .rotationEffect(.degrees(degrees))
        }
        .opacity(model.isRunning ? 1 : 0.5)
    }
}
