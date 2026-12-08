import AppKit

/// The menu bar icon: a record with a small motion mark beside it, as if it has just been scratched.
/// Drawn in code as a template image, so it follows the menu bar's color and stays crisp at any scale.
enum MenuBarIcon {
    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setStrokeColor(NSColor.black.cgColor)

            // The record: a disc with a thin groove ring and a spindle hole, cut out with the even-odd rule
            let center = CGPoint(x: 7.3, y: 9)
            let record = CGMutablePath()
            for radius: CGFloat in [6.8, 4.9, 4.2, 1.4] {
                record.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            }
            ctx.addPath(record)
            ctx.fillPath(using: .evenOdd)

            // The motion mark: a small bracket just right of the record
            ctx.setLineWidth(1.3)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: 15.3, y: 5.4))
            ctx.addQuadCurve(to: CGPoint(x: 15.3, y: 12.6), control: CGPoint(x: 17, y: 9))
            ctx.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }
}
