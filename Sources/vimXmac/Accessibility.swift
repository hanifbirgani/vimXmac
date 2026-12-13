import AppKit
import ApplicationServices
import CoreGraphics
import HintCore

struct Target {
    let rect: CGRect
    let element: AXUIElement?
    let pid: pid_t?
    let role: String
    var point: CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }
}

private struct TargetGeometry: Hashable {
    let midX: Int
    let midY: Int
    let width: Int
    let height: Int

    init(_ rect: CGRect) {
        midX = Int(rect.midX.rounded())
        midY = Int(rect.midY.rounded())
        width = Int(rect.width.rounded())
        height = Int(rect.height.rounded())
    }
}

struct Display {
    let screen: NSScreen
    let bounds: CGRect
    static func all() -> [Display] {
        NSScreen.screens.map { screen in
            let number =
                screen.deviceDescription[
                    NSDeviceDescriptionKey("NSScreenNumber")
                ] as? NSNumber
            let bounds =
                number.map {
                    CGDisplayBounds(CGDirectDisplayID($0.uint32Value))
                } ?? screen.frame

            return Display(screen: screen, bounds: bounds)
        }
    }
}

enum AX {
    static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, name as CFString, &result)
        return status == .success ? result : nil
    }

    static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = value(element, name),
            CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return nil
        }

        return unsafeBitCast(value, to: AXUIElement.self)
    }
    static func children(
        _ element: AXUIElement,
        _ name: String,
        limit: Int
    ) -> [AXUIElement]? {
        guard limit > 0 else { return [] }

        var count: CFIndex = 0
        guard
            AXUIElementGetAttributeValueCount(
                element,
                name as CFString,
                &count
            ) == .success
        else {
            return nil
        }

        guard count > 0 else { return [] }

        var values: CFArray?
        guard
            AXUIElementCopyAttributeValues(
                element,
                name as CFString,
                0,
                min(count, limit),
                &values
            ) == .success
        else {
            return nil
        }

        return values as? [AXUIElement]
    }
    static func attributes(_ e: AXUIElement, _ names: [String]) -> [String: CFTypeRef] {
        var values: CFArray?
        guard
            AXUIElementCopyMultipleAttributeValues(
                e,
                names as CFArray,
                AXCopyMultipleAttributeOptions(rawValue: 0),
                &values
            ) == .success,
            let array = values as? [AnyObject], array.count == names.count
        else { return [:] }
        var result: [String: CFTypeRef] = [:]
        for (name, value) in zip(names, array) {
            // Per-attribute AX errors are returned as AXValue; callers validate types.
            result[name] = value
        }
        return result
    }
    static func string(_ element: AXUIElement, _ name: String) -> String? {
        value(element, name) as? String
    }

    static func bool(_ element: AXUIElement, _ name: String) -> Bool? {
        value(element, name) as? Bool
    }
    static func rect(_ element: AXUIElement) -> CGRect? {
        rect(
            position: value(element, "AXPosition"),
            size: value(element, "AXSize")
        )
    }

    static func rect(position: CFTypeRef?, size: CFTypeRef?) -> CGRect? {
        guard let position,
            let size,
            CFGetTypeID(position) == AXValueGetTypeID(),
            CFGetTypeID(size) == AXValueGetTypeID()
        else {
            return nil
        }

        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
            AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
            point.x.isFinite,
            point.y.isFinite,
            dimensions.width.isFinite,
            dimensions.height.isFinite,
            abs(point.x) < 1_000_000,
            abs(point.y) < 1_000_000,
            dimensions.width < 1_000_000,
            dimensions.height < 1_000_000,
            dimensions.width >= 2,
            dimensions.height >= 2
        else {
            return nil
        }

        return CGRect(origin: point, size: dimensions)
    }
    static func canPress(_ element: AXUIElement) -> Bool {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success,
            let actions = names as? [String]
        else {
            return false
        }

        return actions.contains("AXPress")
    }
    static func pid(_ e: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(e, &pid) == .success ? pid : nil
    }
    static func related(_ first: AXUIElement, _ second: AXUIElement) -> Bool {
        if CFEqual(first, second) {
            return true
        }

        func isAncestor(_ child: AXUIElement, of wanted: AXUIElement) -> Bool {
            var current = child
            for _ in 0..<5 {
                guard let parent = element(current, "AXParent"),
                    !CFEqual(parent, current)
                else {
                    break
                }

                if CFEqual(parent, wanted) {
                    return true
                }

                current = parent
            }

            return false
        }

        // The hit must be the target itself or one of its descendants.
        return isAncestor(second, of: first)
    }

    static func hit(_ point: CGPoint) -> AXUIElement? {
        var element: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(
            AXUIElementCreateSystemWide(),
            Float(point.x),
            Float(point.y),
            &element
        )

        return status == .success ? element : nil
    }
}

final class Scanner {
    private let actionable: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton",
        "AXPopUpButton", "AXMenuButton", "AXMenuBarItem", "AXMenuItem",
        "AXTextField", "AXTextArea", "AXComboBox", "AXSlider",
        "AXIncrementor", "AXDisclosureTriangle", "AXTab", "AXSwitch",
        "AXRow", "AXCell", "AXListItem", "AXDockItem",
        "AXToolbarButton", "AXSegmentedControl", "AXSearchField",
    ]

    private let containers: Set<String> = [
        "AXApplication", "AXWindow", "AXScrollArea", "AXWebArea",
        "AXGroup", "AXLayoutArea", "AXLayoutItem", "AXMenu", "AXMenuBar",
        "AXList", "AXTable", "AXOutline", "AXToolbar", "AXSplitGroup",
        "AXUnknown",
    ]

    func scan(
        frontPID: pid_t?,
        systemPIDs: [pid_t],
        excludedPIDs: Set<pid_t>,
        screens: [CGRect],
        config: Config,
        cancelled: () -> Bool
    ) -> [Target] {
        let deadline = ProcessInfo.processInfo.systemUptime + config.scanSeconds
        func active() -> Bool { !cancelled() && ProcessInfo.processInfo.systemUptime < deadline }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.12)
        var queue: [(element: AXUIElement, regions: [CGRect], depth: Int)] = []
        let front = frontPID.map(AXUIElementCreateApplication)
        // Focused popup menus can sit outside the window bounds. Only use them as a separate root when exposed.
        if active(), let front, let focused = AX.element(front, "AXFocusedUIElement"),
            ["AXMenu", "AXMenuItem"].contains(AX.string(focused, "AXRole") ?? "")
        {
            queue.append((focused, screens, 0))
        }
        if config.includeSystem {
            if active(), let front, let menu = AX.element(front, "AXMenuBar") {
                queue.append((menu, screens, 0))
            }
            for pid in systemPIDs where pid != frontPID && !excludedPIDs.contains(pid) {
                queue.append((AXUIElementCreateApplication(pid), screens, 0))
            }
        }
        if config.windowScope == .systemwide, active(),
            let windows = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
            ) as? [[String: Any]]
        {
            let statusLayer = CGWindowLevelForKey(.statusWindow)
            var covering: [CGRect] = []
            var axWindows: [pid_t: [(element: AXUIElement, frame: CGRect)]] = [:]
            for window in windows {
                guard active() else { break }
                guard let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                    let layer = window[kCGWindowLayer as String] as? Int32, (0..<statusLayer).contains(layer),
                    let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                    let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary), !frame.isEmpty,
                    (window[kCGWindowAlpha as String] as? Double ?? 1) > 0
                else { continue }
                var regions = screens.map { frame.intersection($0) }.filter { !$0.isEmpty }
                for cover in covering {
                    if regions.isEmpty { break }
                    regions = WindowVisibility.uncovered(regions, by: cover)
                }
                covering.append(frame)
                guard !regions.isEmpty, !excludedPIDs.contains(pid), !systemPIDs.contains(pid) else {
                    continue
                }
                if axWindows[pid] == nil {
                    let app = AXUIElementCreateApplication(pid)
                    var elements = AX.children(app, "AXWindows", limit: 1000) ?? []
                    if elements.isEmpty, pid == frontPID, active(),
                        let window = AX.element(app, "AXFocusedWindow") ?? AX.element(app, "AXMainWindow")
                    {
                        elements = [window]
                    }
                    axWindows[pid] = elements.compactMap { element in
                        guard active(), let frame = AX.rect(element), AX.bool(element, "AXMinimized") != true
                        else { return nil }
                        return (element, frame)
                    }
                }
                // Match by owner and bounds without inspecting window titles.
                if let index = axWindows[pid]?.firstIndex(where: {
                    $0.frame.insetBy(dx: -1, dy: -1).contains(frame)
                        && frame.insetBy(dx: -1, dy: -1).contains($0.frame)
                }), let match = axWindows[pid]?.remove(at: index) {
                    queue.append((match.element, regions, 0))
                }
            }
        } else if active(), let front,
            let window = AX.element(front, "AXFocusedWindow") ?? AX.element(front, "AXMainWindow")
        {
            let regions = AX.rect(window).map { frame in screens.map { frame.intersection($0) } } ?? screens
            queue.append((window, regions, 0))
        }
        var index = 0
        var visited: [CFHashCode: [AXUIElement]] = [:]
        var seen = Set<TargetGeometry>()
        var results: [Target] = []
        while index < queue.count && index < 3500 && results.count < config.maxHints && active() {
            let item = queue[index]
            index += 1
            let hash = CFHash(item.element)
            guard item.depth < 45, !(visited[hash]?.contains(where: { CFEqual($0, item.element) }) ?? false)
            else { continue }
            visited[hash, default: []].append(item.element)
            let names = ["AXRole", "AXHidden", "AXEnabled", "AXPosition", "AXSize"]
            var attrs = AX.attributes(item.element, names)
            if attrs.isEmpty {  // Some custom AX servers do not support batch queries.
                for name in names where active() { attrs[name] = AX.value(item.element, name) }
            }
            guard active() else { break }
            guard attrs["AXHidden"] as? Bool != true else { continue }
            let role = attrs["AXRole"] as? String ?? ""
            if role == "AXWindow" && AX.bool(item.element, "AXMinimized") == true { continue }
            if role == "AXMenu" && AX.bool(item.element, "AXVisible") == false { continue }
            let frame = AX.rect(position: attrs["AXPosition"], size: attrs["AXSize"])
            var regions = item.regions
            if role == "AXScrollArea", let frame = frame {
                regions = regions.map { $0.intersection(frame) }.filter { !$0.isEmpty }
            }
            guard !regions.isEmpty else { continue }
            let eligible = actionable.contains(role)
            if let frame = frame, attrs["AXEnabled"] as? Bool != false,
                eligible || !containers.contains(role), active()
            {
                let intersections = regions.lazy.map { frame.intersection($0) }
                let visibleRegions = intersections.filter { !$0.isNull && $0.width >= 3 && $0.height >= 3 }
                let visible = visibleRegions.max { lhs, rhs in
                    let lhsArea = lhs.width * lhs.height
                    let rhsArea = rhs.width * rhs.height
                    return lhsArea < rhsArea
                }
                if let r = visible {
                    let key = TargetGeometry(r)
                    // Probe custom roles for AXPress only after checking visibility and duplication.
                    if !seen.contains(key), active(), eligible || AX.canPress(item.element) {
                        seen.insert(key)
                        results.append(
                            Target(rect: r, element: item.element, pid: AX.pid(item.element), role: role)
                        )
                    }
                }
            }
            if queue.count < 6000, active() {
                let remaining = min(1000, 6000 - queue.count)
                let children =
                    AX.children(item.element, "AXVisibleChildren", limit: remaining)
                    ?? (active() ? AX.children(item.element, "AXChildren", limit: remaining) : nil) ?? []
                for child in children.prefix(remaining) { queue.append((child, regions, item.depth + 1)) }
            }
        }
        return results.sorted { a, b in
            if Int(a.rect.midY / 16) != Int(b.rect.midY / 16) { return a.rect.midY < b.rect.midY }
            if a.rect.midX != b.rect.midX { return a.rect.midX < b.rect.midX }
            if a.rect.midY != b.rect.midY { return a.rect.midY < b.rect.midY }
            return a.rect.width * a.rect.height < b.rect.width * b.rect.height
        }
    }
}
