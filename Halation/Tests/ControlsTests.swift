import ApplicationServices
import SwiftUI
import XCTest
@testable import Halation

/// Remembers what was sent, and answers only when told to.
private final class QuietLink: SpotifyLink, @unchecked Sendable {
    let readings: AsyncStream<SpotifyState>, output: AsyncStream<SpotifyState>.Continuation
    var sent: [SpotifyCommand] = [], asked = 0
    init() { (readings, output) = AsyncStream.makeStream() }
    func start() {}
    func stop() {}
    func askPermission() { asked += 1 }
    func send(_ command: SpotifyCommand) { sent.append(command) }
}

@MainActor final class ControlsTests: XCTestCase {
    private var stores: [String] = []
    override func tearDown() async throws { for name in stores { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) } }

    private func item(_ state: PlayState = .playing, id: String = "spotify:track:1", position: Double = 10) -> SpotifyState {
        .item(NowPlaying(id: id, title: "Soft Heat", artist: "", album: "", albumArtist: "", length: 200, state: state, position: position, readAt: MacClock.now()))
    }
    private func made(setup: Bool = false, saves: Bool = true) throws -> (Controls, QuietLink, UserDefaults) {
        let name = "halation-tests", store = try XCTUnwrap(UserDefaults(suiteName: name)), link = QuietLink(); stores.append(name)
        store.removePersistentDomain(forName: name)
        let settings = Settings(store: store), shelf = LyricShelf(wait: .zero, settings: settings, saved: { _ in .init() }, find: { _ in .init() })
        let controls = Controls(model: RoomModel(link: link, listensToSound: false, lyrics: shelf, settings: settings, needsSetup: setup, savesSetup: saves))
        controls.hasVoiceOver = { false }
        return (controls, link, store)
    }

    func testBarLeavesAfterThreeSeconds() throws {
        let (controls, _, _) = try made()
        controls.touch(now: 100); XCTAssertFalse(controls.isShown, "nothing to control yet")
        controls.model.take(item()); controls.touch(now: 100); XCTAssertTrue(controls.isShown)
        controls.check(now: 102.9); XCTAssertTrue(controls.isShown); controls.check(now: 103.1); XCTAssertFalse(controls.isShown)
        controls.model.take(item(.paused)); controls.check(now: 500); XCTAssertTrue(controls.isShown, "stays while paused")
        controls.model.take(item()); controls.check(now: 500); XCTAssertFalse(controls.isShown)
        controls.tab(back: false); controls.check(now: 1e9); XCTAssertTrue(controls.isShown, "stays while the keyboard is on it")
        controls.clicked(); controls.check(now: 1e9); XCTAssertNil(controls.focus); XCTAssertFalse(controls.isShown)
        controls.hasVoiceOver = { true }; controls.check(now: 1e9); XCTAssertTrue(controls.isShown, "VoiceOver can always find it")
    }

    func testPlayButtonAnswersAtOnce() throws {
        let (controls, link, _) = try made(), model = controls.model
        model.take(item()); model.playPause(now: 10)
        XCTAssertEqual(model.shownState, .paused); XCTAssertEqual(link.sent, [.pause])
        model.take(item()); XCTAssertEqual(model.shownState, .paused, "an old reading doesn't flick it back")
        model.playPause(now: 10.2); XCTAssertEqual(model.shownState, .playing); XCTAssertEqual(link.sent, [.pause, .play])
        model.playPause(now: 10.4); model.take(item(.paused)); XCTAssertEqual(model.shownState, .paused)
        model.take(item()); XCTAssertEqual(model.shownState, .playing, "Spotify has the last word")
        model.playPause(now: 20); model.forgetOldPress(now: 22); XCTAssertEqual(model.shownState, .playing, "Spotify never agreed")
        model.playPause(now: 30); model.take(item(id: "spotify:track:2")); XCTAssertEqual(model.shownState, .playing, "a new song starts afresh")
    }

    func testTuneChangesApplyAndAreRemembered() throws {
        let (controls, _, store) = try made(), settings = controls.settings
        controls.displays = [Display(id: "a", name: "Built-in Retina Display", isBuiltIn: true, frame: .zero), Display(id: "b", name: "Sceptre F27", isBuiltIn: false, frame: .zero)]; controls.displayID = "a"
        var display: String?; controls.chooseDisplay = { display = $0 }
        XCTAssertEqual(controls.rows.map(\.title), ["Scene", "Light", "Marks", "Lyrics", "Other covers", "Display", "Show as"]); XCTAssertEqual(controls.rows[5].options, ["MacBook", "Sceptre"]); XCTAssertEqual(controls.rows.last?.options, ["Full screen", "Window", "Wallpaper"])
        for row in controls.rows { XCTAssertEqual(row.selected, 0, row.title); row.pick(1) }
        XCTAssertEqual(controls.model.choice, .cover); XCTAssertEqual(display, "b")
        controls.setGlow(9); XCTAssertEqual(settings.glow, 1.5); controls.setGlow(-1); XCTAssertEqual(settings.glow, 0); controls.setGlow(1); controls.adjust(.glow, -1)
        let again = Settings(store: store)
        XCTAssertEqual(again.lightMode, .drift); XCTAssertEqual(again.marks, .light); XCTAssertEqual(again.lyricStyle, .pop); XCTAssertFalse(again.showsOtherCovers); XCTAssertEqual(again.glow, 0.95, accuracy: 0.001)
    }

    /// The panel must notice changes made from the menu or a key.
    func testSettingsTellTheScreen() throws {
        let (controls, _, _) = try made()
        nonisolated(unsafe) var told = 0
        withObservationTracking { _ = controls.rows } onChange: { told += 1 }
        controls.settings.marks = .off
        XCTAssertEqual(told, 1)
    }

    // MARK: Permissions

    func testSetupAsksOnlyWhenPressed() throws {
        let (controls, link, store) = try made(setup: true), model = controls.model
        var opened: [Fix] = []; model.open = { opened.append($0) }
        model.pretendBeatState = .off
        XCTAssertFalse(controls.showsSetup, "nothing until Spotify's first answer"); XCTAssertEqual(controls.spots, [])
        model.take(.closed); XCTAssertTrue(controls.showsSetup); XCTAssertEqual(controls.spots, [.allowSpotify]); controls.press(.allowSpotify); XCTAssertEqual(opened, [.openSpotify])
        model.take(.notAsked); XCTAssertEqual(link.asked, 0, "never asks by itself"); XCTAssertNil(controls.finishTitle)
        controls.press(.allowSpotify); XCTAssertEqual(link.asked, 1)
        model.take(.refused); controls.press(.allowSpotify); XCTAssertEqual(opened, [.openSpotify, .openAutomationSettings])
        model.take(.nothing); XCTAssertEqual(controls.setupSpotify.status, "Allowed"); XCTAssertEqual(controls.spots, [.allowAudio, .finish])
        XCTAssertFalse(model.followsBeat); XCTAssertEqual(controls.finishTitle, "Continue without the beat")
        controls.press(.allowAudio); XCTAssertTrue(model.followsBeat); XCTAssertEqual(controls.setupAudio.status, "Press play in Spotify")
        model.take(item()); model.pretendBeatState = .silent; controls.check(now: 1); XCTAssertEqual(controls.setupAudio.button, .openAudioSettings, "refused, so there's a way to fix it"); XCTAssertEqual(controls.finishTitle, "Continue without the beat")
        model.pretendBeatState = .hearing; controls.check(now: 2); XCTAssertEqual(controls.setupAudio.status, "Allowed"); XCTAssertTrue(model.isSettingUp)
        XCTAssertFalse(controls.isShown); XCTAssertFalse(store.bool(forKey: "hasSetUp"))
        controls.check(now: 4.5); XCTAssertFalse(model.isSettingUp, "nothing left to press"); XCTAssertTrue(store.bool(forKey: "hasSetUp")); XCTAssertTrue(store.bool(forKey: "followsBeat"))
        controls.toggleTune(); XCTAssertTrue(controls.isTuning)
        model.startSetup(); controls.check(now: 10); XCTAssertFalse(controls.isTuning, "never both at once"); controls.check(now: 20); XCTAssertTrue(model.isSettingUp, "opened from the menu, it stays"); controls.press(.finish); XCTAssertFalse(model.isSettingUp)
    }

    func testRefusingTheBeatIsFine() throws {
        let (controls, _, store) = try made(setup: true), model = controls.model
        model.take(item()); controls.press(.finish)
        XCTAssertFalse(model.isSettingUp); XCTAssertFalse(store.bool(forKey: "followsBeat")); XCTAssertEqual(controls.beatHelp, .allowAudio)
        controls.press(.beat); XCTAssertNil(controls.beatHelp)
    }

    func testPretendRunsNeverFinishYourSetup() throws {
        let (controls, _, store) = try made(setup: true, saves: false)
        controls.model.take(item()); controls.press(.allowAudio); controls.press(.finish)
        XCTAssertNil(store.object(forKey: "hasSetUp")); XCTAssertNil(store.object(forKey: "followsBeat"))
    }

    func testEveryDeadEndHasAWayOut() throws {
        let (controls, link, _) = try made(), model = controls.model
        var opened: [Fix] = []; model.open = { opened.append($0) }
        for state in [SpotifyState.closed, .refused, .notAsked] { model.take(state); XCTAssertEqual(controls.spots, [.message]); controls.press(.message) }
        XCTAssertEqual(opened, [.openSpotify, .openAutomationSettings]); XCTAssertEqual(link.asked, 1)
        for state in [SpotifyState.nothing, .asking, .missing, item()] { model.take(state); XCTAssertNil(model.fix) }
    }

    func testNoLyricsNote() async throws {
        let (controls, _, _) = try made(), model = controls.model
        func has(_ id: String, artist: String = "Odd Marrow") async throws -> Bool {
            model.take(.item(NowPlaying(id: id, title: "Kiln", artist: artist, album: "", albumArtist: "", length: 100, state: .playing, position: 0, readAt: MacClock.now())))
            XCTAssertFalse(model.hasNoLyrics && model.lyrics.state == .looking)
            for _ in 0..<200 where model.lyrics.state == .looking { try await Task.sleep(for: .milliseconds(5)) }
            return model.hasNoLyrics
        }
        let song = try await has("spotify:track:1"), advert = try await has("spotify:ad:2", artist: ""), podcast = try await has("spotify:episode:3")
        XCTAssertTrue(song); XCTAssertFalse(advert); XCTAssertFalse(podcast)
    }

    func testAwakeOnlyWhenTold() {
        let awake = KeepAwake()
        XCTAssertFalse(awake.isOn); awake.isOn = true; awake.isOn = true; XCTAssertTrue(awake.isOn); awake.isOn = false; XCTAssertFalse(awake.isOn)
    }

    // MARK: The real window, with keys going through it like yours do

    private func key(_ code: UInt16, _ text: String = "", shift: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [], timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
    }

    func testEverythingWorksByKeyboard() throws {
        let (first, link, _) = try made(), room = RoomController(model: first.model), controls = room.controls
        controls.hasVoiceOver = { false }
        func press(_ code: UInt16, _ text: String = "", shift: Bool = false) throws { room.window.sendEvent(try key(code, text, shift: shift)) }
        controls.model.take(item())
        try press(49, " "); XCTAssertEqual(link.sent, [.pause]); try press(123); try press(124); XCTAssertEqual(link.sent, [.pause, .previous, .next])
        // Tab reaches the bar, and Space then presses that button instead.
        try press(48); try press(48); try press(48); XCTAssertEqual(controls.focus, .next); try press(49, " "); XCTAssertEqual(link.sent.last, .next); XCTAssertEqual(link.sent.count, 4)
        try press(48, shift: true); XCTAssertEqual(controls.focus, .play); try press(53); XCTAssertNil(controls.focus); XCTAssertTrue(room.isFullScreen, "Escape lets go of the button first")
        try press(17, "t"); XCTAssertTrue(controls.isTuning)
        var seen: [Spot] = []
        for _ in controls.spots { try press(48); seen.append(try XCTUnwrap(controls.focus)) }
        XCTAssertEqual(seen, controls.spots); XCTAssertEqual(Set(seen).count, seen.count); XCTAssertFalse(seen.contains(.earlier), "no lyrics to move")
        try press(48); try press(48); XCTAssertEqual(controls.focus, .scene)
        let before = link.sent.count
        try press(124); XCTAssertEqual(controls.model.choice, .cover); try press(123); try press(123); XCTAssertNil(controls.model.choice); XCTAssertEqual(link.sent.count, before, "arrows don't skip songs here")
        try press(19, "2"); XCTAssertEqual(controls.model.choice, .words); try press(29, "0"); XCTAssertNil(controls.model.choice)
        try press(53); XCTAssertFalse(controls.isTuning); XCTAssertTrue(room.isFullScreen, "Escape closes Tune first")
    }

    /// Real clicks through the real window, on the middle of each button in the design.
    func testMouseAndVoiceOver() async throws {
        let (first, link, _) = try made(), room = RoomController(model: first.model), controls = room.controls, window = room.window
        let saved = Settings.shared.displayID; defer { Settings.shared.displayID = saved }
        room.open(); defer { window.orderOut(nil) }
        controls.model.take(item()); controls.touch()
        try await Task.sleep(for: .milliseconds(500))
        let layout = RoomLayout(pixels: window.frame.size)
        func click(_ x: Double, _ y: Double) async throws {
            let at = CGPoint(x: x * layout.scale, y: window.frame.height - y * layout.scale)
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: kind, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                try await Task.sleep(for: .milliseconds(60))
            }
            try await Task.sleep(for: .milliseconds(300))
        }
        let k = ControlsView.size, bar = layout.height - 32 - 34 * k
        func across(_ x: Double) -> Double { 80 + (x - 80) * k }
        try await click(across(118), bar); try await click(across(234), bar); try await click(across(176), bar)
        XCTAssertEqual(link.sent, [.previous, .next, .pause]); XCTAssertNil(controls.focus, "a click never leaves Space stuck on a button")
        try await click(across(292), bar); XCTAssertTrue(controls.isTuning)
        let left = layout.width - 40 - 352 * k
        func down(_ y: Double) -> Double { 20 + (y - 20) * k }
        try await click(left + 214 * k, down(141)); XCTAssertEqual(controls.model.choice, .words)
        try await click(left + 24 * k, down(451)); XCTAssertLessThan(controls.settings.glow, 0.1)
        // Names as VoiceOver finds them.
        // Asked through macOS, from outside the main thread, just as VoiceOver asks. Only this test app looks at itself.
        let names = await Task.detached { () -> [String] in
            let app = AXUIElementCreateApplication(getpid())
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            defer { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
            func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? { var out: CFTypeRef?; AXUIElementCopyAttributeValue(e, name as CFString, &out); return out }
            var names: [String] = []
            func look(_ e: AXUIElement, _ depth: Int) {
                guard depth < 30 else { return }
                for key in [kAXDescriptionAttribute, kAXTitleAttribute] { if let name = value(e, key) as? String, !name.isEmpty { names.append(name) } }
                for child in value(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { look(child, depth + 1) }
            }
            for _ in 0..<2 { names = []; for w in value(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] { look(w, 0) }; try? await Task.sleep(for: .milliseconds(300)) }
            return names
        }.value
        print("NAMES", names)
        for name in ["Previous song", "Pause", "Next song", "Tune the look", "Close", "Scene, Auto", "Glow", "Lyrics earlier"] { XCTAssertTrue(names.contains(name), name) }
        try await click(left + 306 * k, down(58)); XCTAssertFalse(controls.isTuning)
    }

    /// The real window, for a moment, under the desktop's icons.
    func testWallpaper() async throws {
        let (first, link, store) = try made(), room = RoomController(model: first.model), controls = room.controls, window = room.window
        controls.hasVoiceOver = { false }
        let saved = Settings.shared.displayID; defer { Settings.shared.displayID = saved }
        room.open(); defer { window.orderOut(nil); room.close() }
        XCTAssertEqual(room.shown, .fullScreen); XCTAssertFalse(window.ignoresMouseEvents)
        controls.model.take(item(.paused)); controls.check(); XCTAssertTrue(controls.isShown)
        controls.toggleTune(); let row = try XCTUnwrap(controls.rows.last); row.pick(2)
        XCTAssertEqual(room.shown, .wallpaper); XCTAssertTrue(Settings(store: store).isWallpaper, "remembered")
        XCTAssertGreaterThan(window.level.rawValue, Int(CGWindowLevelForKey(.desktopWindow)), "over macOS's picture")
        XCTAssertLessThan(window.level.rawValue, Int(CGWindowLevelForKey(.desktopIconWindow)), "under the icons")
        XCTAssertTrue(window.ignoresMouseEvents); XCTAssertEqual(window.frame, room.display?.frame); XCTAssertFalse(controls.isShown, "no bar that can't be pressed")
        // Tune moves to a window of its own, clear of the menu bar and the Dock, and the keyboard still works there.
        let tune = try XCTUnwrap(room.tuneWindow), area = try XCTUnwrap(NSScreen.screens.first { $0.frame == window.frame }).visibleFrame
        XCTAssertGreaterThan(tune.frame.height, 200); XCTAssertTrue(area.contains(tune.frame), "\(tune.frame) in \(area)"); XCTAssertGreaterThan(tune.level, .normal)
        XCTAssertFalse(controls.spots.contains(.play)); XCTAssertTrue(controls.spots.contains(.showAs))
        tune.sendEvent(try key(49, " ")); XCTAssertEqual(link.sent, [.play])
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(window.level, Wallpaper.level, "stays there")
        tune.sendEvent(try key(53)); XCTAssertFalse(controls.isTuning); try await Task.sleep(for: .milliseconds(250)); XCTAssertNil(room.tuneWindow)
        window.sendEvent(try key(53)); XCTAssertEqual(room.shown, .wallpaper, "Escape doesn't take the wallpaper away")
        // Setup needs buttons, so it comes forward and then goes back.
        controls.model.startSetup(); try await Task.sleep(for: .milliseconds(700)); XCTAssertEqual(room.shown, .fullScreen); XCTAssertFalse(window.ignoresMouseEvents)
        controls.model.finishSetup(); try await Task.sleep(for: .milliseconds(700)); XCTAssertEqual(room.shown, .wallpaper)
        room.choose(.fullScreen); XCTAssertEqual(room.shown, .fullScreen); XCTAssertFalse(window.ignoresMouseEvents); XCTAssertFalse(Settings(store: store).isWallpaper)
    }

    func testWallpaperMenu() throws {
        let (controls, link, _) = try made(); var picked: ShowAs?
        let menu = NSMenu(), wallpaper = WallpaperMenu(controls: controls) { picked = $0 }
        func titles() -> [String] { wallpaper.menuNeedsUpdate(menu); return menu.items.filter { !$0.isSeparatorItem }.map(\.title) }
        func press(_ title: String) throws { _ = titles(); menu.performActionForItem(at: try XCTUnwrap(menu.items.firstIndex { $0.title == title }, title)) }
        controls.model.take(.closed); XCTAssertEqual(titles().first, Fix.openSpotify.title)
        controls.model.take(item()); XCTAssertEqual(titles(), ["Soft Heat", "Pause", "Next Song", "Previous Song", "Tune…", "Show Full Screen", "Show in a Window", "Quit Halation"])
        try press("Next Song"); try press("Previous Song"); try press("Pause"); XCTAssertEqual(link.sent, [.next, .previous, .pause]); XCTAssertEqual(titles()[1], "Play")
        try press("Tune…"); XCTAssertTrue(controls.isTuning); try press("Show in a Window"); XCTAssertEqual(picked, .window)
    }

    func testSetupByKeyboard() throws {
        let (first, link, _) = try made(setup: true), room = RoomController(model: first.model), controls = room.controls
        controls.model.pretendBeatState = .off
        func press(_ code: UInt16, _ text: String = "") throws { room.window.sendEvent(try key(code, text)) }
        controls.model.take(.notAsked)
        try press(49, " "); try press(17, "t"); XCTAssertEqual(link.asked, 0); XCTAssertFalse(controls.isTuning); XCTAssertEqual(link.sent, [])
        try press(48); try press(36); XCTAssertEqual(link.asked, 1)
        controls.model.take(.nothing); controls.check(); try press(48); XCTAssertEqual(controls.focus, .allowAudio); try press(49, " "); XCTAssertTrue(controls.model.followsBeat)
        controls.check(); try press(48); XCTAssertEqual(controls.focus, .finish); try press(36); XCTAssertFalse(controls.model.isSettingUp)
    }
}
