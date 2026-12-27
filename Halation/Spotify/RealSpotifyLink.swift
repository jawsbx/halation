import AppKit
import OSLog

/// Reads the Spotify Mac app. All of it happens on one background queue.
final class RealSpotifyLink: SpotifyLink, @unchecked Sendable {
    static let bundleID = "com.spotify.client"
    let readings: AsyncStream<SpotifyState>
    private let output: AsyncStream<SpotifyState>.Continuation
    private let queue = DispatchQueue(label: "halation.spotify", qos: .userInitiated)
    // Timings only. Song names never go in the log.
    private let log = Logger(subsystem: "local.halation.app", category: "spotify")
    private var turn = 0                       // replaced whenever a new reading is planned, so old plans are dropped
    private var isStopped = true, mayAsk = false
    private var details: NowPlaying?           // the last item read in full
    private var lastState = SpotifyState.closed
    private var failures = 0
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init() { (readings, output) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(8)) }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append((workspace, workspace.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.bundleID else { return }
                self?.readSoon()
            }))
        }
        // Unofficial, so it's only a hint to read now. Everything still works without it.
        let system = DistributedNotificationCenter.default()
        observers.append((system, system.addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"), object: nil, queue: nil) { [weak self] _ in
            self?.log.debug("notice")
            self?.readSoon()
        }))
        queue.async { self.isStopped = false; self.read() }
    }

    func stop() {
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
        queue.async { self.isStopped = true; self.turn += 1 }
    }

    func askPermission() { queue.async { self.mayAsk = true; self.read() } }

    func send(_ command: SpotifyCommand) {
        queue.async {
            guard let spotify = Self.messenger(), spotify.permission(ask: false) == .allowed else { return }
            do { try spotify.send(command) } catch { self.log.error("command failed: \(String(describing: error), privacy: .public)") }
            self.read()
            // Spotify can take a moment to change, and a paused song is otherwise only read every 3 seconds.
            self.queue.asyncAfter(deadline: .now() + 0.4) { self.read() }
        }
    }

    private func readSoon() { queue.async { self.read() } }

    private static func messenger() -> SpotifyMessenger? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }.map { SpotifyMessenger(pid: $0.processIdentifier) }
    }

    // MARK: Reading

    private func read() {
        guard !isStopped else { return }
        turn += 1
        let state = nextState()
        if let state { publish(state) }
        let wait: TimeInterval = switch state ?? lastState {
        case .item(let item) where item.state == .playing: 1
        case _ where state == nil: 1           // that reading failed, so try again soon
        default: 3
        }
        let planned = turn
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.turn == planned else { return }
            self.read()
        }
    }

    private func publish(_ state: SpotifyState) {
        lastState = state
        output.yield(state)
    }

    /// `nil` means Spotify didn't answer properly this time, so the last known state still stands.
    private func nextState() -> SpotifyState? {
        guard let spotify = Self.messenger() else { details = nil; return NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) == nil ? .missing : .closed }
        switch spotify.permission(ask: false) {
        case .allowed: break
        case .refused: return .refused
        case .notAsked:
            guard mayAsk else { return .notAsked }
            mayAsk = false
            publish(.asking)
            let answer = spotify.permission(ask: true)
            log.notice("permission: \(String(describing: answer), privacy: .public)")
            if answer != .allowed { return answer == .refused ? .refused : nil }
        case .unknown: return nil
        }
        do {
            let state = try item(from: spotify)
            failures = 0
            return state
        } catch SpotifyMessenger.Failure.refused { return .refused
        } catch SpotifyMessenger.Failure.gone { details = nil; return .closed
        } catch SpotifyMessenger.Failure.nothingLoaded { return .nothing
        } catch {
            failures += 1
            log.error("reading failed \(self.failures) times: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    private func item(from spotify: SpotifyMessenger) throws -> SpotifyState {
        guard let state = try spotify.playState() else { return .nothing }
        // If the song changes halfway through, the parts wouldn't belong together. Read again.
        for _ in 0..<3 {
            let id = try spotify.text("ID  ")
            guard !id.isEmpty else { return .nothing }
            var item = try details.flatMap { $0.id == id ? $0 : nil } ?? fullDetails(id: id, from: spotify)
            let before = MacClock.now()
            item.position = try spotify.number("pPos")
            let after = MacClock.now()
            item.readAt = (before + after) / 2
            item.state = state
            if details?.id != id, try spotify.text("ID  ") != id { continue }
            details = item
            log.debug("read in \((after - before) * 1000, format: .fixed(precision: 2), privacy: .public) ms, kind \(String(describing: item.kind), privacy: .public), length \(item.length, format: .fixed(precision: 3), privacy: .public) s")
            return .item(item)
        }
        throw SpotifyMessenger.Failure.other(0)
    }

    private func fullDetails(id: String, from spotify: SpotifyMessenger) throws -> NowPlaying {
        NowPlaying(id: id, title: try spotify.text("pnam"), artist: try spotify.text("pArt"), album: try spotify.text("pAlb"), albumArtist: try spotify.text("pAlA"),
                   length: try spotify.number("pDur", of: SpotifyMessenger.track) / 1000,   // Spotify's dictionary says seconds, but it sends milliseconds
                   coverURL: URL(string: try spotify.text("aUrl")), state: .paused, position: 0, readAt: 0)
    }
}
