import AppKit

/// The status bar sign: the hare of the app icon in one ink, in points of an 18 × 18 box, y down.
/// The parts carry the state: the head is the record lamp, the left ear is «я», the right one
/// «они». An ear stands while that voice is listened to and hangs otherwise.
enum MenuBarGlyph {
    enum Head {
        /// Not recording.
        case ring
        /// Recording.
        case solid
        /// Working: an open arc.
        case arc
    }

    private static let side: CGFloat = 18
    private static let center = CGPoint(x: 9, y: 11.9)
    private static let headRadius: CGFloat = 4.6
    private static let ringWidth: CGFloat = 1.4
    private static let earWidth: CGFloat = 2.3

    /// `me` and `them` say which ears stand. Without `color` the image is a template and
    /// the status bar inks it; with it the colour is baked in.
    static func image(
        me: Bool = true,
        them: Bool = true,
        head: Head,
        color: NSColor? = nil,
        label: String
    ) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            // A template keeps only the alpha, so its ink is any opaque colour.
            let ink = color?.cgColor ?? CGColor(gray: 0, alpha: 1)
            cg.setFillColor(ink)
            cg.setStrokeColor(ink)

            cg.setLineCap(.round)
            cg.setLineWidth(earWidth)
            addEar(to: cg, side: -1, stands: me)
            addEar(to: cg, side: 1, stands: them)
            cg.strokePath()
            // The ears end under the middle of the ring: cut at its outer edge they would leave a pale seam.
            let ringRadius = headRadius - ringWidth / 2
            cg.setBlendMode(.clear)
            cg.fillEllipse(in: box(center, ringRadius, ringRadius))
            cg.setBlendMode(.normal)

            cg.setLineCap(.butt)
            cg.setLineWidth(ringWidth)
            switch head {
            case .solid:
                cg.fillEllipse(in: box(center, headRadius, headRadius))
                // The eyes are real holes, so the bar shows through.
                cg.setBlendMode(.clear)
            case .ring:
                cg.strokeEllipse(in: box(center, ringRadius, ringRadius))
            case .arc:
                // Three quarters, clockwise on screen from the bottom to the right.
                cg.addArc(center: center, radius: ringRadius, startAngle: .pi / 2, endAngle: 2 * .pi, clockwise: false)
                cg.strokePath()
            }
            for x in [-1.8, 1.8] {
                cg.fillEllipse(in: box(CGPoint(x: center.x + x, y: 11.5), 0.85, 1.1))
            }
            return true
        }
        image.isTemplate = color == nil
        image.accessibilityDescription = label
        return image
    }

    /// `side` is -1 for the left ear and 1 for the right one.
    private static func addEar(to cg: CGContext, side: CGFloat, stands: Bool) {
        if stands {
            cg.move(to: CGPoint(x: center.x + side * 2.3, y: 7.6))
            cg.addLine(to: CGPoint(x: center.x + side * 3.9, y: 2.2))
        } else {
            cg.move(to: CGPoint(x: center.x + side * 2.6, y: 8.2))
            cg.addQuadCurve(
                to: CGPoint(x: center.x + side * 7.2, y: 11.8),
                control: CGPoint(x: center.x + side * 6.4, y: 6.6)
            )
        }
    }

    private static func box(_ center: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> CGRect {
        CGRect(x: center.x - rx, y: center.y - ry, width: 2 * rx, height: 2 * ry)
    }
}
