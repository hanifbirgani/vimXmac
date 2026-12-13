import AppKit
import CoreGraphics
import HintCore

struct Mark: Equatable {
    let code: String
    let rect: CGRect
}

private func hexColor(_ value: String) -> NSColor {
    let n = UInt32(value.dropFirst(), radix: 16) ?? 0xFFD54A
    return NSColor(
        srgbRed: CGFloat((n >> 16) & 255) / 255,
        green: CGFloat((n >> 8) & 255) / 255,
        blue: CGFloat(n & 255) / 255,
        alpha: 1
    )
}

final class HintView: NSView {
    override var isFlipped: Bool { true }
    var marks: [Mark] = []
    var grid = false
    var prefix = ""
    var message = ""
    var config = Config()
    private var cachedMarks: [Mark] = []
    private var cachedSize = CGSize.zero
    private var cachedFontSize = 0.0
    private var cachedGrid = false
    private var cachedRects: [CGRect] = []
    private func placements(font: NSFont) -> [CGRect] {
        if cachedMarks == marks, cachedSize == bounds.size, cachedFontSize == config.fontSize,
            cachedGrid == grid
        {
            return cachedRects
        }
        var occupied: [CGRect] = []
        for mark in marks {
            let size = (mark.code.uppercased() as NSString).size(withAttributes: [.font: font])
            let w = size.width + 10
            let h = size.height + 5
            let anchor = grid ? CGPoint(x: mark.rect.midX, y: mark.rect.midY) : mark.rect.origin
            let baseX = grid ? anchor.x - w / 2 : anchor.x
            let baseY = grid ? anchor.y - h / 2 : anchor.y
            func clamped(_ x: CGFloat, _ y: CGFloat) -> CGRect {
                CGRect(
                    x: min(max(0, x), max(0, bounds.width - w)),
                    y: min(max(0, y), max(0, bounds.height - h)),
                    width: w,
                    height: h
                )
            }
            var labelRect = clamped(baseX, baseY)
            if !grid {
                outer: for ring in 0...5 {
                    for (dx, dy) in [
                        (0, ring), (ring, 0), (0, -ring), (-ring, 0), (ring, ring), (-ring, ring),
                        (ring, -ring), (-ring, -ring),
                    ] {
                        let candidate = clamped(baseX + CGFloat(dx) * (w + 2), baseY + CGFloat(dy) * (h + 2))
                        if !occupied.contains(where: { $0.intersects(candidate.insetBy(dx: -1, dy: -1)) }) {
                            labelRect = candidate
                            break outer
                        }
                    }
                }
            }
            occupied.append(labelRect)
        }
        cachedMarks = marks
        cachedSize = bounds.size
        cachedFontSize = config.fontSize
        cachedGrid = grid
        cachedRects = occupied
        return occupied
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let font = NSFont.monospacedSystemFont(ofSize: CGFloat(config.fontSize), weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: hexColor(config.foreground),
        ]
        let bg = hexColor(config.background)
        let positions = placements(font: font)
        for (mark, labelRect) in zip(marks, positions) {
            guard mark.code.hasPrefix(prefix) else { continue }
            if grid {
                if mark.code.isEmpty {
                    bg.setFill()
                    mark.rect.fill()
                    continue
                }
                bg.withAlphaComponent(0.7).setStroke()
                let p = NSBezierPath(rect: mark.rect.insetBy(dx: 1, dy: 1))
                p.lineWidth = 2
                p.stroke()
            } else {
                let anchor = mark.rect.origin
                if abs(labelRect.midX - anchor.x) > labelRect.width
                    || abs(labelRect.midY - anchor.y) > labelRect.height
                {
                    bg.setStroke()
                    let line = NSBezierPath()
                    line.move(to: anchor)
                    line.line(to: CGPoint(x: labelRect.midX, y: labelRect.midY))
                    line.lineWidth = 1.2
                    line.stroke()
                }
            }
            let label = mark.code.uppercased() as NSString
            bg.setFill()
            NSBezierPath(roundedRect: labelRect, xRadius: 4, yRadius: 4).fill()
            NSColor.black.withAlphaComponent(0.55).setStroke()
            NSBezierPath(roundedRect: labelRect, xRadius: 4, yRadius: 4).stroke()
            label.draw(at: CGPoint(x: labelRect.minX + 5, y: labelRect.minY + 2), withAttributes: attrs)
        }
        if !message.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white,
            ]
            let size = (message as NSString).size(withAttributes: attrs)
            let rect = CGRect(
                x: max(4, (bounds.width - size.width - 24) / 2),
                y: max(4, bounds.height - 65),
                width: min(bounds.width - 8, size.width + 24),
                height: size.height + 14
            )
            NSColor.black.withAlphaComponent(0.86).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
            (message as NSString).draw(in: rect.insetBy(dx: 12, dy: 7), withAttributes: attrs)
        }
    }
}

final class Overlay {
    private var panels: [NSPanel] = []
    private var views: [HintView] = []
    private var displays: [Display] = []
    func show(marks: [Mark], grid: Bool = false, message: String, config: Config) {
        let current = Display.all()
        if panels.isEmpty || current.map(\.bounds) != displays.map(\.bounds)
            || current.map({ $0.screen.frame }) != displays.map({ $0.screen.frame })
        {
            hide()
            panels.removeAll()
            views.removeAll()
            displays = current
            for display in displays {
                let panel = NSPanel(
                    contentRect: display.screen.frame,
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered,
                    defer: false
                )
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.ignoresMouseEvents = true
                panel.hidesOnDeactivate = false
                panel.isReleasedWhenClosed = false
                panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
                panel.collectionBehavior = [
                    .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
                ]
                let view = HintView(frame: CGRect(origin: .zero, size: display.screen.frame.size))
                view.autoresizingMask = [.width, .height]
                panel.contentView = view
                panels.append(panel)
                views.append(view)
            }
        }
        for (i, display) in displays.enumerated() {
            let sx = display.screen.frame.width / display.bounds.width,
                sy = display.screen.frame.height / display.bounds.height
            let local = marks.filter { display.bounds.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
                .map { m in
                    Mark(
                        code: m.code,
                        rect: CGRect(
                            x: (m.rect.minX - display.bounds.minX) * sx,
                            y: (m.rect.minY - display.bounds.minY) * sy,
                            width: m.rect.width * sx,
                            height: m.rect.height * sy
                        )
                    )
                }
            let view = views[i]
            view.marks = local
            view.prefix = ""
            view.grid = grid
            view.message = message
            view.config = config
            view.needsDisplay = true
            if !panels[i].isVisible { panels[i].orderFrontRegardless() }
        }
    }
    func updatePrefix(_ prefix: String) {
        for view in views where view.prefix != prefix {
            view.prefix = prefix
            view.needsDisplay = true
        }
    }
    func hide() {
        panels.forEach { $0.orderOut(nil) }
        views.forEach {
            $0.marks = []
            $0.prefix = ""
            $0.message = ""
            $0.needsDisplay = true
        }
    }
}
