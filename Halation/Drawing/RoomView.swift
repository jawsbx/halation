import AppKit
import OSLog
import SwiftUI

struct RoomLayer: NSViewRepresentable {
    let model: RoomModel, words: RoomWords, debug: DebugValues
    func makeNSView(context: Context) -> RoomView { RoomView(model: model, words: words, debug: debug) }
    func updateNSView(_ view: RoomView, context: Context) {}
}

/// Draws the room and its light at whatever speed the display runs. Skips frames that would look the same.
@MainActor final class RoomView: NSView {
    private let model: RoomModel, words: RoomWords, debug: DebugValues, metal = CAMetalLayer()
    private var renderer: RoomRenderer?, painter: RoomPainter?, link: CADisplayLink?
    private var light = EdgeLight(), lastTime: CFTimeInterval = 0, lastLook: LightLook?, lastFrame: RoomFrame?, needsDrawing = true, lastRoom: CFTimeInterval = 0
    private var wordsWait = WordsWait(), panLead = 0.0
    private var director = RoomDirector(), rings = RingMaker(), stage: Stage?
    private var time = 0.0, sceneBegan = 0.0, rest = 0.0, restStep = 0.0
    private var bases: [(key: String, soft: Picture?, weight: Double)] = []
    private let costs = GraphicsCosts(), roomCosts = GraphicsCosts()
    /// The light, brightness and room that are on screen now.
    private var lastLit: LightLook?, lastBright: Float = 1, shownRoom = 0, needsShowing = true
    private var pace = Pace.full, lastDrawn = 0.0, wordsMoved = 0.0, lastLoud = 0.0, lastBeat = 0.0
    #if DEBUG
    private var workload = Workload.now(), ticks = 0, lateTicks = 0
    #endif
    private var wasVisible = false
    private var sung: LyricSheet?, lyricsIn = 0.0, lastWord: TimeInterval?, glowShown = -1, glowStrength = 1.0, hasSwapped = false, hidesTitle = false, noteTime = 0.0
    private let log = Logger(subsystem: "local.halation.app", category: "light")

    init(model: RoomModel, words: RoomWords, debug: DebugValues) {
        self.model = model; self.words = words; self.debug = debug
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        metal.isOpaque = true
        metal.framebufferOnly = true
        // The room and the words above it reach the display together. Sent separately, they held each other up and one frame in five was late on the MacBook.
        metal.presentsWithTransaction = true
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        Task { [weak self] in
            // Preparing the drawing code takes a moment the first time, so the window doesn't wait for it.
            do {
                let began = MacClock.now(), new = try await Task.detached { try RoomRenderer() }.value
                self?.metal.device = new.device
                self?.renderer = new
                self?.painter = RoomPainter(new)
                self?.log.notice("ready in \((MacClock.now() - began) * 1000, format: .fixed(precision: 0), privacy: .public) ms")
            } catch { self?.log.error("no drawing: \(String(describing: error), privacy: .public)"); self?.debug.light = "Couldn't start" }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer { metal }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate(); link = nil
        guard window != nil else { return }
        // This link follows the window to whichever display it's on.
        link = displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
        resize()
    }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); resize() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); resize() }

    private func resize() {
        guard let window, bounds.width > 0, bounds.height > 0 else { return }
        metal.contentsScale = window.backingScaleFactor
        metal.drawableSize = convertToBacking(bounds).size
        setPace(.full)
        needsDrawing = true
    }

    private func setPace(_ new: Pace) {
        guard let screen = window?.screen else { return }
        let most = Float(screen.maximumFramesPerSecond), rate = Float(new.rate(Double(most)))
        pace = new
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    /// Only on a display that can do it, and only if you've turned it on.
    private var boost: Float {
        guard Settings.shared.brighterCore, let screen = window?.screen, screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1 else { return 1 }
        return 1.6
    }

    /// Square on a display with square corners. Rounded on the MacBook, and in a window.
    private var corner: Float {
        guard let window, !window.styleMask.contains(.titled), let screen = window.screen,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return 10 }
        return CGDisplayIsBuiltin(number) != 0 ? 10 : 0
    }

    /// Works out one frame of the room. Anything slow is already drawn, or being drawn elsewhere.
    private func arrange(_ wish: RoomModel.RoomInput, _ painter: RoomPainter, _ renderer: RoomRenderer, _ passed: TimeInterval) -> RoomFrame {
        let pixels = RoomRenderer.roomSize(metal.drawableSize), held = director.art
        func find(_ showing: RoomDirector.Showing) -> Stage? {
            let art = showing.art == nil ? nil : showing.art == held?.key && showing.art != wish.art?.key ? held : wish.art
            return painter.stage(key(showing, art), art)
        }
        func key(_ showing: RoomDirector.Showing, _ art: CoverArt?) -> Stage.Key {
            var key = Stage.Key(art: art?.key, isStudied: art?.findings != nil, scene: showing.scene, width: Int(pixels.width), height: Int(pixels.height), amount: wish.marks, glow: wish.colors.glow, accent: wish.colors.accent, isNeutral: wish.colors.isNeutral, isPale: wish.art?.colors.isPale == true)
            if showing.scene == .collage || (showing.scene == .words && model.plan.scrapUntil != nil), case .song(_, let title, let artist) = showing.content { key.labelWidth = labelWidth(title, artist) }
            return key
        }
        // Start on the next picture as soon as it's known, so it's ready by the time the old one has gone.
        if director.shown != wish.wanted { _ = find(wish.wanted) }
        let isNewSong = director.shown.map { $0.content != wish.wanted.content } ?? false
        let waits = wordsWait.step(wish.wanted.content, isLooking: model.choice == nil && model.lyrics.state == .looking, passed: passed) && isNewSong
        if director.step(wish.wanted, art: wish.art, passed: passed, isReady: { find($0) != nil && !waits }) { stage = nil; sceneBegan = time; tell(wish) }
        guard let shown = director.shown else { return RoomFrame(layout: RoomLayout(pixels: pixels)) }
        // The old song keeps its own colours while it fades.
        if shown.content == wish.wanted.content || stage == nil {
            if let new = painter.stage(key(shown, director.art), director.art) { stage = new }
        }

        restStep += ((wish.isPaused ? 1 : 0) - restStep) * (1 - exp(-passed * 6))
        rest += (restStep - rest) * (1 - exp(-passed * 6))
        if abs(rest - (wish.isPaused ? 1 : 0)) < 0.002 { rest = wish.isPaused ? 1 : 0; restStep = rest }
        // Everything that drifts uses this clock, so a paused room holds still.
        if !wish.reducesMotion { time += passed * (1 - rest) }

        var frame = RoomFrame(layout: RoomLayout(pixels: pixels))
        frame.base = blend(wish, renderer, passed)
        frame.time = time; frame.rest = rest; frame.step = Int(time * 10); frame.scene = shown.scene
        frame.shown = director.fade.value; frame.art = director.artFade.value
        if words.opacity != frame.shown { words.opacity = frame.shown }
        if words.isPaused != wish.isPaused { words.isPaused = wish.isPaused }
        sing(wish, passed)
        tellNoLyrics(passed)
        frame.scrap = words.scrap
        guard let stage, stage.key.scene == shown.scene, stage.key.art == shown.art else { return frame }
        frame.layout = stage.layout; frame.shape = stage.shape
        frame.picture = stage.picture; frame.cut = stage.cut; frame.label = stage.label
        frame.beat = wish.reducesMotion ? 0 : Double(wish.sound.beat) * (1 - rest)
        frame.pan = shown.scene == .collage ? stage.layout.pan(stage.shape, time: time, since: panTime) : 0

        var marks = MarksFrame()
        marks.scene = shown.scene; marks.amount = wish.marks; marks.step = frame.step; marks.pan = frame.pan; marks.rest = rest
        if !wish.reducesMotion {
            marks.beat = frame.beat; marks.beatNumber = wish.sound.beats; marks.bands = wish.sound.bands
            marks.rings = rings.step(beats: wish.sound.beats, time: time)
        }
        frame.drawing = marks.drawing
        if !stage.front.isEmpty { frame.front = stage.front[marks.drawing] }
        if stage.key.art != nil { frame.back = painter.marks(marks, on: stage) }
        return frame
    }

    /// Moves the words along. They're worked out from the song's position on every frame, and only passed on when something moved.
    private func sing(_ wish: RoomModel.RoomInput, _ passed: TimeInterval) {
        guard words.scene == .words, case .song(let id, _, _) = words.content else { lyricsIn = 0; sung = nil; return }
        // Once the song itself has changed, the old words hold still while they fade.
        guard model.isOn(id) else { return }
        let sheet = model.lyrics.sheet
        // Words that turn up late, or are swapped for others, fade in instead of appearing.
        if sheet != sung { sung = sheet; lyricsIn = words.opacity < 0.02 ? 1 : 0 }
        lyricsIn = min(1, lyricsIn + passed / 0.4)
        let now = model.lyricTime, shown = WordMotion.smooth(lyricsIn)
        var lines = sheet?.lines(at: now, style: Settings.shared.lyricStyle, isCalm: wish.reducesMotion) ?? []
        for i in lines.indices { lines[i].opacity *= shown }
        // Arriving just before the singing, the large title would only flash up and go. On the scrap, it isn't needed at all.
        let wait = sheet.map { $0.nextStart(after: now) - now } ?? .infinity, scrap = sheet == nil ? 0 : model.plan.scrap(at: now)
        if hasSwapped { hidesTitle = wait < 3.4 }; if wait >= 3.4 { hidesTitle = false }
        hasSwapped = false
        let isOpening = model.plan.scrapUntil != nil && sheet?.lastBegun(at: now) == nil
        if words.scrap != scrap { words.scrap = scrap }
        let title = hidesTitle || isOpening ? 0 : 1 - shown * (1 - (sheet?.title(at: now) ?? 1)), glow = RoomColors.color(wish.colors.glow)
        if words.title != title { words.title = title }
        if words.rest != rest { words.rest = rest }
        let strength = min(1, model.settings.glow)
        if glowShown != wish.colors.glow || glowStrength != strength { glowShown = wish.colors.glow; glowStrength = strength; words.glow = Color(cgColor: glow).opacity(strength) }
        if Redraw.words(words.lines, lines) { words.lines = lines; wordsMoved = lastTime }
        // How late a word lights up, in the debug log only. Never which word.
        let word = sheet?.moment(at: now).flatMap { m in m.started > 0 ? m.phrase.words[m.started - 1].start : nil }
        if let word, word != lastWord { log.debug("word +\((now - word) * 1000, format: .fixed(precision: 0), privacy: .public) ms") }
        lastWord = word
    }

    /// Says once per song that there are no lyrics, for about eight seconds, once the picture has settled.
    private var noteFor: RoomContent?
    private func tellNoLyrics(_ passed: TimeInterval) {
        guard noteTime < 9 else { return }
        if words.scene == .cover, director.fade.value == 1, case .song(let id, _, _) = words.content, model.isOn(id), model.hasNoLyrics { noteTime += passed }
        let note = WordMotion.smooth(WordMotion.part(noteTime, from: 0.3, over: 0.6)) * (1 - WordMotion.smooth(WordMotion.part(noteTime, from: 8, over: 0.6)))
        if words.note != note { words.note = note }
    }

    private var measured: (text: String, width: Double) = ("", 0)
    private func labelWidth(_ title: String, _ artist: String) -> Double {
        if measured.text != title + "\n" + artist { measured = (title + "\n" + artist, RoomPainter.labelWidth(title, artist)) }
        return measured.width
    }

    private var panTime: TimeInterval { time - sceneBegan + panLead }
    /// Another cover may only follow once this picture has settled, and a hidden face has had its moment.
    private var isSettled: Bool {
        guard director.settled >= ScenePlan.hold else { return false }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        return words.scene != .collage || calm || !words.shape.showsFaceLater || panTime >= RoomLayout.faceDone
    }

    /// The words change at the same moment as the picture.
    private func tell(_ wish: RoomModel.RoomInput) {
        guard let shown = director.shown else { return }
        let left = model.choice == nil ? min(model.plan.end, model.plan.nextChange(after: model.lyricTime)) - model.lyricTime : .infinity
        panLead = shown.scene == .collage ? RoomLayout.panLead(ArtShape(director.art?.findings), left: left) : 0
        words.content = shown.content; words.scene = shown.scene; hasSwapped = true
        if shown.content != noteFor { noteFor = shown.content; noteTime = 0 }
        words.isPaper = director.art?.isPaper == true; words.shape = ArtShape(director.art?.findings)
        if case .song(_, let title, let artist) = shown.content { words.labelWidth = labelWidth(title, artist) }
        let findings = director.art?.findings
        debug.cover = director.art == nil ? "None yet" : director.art!.isPaper ? "No cover, cream paper" : "\(findings?.cutout.map { "Cut-out, \($0.letters.count) letters" } ?? "Plain print, \(findings?.reason ?? "still looking")"), \(String(format: "#%06X", wish.colors.glow))"
        log.notice("showing \(shown.scene.rawValue, privacy: .public), \(self.debug.cover, privacy: .public)")
    }

    /// The blurred covers cross-fade while the sharp picture is away, so the room never cuts to black.
    private func blend(_ wish: RoomModel.RoomInput, _ renderer: RoomRenderer, _ passed: TimeInterval) -> [RoomFrame.Base] {
        let goal = wish.art?.key ?? (wish.isLoading ? bases.max { $0.weight < $1.weight }?.key ?? "" : "")
        if !bases.contains(where: { $0.key == goal }) { bases.append((goal, wish.art.flatMap { renderer.picture($0.soft) }, bases.isEmpty ? 1 : 0)) }
        let part = 1 - exp(-passed * 1.9)
        for i in bases.indices { bases[i].weight += ((bases[i].key == goal ? 1 : 0) - bases[i].weight) * part }
        bases.removeAll { $0.key != goal && $0.weight < 0.003 }
        if bases.count == 1 { bases[0].weight = 1 }
        let sum = bases.reduce(0) { $0 + $1.weight }
        return bases.compactMap { base in base.soft.map { .init(soft: $0, weight: base.weight / sum) } }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let isVisible = window?.occlusionState.contains(.visible) == true
        if isVisible != wasVisible { wasVisible = isVisible; log.notice("\(isVisible ? "on screen, drawing" : "hidden, not drawing", privacy: .public)") }
        guard let renderer, let painter, let window, isVisible, metal.drawableSize.width > 0 else { lastTime = 0; return }
        let passed = lastTime == 0 ? 0 : min(1, link.targetTimestamp - lastTime)
        guard let input = model.lightInput(), let wish = model.roomInput(passed: passed, isSettled: isSettled) else { return }
        #if DEBUG
        ticks += 1; if passed > 1.5 / pace.rate(Double(window.screen?.maximumFramesPerSecond ?? 60)) { lateTicks += 1 }
        #endif
        lastTime = link.targetTimestamp
        let frame = arrange(wish, painter, renderer, passed)
        var look = light.step(input, passed: passed)
        look.spill *= Float(model.settings.glow)
        let wantsBoost = boost > 1
        if wantsBoost != metal.wantsExtendedDynamicRangeContent {
            metal.wantsExtendedDynamicRangeContent = wantsBoost
            metal.pixelFormat = wantsBoost ? .rgba16Float : .bgra8Unorm
            metal.colorspace = CGColorSpace(name: wantsBoost ? CGColorSpace.extendedSRGB : CGColorSpace.sRGB)
            needsDrawing = true
        }
        let now = link.targetTimestamp
        // Far below the quietest ordinary song.
        if wish.sound.loudness > -60 { lastLoud = now }
        if frame.beat > 0.02 || look.beat > 0.02 { lastBeat = now }
        if look != lastLook || frame != lastFrame { lastDrawn = now }
        lastLook = look
        let wanted = Pace.pick(wordsMove: now - wordsMoved < 0.5, sinceBeat: now - lastBeat, isFading: director.fade.value != 1 || director.artFade.value != 1, unchanged: now - lastDrawn, hears: model.beatState == .hearing, quiet: now - lastLoud)
        if wanted != pace { setPace(wanted) }
        if !renderer.isDrawingRoom, needsDrawing || (frame != lastFrame && now - lastRoom > Redraw.roomWait(lastFrame, frame)) {
            renderer.startRoom(frame, waits: false) { [roomCosts] in roomCosts.add($0) }
            if needsDrawing { needsShowing = true }
            needsDrawing = false; lastFrame = frame; lastRoom = now
        }
        // Then show it when it's done, or sooner if the light has visibly moved.
        let size = metal.drawableSize, most = Float(window.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1), bright = wantsBoost ? min(boost, max(1, most)) : 1, finished = renderer.finishedRooms
        guard needsShowing || finished != shownRoom || abs(bright - lastBright) > 0.01 || Redraw.light(lastLit, look, width: size.width, height: size.height), let drawable = metal.nextDrawable() else { return }
        lastLit = look; lastBright = bright; shownRoom = finished; needsShowing = false
        var sent: MTLCommandBuffer?
        renderer.draw(nil, look, into: drawable.texture, corner: corner, boost: bright, finish: { work in
            work.addCompletedHandler { [costs] in costs.add($0.gpuEndTime - $0.gpuStartTime) }
            sent = work
        })
        if let sent { sent.waitUntilScheduled(); drawable.present() }
        if let report = costs.report() {
            let room = roomCosts.report()
            #if DEBUG
            let work = Workload.now(), frames = Double(max(1, ticks))
            log.debug("\(self.ticks, privacy: .public) ticks, \(self.lateTicks, privacy: .public) late, app graphics \((work.graphics - self.workload.graphics) / frames, format: .fixed(precision: 2), privacy: .public) ms, main thread \((work.main - self.workload.main) / frames, format: .fixed(precision: 2), privacy: .public) ms each")
            workload = work; ticks = 0; lateTicks = 0
            #endif
            debug.light = String(format: "%.2f ms a frame, slowest %.2f", report.average, report.slowest)
            log.debug("\(report.frames, privacy: .public) frames, average \(report.average, format: .fixed(precision: 2), privacy: .public) ms, slowest \(report.slowest, format: .fixed(precision: 2), privacy: .public) ms at \(Int(self.metal.drawableSize.width), privacy: .public) wide, head \(look.head, format: .fixed(precision: 3), privacy: .public), room \(room?.frames ?? 0, privacy: .public) at \(room?.average ?? 0, format: .fixed(precision: 2), privacy: .public) ms")
        }
    }
}

#if DEBUG
/// What the whole app has cost so far, in milliseconds. SwiftUI's own drawing only shows up here.
struct Workload {
    var graphics = 0.0, main = 0.0
    @MainActor static func now() -> Workload {
        var out = Workload(), power = task_power_info_v2(), count = mach_msg_type_number_t(MemoryLayout<task_power_info_v2>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &power) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO_V2), $0, &count) } }
        if ok == KERN_SUCCESS { out.graphics = Double(power.gpu_energy.task_gpu_utilisation) / 1e6 }
        out.main = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6
        return out
    }
}
#endif

/// Adds up how long the graphics chip spends on each frame. Finished frames report from another thread.
final class GraphicsCosts: @unchecked Sendable {
    private let lock = NSLock()
    private var frames = 0, total = 0.0, slowest = 0.0, since = MacClock.now()

    func add(_ seconds: Double) { lock.withLock { frames += 1; total += seconds; slowest = max(slowest, seconds) } }

    /// About every two seconds, in milliseconds.
    func report() -> (frames: Int, average: Double, slowest: Double)? {
        lock.withLock {
            guard frames > 0, MacClock.now() - since >= 2 else { return nil }
            defer { frames = 0; total = 0; slowest = 0; since = MacClock.now() }
            return (frames, total / Double(frames) * 1000, slowest * 1000)
        }
    }
}
