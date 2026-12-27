#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import PerchCore

final class NotchGeometryTests: XCTestCase {
    private let notched = NotchGeometry(screen: ScreenMetrics(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        notchHeight: 32, leftAreaWidth: 663, rightAreaWidth: 664, menuBarHeight: 33
    ))
    /// An external display placed to the left of and above the main one.
    private let external = NotchGeometry(screen: ScreenMetrics(
        frame: CGRect(x: -1920, y: 100, width: 1920, height: 1080),
        notchHeight: 0, leftAreaWidth: 0, rightAreaWidth: 0, menuBarHeight: 25
    ))

    func testClosedNotchCoversPhysicalNotchExactly() {
        let size = notched.closedSize(showsStrip: false)
        XCTAssertEqual(size, CGSize(width: 185, height: 32))
        XCTAssertEqual(notched.windowFrame(for: size), CGRect(x: 663, y: 950, width: 185, height: 32))
    }

    func testStripWidensBothSidesEqually() {
        let plain = notched.windowFrame(for: notched.closedSize(showsStrip: false))
        let strip = notched.windowFrame(for: notched.closedSize(showsStrip: true))
        XCTAssertEqual(plain.minX - strip.minX, 52)
        XCTAssertEqual(strip.maxX - plain.maxX, 52)
    }

    func testScreenWithoutNotchIsCenteredOnThatScreen() {
        let frame = external.windowFrame(for: external.closedSize(showsStrip: false))
        XCTAssertEqual(frame, CGRect(x: -1055, y: 1155, width: 190, height: 25))
    }

    func testHiddenMenuBarStillLeavesAHoverTarget() {
        var screen = external.screen
        screen.menuBarHeight = 0
        XCTAssertEqual(NotchGeometry(screen: screen).notchSize.height, 24)
    }

    func testOpenSizeStaysFlushWithTopAndFitsNarrowScreens() {
        XCTAssertEqual(notched.windowFrame(for: notched.openSize).maxY, 982)
        var screen = external.screen
        screen.frame.size.width = 500
        XCTAssertEqual(NotchGeometry(screen: screen).openSize.width, 500)
    }
}

final class NotchStateMachineTests: XCTestCase {
    private var machine = NotchStateMachine(openDelay: 0.1, closeDelay: 0.3)

    func testOpensOnlyAfterHoverDelay() {
        XCTAssertEqual(machine.tick(inside: true, held: false, now: 0), .closed)
        XCTAssertEqual(machine.tick(inside: true, held: false, now: 0.05), .closed)
        XCTAssertEqual(machine.tick(inside: true, held: false, now: 0.1), .open)
    }

    func testPassingOverResetsTheDelay() {
        machine.tick(inside: true, held: false, now: 0)
        machine.tick(inside: false, held: false, now: 0.05)
        XCTAssertEqual(machine.tick(inside: true, held: false, now: 0.12), .closed)
    }

    func testBriefSlipOutsideDoesNotClose() {
        machine.set(.open)
        machine.tick(inside: false, held: false, now: 1)
        machine.tick(inside: true, held: false, now: 1.2)
        XCTAssertEqual(machine.tick(inside: false, held: false, now: 1.35), .open)
        XCTAssertEqual(machine.tick(inside: false, held: false, now: 1.7), .closed)
    }

    func testStaysOpenWhileDraggingAFileOut() {
        machine.set(.open)
        machine.tick(inside: false, held: true, now: 0)
        XCTAssertEqual(machine.tick(inside: false, held: true, now: 10), .open)
        machine.tick(inside: false, held: false, now: 10.1)
        XCTAssertEqual(machine.tick(inside: false, held: false, now: 10.4), .closed)
    }

    func testDraggingAWindowAcrossDoesNotOpen() {
        machine.tick(inside: true, held: true, now: 0)
        XCTAssertEqual(machine.tick(inside: true, held: true, now: 5), .closed)
    }
}

final class ModuleSelectionTests: XCTestCase {
    func testTurningOffCurrentModuleMovesToFirstVisible() {
        var selection = ModuleSelection(enabled: [.media, .calendar, .shelf])
        selection.select(.shelf)
        selection.setEnabled(.shelf, false)
        XCTAssertEqual(selection.current, .media)
        XCTAssertEqual(selection.visible, [.media, .calendar])
    }

    func testTurningOffAnotherModuleKeepsCurrent() {
        var selection = ModuleSelection(enabled: [.media, .calendar, .shelf])
        selection.select(.shelf)
        selection.setEnabled(.media, false)
        XCTAssertEqual(selection.current, .shelf)
    }

    func testAllOffThenOneOnSelectsIt() {
        var selection = ModuleSelection(enabled: [])
        XCTAssertNil(selection.current)
        selection.select(.media)
        XCTAssertNil(selection.current)
        selection.setEnabled(.calendar, true)
        XCTAssertEqual(selection.current, .calendar)
    }
}

final class DismissTests: XCTestCase {
    func testStaysClosedUntilPointerLeaves() {
        var machine = NotchStateMachine()
        machine.set(.open)
        machine.dismiss()
        XCTAssertEqual(machine.tick(inside: true, held: false, now: 1), .closed)
        XCTAssertEqual(machine.tick(inside: true, held: false, now: 5), .closed)
        machine.tick(inside: false, held: false, now: 6)
        machine.tick(inside: true, held: false, now: 7)
        XCTAssertEqual(machine.tick(inside: true, held: false, now: 8), .open)
    }
}
