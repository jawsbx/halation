import CoreText
import XCTest
@testable import Halation

final class DisplayChooserTests: XCTestCase {
    let mac = Display(id: "mac", name: "Built-in Retina Display", isBuiltIn: true, frame: CGRect(x: 0, y: 0, width: 1512, height: 982))
    let sceptre = Display(id: "sceptre", name: "Sceptre F27", isBuiltIn: false, frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080))
    let tv = Display(id: "tv", name: "TV", isBuiltIn: false, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080))

    func testOpensOnTheSceptreWhenConnected() { XCTAssertEqual(DisplayChooser.pick(saved: nil, from: [mac, tv, sceptre]), sceptre) }
    func testOpensOnTheMacBookOtherwise() { XCTAssertEqual(DisplayChooser.pick(saved: nil, from: [tv, mac]), mac) }
    func testUsesTheDisplayYouPicked() { XCTAssertEqual(DisplayChooser.pick(saved: "mac", from: [mac, sceptre]), mac) }
    func testFallsBackWhenThePickedDisplayIsUnplugged() { XCTAssertEqual(DisplayChooser.pick(saved: "tv", from: [mac, sceptre]), sceptre) }
    func testClosedLidUsesWhatIsLeft() { XCTAssertEqual(DisplayChooser.pick(saved: "mac", from: [tv]), tv) }
    func testNoDisplays() { XCTAssertNil(DisplayChooser.pick(saved: "mac", from: [])) }
}

final class SettingsTests: XCTestCase {
    @MainActor func testRemembersTheDisplay() throws {
        let name = "halation-tests", store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        XCTAssertNil(Settings(store: store).displayID)
        Settings(store: store).displayID = "mac"
        XCTAssertEqual(Settings(store: store).displayID, "mac")
        Settings(store: store).displayID = nil
        XCTAssertNil(Settings(store: store).displayID)
    }
}

final class PermissionTests: XCTestCase {
    /// Without these, macOS refuses to even ask.
    func testExplainsBothPermissions() {
        for key in ["NSAppleEventsUsageDescription", "NSAudioCaptureUsageDescription"] { XCTAssertNotNil(Bundle.main.object(forInfoDictionaryKey: key), key) }
    }
}

final class FigtreeTests: XCTestCase {
    func testComesFromInsideTheApp() throws {
        let font = try XCTUnwrap(Figtree.ctFont(40, weight: 800))
        let url = try XCTUnwrap(CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL)
        XCTAssertTrue(url.path.contains("Halation.app/Contents/Resources"), url.path)
        XCTAssertNotNil(Bundle.main.url(forResource: "Figtree-OFL", withExtension: "txt"))
    }
    func testWeightChangesTheLetters() throws {
        func width(_ weight: CGFloat) throws -> CGFloat {
            let font = try XCTUnwrap(Figtree.ctFont(40, weight: weight))
            return CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(NSAttributedString(string: "Halation", attributes: [.init(kCTFontAttributeName as String): font])), []).width
        }
        XCTAssertGreaterThan(try width(900), try width(300) + 5)
    }
}

@MainActor final class RoomTests: XCTestCase {
    private func key(_ code: UInt16, _ text: String) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
    }

    /// Opens the real window for a moment on each connected display.
    func testCoversEachDisplayAndEscapeLeaves() throws {
        let saved = Settings.shared.displayID
        defer { Settings.shared.displayID = saved }
        let room = RoomController(model: RoomModel(link: FakeSpotifyLink(songs: []), listensToSound: false))
        room.open()
        defer { room.window.orderOut(nil); room.close() }
        room.set(.fullScreen)
        for display in Displays.connected() {
            room.choose(displayID: display.id)
            XCTAssertEqual(room.window.frame, display.frame, display.name)
            XCTAssertFalse(room.window.hasShadow)

            room.window.keyDown(with: try key(53, "\u{1b}"))
            XCTAssertFalse(room.isFullScreen)
            XCTAssertTrue(room.window.styleMask.contains(.titled))
            XCTAssertEqual(room.window.level, .normal)
            XCTAssertTrue(display.frame.contains(room.window.frame), "the window should stay on \(display.name)")

            room.setFullScreen(true)
            XCTAssertEqual(room.window.frame, display.frame, "back to full screen on \(display.name)")
        }
    }

    func testRoomIsPureBlackUntilDebugIsShown() throws {
        let room = RoomController(model: RoomModel(link: FakeSpotifyLink(songs: []), listensToSound: false))
        let view = try XCTUnwrap(room.window.contentView)
        view.frame = CGRect(x: 0, y: 0, width: 640, height: 360)
        func brightest() throws -> CGFloat {
            view.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            var most: CGFloat = 0
            for x in stride(from: 0, to: image.pixelsWide, by: 2) { for y in stride(from: 0, to: image.pixelsHigh, by: 2) {
                guard let c = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                most = max(most, c.redComponent, c.greenComponent, c.blueComponent)
            } }
            if let folder = ProcessInfo.processInfo.environment["SNAPSHOT_FOLDER"] { try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/room-\(room.debug.isShown ? "debug" : "black").png")) }
            return most
        }
        XCTAssertEqual(try brightest(), 0)
        room.window.keyDown(with: try key(2, "d"))
        XCTAssertTrue(room.debug.isShown)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertGreaterThan(try brightest(), 0.5)
    }
}
