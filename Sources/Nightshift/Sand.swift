import SwiftUI

/// The wait before Deck A starts, as an hourglass: grains drop from the top of the record and heap up at the bottom, a
/// pair a second. The record is one grid of lamps, and the grains and the digits are the same lamps; the sand falls
/// straight through the digits. It only depends on how much of the wait is over, so a deck opened halfway through has
/// the heap it should have.
final class Sand {
    /// Cells from the middle to the record's edge
    static let radius = 11.22
    static let perSecond = 2
    private static let half = 12, side = 25
    private static let dt = 1.0 / 60
    private static let gravity = 48.0, topSpeed = 30.0   // In cells

    private struct Grain {
        var i: Int, j: Int
        var y = 0.0            // How far into the next cell it has fallen
        var speed = 5.0
        var loose = 1.0        // How ready it is to slide: from landing, or from a knock close by
        var glow = 1.0         // Bright while it falls, then dims to `tone`
        var tone: Double
        var way = 0            // The side it last slid to
        var pass = 0
    }

    private var grains: [Grain] = []
    private var cells: [Int16] = []      // The grain in each cell, or -1
    private var lamps: [Double] = []
    private var digits: Set<Int> = []
    private var shown = -1
    private var due: [Double] = []
    private var total = 0.0
    private(set) var time = 0.0
    private var pass = 0
    private var seed: UInt64 = 0
    private var anchor: (building: Double, date: Date)?

    var count: Int { grains.count }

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
        if shown < 0 { setDigits() }
    }

    private func reset(total: Double) {
        self.total = total
        time = 0
        grains = []
        cells = [Int16](repeating: -1, count: Self.side * Self.side)
        lamps = [Double](repeating: 0, count: Self.side * Self.side)
        digits = []
        shown = -1
        due = []
        pass = 0
        seed = 0x9E37_79B9_7F4A_7C15
    }

    // MARK: The sand

    static func index(_ i: Int, _ j: Int) -> Int { (j + half) * side + i + half }

    private func random() -> Double {   // The same every time, so the heap is too
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 11) / Double(1 << 53)
    }

    private func isFree(_ i: Int, _ j: Int) -> Bool {
        guard abs(i) < Self.half, abs(j) < Self.half else { return false }
        // Round at the bottom and the sides, open where the sand comes in
        guard (i * i + j * j) <= 117 || (j < -6 && abs(i) < 6) else { return false }
        return cells[Self.index(i, j)] < 0
    }

    private func move(_ g: Int, to i: Int, _ j: Int) {
        cells[Self.index(grains[g].i, grains[g].j)] = -1
        grains[g].i = i
        grains[g].j = j
        cells[Self.index(i, j)] = Int16(g)
    }

    private func step() {
        let dt = Self.dt
        let before = Int(time)
        time += dt
        pass += 1
        if Int(time) != before {
            setDigits()
            for k in 0..<Self.perSecond { due.append(Double(k) * 0.42 + random() * 0.2) }
        }
        due = due.compactMap { wait in
            if wait > dt { return wait - dt }
            let i = Int(((random() + random() - 1) * 1.9).rounded())
            if isFree(i, -11) {
                cells[Self.index(i, -11)] = Int16(grains.count)
                grains.append(Grain(i: i, j: -11, tone: 0.15 + random() * 0.2))
            }
            return nil
        }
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
            let want = digits.contains(k) ? 1 : g >= 0 ? grains[g].tone + (1 - grains[g].tone) * grains[g].glow : 0
            lamps[k] = want >= lamps[k] ? want : max(want, lamps[k] - dt * (lamps[k] > 0.5 ? 7 : 4))
        }
    }

    private func move(_ g: Int) {
        let dt = Self.dt
        var q = grains[g]
        q.pass = pass
        q.glow = max(0, q.glow - dt * 1.7)
        if isFree(q.i, q.j + 1) {
            q.speed = min(Self.topSpeed, q.speed + Self.gravity * dt)
            q.y += q.speed * dt
            q.glow = max(q.glow, 0.8)
            q.loose = 1
            grains[g] = q
            while grains[g].y >= 1 && isFree(q.i, grains[g].j + 1) {
                move(g, to: q.i, grains[g].j + 1)
                grains[g].y -= 1
            }
            if grains[g].y >= 1 { grains[g].y = 0 }
            return
        }
        if q.speed > 6 {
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
        let first = q.way == 0 ? 1 : q.way
        if let way = [first, -first].first(where: { isFree(q.i + $0, q.j) && isFree(q.i + $0, q.j + 1) }) {
            let steep = isFree(q.i + way, q.j + 2)
            if random() < (steep ? 18 : 16 * q.loose * q.loose) * dt {
                q.way = way
                q.speed = 3
                q.glow = max(q.glow, 0.45)
                grains[g] = q
                move(g, to: q.i + way, q.j)
                q = grains[g]
            }
        }
        q.loose = max(0, q.loose - dt * 1.1)
        if q.loose == 0 { q.way = 0 }
        grains[g] = q
    }

    // MARK: The digits

    static let glyphs: [Character: [String]] = [
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
        "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["01110", "10000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00001", "01110"],
        ":": ["0", "1", "0", "0", "0", "1", "0"],
    ]

    private func setDigits() {
        let left = max(0, Int((total - time).rounded(.up)))
        guard left != shown else { return }
        shown = left
        digits = []
        var x = -9
        for c in String(format: "%d:%02d", min(left / 60, 9), left % 60) {
            let rows = Self.glyphs[c] ?? []
            for (y, row) in rows.enumerated() {
                for (n, on) in row.enumerated() where on == "1" { digits.insert(Self.index(x + n, y - 5)) }   // A little above the middle, clear of the heap
            }
            x += (rows.first?.count ?? 0) + 1
        }
        for k in digits { lamps[k] = 1 }
    }

    // MARK: For the self-test

    /// Nil when every grain is on the record, has a cell of its own and, unless it is falling, something under it
    func fault() -> String? {
        var seen = Set<Int>()
        for g in grains {
            if !seen.insert(Self.index(g.i, g.j)).inserted { return "two grains in cell \(g.i), \(g.j)" }
            if g.j > 0 && g.i * g.i + g.j * g.j > 117 { return "a grain off the record at \(g.i), \(g.j)" }
            if g.speed == 0 && isFree(g.i, g.j + 1) { return "a grain hangs at \(g.i), \(g.j)" }
        }
        return nil
    }
}

/// The record while Deck A waits: the hourglass, and at the end one slanted row of light that rolls from the top left
/// to the bottom right and leaves the cover behind it
struct WaitingRecord: View {
    let sand: Sand
    /// Seconds to go; nil once the wait is over
    let building: Double?
    /// When the light set off
    let ended: Date?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let sweepSeconds = 1.4

    private struct Lamp { let i: Int, j: Int, k: Int, along: Double }
    private static let lamps: [Lamp] = {
        var all: [Lamp] = []
        for j in -12...12 {
            for i in -12...12 where (Double(i * i + j * j)).squareRoot() < Sand.radius + 0.6 {
                // Uneven, so the light's edge is not a ruler's
                let x = sin(Double(i) * 127.1 + Double(j) * 311.7 + 17.3) * 43758.5453
                all.append(Lamp(i: i, j: j, k: Sand.index(i, j), along: Double(i + j) * 0.7071 + (x - x.rounded(.down)) * 2.4))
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
        var lit = [Path](repeating: Path(), count: steps + 1)
        for lamp in Self.lamps {
            let x = middle.x + (CGFloat(lamp.i) - 0.5) * pitch, y = middle.y + (CGFloat(lamp.j) - 0.5) * pitch
            let passed = lamp.along < back
            if !passed { dark.addRect(CGRect(x: x, y: y, width: pitch + 0.3, height: pitch + 0.3)) }
            var v = values[lamp.k]
            if reduceMotion && v > 0.4 && v < 1 { v = 0.25 }   // The heap grows, and nothing falls
            if passed { v = max(0, 0.62 - (back - lamp.along) * 0.17) }
            else if lamp.along < front { v = 1 }
            else if lamp.along < front + 1.6 { v = max(v, 0.5) }
            let step = Int((v * Double(steps)).rounded())
            if step == 0 && passed { continue }
            lit[step].addRoundedRect(in: CGRect(x: x + pitch * 0.067, y: y + pitch * 0.067, width: pitch * 0.866, height: pitch * 0.866),
                                     cornerSize: CGSize(width: pitch * 0.18, height: pitch * 0.18))
        }
        ctx.fill(dark, with: .color(Color(hex: 0x050607)))
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: pitch * 0.36))
            for step in 3...steps {
                let v = Double(step) / Double(steps)
                layer.fill(lit[step], with: .color(Color(hex: 0xd6eaf0).opacity(v * v * 0.8)))
            }
        }
        for step in 0...steps where !lit[step].isEmpty {
            ctx.fill(lit[step], with: .color(Color(hex: 0xf4fcfe).opacity(step == 0 ? 0.035 : Double(step) / Double(steps))))
        }
    }
}
