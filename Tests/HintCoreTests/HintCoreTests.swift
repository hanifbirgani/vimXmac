import CoreGraphics
import Foundation
import XCTest

@testable import HintCore

final class HintCoreTests: XCTestCase {
    func testCodeCountsAndPrefixFreedom() {
        for n in [0, 1, 9, 10, 81, 82, 350, 1000] {
            let codes = HintCode.make(count: n, alphabet: "asdfghjkl")
            XCTAssertEqual(codes.count, n)
            XCTAssertEqual(Set(codes).count, n)
            XCTAssertLessThanOrEqual(Set(codes.map(\.count)).count, 1)
            XCTAssertEqual(codes, HintCode.make(count: n, alphabet: "asdfghjkl"))
        }
    }
    func testInput() {
        var input = HintInput(codes: ["aa", "as", "sa"])
        XCTAssertEqual(input.append("a"), .pending)
        XCTAssertEqual(input.append("z"), .invalid)
        XCTAssertEqual(input.prefix, "a")
        input.backspace()
        XCTAssertEqual(input.prefix, "")
        XCTAssertEqual(input.append("s"), .pending)
        XCTAssertEqual(input.append("a"), .selected(2))
    }
    func testGrid() {
        let r = CGRect(x: -300, y: -90, width: 900, height: 600)
        let cells = Grid.split(r)
        XCTAssertEqual(cells.count, 9)
        XCTAssertEqual(cells[0].origin, r.origin)
        XCTAssertEqual(cells[8].maxX, r.maxX, accuracy: 0.0001)
        XCTAssertEqual(cells[8].maxY, r.maxY, accuracy: 0.0001)
        XCTAssertEqual(cells.reduce(0) { $0 + $1.width * $1.height }, r.width * r.height, accuracy: 0.01)
    }
    func testGridStopsBeforeSubpointCells() {
        let region = CGRect(x: -3, y: -3, width: 3, height: 6)
        XCTAssertTrue(Grid.canRefine(region))
        XCTAssertTrue(Grid.split(region).allSatisfy { !Grid.canRefine($0) })
        XCTAssertFalse(Grid.canRefine(CGRect(x: 0, y: 0, width: 10, height: 2.9)))
        XCTAssertFalse(Grid.canRefine(CGRect(x: 0, y: 0, width: 2.9, height: 10)))
    }
    func testUncoveredWindowRegions() {
        let window = CGRect(x: -100, y: 0, width: 100, height: 100)
        let cover = CGRect(x: -80, y: 20, width: 60, height: 60)
        let regions = WindowVisibility.uncovered([window], by: cover)
        XCTAssertEqual(Set(regions.map(\.origin.x)), [-100, -80, -20])
        XCTAssertEqual(regions.count, 4)
        XCTAssertTrue(regions.allSatisfy { window.contains($0) && $0.intersection(cover).isEmpty })
        XCTAssertEqual(regions.reduce(0) { $0 + $1.width * $1.height }, 6400)
        XCTAssertTrue(WindowVisibility.uncovered(regions, by: window).isEmpty)
    }
    func testConfig() throws {
        let c = try Config.parse(
            "background = \"#FF0000\" # comment\nmax_hints = 100\nexcluded_apps = [\"com.apple.Terminal\"]\ninclude_system = false"
        )
        XCTAssertEqual(c.background, "#FF0000")
        XCTAssertEqual(c.maxHints, 100)
        XCTAssertEqual(c.excludedApps, ["com.apple.Terminal"])
        XCTAssertFalse(c.includeSystem)
        for bad in [
            "alphabet = \"aaaaaaaaa\"", "font_size = 99", "unknown = true",
            "include_system = true\ninclude_system = false", "background = \"#bad\"",
        ] { XCTAssertThrowsError(try Config.parse(bad)) }
    }

    func testWindowScope() throws {
        XCTAssertEqual(try Config.parse("").windowScope, .focused)
        XCTAssertEqual(try Config.parse("window_scope = \"focused\"").windowScope, .focused)
        XCTAssertEqual(try Config.parse("window_scope = \"systemwide\"").windowScope, .systemwide)
        XCTAssertThrowsError(try Config.parse("window_scope = \"all\""))
        XCTAssertThrowsError(try Config.parse("window_scope = systemwide"))
    }

    func testBundledConfigMatchesDefaults() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sample = packageRoot.appendingPathComponent("Resources/config.toml")
        let text = try String(contentsOf: sample, encoding: .utf8)
        XCTAssertEqual(try Config.parse(text), Config())
    }
}

extension HintCoreTests {
    func testEveryGeneratedCodeSelectsItsOwnIndex() {
        for count in [1, 26, 27, 350, 676, 677, 1000] {
            let codes = HintCode.make(count: count, alphabet: "asdfghjklqwertyuiopzxcvbnm")
            let template = HintInput(codes: codes)
            for (index, code) in codes.enumerated() {
                var input = template
                for (offset, key) in code.enumerated() {
                    XCTAssertEqual(input.append(key), offset == code.count - 1 ? .selected(index) : .pending)
                }
            }
        }
    }
    func testEmptyAndInvalidAlphabet() {
        XCTAssertEqual(HintCode.make(count: -1, alphabet: "ab"), [])
        XCTAssertEqual(HintCode.make(count: 4, alphabet: "aa"), [])
        XCTAssertEqual(HintCode.make(count: 4, alphabet: "a"), [])
        var input = HintInput(codes: [])
        XCTAssertEqual(input.append("a"), .invalid)
        input.backspace()
        XCTAssertEqual(input.prefix, "")
    }
    func testHeldHintKeyDoesNotRepeatOrLeak() {
        var gate = KeyGate()
        var decisions = 0
        var repeats = 0
        XCTAssertTrue(
            gate.down(
                42,
                repeating: false,
                decide: {
                    decisions += 1
                    return .consume
                },
                onRepeat: { repeats += 1 }
            )
        )
        for _ in 0..<20 {
            XCTAssertTrue(
                gate.down(
                    42,
                    repeating: true,
                    decide: {
                        decisions += 1
                        return .pass
                    },
                    onRepeat: { repeats += 1 }
                )
            )
        }
        XCTAssertEqual(decisions, 1)
        XCTAssertEqual(repeats, 0)
        XCTAssertTrue(gate.up(42))
        XCTAssertFalse(gate.up(42))
    }
    func testPassedKeyNeverInterceptedMidHold() {
        var gate = KeyGate()
        XCTAssertFalse(gate.down(12, repeating: false, decide: { .pass }, onRepeat: { XCTFail() }))
        XCTAssertFalse(
            gate.down(
                12,
                repeating: true,
                decide: {
                    XCTFail()
                    return .consume
                },
                onRepeat: { XCTFail() }
            )
        )
        XCTAssertFalse(gate.up(12))
    }
    func testScrollRepeatStopsOnModeExit() {
        var gate = KeyGate()
        var repeats = 0
        XCTAssertTrue(gate.down(4, repeating: false, decide: { .repeatable }, onRepeat: {}))
        XCTAssertTrue(
            gate.down(
                4,
                repeating: true,
                decide: {
                    XCTFail()
                    return .pass
                },
                onRepeat: { repeats += 1 }
            )
        )
        gate.stopRepeats()
        XCTAssertTrue(
            gate.down(
                4,
                repeating: true,
                decide: {
                    XCTFail()
                    return .pass
                },
                onRepeat: { repeats += 1 }
            )
        )
        XCTAssertEqual(repeats, 1)
        XCTAssertTrue(gate.up(4))
    }
    func testScrollEntryRepeatsUntilExternalCancellation() throws {
        let tap = KeyboardTap()
        var scrolling = false
        var steps = 0
        tap.canRepeat = { scrolling }
        tap.onKey = { [weak tap] _, repeating in
            if !repeating {
                tap?.stopRepeats()
                scrolling = true
            }
            steps += 1
            return true
        }
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 38, keyDown: true))
        XCTAssertTrue(tap.receive(type: .keyDown, event: event))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        XCTAssertTrue(tap.receive(type: .keyDown, event: event))
        XCTAssertEqual(steps, 2)
        tap.stopRepeats()
        XCTAssertTrue(tap.receive(type: .keyDown, event: event))
        XCTAssertEqual(steps, 2)
        XCTAssertTrue(tap.receive(type: .keyUp, event: event))
    }
    func testFreshKeyDownReplacesStaleState() {
        var gate = KeyGate()
        XCTAssertTrue(gate.down(7, repeating: false, decide: { .consume }, onRepeat: {}))
        XCTAssertFalse(gate.down(7, repeating: false, decide: { .pass }, onRepeat: {}))
        XCTAssertFalse(gate.up(7))
        XCTAssertTrue(gate.down(8, repeating: false, decide: { .consume }, onRepeat: {}))
        gate.reset()
        XCTAssertFalse(gate.up(8))
    }
    func testKeyGateIndependentKeys() {
        var gate = KeyGate()
        XCTAssertTrue(gate.down(1, repeating: false, decide: { .consume }, onRepeat: {}))
        XCTAssertFalse(gate.down(2, repeating: false, decide: { .pass }, onRepeat: {}))
        XCTAssertFalse(gate.up(2))
        XCTAssertTrue(gate.up(1))
    }
    func testRecursiveGridAtNegativeCoordinates() {
        var rect = CGRect(x: -1920, y: -1080, width: 1920, height: 1080)
        for _ in 0..<7 {
            let cells = Grid.split(rect)
            XCTAssertEqual(cells.count, 9)
            let center = cells[4]
            XCTAssertEqual(center.midX, rect.midX, accuracy: 0.00001)
            XCTAssertEqual(center.midY, rect.midY, accuracy: 0.00001)
            rect = center
        }
    }
    func testConfigRejectsMalformedInputs() {
        for bad in [
            "font_size = nan", "scan_seconds = inf", "max_hints = -1", "scroll_pixels = 1001",
            "excluded_apps = [\"a\",]", "alphabet = \"ABCDEFGHI\"", "background = \"#FFGGAA\"",
            "background = \"#+12345\"", "foreground = \"#-00000\"",
            "background = \"#Ａ12345\"",
            "include_system = maybe", "alphabet = \"asdfghjkl",
        ] {
            XCTAssertThrowsError(try Config.parse(bad), bad)
        }
    }
}
