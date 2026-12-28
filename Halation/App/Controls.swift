import AppKit
import Observation

/// Everything that can be pressed or changed from the room.
enum Spot: Hashable {
    case previous, play, next, tune
    case message
    case allowSpotify, allowAudio, finish
    case close, scene, light, marks, lyrics, glow, covers, display, showAs, earlier, later, beat
}

/// One row of the Tune panel with a few answers to pick from.
struct Choice {
    let spot: Spot, title: String, options: [String], selected: Int?, pick: @MainActor (Int) -> Void
}

/// What's showing over the room, and which part the keyboard is on. The mouse, the keyboard and VoiceOver all end up here.
@MainActor @Observable final class Controls {
    static let staysFor: TimeInterval = 3

    let model: RoomModel
    @ObservationIgnored let settings: Settings
    private(set) var isShown = false
    private(set) var isTuning = false
    /// Only the keyboard sets this. A click clears it, so Space goes back to play and pause.
    private(set) var focus: Spot?
    private(set) var beat = SoundState.off
    var displays: [Display] = []
    var displayID: String?
    @ObservationIgnored var chooseDisplay: (String) -> Void = { _ in }
    var showAs = ShowAs.fullScreen
    @ObservationIgnored var chooseShowAs: (ShowAs) -> Void = { _ in }
    /// Nothing drawn in a wallpaper can be pressed, so the bar and its buttons stay away.
    var isWallpaper = false
    @ObservationIgnored private var touchedAt = -Double.infinity
    @ObservationIgnored var hasVoiceOver: () -> Bool = { NSWorkspace.shared.isVoiceOverEnabled }

    init(model: RoomModel) { self.model = model; settings = model.settings }

    // MARK: Showing

    /// The mouse moved over the room, or a key was pressed.
    func touch(now: TimeInterval = MacClock.now()) { touchedAt = now; check(now: now) }

    /// Called several times a second.
    func check(now: TimeInterval = MacClock.now()) {
        model.forgetOldPress(now: now)
        let sound = model.beatState
        if beat != sound { beat = sound }
        model.finishSetupIfReady(now: now)
        if model.isSettingUp, isTuning { isTuning = false; focus = nil }
        if let focus, !spots.contains(focus) { self.focus = nil }
        let shows = !isWallpaper && model.isSettingUp == false && model.hasSong && (now - touchedAt < Self.staysFor || model.shownState == .paused || focus != nil || isTuning || hasVoiceOver())
        if isShown != shows { isShown = shows }
    }

    func toggleTune() { guard !model.isSettingUp else { return }; isTuning.toggle(); focus = nil; touch() }
    func clicked() { focus = nil; touch() }

    /// Closes whatever is open. False when there was nothing to close.
    func escape() -> Bool {
        if isTuning { isTuning = false; focus = nil; touch(); return true }
        if focus != nil { focus = nil; touch(); return true }
        return false
    }

    /// Not until Spotify's first answer, or the wrong button would flash up.
    var showsSetup: Bool { model.isSettingUp && model.hasRead }

    // MARK: The keyboard

    /// Everything Tab can reach right now, in order.
    var spots: [Spot] {
        if model.isSettingUp {
            guard showsSetup else { return [] }
            return [setupSpotify.button == nil ? nil : .allowSpotify, setupAudio.button == nil ? nil : .allowAudio, finishTitle == nil ? nil : .finish].compactMap(\.self)
        }
        var all: [Spot] = []
        if isTuning {
            all = [.close, .scene, .light, .marks, .lyrics, .glow, .covers, .display, .showAs]
            if canNudge { all += [.earlier, .later] }
            if beatHelp != nil { all.append(.beat) }
        }
        if isWallpaper { return all }
        if model.fix != nil { all.append(.message) }
        if model.hasSong { all += [.previous, .play, .next, .tune] }
        return all
    }

    func tab(back: Bool) {
        let all = spots
        guard !all.isEmpty else { return }
        if let focus, let i = all.firstIndex(of: focus) { self.focus = all[(i + (back ? all.count - 1 : 1)) % all.count] } else { focus = back ? all.last : all.first }
        touch()
    }

    func press(_ spot: Spot) {
        switch spot {
        case .previous: model.send(.previous)
        case .play: model.playPause()
        case .next: model.send(.next)
        case .tune: let byKey = focus != nil; toggleTune(); if byKey { focus = isTuning ? .close : .tune }
        case .close: let byKey = focus != nil; isTuning = false; focus = byKey && model.hasSong ? .tune : nil
        case .message: if let fix = model.fix { model.perform(fix) }
        case .allowSpotify: if let fix = setupSpotify.button { model.perform(fix) }
        case .allowAudio: if let fix = setupAudio.button { model.perform(fix) }
        case .finish: model.finishSetup()
        case .earlier: model.nudgeLyrics(-1)
        case .later: model.nudgeLyrics(1)
        case .beat: if let fix = beatHelp { model.perform(fix) }
        case .scene, .light, .marks, .lyrics, .covers, .display, .showAs: adjust(spot, 1, wraps: true)
        case .glow: break
        }
        touch()
    }

    /// Left and right on a row or the slider. False when this spot has nothing to change.
    @discardableResult func adjust(_ spot: Spot, _ step: Int, wraps: Bool = false) -> Bool {
        if spot == .glow { setGlow(((settings.glow * 20).rounded() + Double(step)) / 20); return true }
        guard let row = rows.first(where: { $0.spot == spot }), !row.options.isEmpty else { return false }
        let at = (row.selected ?? 0) + step, count = row.options.count
        row.pick(wraps ? (at + count) % count : min(count - 1, max(0, at)))
        touch()
        return true
    }
    func setGlow(_ value: Double) { settings.glow = value; touch() }

    // MARK: Tune

    var rows: [Choice] {
        func row<T: CaseIterable & RawRepresentable & Equatable>(_ spot: Spot, _ title: String, _ now: T, _ set: @escaping @MainActor (T) -> Void) -> Choice where T.RawValue == String {
            let all = Array(T.allCases)
            return Choice(spot: spot, title: title, options: all.map(\.rawValue), selected: all.firstIndex(of: now)) { set(all[$0]) }
        }
        let scenes = RoomScene.allCases, names = Self.shortNames(displays)
        return [
            Choice(spot: .scene, title: "Scene", options: ["Auto"] + scenes.map(\.rawValue), selected: model.choice.flatMap { scenes.firstIndex(of: $0) }.map { $0 + 1 } ?? 0) { [model] in model.choice = $0 == 0 ? nil : scenes[$0 - 1] },
            row(.light, "Light", settings.lightMode) { [settings] in settings.lightMode = $0 },
            row(.marks, "Marks", settings.marks) { [settings] in settings.marks = $0 },
            row(.lyrics, "Lyrics", settings.lyricStyle) { [settings] in settings.lyricStyle = $0 },
            Choice(spot: .covers, title: "Other covers", options: ["On", "Off"], selected: settings.showsOtherCovers ? 0 : 1) { [model] in model.showOtherCovers($0 == 0) },
            Choice(spot: .display, title: "Display", options: names, selected: displays.firstIndex { $0.id == displayID }) { [weak self] in
                guard let self, displays.indices.contains($0) else { return }
                chooseDisplay(displays[$0].id)
            },
            row(.showAs, "Show as", showAs) { [weak self] in self?.chooseShowAs($0) },
        ]
    }

    /// "MacBook" and "Sceptre", unless two would look the same.
    static func shortNames(_ displays: [Display]) -> [String] {
        let short = displays.map { $0.isBuiltIn ? "MacBook" : $0.name.split(separator: " ").first.map(String.init) ?? $0.name }
        return short.enumerated().map { i, name in short.filter { $0 == name }.count > 1 ? displays[i].name : name }
    }

    var canNudge: Bool { model.lyrics.sheet != nil }
    var timing: String {
        guard canNudge else { return "No lyrics" }
        let tenths = Int((model.nudge * 10).rounded())
        return tenths == 0 ? "On time" : String(format: "%.1f s %@", abs(Double(tenths)) / 10, tenths < 0 ? "earlier" : "later")
    }

    /// The button beside "Beat is off", or nil while the beat works.
    var beatHelp: Fix? {
        if !model.followsBeat { return .allowAudio }
        return beat == .silent || beat == .failed ? .openAudioSettings : nil
    }

    // MARK: First run

    struct Permission: Equatable { var button: Fix?, status = "", isReady = true }

    var setupSpotify: Permission {
        switch model.state {
        case .missing: Permission(status: "Not installed")
        case .closed: Permission(button: .openSpotify)
        case .notAsked: Permission(button: .allowSpotify)
        case .asking: Permission(status: "Waiting for macOS")
        case .refused: Permission(button: .openAutomationSettings)
        case .nothing, .item: Permission(status: "Allowed")
        }
    }
    var canSeeSpotify: Bool { switch model.state { case .nothing, .item: true; default: false } }

    var setupAudio: Permission {
        guard canSeeSpotify else { return Permission(status: "After Spotify") }
        guard model.followsBeat else { return Permission(button: .allowAudio) }
        if model.soundIsAsking { return Permission(status: "Waiting for macOS") }
        // macOS doesn't say whether it was allowed. Hearing something is the only proof.
        return switch beat {
        case .hearing: Permission(status: "Allowed")
        case .silent, .failed: Permission(button: .openAudioSettings)
        case .off, .starting: Permission(status: model.shownState == .playing ? "Listening…" : "Press play in Spotify")
        }
    }
    /// Setup can always be left once Spotify is allowed.
    var finishTitle: String? { !canSeeSpotify ? nil : model.followsBeat && beat != .silent && beat != .failed ? "Start" : "Continue without the beat" }
}
