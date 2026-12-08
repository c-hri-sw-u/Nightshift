import AppKit
import SwiftUI

/// The menu bar icon, drawn in code as a template image so it follows the menu bar's color.
/// There are several designs; the choice is kept in the user defaults and can be changed from the menu.
enum MenuBarIcon: Int, CaseIterable {
    /// `classic` is the system disc symbol the app has used so far; it stays the default until another is chosen
    case classic, record, tonearm, moon, decks, fader, island

    private static let key = "menuBarIcon"

    static var current: MenuBarIcon {
        get { MenuBarIcon(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .classic }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    var title: String {
        switch self {
        case .classic: return "Classic Disc"
        case .record: return "Record"
        case .tonearm: return "Record and Tonearm"
        case .moon: return "Moon Record"
        case .decks: return "Two Decks"
        case .fader: return "Crossfader"
        case .island: return "Island"
        }
    }

    /// Size in points; every design is 18 high
    var size: NSSize { self == .decks ? NSSize(width: 24, height: 18) : NSSize(width: 18, height: 18) }

    func image(scale: CGFloat = 1) -> NSImage {
        let base = size
        if self == .classic {
            let config = NSImage.SymbolConfiguration(pointSize: 15 * scale, weight: .regular)
            if let symbol = NSImage(systemSymbolName: "opticaldisc", accessibilityDescription: "Nightshift")?
                .withSymbolConfiguration(config) {
                symbol.isTemplate = true
                return symbol
            }
        }
        let image = NSImage(size: NSSize(width: base.width * scale, height: base.height * scale), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: scale, y: scale)
            self.draw(ctx)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Draws in an 18-point-high box, origin bottom-left, in black (only the alpha matters)
    private func draw(_ ctx: CGContext) {
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setLineCap(.round)

        func ring(_ c: CGPoint, _ r: CGFloat, _ width: CGFloat) {
            ctx.setLineWidth(width)
            ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        func dot(_ c: CGPoint, _ r: CGFloat) {
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat) {
            ctx.setLineWidth(width)
            ctx.move(to: a)
            ctx.addLine(to: b)
            ctx.strokePath()
        }
        /// Punch a shape out of what is already drawn
        func erase(_ body: () -> Void) {
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            body()
            ctx.restoreGState()
        }

        let c = CGPoint(x: 9, y: 9)
        switch self {
        case .classic:
            // Only reached if the system symbol is missing
            ring(c, 7.25, 1.5)
            dot(c, 1.6)

        case .record:
            // The console's own record: a ring, a spindle, one engraved line
            ring(c, 7.25, 1.5)
            dot(c, 1.6)
            let k: CGFloat = 0.7071
            line(CGPoint(x: c.x + 3.4 * k, y: c.y + 3.4 * k), CGPoint(x: c.x + 5.2 * k, y: c.y + 5.2 * k), 1.2)
            line(CGPoint(x: c.x - 3.4 * k, y: c.y - 3.4 * k), CGPoint(x: c.x - 5.2 * k, y: c.y - 5.2 * k), 1.2)

        case .tonearm:
            // A solid record with a tonearm lying across it
            let rc = CGPoint(x: 8, y: 8)
            dot(rc, 7)
            erase { dot(rc, 1.7) }
            erase { ring(rc, 4.3, 0.9) }
            erase { line(CGPoint(x: 16.3, y: 16.3), CGPoint(x: 11.2, y: 10.2), 3.6) }
            line(CGPoint(x: 16.3, y: 16.3), CGPoint(x: 11.2, y: 10.2), 1.5)
            dot(CGPoint(x: 16.2, y: 16.2), 1.6)

        case .moon:
            // Night shift: a record with a crescent moon for a label
            ring(c, 7.25, 1.5)
            dot(c, 4.3)
            erase { dot(CGPoint(x: c.x + 2.0, y: c.y + 1.4), 3.7) }

        case .decks:
            // Two records side by side
            let l = CGPoint(x: 6.5, y: 9), r = CGPoint(x: 17.5, y: 9)
            ring(l, 5.5, 1.5)
            dot(l, 1.4)
            dot(r, 6.25)
            erase { dot(r, 1.5) }

        case .fader:
            // A crossfader: a slot and its cap
            line(CGPoint(x: 1.75, y: 9), CGPoint(x: 16.25, y: 9), 1.5)
            let cap = CGRect(x: 8.5, y: 3, width: 5.5, height: 12)
            erase { ctx.fill(cap.insetBy(dx: -1.2, dy: 0)) }
            ctx.addPath(CGPath(roundedRect: cap, cornerWidth: 1.6, cornerHeight: 1.6, transform: nil))
            ctx.fillPath()
            erase { line(CGPoint(x: cap.midX, y: 5.6), CGPoint(x: cap.midX, y: 12.4), 1) }

        case .island:
            // A record dropping out of the notch
            let bar = CGRect(x: 2.5, y: 14, width: 13, height: 3.5)
            let rc = CGPoint(x: 9, y: 7.3)
            ring(rc, 6, 1.5)
            dot(rc, 1.5)
            erase { ctx.fill(bar.insetBy(dx: -1, dy: -1.1)) }
            ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 1.6, cornerHeight: 1.6, transform: nil))
            ctx.fillPath()
        }
    }
}

/// Renders every icon design to a PNG to choose from: `Nightshift --icons out.png`
@MainActor
enum IconSheet {
    static func write(to path: String) -> Bool {
        _ = NSApplication.shared
        func bar(_ icon: MenuBarIcon, dark: Bool) -> some View {
            HStack(spacing: 14) {
                Image(systemName: "wifi")
                Image(nsImage: icon.image()).renderingMode(.template)
                Image(systemName: "battery.75")
            }
            .font(.system(size: 13))
            .foregroundStyle(dark ? Color.white : Color.black)
            .frame(width: 104, height: 24)
            .background(dark ? Color(white: 0.16) : Color(white: 0.90))
        }
        let content = HStack(spacing: 18) {
            ForEach(MenuBarIcon.allCases, id: \.rawValue) { icon in
                VStack(spacing: 10) {
                    Text(icon == .classic ? "now" : "\(icon.rawValue)").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    Image(nsImage: icon.image(scale: 4)).renderingMode(.template).foregroundStyle(.white)
                        .frame(width: 100, height: 76)
                    Text(icon.title).font(.system(size: 10)).foregroundStyle(Color(white: 0.7))
                    bar(icon, dark: true)
                    bar(icon, dark: false)
                }
            }
        }
        .padding(20)
        .background(Color(white: 0.10))

        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let tiff = renderer.nsImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
