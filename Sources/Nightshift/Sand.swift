import SwiftUI

/// The wait before Deck A starts, as an hourglass: the sand of the upper half runs through the neck and heaps up in the
/// lower one, so how much is on either side says how far the wait is. The record is one grid of lamps, and the grains are
/// lamps of it. It only depends on how much of the wait is over, so a deck opened halfway through has the sand where it
/// should be.
final class Sand {
    /// Cells from the middle to the record's edge
    static let radius = 11.22
    /// How much of the upper half is full at the start (with more, the heap would reach up into the neck), and how long
    /// before the end its last grain leaves
    private static let fill = 0.8, tail = 1.5
    private static let half = 12
    static let side = 25
    private static let dt = 1.0 / 60
    private static let gravity = 48.0, topSpeed = 30.0   // In cells

    private struct Grain {
        var i: Int, j: Int
        var y = 0.0            // How far into the next cell it has fallen
        var speed = 0.0
        var loose = 0.0        // How ready it is to slide: from landing, or from a knock close by
        var glow = 0.0         // Bright while it falls, then dims to `tone`
        var tone: Double
        var way = 0            // The side it last slid to
        var pass = 0
    }

    private var grains: [Grain] = []
    private var cells: [Int16] = []      // The grain in each cell, or -1
    private var lamps: [Double] = []
    private var through = 0     // Grains that have left the upper half
    private var due = 0         // Grains that should have by now
    private var total = 0.0
    private(set) var time = 0.0
    private var pass = 0
    private var seed: UInt64 = 0
    private var anchor: (building: Double, date: Date)?

    var count: Int { grains.count }
    /// Grains still in the upper half
    var above: Int { grains.reduce(0) { $0 + ($1.j < 0 ? 1 : 0) } }

    // MARK: Time

    /// How bright each lamp is, 0…1, with `building` seconds still to go. The model says so 20 times a second; between
    /// two of those the clock runs on by itself.
    func lamps(building: Double, of total: Double, at now: Date) -> [Double] {
        if anchor?.building != building { anchor = (building, now) }
        let since = min(0.1, max(0, now.timeIntervalSince(anchor?.date ?? now)))
        advance(to: total - building + since, of: total)
        return lamps
    }

    /// As they were left: the light that ends the wait passes over them
    func lampsAtEnd() -> [Double] {
        if lamps.isEmpty { reset(total: 60) }
        return lamps
    }

    func advance(to elapsed: Double, of total: Double) {
        // Over again: another song, another source
        if lamps.isEmpty || total != self.total || elapsed < time - 2 { reset(total: total) }
        let goal = min(elapsed, total)
        while time + Self.dt <= goal { step() }
    }

    private func reset(total: Double) {
        self.total = total
        time = 0
        grains = []
        cells = [Int16](repeating: -1, count: Self.side * Self.side)
        lamps = [Double](repeating: 0, count: Self.side * Self.side)
        through = 0
        due = 0
        pass = 0
        seed = 0x9E37_79B9_7F4A_7C15
        var room: [(i: Int, j: Int)] = []
        for j in stride(from: -1, to: -Self.half, by: -1) {
            for n in 0..<Self.side {   // From the middle out, so a row that is not full is a small heap
                let i = n % 2 == 0 ? -n / 2 : (n + 1) / 2
                if Self.isInside(i, j) { room.append((i, j)) }
            }
        }
        for cell in room.prefix(Int((Double(room.count) * Self.fill).rounded())) {
            let k = Self.index(cell.i, cell.j)
            cells[k] = Int16(grains.count)
            grains.append(Grain(i: cell.i, j: cell.j, tone: 0.3 + random() * 0.25))
            lamps[k] = grains[grains.count - 1].tone
        }
    }

    // MARK: The sand

    static func index(_ i: Int, _ j: Int) -> Int { (j + half) * side + i + half }

    private func random() -> Double {   // The same every time, so the heap is too
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 11) / Double(1 << 53)
    }

    /// How far the glass goes to either side of the middle: a neck three rows long and a single cell wide, then ever wider
    static func reach(_ j: Int) -> Int { max(0, abs(j) - 1) }

    /// The glass: the record's circle, pinched in the middle
    static func isInside(_ i: Int, _ j: Int) -> Bool { i * i + j * j <= 117 && abs(i) <= reach(j) }

    private func isFree(_ i: Int, _ j: Int) -> Bool { Self.isInside(i, j) && cells[Self.index(i, j)] < 0 }

    private func isTaken(_ i: Int, _ j: Int) -> Bool { Self.isInside(i, j) && cells[Self.index(i, j)] >= 0 }

    /// Whether the grain at `i`, `j` can drop a cell. The neck lets one through only when it is time for it
    private func canFall(_ i: Int, _ j: Int) -> Bool { isFree(i, j + 1) && (j != -1 || through < due) }

    private func move(_ g: Int, to i: Int, _ j: Int) {
        cells[Self.index(grains[g].i, grains[g].j)] = -1
        grains[g].i = i
        grains[g].j = j
        cells[Self.index(i, j)] = Int16(g)
    }

    private func step() {
        let dt = Self.dt
        time += dt
        pass += 1
        due = min(grains.count, Int(time / max(1, total - Self.tail) * Double(grains.count)) + 1)
        // From the bottom row up, so a column falls together
        for j in stride(from: Self.half - 1, through: -Self.half + 1, by: -1) {
            let leftToRight = random() < 0.5
            for n in (-Self.half + 1)..<Self.half {
                let g = Int(cells[Self.index(leftToRight ? n : -n, j)])
                if g >= 0 && grains[g].pass != pass { move(g) }
            }
        }
        // On at once, off a little slower: that is a falling grain's tail
        for k in lamps.indices {
            let g = Int(cells[k])
            let want = g >= 0 ? grains[g].tone + (1 - grains[g].tone) * grains[g].glow : 0
            lamps[k] = want >= lamps[k] ? want : max(want, lamps[k] - dt * (lamps[k] > 0.5 ? 7 : 4))
        }
    }

    private func move(_ g: Int) {
        let dt = Self.dt
        var q = grains[g]
        let upper = q.j < 0
        q.pass = pass
        q.glow = max(0, q.glow - dt * 1.7)
        if canFall(q.i, q.j) {
            // In the upper half the sand only settles; past the neck it falls
            q.speed = min(upper ? 9 : Self.topSpeed, max(q.speed, upper ? 6 : 3) + Self.gravity * dt)
            q.y += q.speed * dt
            q.glow = max(q.glow, upper ? 0.25 : 0.9)
            q.loose = 1
            grains[g] = q
            while grains[g].y >= 1 && canFall(q.i, grains[g].j) {
                if grains[g].j == -1 { through += 1 }
                move(g, to: q.i, grains[g].j + 1)
                grains[g].y -= 1
            }
            if grains[g].y >= 1 { grains[g].y = 0 }
            return
        }
        if !upper && q.speed > 6 {
            // It lands: a knock that loosens what lies around it
            for i in -2...2 {
                for j in 0...2 where abs(q.i + i) < Self.half && abs(q.j + j) < Self.half {
                    let o = Int(cells[Self.index(q.i + i, q.j + j)])
                    if o >= 0 && o != g { grains[o].loose = max(grains[o].loose, 0.55 * random() * q.speed / 25) }
                }
            }
            if q.way == 0 { q.way = random() < 0.5 ? -1 : 1 }
        }
        q.speed = 0
        q.y = 0
        if upper { settle(g, &q) } else { slide(g, &q) }
        q.loose = max(0, q.loose - dt * 1.1)
        if q.loose == 0 { q.way = 0 }
        grains[g] = q
    }

    /// Down the side of the heap
    private func slide(_ g: Int, _ q: inout Grain) {
        let first = q.way == 0 ? 1 : q.way
        guard let way = [first, -first].first(where: { isFree(q.i + $0, q.j) && isFree(q.i + $0, q.j + 1) }) else { return }
        let steep = isFree(q.i + way, q.j + 2)
        guard random() < (steep ? 18 : 16 * q.loose * q.loose) * Self.dt else { return }
        shift(g, &q, way, glow: 0.45)
        q.speed = 3
    }

    /// Toward the middle of the upper half, where the sand sinks: quickly down a slope, slowly along the level
    private func settle(_ g: Int, _ q: inout Grain) {
        guard q.i != 0 else { return }
        let way = q.i > 0 ? -1 : 1
        // Only on top of the sand there: a gap on its way up through a falling column is not filled from the side, or
        // the middle would never sink
        guard isFree(q.i + way, q.j), !isTaken(q.i + way, q.j - 1) else { return }
        guard random() < (q.j == -1 || isFree(q.i + way, q.j + 1) ? 7 : 2.5) * Self.dt else { return }
        shift(g, &q, way, glow: 0.2)
        q.speed = 3
    }

    private func shift(_ g: Int, _ q: inout Grain, _ way: Int, glow: Double) {
        move(g, to: q.i + way, q.j)
        q.i += way
        q.way = way
        q.glow = max(q.glow, glow)
    }

    // MARK: For the self-test

    /// Nil when every grain is in the glass, has a cell of its own and, unless it is falling, something under it
    func fault() -> String? {
        var seen = Set<Int>()
        for g in grains {
            if !seen.insert(Self.index(g.i, g.j)).inserted { return "two grains in cell \(g.i), \(g.j)" }
            if !Self.isInside(g.i, g.j) { return "a grain outside the glass at \(g.i), \(g.j)" }
            if g.speed == 0 && g.j != -1 && isFree(g.i, g.j + 1) { return "a grain hangs at \(g.i), \(g.j)" }
        }
        return nil
    }
}

/// The cover as the lamps show it while Deck A waits: one color for each, the cover's average there. The hourglass is in it
/// as a shade: its glass and its wall are a step darker than the lamps around them
final class Mosaic {
    static let around = 0.5, glass = 0.26
    private var cover: NSImage?
    private var made: Image?

    /// 25 × 25 pixels, a lamp each. Made once per cover
    func image(of cover: NSImage?) -> Image {
        if let made, cover === self.cover { return made }
        var pixels = [UInt8](repeating: 255, count: Sand.side * Sand.side * 4)
        for (k, c) in Self.colors(of: cover).enumerated() {
            for n in 0..<3 { pixels[k * 4 + n] = UInt8(c[n].rounded()) }
        }
        let image = Self.image(&pixels) ?? Image(nsImage: NSImage())
        self.cover = cover
        made = image
        return image
    }

    /// The cover's radius against the lamps', which end just inside it
    static let coverSize = 74 / 73.6

    /// 25 × 25 pixels, a lamp each
    static func image(_ pixels: inout [UInt8]) -> Image? {
        pixels.withUnsafeMutableBytes { context($0.baseAddress, Sand.side)?.makeImage() }
            .map { Image(decorative: $0, scale: 1).interpolation(.none) }
    }

    private static func context(_ data: UnsafeMutableRawPointer?, _ side: Int) -> CGContext? {
        CGContext(data: data, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Red, green and blue of each lamp, 0…255, by `Sand.index`, with the hourglass in them
    static func colors(of cover: NSImage?) -> [[Double]] {
        var colors = averages(of: cover, side: Sand.side, fine: 8, across: 2 * Sand.radius * coverSize)
        let lamps = WaitingRecord.lamps
        even(&colors, over: lamps.map(\.k))
        var shown = [[Double]](repeating: [0, 0, 0], count: colors.count)
        for lamp in lamps { shown[lamp.k] = colors[lamp.k].map { $0 * (lamp.around ? around : glass) } }
        return shown
    }

    /// The cover in `side` × `side` cells, each its average there, looked at `fine` times along a side. The cover is
    /// `across` cells wide. Without one, gray
    static func averages(of cover: NSImage?, side: Int, fine: Int, across: Double) -> [[Double]] {
        var colors = [[Double]](repeating: [115, 115, 115], count: side * side)
        guard let cover, let cg = cover.cgImage(forProposedRect: nil, context: nil, hints: nil), cg.width > 0, cg.height > 0 else { return colors }
        let big = side * fine
        var pixels = [UInt8](repeating: 0, count: big * big * 4)
        pixels.withUnsafeMutableBytes { bytes in
            guard let ctx = context(bytes.baseAddress, big) else { return }
            // As on the record, which it fills
            let scale = across * Double(fine) / Double(min(cg.width, cg.height))
            let w = Double(cg.width) * scale, h = Double(cg.height) * scale
            ctx.interpolationQuality = .medium
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: big, height: big))
            ctx.draw(cg, in: CGRect(x: (Double(big) - w) / 2, y: (Double(big) - h) / 2, width: w, height: h))
        }
        for j in 0..<side {
            for i in 0..<side {
                var sum = [0, 0, 0]
                for y in 0..<fine { for x in 0..<fine {
                    let p = ((j * fine + y) * big + i * fine + x) * 4
                    for n in 0..<3 { sum[n] += Int(pixels[p + n]) }
                } }
                colors[j * side + i] = sum.map { Double($0) / Double(fine * fine) }
            }
        }
        return colors
    }

    /// Evens covers out, so a mosaic reads as well on a black one as on a white one. `cells`: those that show
    static func even(_ colors: inout [[Double]], over cells: [Int]) {
        let mean = cells.reduce(0) { $0 + 0.2126 * colors[$1][0] + 0.7152 * colors[$1][1] + 0.0722 * colors[$1][2] } / Double(cells.count)
        let gain = min(3, max(0.75, 115 / (mean + 8)))
        for k in colors.indices { colors[k] = colors[k].map { min(255, $0 * gain + 26) } }
    }
}

/// The record while Deck A waits: the hourglass, and at the end one slanted row of light that rolls from the top left
/// to the bottom right and leaves the cover behind it
struct WaitingRecord: View {
    let sand: Sand
    let mosaic: Image
    /// Seconds to go; nil once the wait is over
    let building: Double?
    /// When the light set off
    let ended: Date?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let sweepSeconds = 1.4

    /// `around`: beside the hourglass, past its wall, which is one lamp thick and has no top or bottom
    struct Lamp { let i: Int, j: Int, k: Int, along: Double, around: Bool }
    static let lamps: [Lamp] = {
        var all: [Lamp] = []
        for j in -12...12 {
            for i in -12...12 where (Double(i * i + j * j)).squareRoot() < Sand.radius + 0.6 {
                // Uneven, so the light's edge is not a ruler's
                let x = sin(Double(i) * 127.1 + Double(j) * 311.7 + 17.3) * 43758.5453
                all.append(Lamp(i: i, j: j, k: Sand.index(i, j), along: Double(i + j) * 0.7071 + (x - x.rounded(.down)) * 2.4,
                                around: abs(i) > Sand.reach(j) + 1))
            }
        }
        return all
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion && building != nil ? 0.5 : 1.0 / 30)) { t in
            let values = building.map { sand.lamps(building: $0, of: DeckModel.mixLagSeconds, at: t.date) } ?? sand.lampsAtEnd()
            let since = ended.map { max(0, t.date.timeIntervalSince($0)) }
            Canvas { ctx, size in draw(ctx, size, values, since) }
        }
        .clipShape(Circle())
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(building.map { "Deck A starts in \(Int($0.rounded(.up))) seconds" } ?? "Deck A starts")
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ values: [Double], _ since: Double?) {
        let pitch = size.width / 2 / Sand.radius
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        var ctx = ctx
        var front = -Double.infinity
        if let since {
            if reduceMotion { ctx.opacity = max(0, 1 - since / 0.4) } else { front = -15 + since * 31 }
        }
        let back = front - 9
        let steps = 16
        var dark = Path()
        var plain = Path()
        var lit = [Path](repeating: Path(), count: steps + 1)
        for lamp in Self.lamps {
            let x = middle.x + (CGFloat(lamp.i) - 0.5) * pitch, y = middle.y + (CGFloat(lamp.j) - 0.5) * pitch
            let passed = lamp.along < back
            if !passed { dark.addRect(CGRect(x: x, y: y, width: pitch + 0.3, height: pitch + 0.3)) }
            let cell = CGRect(x: x + pitch * 0.067, y: y + pitch * 0.067, width: pitch * 0.866, height: pitch * 0.866)
            var v = values[lamp.k]
            if reduceMotion && v > 0.55 { v = 0.42 }   // The sand changes sides, and nothing flashes
            if passed { v = max(0, 0.62 - (back - lamp.along) * 0.17) }
            else if lamp.along < front { v = 1 }
            else if lamp.along < front + 1.6 { v = max(v, 0.5) }
            let step = Int((v * Double(steps)).rounded())
            if !passed && v < 1 { plain.addRoundedRect(in: cell, cornerSize: CGSize(width: pitch * 0.18, height: pitch * 0.18)) }
            if step == 0 { continue }
            lit[step].addRoundedRect(in: cell, cornerSize: CGSize(width: pitch * 0.18, height: pitch * 0.18))
        }
        ctx.fill(dark, with: .color(Color(hex: 0x050607)))
        // The cover's colors in the lamps, with the sand's light over them
        ctx.drawLayer { layer in
            layer.clip(to: plain)
            layer.draw(mosaic, in: CGRect(x: middle.x - 12.5 * pitch, y: middle.y - 12.5 * pitch, width: 25 * pitch, height: 25 * pitch))
        }
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: pitch * 0.36))
            for step in 3...steps {
                let v = Double(step) / Double(steps)
                layer.fill(lit[step], with: .color(Color(hex: 0xd6eaf0).opacity(v * v * 0.8)))
            }
        }
        for step in 1...steps where !lit[step].isEmpty {
            ctx.fill(lit[step], with: .color(Color(hex: 0xf4fcfe).opacity(Double(step) / Double(steps))))
        }
    }
}
