import AppKit
import SwiftUI

/// The black window. It can take key presses without a title bar, and may cover the menu bar and notch.
final class RoomWindow: NSWindow {
    var onKey: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect {
        styleMask.contains(.titled) ? super.constrainFrameRect(frame, to: screen) : frame
    }
    var onClick: () -> Void = {}
    /// Keys come here before anything drawn in the room, so Space and the arrows always mean the same thing.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
        if event.type == .leftMouseDown { onClick() }
    }
    override func keyDown(with event: NSEvent) { if onKey?(event) != true { super.keyDown(with: event) } }
}

/// The first click counts, even while you're using another app.
private final class RoomHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Puts the window on the right display and keeps it there.
@MainActor final class RoomController: NSObject, NSWindowDelegate {
    /// Above the menu bar (24) and its icons (25), so nothing shows over the room.
    private static let onTop = NSWindow.Level(rawValue: 26)
    /// Just below normal windows. At the normal level it would still cover an app that's in its own full screen.
    private static let behind = NSWindow.Level(rawValue: -1)

    let window = RoomWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    let debug = DebugValues()
    private let words = RoomWords(), awake = KeepAwake()
    let controls: Controls
    /// What you picked. Setup has buttons to press, so a wallpaper waits until that's done.
    private(set) var showAs = ShowAs.fullScreen
    private(set) var shown = ShowAs.fullScreen
    var isFullScreen: Bool { shown == .fullScreen }
    private lazy var wallpaperMenu = WallpaperMenu(controls: controls) { [weak self] in self?.choose($0) }
    private(set) var tuneWindow: TuneWindow?
    /// A small window's place in the stack. Only the long test run raises it, because a covered room stops drawing.
    var smallLevel = NSWindow.Level.normal
    private(set) var display: Display?
    private let pointer = PointerHider()
    private lazy var counter = FrameCounter { [debug] in debug.frameRate = $0 }
    private var yieldTimer: Timer?
    private let model: RoomModel
    private var macOSIsAsking = false

    init(model: RoomModel) {
        self.model = model
        controls = Controls(model: model)
        super.init()
        model.onAsking = { [weak self] in self?.macOSIsAsking = $0; self?.updateLevel() }
        window.title = "Halation"
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true
        window.contentMinSize = NSSize(width: 640, height: 360)
        window.delegate = self
        window.onClick = { [weak self] in self?.controls.clicked() }
        controls.chooseDisplay = { [weak self] in self?.choose(displayID: $0) }
        controls.chooseShowAs = { [weak self] in self?.choose($0) }
        window.onKey = { [weak self] in self?.handle($0) ?? false }
        let room = RoomHost(rootView: ZStack(alignment: .topLeading) {
            Color.black
            RoomLayer(model: model, words: words, debug: debug)
            RoomText(words: words)
            ControlsView(controls: controls, words: words)
            SoundMeterPlace(model: model, debug: debug)
            DebugOverlay(values: debug, model: model)
        }.ignoresSafeArea())
        room.sizingOptions = []
        window.contentView = room
    }

    func open() {
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.displaysChanged() }
        }
        if model.settings.isWallpaper { showAs = .wallpaper }
        refresh(always: true)
        pointer.start(moved: { [weak self] place in
            // Only over this window, so working on the other display doesn't bring the bar up.
            guard let self, shown != .wallpaper, window.isVisible, window.level != Self.behind, window.frame.contains(place) else { return }
            controls.touch()
        }, everyTime: { [weak self] in
            guard let self else { return }
            controls.check()
            if words.isBarShown != controls.isShown { words.isBarShown = controls.isShown }
            updateTuneWindow()
        }) { [weak self] in
            guard let self, isFullScreen, NSApp.isActive else { return nil }
            return window.frame
        }
        yieldTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(); self?.updateLevel(); self?.updateAwake() }
        }
    }

    /// Only while music plays and you can see the room. A wallpaper never keeps the display on.
    private func updateAwake() { awake.isOn = shown != .wallpaper && model.shownState == .playing && !model.isSettingUp && window.occlusionState.contains(.visible) && !window.isMiniaturized }
    func close() { awake.isOn = false; wallpaperMenu.isShown = false; tuneWindow?.orderOut(nil) }

    // MARK: Display

    func choose(displayID: String?) {
        Settings.shared.displayID = displayID
        place()
    }

    func displaysChanged() { place() }

    private func place() {
        let connected = Displays.connected()
        guard let target = DisplayChooser.pick(saved: Settings.shared.displayID, from: connected) else { return }
        controls.displays = connected; controls.displayID = target.id
        let moved = target.id != display?.id
        display = target
        if shown != .window {
            if window.styleMask != .borderless { window.styleMask = .borderless }
            window.hasShadow = false
            window.setFrame(target.frame, display: true)
        } else {
            let wasFull = !window.styleMask.contains(.titled)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.hasShadow = true
            if moved || wasFull {
                let width = min(1280, target.frame.width * 0.75), size = NSSize(width: width, height: width * 9 / 16)
                window.setFrame(NSRect(x: target.frame.midX - size.width / 2, y: target.frame.midY - size.height / 2, width: size.width, height: size.height), display: true)
            }
        }
        updateLevel()
        updateDebug()
    }

    // MARK: Full screen

    func setFullScreen(_ on: Bool) { set(on ? .fullScreen : .window) }

    /// Your own choice. Only a wallpaper is remembered for next time.
    func choose(_ new: ShowAs) { model.settings.isWallpaper = new == .wallpaper; set(new) }

    func set(_ new: ShowAs) { showAs = new; refresh() }

    private func refresh(always: Bool = false) {
        let new = showAs == .wallpaper && model.isSettingUp ? ShowAs.fullScreen : showAs
        if controls.showAs != showAs { controls.showAs = showAs }
        guard always || new != shown else { return }
        shown = new
        controls.isWallpaper = new == .wallpaper; controls.check()
        place()
        show()
        wallpaperMenu.isShown = new == .wallpaper
        updateTuneWindow()
    }

    /// In a wallpaper the Tune panel gets a window of its own, because nothing behind your icons can be clicked.
    private func updateTuneWindow() {
        guard shown == .wallpaper, controls.isTuning, let display else { tuneWindow?.orderOut(nil); tuneWindow = nil; return }
        let isNew = tuneWindow == nil
        if isNew {
            let new = TuneWindow(controls: controls, unit: RoomLayout(pixels: display.frame.size).scale * ControlsView.size)
            new.onKey = { [weak self] in self?.handle($0) ?? false }
            new.onClick = { [weak self] in self?.controls.clicked() }
            tuneWindow = new
        }
        tuneWindow?.place(in: NSScreen.screens.first { $0.frame == display.frame }?.visibleFrame ?? display.frame)
        if isNew { tuneWindow?.makeKeyAndOrderFront(nil) }
    }

    private func show() {
        // Full screen joins every space, so it also covers another app's own full screen. A small window stays in one.
        window.collectionBehavior = shown == .wallpaper ? Wallpaper.behavior : isFullScreen ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.fullScreenNone]
        // Clicks on a wallpaper belong to the desktop and its icons.
        window.ignoresMouseEvents = shown == .wallpaper
        window.makeKeyAndOrderFront(nil)
    }

    /// Stay on top, unless you're using another app on this same display. Then the room waits behind it.
    private func updateLevel() {
        // macOS's permission question must never be hidden behind the room.
        let level = shown == .wallpaper ? Wallpaper.level : macOSIsAsking ? .normal : !isFullScreen ? smallLevel : anotherAppNeedsThisDisplay() ? Self.behind : Self.onTop
        if window.level != level { window.level = level; updateDebug() }
    }

    private func anotherAppNeedsThisDisplay() -> Bool {
        guard !NSApp.isActive, let front = NSWorkspace.shared.frontmostApplication, let main = NSScreen.screens.first else { return false }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        // Window lists count down from the top of the main display. Window frames count up from its bottom.
        let room = CGRect(x: window.frame.minX, y: main.frame.maxY - window.frame.maxY, width: window.frame.width, height: window.frame.height)
        return list.contains { info in
            guard info[kCGWindowOwnerPID as String] as? pid_t == front.processIdentifier, info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
            let shared = frame.intersection(room)
            return !shared.isNull && shared.width > 80 && shared.height > 80
        }
    }

    /// Closing the window quits. Hiding it for a moment doesn't.
    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }

    // MARK: Keys

    private func handle(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let focus = controls.focus
        switch event.keyCode {
        case 53: if !controls.escape(), shown != .wallpaper { setFullScreen(false) }; return true   // Escape
        case 48: controls.tab(back: event.modifierFlags.contains(.shift)); return true   // Tab
        case 49, 36, 76:                                                       // Space, Return, Enter
            if event.isARepeat { return true }
            if let focus { controls.press(focus) } else if event.keyCode == 49 { if !model.isSettingUp { model.playPause(); controls.touch() } } else { return false }
            return true
        case 123, 124:                                                         // Left, Right
            let step = event.keyCode == 123 ? -1 : 1
            if let focus, controls.adjust(focus, step) { return true }
            if !event.isARepeat, !model.isSettingUp { model.send(step < 0 ? .previous : .next); controls.touch() }
            return true
        default: break
        }
        if model.isSettingUp { return false }
        controls.touch()
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "t": if !event.isARepeat { controls.toggleTune() }; return true
        case "0": model.choice = nil; return true
        case "1": model.choice = .cover; return true
        case "2": model.choice = .words; return true
        case "3": model.choice = .collage; return true
        case "[": model.nudgeLyrics(-1); return true
        case "]": model.nudgeLyrics(1); return true
        default: break
        }
        if event.charactersIgnoringModifiers?.lowercased() == "d" { toggleDebug(); return true }
        return false
    }

    // MARK: Debug

    func toggleDebug() {
        debug.isShown.toggle()
        updateDebug()
        if debug.isShown, let view = window.contentView { counter.start(in: view) } else { counter.stop() }
    }

    private func updateDebug() {
        guard let display else { return }
        let screen = NSScreen.screens.first { $0.frame == display.frame }
        debug.maxFrameRate = screen?.maximumFramesPerSecond ?? 0
        debug.display = "\(display.name), \(Int(display.frame.width)) × \(Int(display.frame.height)) at \(Int(screen?.backingScaleFactor ?? 1))×"
        debug.window = shown == .wallpaper ? "Wallpaper" : !isFullScreen ? "In a window" : window.level == Self.onTop ? "Full screen, on top" : "Full screen, behind the app you're using"
    }
}
