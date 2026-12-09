import AppKit

// Draws Nightshift's app icon (1024 x 1024) and the DMG window's background, in code, so they can be remade.
//   swift scripts/make-icon.swift icon out.png [ink|led|rim]
//   swift scripts/make-icon.swift dmg out.png [scale]
// The icon is the menu bar icon grown up, in the console's matte graphite finish.

let args = CommandLine.arguments
let orange = NSColor(red: 1.0, green: 0.42, blue: 0.21, alpha: 1)
let orangeDeep = NSColor(red: 0.93, green: 0.27, blue: 0.13, alpha: 1)
let offWhite = NSColor(white: 0.93, alpha: 1)

func render(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    draw(ctx.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

/// The icon, in the console's own finish: a matte graphite tile with a lit top edge, a record sitting in a
/// recessed well, a dark label with the deck's small orange light, and the scratch mark as an arc around the record
/// (concentric with it). `style`: "ink" (the mark in off-white), "led" (the mark lit orange, like a key's light)
/// or "rim" (no mark beside it: the platter's own position arc along the rim, as on the console).
func icon(style: String) -> NSBitmapImageRep {
    render(1024, 1024) { c in
        let space = CGColorSpaceCreateDeviceRGB()
        func gradient(_ colors: [NSColor], _ locations: [CGFloat]? = nil) -> CGGradient {
            CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray, locations: locations)!
        }
        // The tile: macOS's grid, 824 inside 1024, corner radius ~185, with a soft shadow
        let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: NSColor.black.withAlphaComponent(0.5).cgColor)
        c.addPath(shape); c.setFillColor(NSColor.black.cgColor); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(shape); c.clip()
        c.drawLinearGradient(gradient([NSColor(white: 0.235, alpha: 1), NSColor(white: 0.135, alpha: 1)]),
                             start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
        // Matte grain
        var seed: UInt32 = 12345
        for _ in 0..<26000 {
            seed = seed &* 1664525 &+ 1013904223
            let x = CGFloat(seed % 1024); seed = seed &* 1664525 &+ 1013904223
            let y = CGFloat(seed % 1024); seed = seed &* 1664525 &+ 1013904223
            c.setFillColor(NSColor(white: seed % 2 == 0 ? 1 : 0, alpha: 0.018).cgColor)
            c.fill(CGRect(x: x, y: y, width: 1.5, height: 1.5))
        }

        let R: CGFloat = style == "rim" ? 318 : 292
        let onRim = style == "rim"
        let center = CGPoint(x: onRim ? 512 : 512 - 0.15 * R, y: 512)
        func disc(_ r: CGFloat) -> CGRect { CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r) }
        // The well the record sits in: recessed, dark at the top edge, catching light at the bottom
        c.setFillColor(NSColor(white: 0.05, alpha: 1).cgColor)
        c.fillEllipse(in: disc(R + 16))
        c.saveGState()
        c.addEllipse(in: disc(R + 16)); c.clip()
        c.setStrokeColor(NSColor(white: 1, alpha: 0.10).cgColor); c.setLineWidth(3)
        c.addArc(center: center, radius: R + 14.5, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false); c.strokePath()
        c.restoreGState()
        // The record, with fine grooves and a sheen across them
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: NSColor.black.withAlphaComponent(0.8).cgColor)
        c.setFillColor(NSColor(white: 0.075, alpha: 1).cgColor)
        c.fillEllipse(in: disc(R))
        c.restoreGState()
        c.setLineWidth(1.4)
        var r: CGFloat = R * 0.66
        while r < R - 6 {
            c.setStrokeColor(NSColor(white: 1, alpha: 0.045).cgColor)
            c.strokeEllipse(in: disc(r))
            r += 5.5
        }
        c.saveGState()
        c.addEllipse(in: disc(R)); c.clip()
        c.drawLinearGradient(gradient([NSColor(white: 1, alpha: 0), NSColor(white: 1, alpha: 0.10), NSColor(white: 1, alpha: 0)], [0.38, 0.5, 0.62]),
                             start: CGPoint(x: center.x - R, y: center.y + R), end: CGPoint(x: center.x + R, y: center.y - R), options: [])
        c.restoreGState()
        // The label: dark graphite, a fine ring, the deck's orange light and the spindle
        let L = R * 0.40
        c.saveGState()
        c.addEllipse(in: disc(L)); c.clip()
        c.drawLinearGradient(gradient([NSColor(white: 0.20, alpha: 1), NSColor(white: 0.13, alpha: 1)]),
                             start: CGPoint(x: center.x, y: center.y + L), end: CGPoint(x: center.x, y: center.y - L), options: [])
        c.restoreGState()
        c.setStrokeColor(NSColor(white: 1, alpha: 0.10).cgColor); c.setLineWidth(2)
        c.strokeEllipse(in: disc(L - 1))
        let dot = CGPoint(x: center.x - L * 0.52, y: center.y - L * 0.30)
        c.saveGState()
        c.setShadow(offset: .zero, blur: 18, color: orange.withAlphaComponent(0.9).cgColor)
        c.setFillColor(orange.cgColor)
        c.fillEllipse(in: CGRect(x: dot.x - 11, y: dot.y - 11, width: 22, height: 22))
        c.restoreGState()
        c.setFillColor(offWhite.cgColor)
        c.fillEllipse(in: disc(10))

        // The scratch mark: an arc around the record, same centre, on its right
        let arcR = R + 70
        c.setLineCap(.round)
        c.setLineWidth(34)
        if onRim {
            // As on the console's platter: the position arc around the rim, in the record's own curve
            c.setLineWidth(16)
            c.setStrokeColor(offWhite.cgColor)
            c.addArc(center: center, radius: R + 1, startAngle: .pi * 0.5, endAngle: -.pi * 0.62, clockwise: true); c.strokePath()
        } else if style == "led" {
            c.saveGState()
            c.setShadow(offset: .zero, blur: 40, color: orange.withAlphaComponent(0.85).cgColor)
            c.setStrokeColor(orange.cgColor)
            c.addArc(center: center, radius: arcR, startAngle: -.pi * 0.26, endAngle: .pi * 0.26, clockwise: false); c.strokePath()
            c.restoreGState()
        } else {
            c.setStrokeColor(offWhite.cgColor)
            c.addArc(center: center, radius: arcR, startAngle: -.pi * 0.26, endAngle: .pi * 0.26, clockwise: false); c.strokePath()
        }
        c.restoreGState()
        // The lit top edge, as on the console's bodies
        c.saveGState()
        c.addPath(CGPath(roundedRect: tile.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 183, cornerHeight: 183, transform: nil))
        c.replacePathWithStrokedPath()
        c.clip()
        c.drawLinearGradient(gradient([NSColor(white: 1, alpha: 0.22), NSColor(white: 1, alpha: 0)]),
                             start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 512), options: [])
        c.restoreGState()
    }
}

/// The DMG window's background, 640 x 400 pt: the app on the left, Applications on the right, an arrow between
func dmgBackground(scale: CGFloat) -> NSBitmapImageRep {
    let w: CGFloat = 640, h: CGFloat = 400
    return render(Int(w * scale), Int(h * scale)) { c in
        c.scaleBy(x: scale, y: scale)
        let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                            colors: [NSColor(white: 0.19, alpha: 1).cgColor,
                                     NSColor(white: 0.11, alpha: 1).cgColor] as CFArray,
                            locations: [0, 1])!
        c.drawLinearGradient(bg, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])
        func text(_ s: String, _ y: CGFloat, size: CGFloat, color: NSColor, weight: NSFont.Weight = .regular) {
            let ps = NSMutableParagraphStyle(); ps.alignment = .center
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: ps]
            (s as NSString).draw(in: NSRect(x: 0, y: y, width: w, height: size * 1.5), withAttributes: a)
        }
        text("Nightshift", h - 70, size: 26, color: offWhite, weight: .semibold)
        text("Drag Nightshift into Applications", h - 100, size: 13, color: NSColor(white: 0.7, alpha: 1))
        // The arrow between the two icons (icons sit at x 170 and 470, y 210 from the top)
        let y = h - 210
        c.setStrokeColor(orange.cgColor)
        c.setLineWidth(5)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.move(to: CGPoint(x: 262, y: y)); c.addLine(to: CGPoint(x: 372, y: y)); c.strokePath()
        c.move(to: CGPoint(x: 352, y: y + 16)); c.addLine(to: CGPoint(x: 374, y: y)); c.addLine(to: CGPoint(x: 352, y: y - 16)); c.strokePath()
        text("Then open it from Applications. It lives in the menu bar and the notch.", 34, size: 11, color: NSColor(white: 0.5, alpha: 1))
    }
}

let rep: NSBitmapImageRep
switch args[1] {
case "icon": rep = icon(style: args.count > 3 ? args[3] : "ink")
default: rep = dmgBackground(scale: args.count > 3 ? CGFloat(Double(args[3]) ?? 1) : 1)
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
