import AppKit
import Observation
import OSLog

/// What the room knows right now. Views only read from it.
@MainActor @Observable final class RoomModel {
    private(set) var state = SpotifyState.closed
    private(set) var hasRead = false
    private(set) var clock = SongClock()
    private(set) var lastCorrection = SongClock.Correction.ignored
    /// Called when macOS is about to ask a question, and when it's been answered.
    @ObservationIgnored var onAsking: (Bool) -> Void = { _ in }
    @ObservationIgnored private(set) var sound: SoundTap!
    @ObservationIgnored private let listensToSound: Bool
    private(set) var soundIsAsking = false
    @ObservationIgnored private let link: SpotifyLink
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "local.halation.app", category: "clock")

    /// The scene you picked, or `nil` to follow the song.
    var choice: RoomScene?
    /// The scene the room is heading for.
    var scene: RoomScene { choice ?? plan.scene(at: lyricTime) }
    /// This song's scenes. Only worked out again when the song or its words change.
    var plan: ScenePlan {
        guard case .item(let item) = state, item.kind != .advert else { return .coverOnly }
        let key = PlanKey(id: item.id, length: item.length, words: lyrics.version)
        if let planned, planned.key == key { return planned.plan }
        let new = ScenePlan(lyrics.sheet, length: item.length)
        planned = (key, new)
        return new
    }
    private struct PlanKey: Equatable { var id: String, length: TimeInterval, words: Int }
    @ObservationIgnored private var planned: (key: PlanKey, plan: ScenePlan)?
    @ObservationIgnored let covers: CoverShelf
    @ObservationIgnored private var nudgeFor: String?
    @ObservationIgnored private var turns = CoverTurns()
    @ObservationIgnored private(set) var otherCoverShown: String?

    @ObservationIgnored let lyrics: LyricShelf
    @ObservationIgnored let delay = OutputDelay()
    /// Seconds later (or sooner) for this song's words.
    private(set) var nudge = 0.0

    @ObservationIgnored let settings: Settings
    /// `needsSetup` shows the first-time screen. Pretend runs pass `savesSetup: false`, so they never mark yours as done.
    init(link: SpotifyLink, listensToSound: Bool = true, covers: CoverShelf? = nil, lyrics: LyricShelf? = nil, settings: Settings = .shared, needsSetup: Bool = false, savesSetup: Bool = true) {
        self.settings = settings; self.savesSetup = savesSetup
        isSettingUp = needsSetup
        followsBeat = !needsSetup && (!listensToSound || settings.followsBeat)
        self.link = link
        self.covers = covers ?? CoverShelf()
        self.lyrics = lyrics ?? LyricShelf()
        self.listensToSound = listensToSound
        sound = SoundTap { [weak self] asking in Task { @MainActor in self?.soundAsking(asking) } }
    }

    private var isAsking: Bool { state == .asking || soundIsAsking }

    private func soundAsking(_ asking: Bool) {
        guard asking != soundIsAsking else { return }
        soundIsAsking = asking
        onAsking(isAsking)
    }

    func start() {
        let readings = link.readings
        listening = Task { [weak self] in for await state in readings { self?.take(state) } }
        link.start()
        if listensToSound, followsBeat { sound.start() }
    }

    func stop() { listening?.cancel(); link.stop(); if listensToSound { sound.stop() } }
    func send(_ command: SpotifyCommand) { link.send(command) }

    // MARK: Play and pause

    /// What the button should show. It changes the moment you press, then Spotify's own answer takes over.
    var shownState: PlayState? { guard case .item(let item) = state else { return nil }; return pressed?.state ?? item.state }
    var hasSong: Bool { if case .item = state { true } else { false } }
    private var pressed: (state: PlayState, id: String, until: TimeInterval)?

    func playPause(now: TimeInterval = MacClock.now()) {
        guard case .item(let item) = state, let shownState else { send(.playPause); return }
        pressed = (shownState == .playing ? .paused : .playing, item.id, now + 1.5)
        send(shownState == .playing ? .pause : .play)
    }
    /// If Spotify never agrees, the button goes back to the truth.
    func forgetOldPress(now: TimeInterval) { if let pressed, now > pressed.until { self.pressed = nil } }

    // MARK: Permissions and setup

    private(set) var isSettingUp: Bool
    /// Whether you've allowed listening. Nothing listens before that.
    private(set) var followsBeat: Bool
    @ObservationIgnored private let savesSetup: Bool
    @ObservationIgnored private var heardAt: TimeInterval?
    @ObservationIgnored private var askedInSetup = false
    /// For trying the app without Spotify.
    @ObservationIgnored var pretendBeatState: SoundState?
    var beatState: SoundState { listensToSound ? sound.state : pretendBeatState ?? .hearing }
    /// Opens Spotify or System Settings. Tests replace it.
    @ObservationIgnored var open: @MainActor (Fix) -> Void = RoomModel.reallyOpen

    /// The button under the message on screen.
    var fix: Fix? { if !isSettingUp, !hasSong, case .message(_, _, let fix) = message { fix } else { nil } }

    func perform(_ fix: Fix) {
        switch fix {
        case .allowSpotify: link.askPermission()
        case .allowAudio: allowBeat()
        case .openSpotify, .openAutomationSettings, .openAudioSettings: open(fix)
        }
    }
    private func allowBeat() {
        followsBeat = true; askedInSetup = isSettingUp
        if savesSetup { settings.followsBeat = true }
        if listensToSound { sound.start(); sound.askPermission() }
    }
    private static func reallyOpen(_ fix: Fix) {
        switch fix {
        case .openSpotify:
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: RealSpotifyLink.bundleID) { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
        case .openAutomationSettings, .openAudioSettings:
            let page = fix == .openAudioSettings ? "Privacy_AudioCapture" : "Privacy_Automation"
            if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(page)") { NSWorkspace.shared.open(url) }
        case .allowSpotify, .allowAudio: break
        }
    }

    func startSetup() { heardAt = nil; askedInSetup = false; isSettingUp = true }
    func finishSetup() {
        isSettingUp = false
        if savesSetup { settings.hasSetUp = true }
    }
    /// Once Spotify is playing and its sound arrives, there's nothing left to press.
    func finishSetupIfReady(now: TimeInterval) {
        guard isSettingUp, askedInSetup, shownState == .playing, beatState == .hearing else { heardAt = nil; return }
        guard let heardAt else { heardAt = now; return }
        if now - heardAt > 2 { finishSetup() }
    }
    /// After a visit to System Settings.
    func cameBack() { if listensToSound, followsBeat { sound.tryAgainIfSilent() } }

    // MARK: Choices shared by the menu and the Tune panel

    func showOtherCovers(_ on: Bool) { settings.showsOtherCovers = on; if !on { covers.stopLooking() } }

    /// Covers and lyrics are fetched again when they're next needed. Your choices stay.
    func clearSavedFiles() {
        Task.detached { for name in ["covers", "lyrics"] { try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "Halation/\(name)")) } }
    }

    /// Only for a song that was looked up and has none. Never for adverts, podcasts or instrumentals.
    var hasNoLyrics: Bool {
        guard case .item(let item) = state, item.kind == .song || item.kind == .localFile else { return false }
        return lyrics.state == .none
    }

    // MARK: What the light and picture need

    /// What the edge light should show right now. Nothing until Spotify's first answer, so opening Halation never flashes the wrong light.
    func lightInput() -> EdgeLight.Input? {
        guard hasRead else { return nil }
        var input = EdgeLight.Input()
        input.mode = settings.lightMode
        if isSettingUp {
            // A short light goes round by itself while you set things up.
            input.what = .song(id: "setup"); input.length = 1; input.isPlaying = true; input.mode = .drift; input.color = .nothingPlaying
            return input
        }
        input.reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard case .item(let item) = state else { input.color = .nothingPlaying; return input }
        let now = MacClock.now()
        input.what = .song(id: item.id)
        input.position = clock.position(at: now)
        input.length = item.length
        input.isPlaying = item.state == .playing && item.kind != .advert
        input.beat = soundNow(input.position).beat
        input.color = colors(of: item).map { LightColor($0.glow) }
        return input
    }
    /// For trying the app without Spotify.
    @ObservationIgnored var pretendSound: ((TimeInterval) -> SoundFrame)?
    @ObservationIgnored private var late = SoundDelay()
    /// The sound as you hear it now, which is a little after Halation does.
    private func soundNow(_ position: TimeInterval) -> SoundFrame { late.step(listensToSound ? sound.frame : pretendSound?(position) ?? SoundFrame(), at: MacClock.now(), delay: delay.now()) }

    // MARK: The words

    /// Whether this is still the song that's playing. The one on screen changes a little later.
    func isOn(_ id: String) -> Bool { if case .item(let item) = state { item.id == id } else { false } }
    /// The song's position as you hear it, with your own correction.
    var lyricTime: TimeInterval { clock.position(at: MacClock.now()) - delay.now() - nudge }

    /// In tenths of a second. Below zero is sooner.
    func nudgeLyrics(_ steps: Int) {
        guard case .item(let item) = state, lyrics.sheet != nil else { return }
        nudge = min(5, max(-5, ((nudge * 10).rounded() + Double(steps)) / 10))
        lyrics.settings.lyricNudges[item.id] = nudge == 0 ? nil : nudge
    }

    // MARK: The picture

    struct RoomInput { var wanted: RoomDirector.Showing, art: CoverArt?, colors: AlbumColors, isPaused: Bool, isLoading: Bool, sound: SoundFrame, marks: Double, reducesMotion: Bool }

    /// The album's colour, from Spotify's cover only, unless you picked one.
    func colors(of item: NowPlaying) -> AlbumColors? {
        guard var colors = covers.colors(of: item) else { return nil }
        let picked = settings.albumColors
        if !picked.isEmpty, let own = picked[CoverShelf.album(item).key] { colors.glow = own; colors.isNeutral = false }
        return colors
    }

    /// What the room should be showing. The director decides when it's safe to change.
    /// `isSettled` is false until the picture on screen has had its moment.
    func roomInput(passed: TimeInterval, isSettled: Bool = true) -> RoomInput? {
        guard hasRead else { return nil }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, marks = settings.marks.share
        guard case .item(let item) = state, !isSettingUp else {
            return RoomInput(wanted: .init(content: isSettingUp ? .setup : message, scene: .cover, art: nil), art: nil, colors: ColorPicker.noCover, isPaused: false, isLoading: false, sound: SoundFrame(), marks: marks, reducesMotion: calm)
        }
        let isPlaying = item.state == .playing
        var art: CoverArt?, isLoading = false
        switch covers.cover(of: item) {
        case .ready(let cover): art = cover
        case .none: art = .paper
        case .loading: isLoading = true
        }
        let others = art == nil ? [] : covers.otherCovers(of: item)
        let scene = scene, wait = !isSettled ? nil : plan.coverWait(at: lyricTime, in: scene, isAuto: choice == nil, sheet: lyrics.sheet)
        otherCoverShown = turns.step(song: item.id, others: others.map(\.key), isPlaying: isPlaying && art != nil, passed: passed, wait: wait)
        if let otherCoverShown, let other = others.first(where: { $0.key == otherCoverShown }) { art = other }
        let content = item.kind == .advert ? RoomContent.song(id: item.id, title: "Advert", artist: "") : .song(id: item.id, title: item.title, artist: item.artist)
        return RoomInput(wanted: .init(content: content, scene: scene, art: art?.key), art: art, colors: colors(of: item) ?? ColorPicker.noCover, isPaused: !isPlaying, isLoading: isLoading,
                         sound: soundNow(clock.position(at: MacClock.now())), marks: marks, reducesMotion: calm)
    }

    /// The other cover on screen won't be used again.
    func hideThisCover() {
        guard let otherCoverShown else { return }
        settings.hiddenCovers.append(otherCoverShown)
        turns.reset()
    }

    private var message: RoomContent {
        switch state {
        case .asking: .message(title: "macOS is asking", help: "Choose Allow, so Halation can see what’s playing.")
        case .refused: .message(title: "Halation can’t see Spotify", help: "Turn it on in System Settings, under Privacy & Security, then Automation.", fix: .openAutomationSettings)
        case .notAsked: .message(title: "Halation can’t see Spotify yet", help: "Press the button, then choose Allow when macOS asks.", fix: .allowSpotify)
        case .missing: .message(title: "Spotify isn’t on this Mac", help: "Install it from spotify.com, then come back here.")
        case .nothing: .message(title: "Nothing is playing", help: "Play something in Spotify. The room lights up by itself.")
        case .closed, .item: .message(title: "Spotify isn’t open", help: "Open it and play something. The room lights up by itself.", fix: .openSpotify)
        }
    }

    func take(_ new: SpotifyState) {
        let wasAsking = isAsking
        defer { if isAsking != wasAsking { onAsking(isAsking) } }
        if case .item(let item) = new {
            lastCorrection = clock.read(item)
            log.debug("correction \(String(describing: self.lastCorrection), privacy: .public) at \(item.position, format: .fixed(precision: 3), privacy: .public) s, shown \((MacClock.now() - item.readAt) * 1000, format: .fixed(precision: 1), privacy: .public) ms after reading")
        }
        if case .item(let item) = new { sound.setPlaying(item.state == .playing) } else { sound.setPlaying(false) }
        if case .item(let item) = new {
            if item.id != nudgeFor { nudgeFor = item.id; nudge = lyrics.settings.lyricNudges[item.id] ?? 0 }
            lyrics.follow(item)
        }
        if let old = pressed, case .item(let item) = new, item.id == old.id, item.state != old.state {} else { pressed = nil }
        if state != new { state = new }
        hasRead = true
    }
}
