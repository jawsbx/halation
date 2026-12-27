import CoreAudio
import Foundation
import OSLog
import os

/// Listens to Spotify while it plays, and keeps the latest levels ready for drawing. Never saves or sends sound.
final class SoundTap: @unchecked Sendable {
    /// How long to keep listening after a pause. Letting go also removes macOS's privacy dot.
    static let restAfter: TimeInterval = 10

    private struct Shared { var frame = SoundFrame(); var state = SoundState.off; var isAsking = false }
    private let shared = OSAllocatedUnfairLock(initialState: Shared())
    private let queue = DispatchQueue(label: "halation.sound", qos: .userInteractive)
    // Timings and counts only.
    private let log = Logger(subsystem: "local.halation.app", category: "sound")
    private let onAsking: @Sendable (Bool) -> Void

    // Everything below is only touched on `queue`.
    private var tap: ProcessTap?, analyzer: SoundAnalyzer?, timer: DispatchSourceTimer?
    private var isWanted = false, asksOnce = false, unwantedSince: TimeInterval = 0, ticks = 0, retryAt: TimeInterval = 0
    private var secondsSilent = 0, secondsStalled = 0, last = (calls: 0, withSound: 0, beats: 0)
    private var needsRebuild = false, listener: AudioObjectPropertyListenerBlock?

    /// `onAsking` says when macOS may be showing its permission question.
    init(onAsking: @escaping @Sendable (Bool) -> Void) { self.onAsking = onAsking }

    /// The newest levels. Safe to read from drawing code: it never waits for the sound.
    var frame: SoundFrame { shared.withLock { $0.frame } }
    var state: SoundState { shared.withLock { $0.state } }

    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            let changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.needsRebuild = true }
            listener = changed
            var address = AudioObjects.address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectAddPropertyListenerBlock(AudioObjects.system, &address, queue, changed)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(1))
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer
        }
    }

    /// Lets go of everything before returning, unless macOS is still waiting for your answer.
    func stop() {
        let done = DispatchSemaphore(value: 0)
        queue.async { [self] in
            timer?.cancel(); timer = nil
            if let listener { var address = AudioObjects.address(kAudioHardwarePropertyDefaultOutputDevice); AudioObjectRemovePropertyListenerBlock(AudioObjects.system, &address, queue, listener) }
            letGo(.off)
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1)
    }

    /// Tries once even while nothing plays, so macOS asks its question right after you press the button.
    func askPermission() { queue.async { [self] in asksOnce = true; retryAt = 0; if state == .silent { tap = nil } } }

    /// You may have just allowed it in System Settings. Only a new start can tell.
    func tryAgainIfSilent() { queue.async { [self] in if state == .silent || state == .failed { tap = nil; retryAt = 0 } } }

    /// Say whether Spotify is playing.
    func setPlaying(_ playing: Bool) {
        queue.async { [self] in
            guard playing != isWanted else { return }
            isWanted = playing
            unwantedSince = MacClock.now()
            retryAt = 0
        }
    }

    // MARK: On the sound queue

    private func tick() {
        ticks += 1
        let now = MacClock.now()
        if !isWanted, tap != nil, now - unwantedSince > Self.restAfter { letGo(.off) }
        if needsRebuild { needsRebuild = false; if tap != nil { log.notice("output changed"); tap = nil } }
        if isWanted || asksOnce, tap == nil, now >= retryAt { listen() }

        if let tap, let analyzer {
            let samples = tap.ring.take()
            if !samples.isEmpty { analyzer.feed(samples) }
            let frame = analyzer.frame
            shared.withLock { $0.frame = frame }
        } else {
            shared.withLock { if $0.frame.beat > 0.001 || $0.frame.bands.contains(where: { $0 > 0.001 }) { $0.frame.beat *= 0.94; $0.frame.bands = $0.frame.bands.map { $0 * 0.94 } } }
        }
        if ticks % 100 == 0 { everySecond() }
    }

    private func listen() {
        let processes = AudioObjects.spotify()
        guard !processes.isEmpty else { retryAt = MacClock.now() + 0.5; return }
        set(.starting)
        let began = MacClock.now()
        // Starting takes a moment. Much longer means macOS is asking you something.
        shared.withLock { $0.isAsking = true }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, self.shared.withLock({ $0.isAsking }) else { return }
            self.onAsking(true)
        }
        defer { shared.withLock { $0.isAsking = false }; onAsking(false) }
        do {
            let new = try ProcessTap(processes: processes)
            tap = new
            asksOnce = false; unwantedSince = MacClock.now()
            analyzer = SoundAnalyzer(rate: new.rate)
            secondsSilent = 0; secondsStalled = 0; last = (0, 0, 0)
            log.notice("listening after \((MacClock.now() - began) * 1000, format: .fixed(precision: 0), privacy: .public) ms at \(new.rate, privacy: .public) Hz")
        } catch {
            let failure = error as? ProcessTap.Failure
            log.error("couldn't listen: \(failure?.step ?? "?", privacy: .public) \(failure?.code ?? 0, privacy: .public)")
            retryAt = MacClock.now() + 3
            set(.failed)
        }
    }

    private func letGo(_ state: SoundState) {
        if tap != nil { log.notice("stopped listening") }
        tap = nil; analyzer = nil
        set(state)
    }

    private func set(_ state: SoundState) { shared.withLock { $0.state = state } }

    private func everySecond() {
        guard let tap, let analyzer else { return }
        let calls = tap.ring.calls.load(ordering: .relaxed), withSound = tap.ring.callsWithSound.load(ordering: .relaxed)
        let newCalls = calls - last.calls, newSound = withSound - last.withSound, newBeats = analyzer.beats - last.beats
        last = (calls, withSound, analyzer.beats)
        let processes = AudioObjects.spotify(), isPlaying = processes.contains(where: AudioObjects.isPlaying)
        if newSound > 0 { secondsSilent = 0; set(.hearing) } else if isPlaying { secondsSilent += 1; if secondsSilent >= 4 { set(.silent) } }
        secondsStalled = isPlaying && newCalls == 0 ? secondsStalled + 1 : 0
        log.debug("callbacks \(newCalls, privacy: .public), with sound \(newSound, privacy: .public), beats \(newBeats, privacy: .public), loudness \(analyzer.frame.loudness, format: .fixed(precision: 1), privacy: .public), spotify \(isPlaying ? "playing" : "quiet", privacy: .public)")
        // Spotify was reopened, the speakers now run at another rate, or the sound stopped arriving.
        if processes != tap.processes || abs(tap.currentRate - tap.rate) > 1 || secondsStalled >= 3 {
            log.notice("starting again")
            self.tap = nil
        }
    }
}
