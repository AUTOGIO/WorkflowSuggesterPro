import AppKit

/// Menu-bar template image: a black spark drawn at 18 points. Template rendering lets
/// AppKit tint it for light and dark menu bars.
enum MenuBarIcon {
    static let image: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.black.setFill()
        spark(center: NSPoint(x: 7.2, y: 8.0), outer: 5.6, waist: 1.35).fill()
        spark(center: NSPoint(x: 14.4, y: 14.2), outer: 2.5, waist: 0.6).fill()
        image.unlockFocus()
        image.isTemplate = true
        image.accessibilityDescription = "WorkflowSuggester Pro"
        return image
    }()

    private static func spark(center: NSPoint, outer: CGFloat, waist: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        let vertices: [(CGFloat, CGFloat)] = [
            (0, outer),
            (waist, waist),
            (outer, 0),
            (waist, -waist),
            (0, -outer),
            (-waist, -waist),
            (-outer, 0),
            (-waist, waist),
        ]
        for (index, vertex) in vertices.enumerated() {
            let point = NSPoint(x: center.x + vertex.0, y: center.y + vertex.1)
            if index == 0 {
                path.move(to: point)
            } else {
                path.line(to: point)
            }
        }
        path.close()
        return path
    }
}
