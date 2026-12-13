import AppKit
import CoreGraphics
import HintCore

struct Shortcut: Equatable {
    let key: String
    let modifiers: CGEventFlags
    static let mask: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
    init(_ value: String) throws {
        let parts = value.lowercased().split(separator: "+", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard let last = parts.last,
            last == "space" || (last.count == 1 && "abcdefghijklmnopqrstuvwxyz0123456789".contains(last))
        else {
            throw NSError(
                domain: "vimXmac",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey: "Shortcut must end in space, an ASCII letter, or a digit."
                ]
            )
        }
        var flags: CGEventFlags = []
        for part in parts.dropLast() {
            let flag: CGEventFlags
            switch part {
            case "ctrl", "control": flag = .maskControl
            case "shift": flag = .maskShift
            case "cmd", "command": flag = .maskCommand
            case "alt", "option": flag = .maskAlternate
            default:
                throw NSError(
                    domain: "vimXmac",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Unknown shortcut modifier: \(part)"]
                )
            }
            guard !flags.contains(flag) else {
                throw NSError(
                    domain: "vimXmac",
                    code: 3,
                    userInfo: [NSLocalizedDescriptionKey: "Duplicate shortcut modifier"]
                )
            }
            flags.insert(flag)
        }
        guard !flags.intersection([.maskControl, .maskAlternate, .maskCommand]).isEmpty else {
            throw NSError(
                domain: "vimXmac",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "Global shortcuts require Control, Option, or Command."]
            )
        }
        key = last
        modifiers = flags
    }
    func matches(_ event: CGEvent) -> Bool {
        guard event.flags.intersection(Self.mask) == modifiers else { return false }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if key == "space" { return code == 49 }
        guard code != 49, let keyEvent = NSEvent(cgEvent: event) else { return false }
        if keyEvent.charactersIgnoringModifiers?.lowercased() == key { return true }
        return modifiers.contains(.maskShift) && keyEvent.characters(byApplyingModifiers: []) == key
    }
}

final class KeyboardTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var gate = KeyGate()
    var onKey: ((CGEvent, Bool) -> Bool)?
    var onInterrupted: (() -> Void)?
    var onPointer: (() -> Void)?
    var canRepeat: (() -> Bool)?
    func stopRepeats() { gate.stopRepeats() }
    var installed: Bool { port.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false }
    @discardableResult func start() -> Bool {
        if installed { return true }
        stop()
        let types: [CGEventType] = [.keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, context in
                    guard let context = context else { return Unmanaged.passUnretained(event) }
                    let listener = Unmanaged<KeyboardTap>.fromOpaque(context).takeUnretainedValue()
                    return listener.receive(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            )
        else { return false }
        port = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        guard let source = source else {
            stop()
            return false
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }
    func receive(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            gate.stopRepeats()
            onInterrupted?()
            if let port = port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        if type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown {
            if event.getIntegerValueField(.eventSourceUserData) != Mouse.signature { onPointer?() }
            return false
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp { return gate.up(code) }
        guard type == .keyDown else { return false }
        let repeating = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        // Run callbacks outside the gate mutation because mode changes stop held repeats.
        let handled = !repeating && onKey?(event, false) == true
        let repeatable = handled && canRepeat?() == true
        var repeatKey = false
        let consumed = gate.down(
            code,
            repeating: repeating,
            decide: {
                guard handled else { return .pass }
                return repeatable ? .repeatable : .consume
            },
            onRepeat: { repeatKey = true }
        )
        if repeatKey && canRepeat?() == true { _ = onKey?(event, true) }
        return consumed
    }
    func stop() {
        if let source = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port = port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        source = nil
        port = nil
        gate.reset()
    }
    deinit { stop() }
}

enum Mouse {
    static let signature: Int64 = 0x4B455948494E54
    static func send(_ type: CGEventType, at p: CGPoint, button: CGMouseButton = .left, count: Int64 = 1) {
        guard
            let e = CGEvent(
                mouseEventSource: nil,
                mouseType: type,
                mouseCursorPosition: p,
                mouseButton: button
            )
        else { return }
        e.flags = []
        e.setIntegerValueField(.eventSourceUserData, value: signature)
        e.setIntegerValueField(.mouseEventClickState, value: count)
        e.post(tap: .cghidEventTap)
    }
    static func click(_ p: CGPoint, right: Bool = false, double: Bool = false) {
        let button: CGMouseButton = right ? .right : .left
        let down: CGEventType = right ? .rightMouseDown : .leftMouseDown
        let up: CGEventType = right ? .rightMouseUp : .leftMouseUp
        send(.mouseMoved, at: p)
        send(down, at: p, button: button)
        send(up, at: p, button: button)
        if double {
            Thread.sleep(forTimeInterval: 0.045)
            send(down, at: p, count: 2)
            send(up, at: p, count: 2)
        }
    }
    static func drag(from a: CGPoint, to b: CGPoint, cancelled: () -> Bool) {
        guard !cancelled() else { return }
        var last = a
        send(.mouseMoved, at: a)
        send(.leftMouseDown, at: a)
        Thread.sleep(forTimeInterval: 0.08)
        defer { send(.leftMouseUp, at: last) }
        for step in 1...20 {
            guard !cancelled() else { break }
            let t = CGFloat(step) / 20
            last = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            send(.leftMouseDragged, at: last)
            Thread.sleep(forTimeInterval: 0.012)
        }
    }
    static func scroll(x: Int32, y: Int32, at point: CGPoint?) {
        guard
            let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 2,
                wheel1: y,
                wheel2: x,
                wheel3: 0
            )
        else { return }
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: signature)
        if let point = point { event.location = point }
        event.post(tap: .cghidEventTap)
    }
}
