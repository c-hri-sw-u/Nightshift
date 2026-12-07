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
                Text("正在接管：\(model.activeName)").font(.headline)
            } else {
                Text("还没接管任何 App").font(.headline)
                Spacer()
                Menu("选择音源") {
                    ForEach(model.sources) { src in
                        Button(src.isPlaying ? "🔊 \(src.name)" : src.name) { model.start(src) }
                    }
                    Divider()
                    Button("刷新") { model.refreshSources() }
                }
                .frame(width: 120)
            }
            Spacer()
            if model.isRunning {
                Button("停止") { model.stop() }
            }
        }
    }

    private var statusRow: some View {
        HStack {
            Label(model.following ? "LIVE" : String(format: "落后 %.2fs", model.lag),
                  systemImage: model.following ? "dot.radiowaves.left.and.right" : "clock.arrow.circlepath")
                .foregroundStyle(model.following ? .green : .orange)
            Spacer()
            Text(String(format: "缓存 %.0fs", model.buffered)).foregroundStyle(.secondary)
            ProgressView(value: Double(min(model.peak, 1)))
                .frame(width: 60)
        }
        .font(.callout.monospacedDigit())
    }

    private var transport: some View {
        HStack {
            Button { model.backToLive() } label: { Label("回到直播 (L)", systemImage: "forward.end") }
            Button { model.toggleMotor() } label: {
                Label(model.motorOn ? "刹车 (M)" : "启动 (M)", systemImage: model.motorOn ? "stop.circle" : "play.circle")
            }
            Button("打 Cue (C)") { model.setCue() }
            Button("回 Cue (V)") { model.jumpToCue() }.disabled(!model.hasCue)
        }
        .disabled(!model.isRunning)
    }

    private var mixer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Live").frame(width: 44, alignment: .leading)
                Slider(value: $model.crossfader, in: 0...1)
                Text("Deck").frame(width: 44, alignment: .trailing)
            }
            Toggle("搓碟推子曲线（硬切）", isOn: $model.scratchCurve)
            HStack {
                Text("LPF").frame(width: 44, alignment: .leading)
                Slider(value: $model.filter, in: -1...1)
                Text("HPF").frame(width: 44, alignment: .trailing)
            }
            .onTapGesture(count: 2) { model.filter = 0 }
            HStack {
                Text("Echo").frame(width: 44, alignment: .leading)
                Slider(value: $model.echoMix, in: 0...1)
                Text(String(format: "%.0f%%", model.echoMix * 100)).frame(width: 44, alignment: .trailing)
            }
            HStack {
                Text("反馈").frame(width: 44, alignment: .leading)
                Slider(value: $model.echoFeedback, in: 0...0.9)
                Text("时间").frame(width: 32)
                Slider(value: $model.echoTimeMs, in: 60...1000)
                Text("\(Int(model.echoTimeMs))ms").frame(width: 56, alignment: .trailing)
            }
            HStack {
                Text("灵敏度").frame(width: 44, alignment: .leading)
                Slider(value: $model.sensitivity, in: 0.5...10)
                Toggle("反向", isOn: $model.reverseDirection).frame(width: 64)
            }
        }
        .font(.callout)
    }

    private var keyHelp: some View {
        Text("把光标放在唱片上：双指按住 = 停住唱片，双指左右/上下滑 = 搓，抬起 = 松手。\n按住空格 = 切掉 Deck（transformer）· L 回到直播 · M 刹车/启动 · C 打 Cue · V 回 Cue")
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
