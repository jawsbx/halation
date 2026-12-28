import AppKit

@main @MainActor final class HalationApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private var room: RoomController?
    private var model: RoomModel?

    static func main() {
        let app = NSApplication.shared, delegate = HalationApp()
        app.delegate = delegate
        // macOS only lets a background app's window appear over another app's full screen.
        // Halation starts as one, shows its window, then gets its Dock icon and menus. Changing this order breaks it.
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests load inside the app. They don't need the window.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        let link = makeLink(), isReal = link is RealSpotifyLink
        let testsSetup = !isReal && UserDefaults.standard.bool(forKey: "testSetup")
        let model = RoomModel(link: link, listensToSound: isReal, lyrics: isReal ? nil : pretendLyrics(), needsSetup: isReal ? !Settings.shared.hasSetUp : testsSetup, savesSetup: isReal), room = RoomController(model: model)
        if !isReal { model.pretendSound = SoundFrame.pretend }
        #if DEBUG
        // Sound that never arrives, or a song so quiet that nothing beats.
        if !isReal, let kind = UserDefaults.standard.string(forKey: "testSound") {
            model.pretendSound = { _ in SoundFrame(loudness: kind == "quiet" ? -70 : -120) }
            if kind == "off" { model.pretendBeatState = .off }
        }
        #endif
        self.room = room
        self.model = model
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak model] _ in MainActor.assumeIsolated { model?.cameBack() } }
        NSApp.mainMenu = makeMenu()
        room.open()
        NSApp.activate()
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
            room.window.makeKeyAndOrderFront(nil)
            // After the window is settled, because this may make macOS ask for permission.
            model.start()
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "debugOverlay") { room.toggleDebug() }
        if UserDefaults.standard.bool(forKey: "testUnplug") { pretendToUnplug() }
        if UserDefaults.standard.bool(forKey: "testWallpaper") { room.set(.wallpaper) }
        if UserDefaults.standard.bool(forKey: "testEscape") { leaveAndReturn() }
        if UserDefaults.standard.bool(forKey: "testWords") { model.choice = .words }
        if UserDefaults.standard.bool(forKey: "testCover") { model.choice = .cover }
        if UserDefaults.standard.bool(forKey: "testTune") {
            // Tune opens, then the song pauses, so both can be watched in the log.
            Task { try? await Task.sleep(for: .seconds(6)); room.controls.toggleTune(); try? await Task.sleep(for: .seconds(18)); model.playPause() }
        }
        if UserDefaults.standard.bool(forKey: "testScenes") { tryEveryScene() }
        let every = UserDefaults.standard.double(forKey: "testSoak")
        if every > 0 {
            // A long evening: a new song every few seconds, now and then a pause.
            room.setFullScreen(false); room.smallLevel = NSWindow.Level(rawValue: 27)
            // Nearly all of it is off the outer edge, so it draws at full size without covering anyone's work.
            room.window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            if let area = room.window.screen?.frame { room.window.setFrame(area.offsetBy(dx: (area.width - 4) * (area.minX > 0 ? 1 : -1), dy: 0), display: true) }
            Task {
                var songs = 0
                while true {
                    try? await Task.sleep(for: .seconds(every)); songs += 1
                    if songs % 10 == 0 { model.playPause(); try? await Task.sleep(for: .seconds(4)); model.playPause() }
                    model.send(.next)
                }
            }
        }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) { room?.close(); model?.stop() }

    #if DEBUG
    private var longSong: TimeInterval { let set = UserDefaults.standard.double(forKey: "testLength"); return set > 0 ? set : 62 }
    #endif

    private func makeLink() -> SpotifyLink {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "testState") {
            let link = FakeSpotifyLink(songs: [])
            link.show(["closed": .closed, "missing": .missing, "notAsked": .notAsked, "refused": .refused, "nothing": .nothing][name])
            return link
        }
        if UserDefaults.standard.bool(forKey: "testLong") { return FakeSpotifyLink(songs: [.init(id: "spotify:track:long", title: "Soft Heat", artist: "Odd Marrow", album: "KILN", albumArtist: "Odd Marrow", length: longSong, cover: "kiln")]) }
        if UserDefaults.standard.bool(forKey: "pretendSpotify"), let file = Bundle.main.url(forResource: "PretendSongs", withExtension: "json"), let link = try? FakeSpotifyLink(file: file) { return link }
        #endif
        return RealSpotifyLink()
    }

    /// Invented words from inside the app, so trying it never asks LRCLIB.
    private func pretendLyrics() -> LyricShelf {
        let all = Bundle.main.url(forResource: "PretendLyrics", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:]
        #if DEBUG
        // One song with an intro, a solo and an ending, to watch the scenes change by themselves.
        if UserDefaults.standard.bool(forKey: "testLong") {
            // With `-testLength`, a song of an ordinary length that's sung all the way through. The light moves at its true speed.
            let starts = longSong == 62 ? [9, 11, 33, 35] : Array(stride(from: 2, to: Int(longSong) - 4, by: 3))
            let text = starts.map { String(format: "[%02d:%02d.00] leave the door open", $0 / 60, $0 % 60) }.joined(separator: "\n")
            return LyricShelf(wait: .zero, saved: { _ in .init(choices: [.init(record: 0, timing: .lines, isLRC: true, text: text)]) }, find: { _ in .init() })
        }
        // The hardest thing to draw: one huge word, blurring in and glowing, again and again.
        if UserDefaults.standard.bool(forKey: "testGlow") {
            let text = "version: '1.0'\nlines:\n" + (0..<9).map { "- text: glowing\n  start_ms: \(500 + $0 * 1500)\n  end_ms: \(1900 + $0 * 1500)\n  words:\n  - text: glowing\n    start_ms: \(500 + $0 * 1500)\n    end_ms: \(1900 + $0 * 1500)\n" }.joined()
            return LyricShelf(wait: .zero, saved: { _ in .init(choices: [.init(record: 0, timing: .words, isLRC: false, text: text)]) }, find: { _ in .init() })
        }
        #endif
        let isSlow = UserDefaults.standard.bool(forKey: "testSlow")
        return LyricShelf(wait: .milliseconds(isSlow ? 500 : 100), saved: { _ in nil }, find: { song in
            // About as long as a real lookup.
            if isSlow { try await Task.sleep(for: .seconds(1.2)) }
            return LyricsFinder.Found(choices: (all[song.id] ?? []).enumerated().compactMap { i, text in LyricSheet(LyricsReader.lyricsfile(text), length: song.length).map { .init(record: i, timing: $0.timing, isLRC: false, text: text) } })
        })
    }

    // MARK: Menu

    private func makeMenu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String) -> NSMenu { let item = NSMenuItem(), menu = NSMenu(title: title); item.submenu = menu; bar.addItem(item); return menu }
        let app = add("Halation")
        app.addItem(withTitle: "About Halation", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Set Up Again…", action: #selector(setUpAgain), keyEquivalent: "").target = self
        app.addItem(withTitle: "Clear Saved Covers and Lyrics", action: #selector(clearSaved), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Halation", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Halation", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let view = add("View")
        let full = view.addItem(withTitle: "Full Screen", action: #selector(toggleFullScreen), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.command, .control]; full.target = self
        let wallpaper = view.addItem(withTitle: "Wallpaper", action: #selector(toggleWallpaper), keyEquivalent: "w")
        wallpaper.keyEquivalentModifierMask = [.command, .control]; wallpaper.target = self
        let display = view.addItem(withTitle: "Display", action: nil, keyEquivalent: ""), list = NSMenu(title: "Display")
        list.delegate = self; display.submenu = list
        let tune = view.addItem(withTitle: "Tune", action: #selector(toggleTune), keyEquivalent: "t")
        tune.keyEquivalentModifierMask = []; tune.target = self
        view.addItem(.separator())
        let light = view.addItem(withTitle: "Light", action: nil, keyEquivalent: ""), modes = NSMenu(title: "Light")
        for mode in LightMode.allCases { let item = modes.addItem(withTitle: mode.rawValue, action: #selector(chooseLight(_:)), keyEquivalent: ""); item.target = self; item.representedObject = mode.rawValue }
        light.submenu = modes
        view.addItem(withTitle: "Brighter Line on XDR Display", action: #selector(toggleBrighter), keyEquivalent: "").target = self
        view.addItem(.separator())
        func choices(_ title: String, _ names: [String], _ action: Selector, keys: Bool = false) {
            let item = view.addItem(withTitle: title, action: nil, keyEquivalent: ""), menu = NSMenu(title: title)
            for (i, name) in names.enumerated() {
                let one = menu.addItem(withTitle: name, action: action, keyEquivalent: keys ? "\(i)" : "")
                one.keyEquivalentModifierMask = []; one.target = self; one.representedObject = name
            }
            item.submenu = menu
        }
        choices("Scene", ["Auto"] + RoomScene.allCases.map(\.rawValue), #selector(chooseScene(_:)), keys: true)
        choices("Marks", MarksAmount.allCases.map(\.rawValue), #selector(chooseMarks(_:)))
        view.addItem(.separator())
        view.addItem(withTitle: "Other Covers", action: #selector(toggleOtherCovers), keyEquivalent: "").target = self
        view.addItem(withTitle: "Hide This Cover", action: #selector(hideCover), keyEquivalent: "").target = self
        view.addItem(withTitle: "Choose Album Color…", action: #selector(chooseColor), keyEquivalent: "").target = self
        view.addItem(withTitle: "Use Cover's Own Color", action: #selector(forgetColor), keyEquivalent: "").target = self
        view.addItem(.separator())
        choices("Lyrics", LyricStyle.allCases.map(\.rawValue), #selector(chooseLyrics(_:)))
        view.addItem(withTitle: "Look Up Lyrics", action: #selector(toggleLyrics), keyEquivalent: "").target = self
        view.addItem(withTitle: "Try Other Lyrics", action: #selector(tryOtherLyrics), keyEquivalent: "").target = self
        for (title, key, step) in [("Words Sooner", "[", -1), ("Words Later", "]", 1)] {
            let item = view.addItem(withTitle: title, action: #selector(nudge(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = []; item.target = self; item.tag = step
        }
        view.addItem(.separator())
        view.addItem(withTitle: "Debug Values", action: #selector(toggleDebug), keyEquivalent: "").target = self
        return bar
    }

    /// The display list is rebuilt each time it's opened, so it always matches what's connected.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let saved = Settings.shared.displayID
        for (title, id) in [("Automatic", nil as String?)] + Displays.connected().map({ ($0.name, $0.id) }) {
            let item = menu.addItem(withTitle: title, action: #selector(chooseDisplay(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = id; item.state = id == saved ? .on : .off
        }
    }

    @objc private func chooseLight(_ item: NSMenuItem) { if let mode = (item.representedObject as? String).flatMap(LightMode.init) { Settings.shared.lightMode = mode } }
    @objc private func chooseScene(_ item: NSMenuItem) { model?.choice = (item.representedObject as? String).flatMap(RoomScene.init) }
    @objc private func chooseMarks(_ item: NSMenuItem) { if let marks = (item.representedObject as? String).flatMap(MarksAmount.init) { Settings.shared.marks = marks } }
    @objc private func chooseLyrics(_ item: NSMenuItem) { if let style = (item.representedObject as? String).flatMap(LyricStyle.init) { Settings.shared.lyricStyle = style } }
    @objc private func toggleOtherCovers() { model?.showOtherCovers(!Settings.shared.showsOtherCovers) }
    @objc private func setUpAgain() { model?.startSetup() }
    @objc private func clearSaved() { model?.clearSavedFiles() }
    @objc private func toggleTune() { room?.controls.toggleTune() }
    @objc private func hideCover() { model?.hideThisCover() }
    @objc private func toggleLyrics() { Settings.shared.looksUpLyrics.toggle(); model?.lyrics.lookUpChanged() }
    @objc private func tryOtherLyrics() { model?.lyrics.tryOther() }
    @objc private func nudge(_ item: NSMenuItem) { model?.nudgeLyrics(item.tag) }

    /// The album that's playing, if it can have its own colour.
    private var albumKey: String? {
        guard let model, case .item(let item) = model.state, !item.album.isEmpty else { return nil }
        return CoverShelf.album(item).key
    }
    private var coloring: String?
    @objc private func chooseColor() {
        guard let key = albumKey, let model, case .item(let item) = model.state else { return }
        let panel = NSColorPanel.shared
        // Setting a colour tells the target too, so it's connected last.
        panel.setTarget(nil); panel.setAction(nil)
        if let glow = model.colors(of: item)?.glow { panel.color = NSColor(cgColor: RoomColors.color(glow)) ?? .white }
        coloring = key
        panel.showsAlpha = false; panel.isContinuous = true
        panel.setTarget(self); panel.setAction(#selector(pickedColor(_:)))
        // The room sits above normal windows, so the panel has to sit above the room.
        panel.level = NSWindow.Level(rawValue: 27)
        panel.makeKeyAndOrderFront(nil)
    }
    @objc private func pickedColor(_ panel: NSColorPanel) {
        guard let coloring, let c = panel.color.usingColorSpace(.sRGB) else { return }
        func part(_ v: CGFloat) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        Settings.shared.albumColors[coloring] = part(c.redComponent) << 16 | part(c.greenComponent) << 8 | part(c.blueComponent)
    }
    @objc private func forgetColor() { if let key = albumKey { Settings.shared.albumColors[key] = nil } }

    @objc private func toggleBrighter() { Settings.shared.brighterCore.toggle() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(chooseLight(_:)) { item.state = item.representedObject as? String == Settings.shared.lightMode.rawValue ? .on : .off }
        let settings = Settings.shared, name = item.representedObject as? String
        switch item.action {
        case #selector(chooseScene(_:)): item.state = name == model?.choice?.rawValue ?? "Auto" ? .on : .off
        case #selector(chooseMarks(_:)): item.state = name == settings.marks.rawValue ? .on : .off
        case #selector(chooseLyrics(_:)): item.state = name == settings.lyricStyle.rawValue ? .on : .off
        case #selector(toggleFullScreen): item.state = room?.showAs == .fullScreen ? .on : .off
        case #selector(toggleWallpaper): item.state = room?.showAs == .wallpaper ? .on : .off
        case #selector(toggleTune): item.state = room?.controls.isTuning == true ? .on : .off; return model?.isSettingUp == false
        case #selector(toggleOtherCovers): item.state = settings.showsOtherCovers ? .on : .off
        case #selector(toggleLyrics): item.state = settings.looksUpLyrics ? .on : .off
        case #selector(tryOtherLyrics): return (model?.lyrics.count ?? 0) > 1
        case #selector(nudge(_:)): return model?.lyrics.sheet != nil
        case #selector(hideCover): return model?.otherCoverShown != nil
        case #selector(chooseColor): return albumKey != nil
        case #selector(forgetColor): return albumKey.map { settings.albumColors[$0] != nil } ?? false
        default: break
        }
        if item.action == #selector(toggleBrighter) { item.state = Settings.shared.brighterCore ? .on : .off }
        return true
    }

    @objc private func chooseDisplay(_ item: NSMenuItem) { room?.choose(displayID: item.representedObject as? String) }
    @objc private func toggleFullScreen() { room.map { $0.choose($0.showAs == .fullScreen ? .window : .fullScreen) } }
    @objc private func toggleWallpaper() { room.map { $0.choose($0.showAs == .wallpaper ? .fullScreen : .wallpaper) } }
    @objc private func toggleDebug() { room?.toggleDebug() }

    #if DEBUG
    /// Shows each scene for five seconds, or `-testSeconds`, then skips ten songs quickly, then pauses.
    private func tryEveryScene() {
        let hold = max(5, UserDefaults.standard.double(forKey: "testSeconds"))
        Task { [weak self] in
            for scene in [RoomScene.words, .collage, .cover] { try? await Task.sleep(for: .seconds(hold)); self?.model?.choice = scene }
            try? await Task.sleep(for: .seconds(4))
            for _ in 0..<10 { self?.model?.send(.next); try? await Task.sleep(for: .milliseconds(150)) }
            try? await Task.sleep(for: .seconds(6))
            self?.model?.send(.pause)
        }
    }

    /// Leaves full screen after 3 seconds, then goes back after 6.
    private func leaveAndReturn() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.room?.setFullScreen(false)
            try? await Task.sleep(for: .seconds(3))
            self?.room?.setFullScreen(true)
        }
    }

    /// Acts as if the current display was unplugged after 3 seconds, then plugged back in after 7.
    private func pretendToUnplug() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let room = self?.room, let id = room.display?.id else { return }
            Displays.pretendUnplugged = [id]; room.displaysChanged()
            try? await Task.sleep(for: .seconds(4))
            Displays.pretendUnplugged = []; room.displaysChanged()
        }
    }
    #endif
}
