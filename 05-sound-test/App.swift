import AppKit
import CoreAudio

/// Everything runs on one queue except drawing. The window only reads the latest numbers.
final class Listener: @unchecked Sendable {
    struct Shown { var bands = [Float](repeating: 0, count: 24); var beat: Float = 0; var title = "Starting"; var note = "" }
    private let q = DispatchQueue(label: "sound", qos: .userInteractive), lock = NSLock(); private var shown = Shown()
    private let tap = SpotifyTap(); private var an: Analyzer?, madeFor: Ring?, timer: DispatchSourceTimer?, log: FileHandle?, frames: FileHandle?, ticks = 0, quietFor = 0, deadFor = 0, last = (calls: 0, loud: 0, beats: 0), t0 = Date(), needsRefresh = true, force = false, everHeard = false
    private var out = AudioObjectID(0), outRate = 0.0
    var now: Shown { lock.withLock { shown } }

    init() {
        let a = CommandLine.arguments; if let i = a.firstIndex(of: "--log"), i + 1 < a.count { let d = a[i + 1]; for n in ["log.txt", "frames.csv"] { FileManager.default.createFile(atPath: d + "/" + n, contents: nil) }; log = FileHandle(forWritingAtPath: d + "/log.txt"); frames = FileHandle(forWritingAtPath: d + "/frames.csv") }
        tap.say = { [weak self] in self?.write($0) }
        for s in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultOutputDevice] { var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain); AudioObjectAddPropertyListenerBlock(SpotifyTap.system, &a, q) { [weak self] _, _ in self?.needsRefresh = true } }
        let t = DispatchSource.makeTimerSource(queue: q); t.schedule(deadline: .now() + 0.2, repeating: .milliseconds(10), leeway: .milliseconds(1)); t.setEventHandler { [weak self] in self?.tick() }; t.resume(); timer = t
    }
    private func write(_ s: String) { log?.write(Data(String(format: "%7.2f  %@\n", Date().timeIntervalSince(t0), s).utf8)) }
    func quit() { q.sync { timer?.cancel(); tap.stop(); write("closed cleanly") } }

    private func tick() {
        ticks += 1
        if needsRefresh, ticks % 20 == 0 { needsRefresh = false; let o = SpotifyTap.output, r = SpotifyTap.get(o, kAudioDevicePropertyNominalSampleRate, 0.0)
            if out != 0, o != out || r != outRate { write("sound output changed to \(SpotifyTap.text(o, kAudioObjectPropertyName)), \(Int(r)) Hz"); force = true }; out = o; outRate = r; tap.refresh(force: force); force = false }
        if tap.running, madeFor !== tap.ring { madeFor = tap.ring; an = Analyzer(rate: tap.rate); last = (0, 0, 0); quietFor = 0; deadFor = 0 }
        let x = tap.running ? tap.ring.take() : []
        if !x.isEmpty, let an { an.feed(x) { f in self.frames?.write(Data((String(format: "%.3f,%.1f,%d,", f.time, f.loudness, f.beat == 1 ? 1 : 0) + f.raw.map { String(format: "%.1f", $0) }.joined(separator: ",") + "\n").utf8)) } }
        let f = an?.frame; lock.withLock { if tap.running, let f { shown.bands = f.bands; shown.beat = f.beat } else { shown.bands = shown.bands.map { $0 * 0.94 }; shown.beat *= 0.9 } }
        if ticks % 100 == 0 { second() }
    }

    private func second() {
        if ticks % 300 == 0 { needsRefresh = true }
        let P = SpotifyTap.processes(), S = P.filter(SpotifyTap.isSpotify), playing = S.contains(where: SpotifyTap.isPlaying), others = P.filter { !SpotifyTap.isSpotify($0) && SpotifyTap.isPlaying($0) }.count
        let calls = tap.ring.calls.load(ordering: .relaxed), loud = tap.ring.loud.load(ordering: .relaxed), dc = calls - last.calls, dl = loud - last.loud, beats = an?.beats.count ?? 0
        if dl > 0 { everHeard = true; quietFor = 0 } else if playing { quietFor += 1 }; deadFor = tap.running && playing && dc == 0 ? deadFor + 1 : 0
        let tempo = an?.tempo(); write("spotify \(playing ? "playing" : "quiet")  others playing \(others)  callbacks \(dc)  with sound \(dl)  loudness \(String(format: "%.1f", an?.frame.loudness ?? -120))  beats +\(max(0, beats - last.beats))  tempo \(tempo.map { String(format: "%.1f, %.0f%% steady", $0.bpm, $0.steady * 100) } ?? "-")")
        last = (calls, loud, beats)
        if deadFor == 3 { write("no callbacks for 3 s, trying the other way"); tap.swapWay() }
        let (t, n): (String, String) = S.isEmpty ? ("Open Spotify", "The test starts by itself when Spotify is open.")
            : !playing ? ("Press play in Spotify", "Only Spotify moves this meter. Other sounds shouldn't.")
            : dl > 0 ? ("Hearing Spotify", "Tap your foot to the music. The dot should pulse with you.")
            : quietFor < 4 ? ("Listening", "") : ("Spotify is playing, but no sound is coming through", "In System Settings, open Privacy & Security, then Screen & System Audio Recording, and turn on Halation Sound Test.")
        lock.withLock { shown.title = t; shown.note = n }
    }
}

final class Meter: NSView {
    let listener: Listener; private var link: CADisplayLink?
    init(_ l: Listener) { listener = l; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override func viewDidMoveToWindow() { link?.invalidate(); guard window != nil else { return }; link = displayLink(target: self, selector: #selector(step)); link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60); link?.add(to: .main, forMode: .common) }
    @objc private func step() { needsDisplay = true }
    override func draw(_ r: NSRect) {
        let s = listener.now, w = bounds.width, h = bounds.height, white = NSColor(red: 0.95, green: 0.94, blue: 0.91, alpha: 1)
        NSColor.black.setFill(); bounds.fill()
        let left: CGFloat = 40, right = w - 190, gap: CGFloat = 6, bw = (right - left - gap * 23) / 24, base: CGFloat = 120, tall = h - base - 50
        for (i, v) in s.bands.enumerated() { let y = max(bw, tall * CGFloat(v)); white.withAlphaComponent(0.25 + 0.7 * CGFloat(v)).setFill(); NSBezierPath(roundedRect: NSRect(x: left + CGFloat(i) * (bw + gap), y: base, width: bw, height: y), xRadius: bw / 2, yRadius: bw / 2).fill() }
        let c = NSPoint(x: w - 95, y: base + tall / 2), R = 26 + 26 * CGFloat(s.beat); white.withAlphaComponent(0.15 + 0.85 * CGFloat(s.beat)).setFill(); NSBezierPath(ovalIn: NSRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)).fill()
        (s.title as NSString).draw(at: NSPoint(x: left, y: 66), withAttributes: [.font: NSFont.systemFont(ofSize: 22, weight: .semibold), .foregroundColor: white])
        (s.note as NSString).draw(in: NSRect(x: left, y: 16, width: w - 80, height: 42), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: white.withAlphaComponent(0.7)])
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    let listener = Listener(); var window: NSWindow!, term: DispatchSourceSignal?
    func applicationDidFinishLaunching(_ n: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 420), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Halation Sound Test"; window.appearance = NSAppearance(named: .darkAqua); window.contentMinSize = NSSize(width: 620, height: 340); window.isReleasedWhenClosed = false; window.contentView = Meter(listener); window.center(); window.makeKeyAndOrderFront(nil); NSApp.activate()
        let m = NSMenu(), i = NSMenuItem(), sub = NSMenu(); sub.addItem(withTitle: "Quit Halation Sound Test", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); i.submenu = sub; m.addItem(i); NSApp.mainMenu = m
        signal(SIGTERM, SIG_IGN); term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main); term?.setEventHandler { NSApp.terminate(nil) }; term?.resume()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { listener.quit() }
}

@main struct Main { static func main() { let a = NSApplication.shared, d = Delegate(); a.delegate = d; a.setActivationPolicy(.regular); withExtendedLifetime(d) { a.run() } } }
