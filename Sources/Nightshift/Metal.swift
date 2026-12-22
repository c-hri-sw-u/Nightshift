import AppKit
import SwiftUI

/// The console's look: one sheet of bead-blasted metal cut by two seams, keys and readouts lit by white light.
/// Dark and silver are built the same way; only the metal differs.
enum Theme: String, CaseIterable {
    case black, silver, duo

    var name: String {
        switch self {
        case .black: return "Black"
        case .silver: return "Silver"
        case .duo: return "Black with Silver Mixer"
        }
    }
    var deck: Metal { self == .silver ? .silver : .black }
    var mixer: Metal { self == .black ? .black : .silver }
}

/// One metal: its own colors, and how light falls on it and shines through it
struct Metal {
    let sheet: [Color]          // The panel, top left to bottom right
    let edgeLight: [Color]      // The rolled-off edge: a fine line, then a wide soft one
    let edgeShade: [Color]
    let light: Color            // The lit lip of anything that stands out
    let shadow: Color
    let ink: Color              // Print on keys
    let soft: Color             // Print on the panel
    let key: [Color]
    let knob: [Color]
    let knobRim: Double
    let knobHand: Color
    let track: Color            // The knob's ring, unlit and lit
    let value: Color
    let window: Color           // Readout windows, and an unlit cell in them
    let windowCell: Color
    let hole: Color
    let cell: Color             // An unlit cell of the meter, in the bare metal
    let full: Double            // Brightness of light through the metal, and of its dimmer kind
    let dim: Double
    let lip: Color              // The metal rim round a lit key
    let bloom: [Color]          // Light spilling from a lit key, near to far
    let grain: Image

    static let black = Metal(
        sheet: [Color(hex: 0x242527), Color(hex: 0x1c1d1f), Color(hex: 0x18191a)],
        edgeLight: [.white.opacity(0.14), .white.opacity(0.05)],
        edgeShade: [.black.opacity(0.8), .black.opacity(0.45)],
        light: Color(hex: 0x434648), shadow: .black.opacity(0.67),
        ink: Color(hex: 0xe6e9ea), soft: Color(hex: 0xb0b5b7),
        key: [Color(hex: 0x3a3c3f), Color(hex: 0x2e3032)],
        knob: [Color(hex: 0x56595c), Color(hex: 0x2c2e30)], knobRim: 0.14, knobHand: Skin.light,
        track: Color(hex: 0x0c0d0e), value: Skin.light.opacity(0.6),
        window: Color(hex: 0x0b0c0d), windowCell: Color(hex: 0x191b1c), hole: Color(hex: 0x0e0f10),
        cell: .white.opacity(0.035), full: 0.85, dim: 0.5,
        lip: Color(hex: 0xa9b3b7),
        bloom: [Color(hex: 0xeaf6fa).opacity(0.69), Color(hex: 0xdcedf4).opacity(0.33), Color(hex: 0xd3e8f0).opacity(0.18)],
        grain: Grain.fine)

    static let silver = Metal(
        sheet: [Color(hex: 0xc6c9ca), Color(hex: 0xb2b5b6), Color(hex: 0xa5a8aa)],
        edgeLight: [.white.opacity(0.45), .white.opacity(0.25)],
        edgeShade: [Color(hex: 0x4a4f52).opacity(0.6), Color(hex: 0x4a4f52).opacity(0.35)],
        light: Color(hex: 0xe4e7e8), shadow: .black.opacity(0.4),
        ink: Color(hex: 0x0d0f10), soft: Color(hex: 0x33383a),
        key: [Color(hex: 0xc3c6c8), Color(hex: 0xa3a7a9)],
        knob: Skin.cap, knobRim: 0.35, knobHand: Color(hex: 0x0d0f10),
        track: Color(hex: 0x8b9092), value: Color(hex: 0x3a3f42),
        window: Color(hex: 0x0f1011), windowCell: Color(hex: 0x1f2224), hole: Color(hex: 0x83888a),
        cell: Color(hex: 0xe6f4f8).opacity(0.165), full: 1, dim: 0.62,
        lip: .white,
        bloom: [.white.opacity(0.75), .white.opacity(0.56), .white.opacity(0.4)],
        grain: Grain.coarse)
}

private struct MetalKey: EnvironmentKey {
    static let defaultValue = Metal.black
}

extension EnvironmentValues {
    /// The metal the controls are set in
    var metal: Metal {
        get { self[MetalKey.self] }
        set { self[MetalKey.self] = newValue }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

/// Blasted metal: fine light and dark specks, two to a point, in a tile of 160 points
enum Grain {
    static let coarse = tile(strength: 46)
    static let fine = tile(strength: 20)

    private static func tile(strength: Double) -> Image {
        let n = 320
        var random = SystemRandomNumberGenerator()
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) {
            let v = Double.random(in: 0...1, using: &random) + Double.random(in: 0...1, using: &random) - 1
            let alpha = UInt8(abs(v) * strength)
            // Premultiplied: a white speck is its own alpha, a black one is zero
            if v > 0 { for c in 0..<3 { pixels[i * 4 + c] = alpha } }
            pixels[i * 4 + 3] = alpha
        }
        guard let data = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return Image(nsImage: NSImage(size: NSSize(width: 160, height: 160))) }
        return Image(decorative: image, scale: 2)
    }
}

/// One of the three parts of the sheet. The outer corners follow the panel's; at the seams they are small.
/// The edge rolls off softly: light on the top left, shade on the bottom right.
struct Plate: View {
    enum Part { case left, middle, right }
    let part: Part

    @Environment(\.metal) private var metal

    var body: some View {
        let outer = Layout.plateCorner, seam: CGFloat = 4
        let l = part == .left ? outer : seam, r = part == .right ? outer : seam
        let shape = UnevenRoundedRectangle(topLeadingRadius: l, bottomLeadingRadius: l,
                                           bottomTrailingRadius: r, topTrailingRadius: r, style: .circular)
        let sheet = LinearGradient(stops: [.init(color: metal.sheet[0], location: 0), .init(color: metal.sheet[1], location: 0.45),
                                           .init(color: metal.sheet[2], location: 1)],
                                   startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1))
        shape.fill(sheet
            .shadow(.inner(color: metal.edgeShade[1], radius: 2.5, x: -2.5, y: -3))
            .shadow(.inner(color: metal.edgeLight[1], radius: 2, x: 2, y: 2.5))
            .shadow(.inner(color: metal.edgeShade[0], radius: 0.5, x: -0.6, y: -0.7))
            .shadow(.inner(color: metal.edgeLight[0], radius: 0.4, x: 0.6, y: 0.7)))
            .overlay(metal.grain.resizable(resizingMode: .tile).clipShape(shape).allowsHitTesting(false))
    }
}

/// A screw, sunk in the panel and kept quiet
struct Screw: View {
    @Environment(\.metal) private var metal

    var body: some View {
        Circle().fill(metal.hole.shadow(.inner(color: metal.shadow, radius: 0.5, y: 0.7)))
            .overlay(Circle().strokeBorder(Color.black.opacity(0.27), lineWidth: 0.6).frame(width: 4.4, height: 4.4))
            .frame(width: 9, height: 9)
            .opacity(0.4)
            .allowsHitTesting(false)
    }
}

/// A recessed black window, for displays
struct Well: View {
    var corner: CGFloat = 3

    @Environment(\.metal) private var metal

    var body: some View {
        RoundedRectangle(cornerRadius: corner)
            .fill(metal.window.shadow(.inner(color: metal.shadow, radius: 0.75, y: 1)))
            .background(RoundedRectangle(cornerRadius: corner).fill(metal.light).offset(y: 0.7))
    }
}

/// A metal key. On and off are two states of the same key: on, its frosted face is lit evenly from behind and the
/// light spills over the rim onto the panel.
struct KeyFace: View {
    var corner: CGFloat = 4
    /// How brightly it is lit: 0 is off
    let lit: Double

    @Environment(\.metal) private var metal

    var body: some View {
        let cap = RoundedRectangle(cornerRadius: corner)
        // Set in with padding, not inset(by:): on screen (though not in --snapshot), an inset shape with a gradient and
        // a blur is drawn at its full size and with square corners, sticking out of the key
        let face = RoundedRectangle(cornerRadius: max(1, corner - 1.2))
        ZStack {
            cap.fill(LinearGradient(stops: [.init(color: metal.key[0], location: 0.15), .init(color: metal.key[1], location: 0.9)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)
                .shadow(.inner(color: metal.light, radius: 0, x: 0.5, y: 0.7)))
                .shadow(color: metal.shadow, radius: 0.9, x: 0.7, y: 1.2)
            if lit > 0 {
                ZStack {
                    face.fill(metal.bloom[2]).padding(1.5).blur(radius: 9).offset(y: 1)
                    face.fill(metal.bloom[1]).padding(1.5).blur(radius: 5)
                    face.fill(metal.bloom[0]).padding(1.5).blur(radius: 2.5)
                    face.fill(LinearGradient(colors: [.white, Color(hex: 0xf8fcfd), Color(hex: 0xe3ebee)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .padding(1.5).blur(radius: 0.45)
                    // What keeps it a key: its lip catches light above and turns dark below
                    cap.strokeBorder(LinearGradient(colors: [metal.lip, Color(hex: 0x7f898e).opacity(0.45), Color(hex: 0x596368).opacity(0.5)],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.7)
                }
                .opacity(lit)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: lit > 0 ? 0.05 : 0.16), value: lit)
    }
}

extension View {
    /// The print on a key: dark on a lit face
    func keyPrint(_ metal: Metal, lit: Bool) -> some View {
        foregroundStyle(lit ? Color(hex: 0x15191b) : metal.ink)
    }
}

// MARK: - Pixels

/// Square cells for the readouts and the song names
enum Cells {
    /// The cells of `grid` that are on, as one path
    static func path(_ grid: PixelGrid, pitch: CGFloat, cell: CGFloat, at origin: CGPoint) -> Path {
        var path = Path()
        for y in 0..<grid.height {
            for x in 0..<grid.width where grid.on[y * grid.width + x] {
                path.addRect(CGRect(x: origin.x + CGFloat(x) * pitch, y: origin.y + CGFloat(y) * pitch, width: cell, height: cell))
            }
        }
        return path
    }

    /// Lit cells, with a little light round them
    static func light(_ ctx: GraphicsContext, _ path: Path, color: Color, opacity: Double, halo: Double) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 1.1))
            layer.opacity = opacity * halo
            layer.fill(path, with: .color(color))
        }
        ctx.fill(path, with: .color(color.opacity(opacity)))
    }
}

struct PixelGrid: Equatable {
    var width = 0
    var height = 0
    var on: [Bool] = []
}

/// The readouts' digits, three cells by five
enum PixelDigits {
    private static let rows: [Character: [String]] = [
        "0": ["111", "101", "101", "101", "111"], "1": ["010", "110", "010", "010", "111"],
        "2": ["111", "001", "111", "100", "111"], "3": ["111", "001", "111", "001", "111"],
        "4": ["101", "101", "111", "001", "001"], "5": ["111", "100", "111", "001", "111"],
        "6": ["111", "100", "111", "101", "111"], "7": ["111", "001", "001", "001", "001"],
        "8": ["111", "101", "111", "101", "111"], "9": ["111", "101", "111", "001", "111"],
        ":": ["0", "1", "0", "1", "0"], ".": ["0", "0", "0", "0", "1"],
        "−": ["000", "000", "111", "000", "000"], "/": ["001", "001", "010", "100", "100"],
        " ": ["000", "000", "000", "000", "000"],
    ]

    /// Nil when the text has anything but digits and their signs
    static func grid(_ text: String) -> PixelGrid? {
        let glyphs = text.compactMap { rows[$0] }
        guard !glyphs.isEmpty, glyphs.count == text.count else { return nil }
        let lines = (0..<5).map { y in glyphs.map { $0[y] }.joined(separator: "0") }
        return PixelGrid(width: lines[0].count, height: 5, on: lines.joined().map { $0 == "1" })
    }
}

/// Words in square cells, ten rows high: Fusion Pixel (Resources/FusionPixel-LICENSE.txt), which has Latin and Chinese
/// letters; the system's fonts stand in for whatever it lacks
@MainActor
enum PixelFont {
    static let height = 10

    private static let font: CTFont = {
        // Not Bundle.module: that looks beside the app, not in its Resources, and stops the app when it finds nothing
        let folder = Bundle.main.resourceURL?.appendingPathComponent("Nightshift_Nightshift.bundle")
        if let folder, let bundle = Bundle(url: folder), let url = bundle.url(forResource: "FusionPixel10", withExtension: "ttf"),
           let found = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], let first = found.first {
            return CTFontCreateWithFontDescriptor(first, 10, nil)
        }
        return NSFont.monospacedSystemFont(ofSize: 9, weight: .medium)
    }()

    private static var made: [String: PixelGrid] = [:]

    private static func line(_ text: String) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]))
    }

    static func grid(_ text: String) -> PixelGrid {
        if let known = made[text] { return known }
        let line = line(text)
        let width = Int(CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up))
        var grid = PixelGrid(width: max(0, width), height: height, on: [Bool](repeating: false, count: max(0, width) * height))
        if width > 0, let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            ctx.setAllowsAntialiasing(false)
            ctx.setShouldSmoothFonts(false)
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.textPosition = CGPoint(x: 0, y: 2)   // Two rows below the baseline
            CTLineDraw(line, ctx)
            if let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) {
                for i in grid.on.indices { grid.on[i] = bytes[i] > 127 }
            }
        }
        if made.count > 200 { made.removeAll() }
        made[text] = grid
        return grid
    }

    /// The text, cut short with "..." when it is wider than `limit` cells. Three full stops: the font's own "…"
    /// floats at half height, as in Chinese
    static func grid(_ text: String, limit: Int) -> PixelGrid {
        let whole = grid(text)
        if whole.width <= limit { return whole }
        var short = text
        while !short.isEmpty {
            short.removeLast()
            let width = CTLineGetTypographicBounds(line(short + "..."), nil, nil, nil)
            if Int(width.rounded(.up)) <= limit { return grid(short.trimmingCharacters(in: .whitespaces) + "...") }
        }
        return PixelGrid()
    }
}

/// A song's name, its light shining straight through the panel, with no window: the title, then the artist dimmer
struct SongName: View {
    let title: String
    var artist = ""
    /// The whole name is dim: something is said in place of a name
    var quiet = false

    @Environment(\.metal) private var metal
    static let pitch: CGFloat = 1.35, cell: CGFloat = 1.33

    var body: some View {
        Canvas { ctx, size in
            MainActor.assumeIsolated {
                let limit = Int(size.width / Self.pitch)
                let name = PixelFont.grid(title, limit: limit)
                draw(ctx, name, at: 0, quiet ? metal.dim : 1)
                let left = limit - name.width - 5
                if !artist.isEmpty && left > 20 {
                    draw(ctx, PixelFont.grid(artist, limit: left), at: name.width + 5, metal.dim)
                }
            }
        }
        .frame(height: CGFloat(PixelFont.height) * Self.pitch)
        .accessibilityElement()
        .accessibilityLabel(artist.isEmpty ? title : "\(title), \(artist)")
    }

    @MainActor
    private func draw(_ ctx: GraphicsContext, _ grid: PixelGrid, at column: Int, _ strength: Double) {
        let path = Cells.path(grid, pitch: Self.pitch, cell: Self.cell, at: CGPoint(x: CGFloat(column) * Self.pitch, y: 0))
        Cells.light(ctx, path, color: Skin.light, opacity: metal.full * strength, halo: 0.25)
    }
}

/// The deck's letter at the end of the song name's row, on the same cells, its strokes two wide
struct DeckLetter: View {
    let id: DeckID

    @Environment(\.metal) private var metal
    private static let a = grid(["011110", "110011", "110011", "111111", "110011", "110011", "110011"])
    private static let b = grid(["111110", "110011", "110011", "111110", "110011", "110011", "111110"])

    private static func grid(_ rows: [String]) -> PixelGrid {
        PixelGrid(width: 6, height: 7, on: rows.joined().map { $0 == "1" })
    }

    var body: some View {
        Canvas { ctx, _ in
            // Its top is level with a capital's: one row down
            let path = Cells.path(id == .a ? Self.a : Self.b, pitch: SongName.pitch, cell: SongName.cell, at: CGPoint(x: 0, y: SongName.pitch))
            Cells.light(ctx, path, color: Skin.light, opacity: metal.full, halo: 0.25)
        }
        .frame(width: 6 * SongName.pitch, height: 10 * SongName.pitch)
        .accessibilityElement()
        .accessibilityLabel(id == .a ? "Deck A" : "Deck B")
    }
}

/// A readout: a value in square cells in a black window, and what it is printed beside it
struct Readout: View {
    enum Tone { case lit, dim, warning }
    let value: String
    var unit = ""
    var tone = Tone.lit

    @Environment(\.metal) private var metal

    var body: some View {
        HStack(spacing: 5) {
            window
            if !unit.isEmpty { Text(unit).font(Skin.caption(8.5)).foregroundStyle(metal.soft).lineLimit(1).fixedSize() }
        }
        .accessibilityElement()
        .accessibilityLabel("\(value) \(unit)")
    }

    private var window: some View {
        let digits = PixelDigits.grid(value)
        let grid = digits ?? PixelFont.grid(value)
        let pitch: CGFloat = digits == nil ? 1.35 : 2.1, cell: CGFloat = digits == nil ? 1.33 : 1.7
        let pad = CGPoint(x: 3.4, y: digits == nil ? 1.9 : 3.4)
        let color = tone == .warning ? Skin.orange : Skin.light
        return Canvas { ctx, _ in
            if digits != nil {
                // Unlit cells show faintly behind the digits
                let all = PixelGrid(width: grid.width, height: grid.height, on: grid.on.map { _ in true })
                ctx.fill(Cells.path(all, pitch: pitch, cell: cell, at: pad), with: .color(metal.windowCell))
            }
            Cells.light(ctx, Cells.path(grid, pitch: pitch, cell: cell, at: pad), color: color,
                        opacity: tone == .dim ? 0.5 : 1, halo: 0.45)
        }
        .frame(width: CGFloat(grid.width) * pitch - (pitch - cell) + pad.x * 2, height: 17)
        .background(Well())
    }
}

// MARK: - Meter

/// The level meter: cells of light in the bare metal, for A, the master and B. A cell comes on at once; when it goes
/// off it drops to a faint afterimage that is gone a beat later, so only the last hit shows. When a source starts, a
/// slanted bar of light rolls over all the cells before the levels come up.
struct LevelMeter: View {
    @EnvironmentObject var model: DeckModel
    @Environment(\.metal) private var metal
    @Environment(\.isSnapshot) private var isSnapshot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let columns = 8, rows = 19
    private static let pitch: CGFloat = 5, cell: CGFloat = 4.4, pad: CGFloat = 6
    static var size: CGSize {
        CGSize(width: CGFloat(columns) * pitch - (pitch - cell), height: CGFloat(rows) * pitch - (pitch - cell))
    }
    private static let light = MeterLight()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !model.isRunning || isSnapshot)) { time in
            let cells = Self.light.cells(at: isSnapshot ? nil : time.date.timeIntervalSinceReferenceDate,
                                         levels: [model.a.peak, model.masterPeak, model.b.peak].map(Self.level),
                                         running: model.isRunning, beat: 60 / (model.mix.bpm[0] ?? 122),
                                         sweep: !reduceMotion, full: metal.full)
            Canvas { ctx, size in
                ctx.drawLayer { layer in
                    var unlit = Path(), shapes: [(Path, Double)] = []
                    for (i, value) in cells.enumerated() {
                        let r = CGRect(x: Self.pad + CGFloat(i % Self.columns) * Self.pitch, y: Self.pad + CGFloat(i / Self.columns) * Self.pitch,
                                       width: Self.cell, height: Self.cell)
                        let shape = Path(roundedRect: r, cornerRadius: 0.7)
                        unlit.addPath(shape)
                        if value > 0.004 { shapes.append((shape, value)) }
                    }
                    layer.fill(unlit, with: .color(metal.cell))
                    layer.drawLayer { halo in
                        halo.addFilter(.blur(radius: 2))
                        for (shape, value) in shapes { halo.fill(shape, with: .color(Skin.light.opacity(value * 0.45))) }
                    }
                    for (shape, value) in shapes { layer.fill(shape, with: .color(Skin.light.opacity(value))) }
                    // The light comes through the metal, so the metal's grain shows in it
                    layer.blendMode = .destinationOut
                    layer.fill(Path(CGRect(origin: .zero, size: size)), with: .tiledImage(Grain.coarse))
                }
            }
            .frame(width: Self.size.width + Self.pad * 2, height: Self.size.height + Self.pad * 2)
        }
        .padding(-Self.pad)
        .accessibilityHidden(true)
    }

    /// 36 dB from the bottom cell to the top
    private static func level(_ peak: Float) -> Double {
        let db = peak > 0.000_01 ? 20 * log10(Double(peak)) : -90
        return max(0, min(1, (db + 36) / 36))
    }
}

/// How bright each of the meter's cells is, from one frame to the next. Kept while the panel is closed, so that the
/// bar of light rolls once for each start, not each time the panel opens.
@MainActor
final class MeterLight {
    private static let sweepTime = 1.1
    /// No two cells are quite equally bright
    private let uneven = (0..<LevelMeter.columns * LevelMeter.rows).map { _ in Double.random(in: 0.84...1) }
    private var ghost = [Double](repeating: 0, count: LevelMeter.columns * LevelMeter.rows)
    private var last = 0.0
    private var started = -Double.infinity
    private var wasRunning = false

    /// `now` is nil for a still picture: the levels alone
    func cells(at now: Double?, levels: [Double], running: Bool, beat: Double, sweep: Bool, full: Double) -> [Double] {
        let columns = LevelMeter.columns, rows = LevelMeter.rows
        guard running else {
            wasRunning = false
            return [Double](repeating: 0, count: columns * rows)
        }
        let time = now ?? 0
        if now != nil {
            if !wasRunning {
                ghost = ghost.map { _ in 0 }
                started = sweep ? time : -.infinity
            }
            wasRunning = true
        }
        let t = now == nil ? 1 : min(1, (time - started) / Self.sweepTime)
        let eased = t < 0.5 ? 2 * t * t : 1 - 2 * (1 - t) * (1 - t)
        let front = -5 + 39 * eased
        let up = now == nil ? 1 : min(1, max(0, ((time - started) / Self.sweepTime - 0.95) * 3))

        var on = [Double](repeating: 0, count: columns * rows)
        for y in 0..<rows {
            for x in 0..<columns {
                var v = x % 3 == 2 ? 0 : min(1, max(0, levels[x / 3] * up * Double(rows) - Double(rows - 1 - y)))
                if t < 1 {
                    let d = (Double(x) * 1.5 + Double(y) - front) / 1.9
                    v = max(v, exp(-d * d))
                }
                on[y * columns + x] = v
            }
        }
        if now != nil {
            let fade = min(0.1, max(0, time - last)) / beat
            last = time
            for i in on.indices { ghost[i] = on[i] >= ghost[i] ? on[i] : max(on[i], ghost[i] - fade) }
        }
        return on.indices.map { i in
            let x = i % columns, y = i / columns
            // A lit cell warms the ones next to it
            var near = 0.0
            if x > 0 { near += on[i - 1] }
            if x < columns - 1 { near += on[i + 1] }
            if y > 0 { near += on[i - columns] }
            if y < rows - 1 { near += on[i + columns] }
            let after = now == nil ? 0 : 0.24 * ghost[i] * uneven[i]
            return max(full * on[i] * uneven[i], after, 0.05 * near)
        }
    }
}
