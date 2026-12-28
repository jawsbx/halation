import AppKit
import SwiftUI

/// Where the room is shown.
enum ShowAs: String, CaseIterable, Sendable { case fullScreen = "Full screen", window = "Window", wallpaper = "Wallpaper" }

enum Wallpaper {
    /// Above macOS's own wallpaper picture and a layer the Dock keeps just over it. Below the desktop's icons.
    static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 2)
    /// On every space, still while spaces slide past, and left out when you switch between windows.
    static let behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
}

/// The menu bar item. A wallpaper can't be clicked, so its controls live here instead.
@MainActor final class WallpaperMenu: NSObject, NSMenuDelegate {
    private let controls: Controls, show: (ShowAs) -> Void
    private var item: NSStatusItem?
    private var model: RoomModel { controls.model }

    init(controls: Controls, show: @escaping (ShowAs) -> Void) { self.controls = controls; self.show = show }

    var isShown: Bool {
        get { item != nil }
        set {
            guard newValue != isShown else { return }
            if let item { NSStatusBar.system.removeStatusItem(item); self.item = nil; return }
            let new = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength), menu = NSMenu(title: "Halation")
            new.button?.image = NSImage(systemSymbolName: "music.note.tv", accessibilityDescription: "Halation")
            menu.delegate = self; menu.autoenablesItems = false
            new.menu = menu; item = new
        }
    }

    /// Rebuilt each time it's opened, so it always matches the song.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector) { menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self }
        if model.hasSong, case .item(let song) = model.state {
            let name = menu.addItem(withTitle: song.artist.isEmpty ? song.title : "\(song.title) – \(song.artist)", action: nil, keyEquivalent: "")
            name.isEnabled = false
            add(model.shownState == .playing ? "Pause" : "Play", #selector(playPause))
            add("Next Song", #selector(next)); add("Previous Song", #selector(previous))
            menu.addItem(.separator())
        } else if let fix = model.fix { add(fix.title, #selector(help)); menu.addItem(.separator()) }
        add(controls.isTuning ? "Close Tune" : "Tune…", #selector(tune))
        menu.addItem(.separator())
        add("Show Full Screen", #selector(fullScreen)); add("Show in a Window", #selector(inWindow))
        menu.addItem(.separator())
        add("Quit Halation", #selector(quit))
    }

    @objc private func playPause() { controls.press(.play) }
    @objc private func next() { controls.press(.next) }
    @objc private func previous() { controls.press(.previous) }
    @objc private func help() { controls.press(.message) }
    @objc private func tune() { controls.toggleTune() }
    @objc private func fullScreen() { show(.fullScreen) }
    @objc private func inWindow() { show(.window) }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// The Tune panel by itself, above your other windows. Only used while the room is the wallpaper.
@MainActor final class TuneWindow: NSPanel {
    var onKey: ((NSEvent) -> Bool)?
    var onClick: () -> Void = {}
    override var canBecomeKey: Bool { true }

    private let host: NSHostingView<TunePanel>

    init(controls: Controls, unit: Double) {
        host = NSHostingView(rootView: TunePanel(controls: controls, unit: unit))
        // Using it doesn't take you out of the app you're in.
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Tune Halation"
        level = .floating; collectionBehavior = [.canJoinAllSpaces]
        isReleasedWhenClosed = false; hidesOnDeactivate = false
        isOpaque = false; backgroundColor = .clear; hasShadow = true
        appearance = NSAppearance(named: .darkAqua)
        contentView = host
    }

    /// Top right, clear of the menu bar and the Dock. Follows the panel when a row comes or goes.
    func place(in area: CGRect) {
        let size = host.fittingSize, new = CGRect(x: area.maxX - size.width - 20, y: area.maxY - size.height - 12, width: size.width, height: size.height)
        if frame != new { setFrame(new, display: true) }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
        if event.type == .leftMouseDown { onClick() }
    }
}
