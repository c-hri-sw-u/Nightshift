import AppKit
import SwiftUI

@main
struct NightshiftApp: App {
    @StateObject private var model = DeckModel()

    var body: some Scene {
        MenuBarExtra("Nightshift", systemImage: "opticaldisc") {
            MenuContent().environmentObject(model)
        }
        .menuBarExtraStyle(.window)

        Window("Nightshift Deck", id: "deck") {
            DeckView().environmentObject(model)
        }
        .windowResizability(.contentSize)
    }
}

struct MenuContent: View {
    @EnvironmentObject var model: DeckModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Nightshift").font(.headline)
                Spacer()
                Button { model.refreshSources() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("刷新 App 列表")
            }
            SourceList()
            Divider()
            HStack {
                Button("打开搓碟台") {
                    openWindow(id: "deck")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("退出") {
                    model.stop()
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(12)
        .frame(width: 300)
        .onAppear { model.refreshSources() }
    }
}

struct SourceList: View {
    @EnvironmentObject var model: DeckModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.sources.isEmpty {
                Text("没找到出声的 App。先在 Spotify / 浏览器里放首歌，再点刷新。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.sources) { src in
                Button {
                    if model.activeSourceID == src.id { model.stop() } else { model.start(src) }
                } label: {
                    HStack(spacing: 8) {
                        if let icon = src.icon {
                            Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                        } else {
                            Image(systemName: "app").frame(width: 18, height: 18)
                        }
                        Text(src.name).lineLimit(1)
                        Spacer()
                        if model.activeSourceID == src.id {
                            Image(systemName: "record.circle.fill").foregroundStyle(.red)
                        } else if src.isPlaying {
                            Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text(model.status).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
