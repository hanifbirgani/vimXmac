import AppKit
import Carbon.HIToolbox
import ApplicationServices
import CoreGraphics
import HintCore

private func menuBarTemplate(from artwork: NSImage) -> NSImage? {
    let pixels = 64
    let bounds = CGRect(x: 0, y: 0, width: pixels, height: pixels)
    var proposedRect = bounds
    let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard let source = artwork.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil),
        let bitmap = CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: pixels * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ),
        let data = bitmap.data
    else { return nil }
    bitmap.draw(source, in: bounds)

    // Keep dark details visible by retaining part of the original opacity in the template.
    let rgba = data.assumingMemoryBound(to: UInt8.self)
    for offset in stride(from: 0, to: pixels * pixels * 4, by: 4) {
        let luma = (54 * Int(rgba[offset]) + 183 * Int(rgba[offset + 1]) + 19 * Int(rgba[offset + 2])) / 256
        let alpha = (Int(rgba[offset + 3]) + 3 * luma) / 4
        rgba[offset] = 0
        rgba[offset + 1] = 0
        rgba[offset + 2] = 0
        rgba[offset + 3] = UInt8(alpha)
    }

    guard let image = bitmap.makeImage() else { return nil }
    let template = NSImage(cgImage: image, size: NSSize(width: 18, height: 18))
    template.accessibilityDescription = "vimXmac"
    template.isTemplate = true
    return template
}

private final class ScanToken {
    private let lock = NSLock()
    private var stopped = false
    func cancel() {
        lock.lock()
        stopped = true
        lock.unlock()
    }
    var cancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }
}

private enum Action: String {
    case click = "Click", double = "Double-click", right = "Right-click", hover = "Hover", focus = "Focus",
        continuous = "Continuous click", drag = "Drag"
}

private enum Mode {
    case idle
    case command
    case scanning
    case hints
    case grid
    case scroll
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let overlay = Overlay()
    private let keyboard = KeyboardTap()
    private let scanner = Scanner()
    private let worker = DispatchQueue(label: "local.vimXmac.accessibility", qos: .userInitiated)

    private var config = Config()
    private var hintShortcut = try! Shortcut("ctrl+space")
    private var commandShortcut = try! Shortcut("ctrl+shift+space")

    private var status: NSStatusItem!
    private var statusLine: NSMenuItem!
    private var permissionItem: NSMenuItem!
    private var timer: Timer?
    private var requestedInputMonitoring = false

    private var mode = Mode.idle
    private var action = Action.click
    private var token: ScanToken?
    private var targets: [Target] = []
    private var input = HintInput(codes: [])
    private var gridRegion: CGRect?
    private var gridHistory: [CGRect?] = []
    private var sourceTarget: Target?
    private var sourceApp: pid_t?
    private var scrollPoint: CGPoint?
    private var performing = false
    private var noticeID = 0
    private var actionToken: ScanToken?
    private var configURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/vimXmac/config.toml")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = status.button,
            let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
            let artwork = NSImage(contentsOf: url),
            let icon = menuBarTemplate(from: artwork)
        {
            button.image = icon
            button.imagePosition = .imageLeft
        }
        status.button?.toolTip = "vimXmac — keyboard navigation"
        let menu = NSMenu()
        menu.delegate = self
        statusLine = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
        menu.addItem(statusLine)
        menu.addItem(.separator())
        func add(_ title: String, _ selector: Selector, _ key: String = "") {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            item.target = self
            menu.addItem(item)
        }
        add("Show hints", #selector(menuHints))
        add("Command mode", #selector(menuCommands))
        add("Mouse grid", #selector(menuGrid))
        menu.addItem(.separator())
        permissionItem = NSMenuItem(title: "Grant Accessibility permission", action: #selector(requestAccess), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)
        add("Open configuration", #selector(openConfig))
        add("Reload configuration", #selector(reloadConfig))
        add("Keyboard guide", #selector(showGuide))
        menu.addItem(.separator())
        add("Quit vimXmac", #selector(quit), "q")
        status.menu = menu
        keyboard.onKey = { [weak self] event, repeating in self?.handle(event, repeating: repeating) ?? false
        }
        keyboard.onInterrupted = { [weak self] in self?.cancel() }
        keyboard.onPointer = { [weak self] in
            guard let self = self, self.mode != .idle || self.performing else { return }
            self.cancel()
        }
        keyboard.canRepeat = { [weak self] in self?.mode == .scroll }
        do {
            try prepareConfig()
            try loadConfig()
        } catch {
            NSLog("vimXmac configuration: %@", error.localizedDescription)
            notify(error.localizedDescription)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(appChanged(_:)),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        refreshPermission()
        let permissionTimer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            self?.refreshPermission()
        }
        RunLoop.main.add(permissionTimer, forMode: .common)
        timer = permissionTimer
        if !AXIsProcessTrusted() { requestAccess() }
    }
    private func prepareConfig() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: configURL.path),
            let url = Bundle.main.url(forResource: "config", withExtension: "toml")
        {
            try fm.copyItem(at: url, to: configURL)
        }
        if !fm.fileExists(atPath: configURL.path) {
            try
                "# vimXmac configuration\nhint_shortcut = \"ctrl+space\"\ncommand_shortcut = \"ctrl+shift+space\"\n"
                .write(to: configURL, atomically: true, encoding: .utf8)
        }
    }
    private func loadConfig() throws {
        let candidate = try Config.parse(String(contentsOf: configURL, encoding: .utf8))
        let a = try Shortcut(candidate.hintShortcut)
        let b = try Shortcut(candidate.commandShortcut)
        guard a != b else {
            throw NSError(
                domain: "vimXmac",
                code: 5,
                userInfo: [NSLocalizedDescriptionKey: "Hint and command shortcuts must differ."]
            )
        }
        cancel()
        config = candidate
        hintShortcut = a
        commandShortcut = b
    }
    @objc private func reloadConfig() {
        do {
            try loadConfig()
            notify("Configuration reloaded")
        } catch { notify(error.localizedDescription) }
    }
    @objc private func openConfig() {
        do {
            try prepareConfig()
            NSWorkspace.shared.open(configURL)
        } catch { notify(error.localizedDescription) }
    }
    @objc private func requestAccess() {
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        } else if !keyboard.installed && !CGPreflightListenEventAccess() {
            requestedInputMonitoring = true
            _ = CGRequestListenEventAccess()
        }
        refreshPermission()
    }
    func menuWillOpen(_ menu: NSMenu) {
        refreshPermission()
    }

    private func refreshPermission() {
        let trusted = AXIsProcessTrusted()
        let secure = IsSecureEventInputEnabled()
        if secure && (mode != .idle || performing) { cancel() }
        if trusted {
            if !keyboard.installed {
                cancel()
                _ = keyboard.start()
            }
        } else if keyboard.installed || mode != .idle || performing {
            cancel()
            keyboard.stop()
        }
        let ready = trusted && keyboard.installed
        permissionItem.isHidden = ready
        if ready {
            statusLine.title = secure ? "Paused during Secure Input" : "Ready · \(config.hintShortcut)"
        } else if !trusted {
            statusLine.title = "Accessibility permission required"
            permissionItem.title = "Grant Accessibility permission"
        } else if !CGPreflightListenEventAccess() {
            statusLine.title = "Input Monitoring permission required"
            permissionItem.title = "Grant Input Monitoring permission"
        } else {
            statusLine.title = "Keyboard listener unavailable"
            permissionItem.title = "Retry keyboard listener"
        }
        if let button = status.button {
            let glyph = button.image == nil ? "⌨" : ""
            button.title = ready ? glyph : glyph + "!"
        }
        if trusted && !ready && !requestedInputMonitoring && !CGPreflightListenEventAccess() {
            requestedInputMonitoring = true
            _ = CGRequestListenEventAccess()
        }
    }
    @objc private func appChanged(_ notification: Notification) {
        if mode != .idle || performing { cancel() }
    }
    @objc private func menuHints() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.begin(.click) }
    }
    @objc private func menuCommands() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.commands() }
    }
    @objc private func menuGrid() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            self.cancel()
            self.startGrid(action: .click)
        }
    }
    @objc private func showGuide() {
        let alert = NSAlert()
        alert.messageText = "vimXmac keyboard guide"
        alert.informativeText =
            "\(config.hintShortcut): click hints\n\(config.commandShortcut): command mode\n\nf click · F double-click · r right-click\nv hover · t focus · c continuous · d drag\nm mouse grid · M right-click grid\ns scroll · h/j/k/l scroll · i insert/exit\nEsc cancel · Backspace undo hint prefix\nGrid: select cells repeatedly, Return clicks the selected region center.\nScroll: g then g / G, Ctrl-d/u, h/j/k/l."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    @objc private func quit() {
        cancel()
        NSApp.terminate(nil)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        cancel()
        guard performing else { return .terminateNow }
        worker.async { DispatchQueue.main.async { sender.reply(toApplicationShouldTerminate: true) } }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        cancel()
        keyboard.stop()
    }
    private func cancel() {
        noticeID += 1
        keyboard.stopRepeats()
        actionToken?.cancel()
        token?.cancel()
        token = nil
        mode = .idle
        targets = []
        input = HintInput(codes: [])
        gridRegion = nil
        gridHistory = []
        sourceTarget = nil
        sourceApp = nil
        scrollPoint = nil
        overlay.hide()
    }
    private func notify(_ message: String) {
        noticeID += 1
        let id = noticeID
        overlay.show(marks: [], message: message, config: config)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self, self.noticeID == id, self.mode == .idle else { return }
            self.overlay.hide()
        }
    }
    private func inputAvailable() -> Bool {
        keyboard.installed && AXIsProcessTrusted() && !IsSecureEventInputEnabled()
    }
    private func allowed() -> Bool {
        guard !performing, inputAvailable() else { return false }
        if let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
            config.excludedApps.contains(id)
        {
            return false
        }
        return true
    }
    private func commands() {
        guard allowed() else { return }
        cancel()
        mode = .command
        overlay.show(
            marks: [],
            message:
                "COMMAND · f click · F double · r right · v hover · t focus · c repeat · d drag · m grid · s scroll · Esc",
            config: config
        )
    }
    private func begin(_ requested: Action, preserveDrag: Bool = false) {
        guard allowed() else { return }
        if !preserveDrag {
            cancel()
        } else {
            token?.cancel()
            overlay.hide()
        }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        action = requested
        sourceApp = frontPID
        mode = .scanning
        let scan = ScanToken()
        token = scan
        let apps = NSWorkspace.shared.runningApplications
        let systemPIDs = apps.filter {
            ["com.apple.dock", "com.apple.systemuiserver", "com.apple.controlcenter"].contains(
                $0.bundleIdentifier ?? ""
            )
        }.map(\.processIdentifier)
        let excludedPIDs = Set(
            apps.filter { config.excludedApps.contains($0.bundleIdentifier ?? "") }.map(\.processIdentifier)
        )
        let screens = Display.all().map(\.bounds)
        let cfg = config
        overlay.show(marks: [], message: "Finding elements… · Esc cancel", config: config)
        worker.async { [weak self] in
            guard let self = self, !scan.cancelled else { return }
            let started = ProcessInfo.processInfo.systemUptime
            let found = self.scanner.scan(
                frontPID: frontPID,
                systemPIDs: systemPIDs,
                excludedPIDs: excludedPIDs,
                screens: screens,
                config: cfg,
                cancelled: { scan.cancelled }
            )
            if ProcessInfo.processInfo.environment["VIMXMAC_DEBUG"] == "1" {
                NSLog(
                    "vimXmac scan: %d targets, %.1f ms, cancelled=%@",
                    found.count,
                    (ProcessInfo.processInfo.systemUptime - started) * 1000,
                    scan.cancelled ? "yes" : "no"
                )
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.token === scan, !scan.cancelled, self.mode == .scanning else {
                    return
                }
                if found.isEmpty {
                    self.startGrid(action: requested, preserveDrag: true)
                    return
                }
                self.targets = found
                self.input = HintInput(codes: HintCode.make(count: found.count, alphabet: cfg.alphabet))
                self.mode = .hints
                self.render()
            }
        }
    }
    private func render() {
        let marks = zip(input.codes, targets).map { Mark(code: $0.0, rect: $0.1.rect) }
        let label =
            action == .drag
            ? (sourceTarget == nil ? "DRAG: source" : "DRAG: destination") : action.rawValue.uppercased()
        let message =
            mode == .grid
            ? "\(label) GRID · refine with letters · Return confirms · Esc"
            : "\(label) · \(targets.count) hints · type label · Esc · Tab grid"
        overlay.show(marks: marks, grid: mode == .grid, message: message, config: config)
    }
    private func startGrid(action requested: Action, preserveDrag: Bool = false) {
        guard allowed() else { return }
        if !preserveDrag {
            cancel()
        } else {
            token?.cancel()
            token = nil
            overlay.hide()
        }
        action = requested
        sourceApp = NSWorkspace.shared.frontmostApplication?.processIdentifier
        mode = .grid
        gridRegion = nil
        gridHistory = []
        setGrid()
    }
    private func setGrid() {
        if let region = gridRegion, !Grid.canRefine(region) {
            targets = []
            input = HintInput(codes: [])
            overlay.show(
                marks: [Mark(code: "", rect: region)], grid: true,
                message: "\(action.rawValue) · Return confirms · Backspace zooms out · Esc", config: config
            )
            return
        }
        let regions = gridRegion.map { Grid.split($0) } ?? Display.all().flatMap { Grid.split($0.bounds) }
        targets = regions.map { Target(rect: $0, element: nil, pid: nil, role: "Grid") }
        input = HintInput(codes: HintCode.make(count: targets.count, alphabet: config.alphabet))
        render()
    }
    private func select(_ index: Int) {
        guard targets.indices.contains(index) else { return }
        let target = targets[index]
        if mode == .grid {
            gridHistory.append(gridRegion)
            gridRegion = target.rect
            setGrid()
            return
        }
        choose(target)
    }
    private func validate(_ t: Target) -> Bool {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.12)
        guard let element = t.element else { return true }
        guard AX.bool(element, "AXEnabled") != false, AX.bool(element, "AXHidden") != true,
            let frame = AX.rect(element), frame.contains(t.point), let hit = AX.hit(t.point),
            let pid = t.pid, AX.pid(hit) == pid
        else { return false }
        return AX.related(element, hit)
    }
    private func choose(_ target: Target) {
        let requested = action
        if requested == .drag, sourceTarget == nil {
            sourceTarget = target
            if mode == .grid {
                startGrid(action: .drag, preserveDrag: true)
            } else {
                begin(.drag, preserveDrag: true)
            }
            return
        }
        let source = sourceTarget
        let appPID = sourceApp
        let cfg = config
        cancel()
        performing = true
        let execution = ScanToken()
        actionToken = execution
        worker.async { [weak self] in
            guard let self = self else { return }
            func canDispatch() -> Bool {
                !execution.cancelled && DispatchQueue.main.sync {
                    self.inputAvailable() && NSWorkspace.shared.frontmostApplication?.processIdentifier == appPID
                } && !execution.cancelled
            }
            let mayPress =
                (requested == .click || requested == .continuous) && cfg.preferAXPress
                && !["AXRow", "AXCell", "AXTextField", "AXTextArea", "AXListItem"].contains(target.role)
            let canPress = !execution.cancelled && mayPress && target.element.map(AX.canPress) == true
            var failure: String?
            if execution.cancelled { /* cancelled before validation */
            } else if !self.validate(target) || (source.map { !self.validate($0) } ?? false) {
                failure = "Element changed or is hidden. Reopen hints, or use the grid."
            } else if canDispatch() {
                switch requested {
                case .click, .continuous:
                    if canPress, let element = target.element {
                        let result = AXUIElementPerformAction(element, "AXPress" as CFString)
                        if result == .actionUnsupported {
                            if !execution.cancelled && self.validate(target) && canDispatch() {
                                Mouse.click(target.point)
                            } else {
                                failure = "Target changed before fallback click."
                            }
                        } else if result != .success {
                            failure = "Accessibility action did not confirm success. Try grid mode."
                        }
                    } else {
                        Mouse.click(target.point)
                    }
                case .double: Mouse.click(target.point, double: true)
                case .right: Mouse.click(target.point, right: true)
                case .hover: Mouse.send(.mouseMoved, at: target.point)
                case .focus:
                    if let element = target.element {
                        let result = AXUIElementSetAttributeValue(
                            element,
                            "AXFocused" as CFString,
                            kCFBooleanTrue
                        )
                        if result == .attributeUnsupported || result == .notImplemented {
                            if !execution.cancelled && self.validate(target) && canDispatch() {
                                Mouse.click(target.point)
                            } else {
                                failure = "Target changed before fallback click."
                            }
                        } else if result != .success {
                            failure = "Focus action did not confirm success. Try grid mode."
                        }
                    } else {
                        Mouse.click(target.point)
                    }
                case .drag:
                    if let source = source {
                        Mouse.drag(from: source.point, to: target.point, cancelled: { execution.cancelled })
                    }
                }
            } else {
                failure = "Action cancelled: active app or permission changed."
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.performing = false
                self.actionToken = nil
                guard !execution.cancelled else { return }
                if let failure = failure {
                    self.notify(failure)
                } else if requested == .continuous,
                    NSWorkspace.shared.frontmostApplication?.processIdentifier == appPID
                {
                    self.begin(.continuous)
                }
            }
        }
    }
    private var gPending = false
    private func enterScroll() {
        cancel()
        mode = .scroll
        gPending = false
        scrollPoint = CGEvent(source: nil)?.location
        overlay.show(
            marks: [],
            message: "SCROLL · h j k l · Ctrl-d/u · gg/G · Esc · scroll at pointer",
            config: config
        )
    }
    private func scroll(_ key: String, control: Bool) {
        let n = Int32(config.scrollPixels)
        if key != "g" { gPending = false }
        switch key {
        case "j": Mouse.scroll(x: 0, y: -n, at: scrollPoint)
        case "k": Mouse.scroll(x: 0, y: n, at: scrollPoint)
        case "h": Mouse.scroll(x: n, y: 0, at: scrollPoint)
        case "l": Mouse.scroll(x: -n, y: 0, at: scrollPoint)
        case "d" where control: Mouse.scroll(x: 0, y: -n * 5, at: scrollPoint)
        case "u" where control: Mouse.scroll(x: 0, y: n * 5, at: scrollPoint)
        case "g":
            if gPending {
                Mouse.scroll(x: 0, y: 100_000, at: scrollPoint)
                gPending = false
            } else {
                gPending = true
            }
        case "G": Mouse.scroll(x: 0, y: -100_000, at: scrollPoint)
        default: break
        }
    }
    private func handle(_ event: CGEvent, repeating: Bool) -> Bool {
        if mode != .idle && !inputAvailable() {
            cancel()
            return false
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let isCommandShortcut = !repeating && commandShortcut.matches(event)
        if isCommandShortcut || (!repeating && hintShortcut.matches(event)) {
            if performing {
                cancel()
                return true
            }
            guard allowed() else { return false }
            if mode != .idle { cancel() } else if isCommandShortcut { commands() } else { begin(.click) }
            return true
        }
        if code == 53 && performing {
            cancel()
            return true
        }
        guard mode != .idle else { return false }
        if code == 53 {
            cancel()
            return true
        }
        let flags = event.flags.intersection(Shortcut.mask)
        let key = NSEvent(cgEvent: event)?.charactersIgnoringModifiers ?? ""
        // Real command shortcuts exit navigation and are passed through to the active app.
        if flags.contains(.maskCommand) || flags.contains(.maskAlternate)
            || (flags.contains(.maskControl) && !(mode == .scroll && ["d", "u"].contains(key.lowercased())))
        {
            cancel()
            return false
        }
        if repeating && (mode != .scroll || !["h", "j", "k", "l", "d", "u"].contains(key.lowercased())) {
            return true
        }
        switch mode {
        case .idle: return false
        case .scanning: if code == 48 { startGrid(action: action, preserveDrag: true) }
        case .command:
            switch key {
            case "f": begin(.click)
            case "F": begin(.double)
            case "r": begin(.right)
            case "v": begin(.hover)
            case "t": begin(.focus)
            case "c": begin(.continuous)
            case "d": begin(.drag)
            case "m": startGrid(action: .click)
            case "M": startGrid(action: .right)
            case "s": enterScroll()
            case "h", "j", "k", "l":
                enterScroll()
                scroll(key, control: false)
            case "i": cancel()
            default: NSSound.beep()
            }
        case .scroll: if key == "i" { cancel() } else { scroll(key, control: flags.contains(.maskControl)) }
        case .hints, .grid:
            if code == 48 && mode == .hints {
                startGrid(action: action, preserveDrag: true)
            } else if code == 51 {
                if !input.prefix.isEmpty {
                    input.backspace()
                    overlay.updatePrefix(input.prefix)
                } else if mode == .grid, !gridHistory.isEmpty {
                    gridRegion = gridHistory.removeLast()
                    setGrid()
                }
            } else if (code == 36 || code == 76) && mode == .grid {
                if let r = gridRegion {
                    choose(Target(rect: r, element: nil, pid: nil, role: "Grid"))
                } else {
                    NSSound.beep()
                }
            } else if let ch = key.lowercased().first, key.count == 1 {
                switch input.append(ch) {
                case .pending: overlay.updatePrefix(input.prefix)
                case .selected(let i): select(i)
                case .invalid: NSSound.beep()
                }
            }
        }
        return true
    }
}
