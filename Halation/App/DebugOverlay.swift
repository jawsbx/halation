import AppKit
import SwiftUI

/// The latest values from each part, for checking only. Press D to show it.
@MainActor @Observable final class DebugValues {
    var isShown = false
    var frameRate = 0
    var maxFrameRate = 0
    var display = ""
    var window = ""
    var light = "Starting"
    var cover = ""
}

struct DebugOverlay: View {
    let values: DebugValues
    let model: RoomModel

    var body: some View {
        if values.isShown {
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 24, verticalSpacing: 6) {
                    row("Frame rate", "\(values.frameRate) of \(values.maxFrameRate)")
                    row("Display", values.display)
                    row("Window", values.window)
                    row("Spotify", spotify)
                    row("Clock", clock)
                    row("Sound", sound)
                    row("Drawing", values.light)
                    row("Cover", values.cover)
                    row("Scene", model.scene.rawValue + (model.choice == nil ? ", following the song" : ", your choice"))
                    row("Lyrics", model.lyrics.summary)
                    row("Words", String(format: "%+.1f s from you, %.0f ms for the speakers", model.nudge, -model.delay.seconds * 1000))
                }
            }
            .font(Figtree.font(15))
            .monospacedDigit()
            .padding(20)
            .background(Color(white: 0.11), in: .rect(cornerRadius: 12))
            .padding(48)
        }
    }

    private var spotify: String {
        switch model.state {
        case .missing: "Not installed"
        case .notAsked: "Not asked yet"
        case .closed: "Closed"
        case .asking: "Waiting for permission"
        case .refused: "Permission refused"
        case .nothing: "Open, nothing loaded"
        case .item(let item): "\(item.state == .playing ? "Playing" : "Paused"), \(item.kind)"
        }
    }

    private var sound: String {
        switch model.sound.state {
        case .off: "Off while paused"
        case .starting: "Starting"
        case .hearing: "Hearing Spotify"
        case .silent: "No sound arriving. Allow system audio to turn the beat on"
        case .failed: "Couldn't listen, trying again"
        }
    }

    private var clock: String { "\(RoomText.time(model.clock.position(at: MacClock.now()))) of \(RoomText.time(model.clock.length)). \(correction)" }

    private var correction: String {
        switch model.lastCorrection {
        case .started: "New song"
        case .ignored: "Matches Spotify"
        case .eased(let error): "Easing \(Int(error * 1000)) ms"
        case .jumped(let error): "Jumped \(String(format: "%.1f", error)) s"
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(Color(white: 0.65))
            Text(value).foregroundStyle(.white)
        }
    }
}

/// Counts the frames the display really delivers.
@MainActor final class FrameCounter: NSObject {
    private var link: CADisplayLink?
    private var frames = 0
    private var since: CFTimeInterval = 0
    private let report: (Int) -> Void

    init(report: @escaping (Int) -> Void) { self.report = report }

    func start(in view: NSView) {
        stop()
        frames = 0; since = 0
        link = view.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func tick(_ link: CADisplayLink) {
        if since == 0 { since = link.timestamp; return }
        frames += 1
        let passed = link.timestamp - since
        if passed >= 1 { report(Int((Double(frames) / passed).rounded())); frames = 0; since = link.timestamp }
    }
}
