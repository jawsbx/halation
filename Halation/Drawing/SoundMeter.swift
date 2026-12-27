import SwiftUI

/// A plain meter for checking the sound. It only shows with the debug panel (press D).
struct SoundMeter: View {
    let read: () -> SoundFrame

    var body: some View {
        TimelineView(.animation) { _ in
            let frame = read()
            Canvas { canvas, size in
                let gap = size.width * 0.006, dot = size.height * 0.8, bar = (size.width - dot - gap * 28) / 24
                for (i, level) in frame.bands.enumerated() {
                    let height = max(bar, size.height * CGFloat(level))
                    canvas.fill(Path(roundedRect: CGRect(x: CGFloat(i) * (bar + gap), y: size.height - height, width: bar, height: height), cornerRadius: bar / 2),
                                with: .color(.white.opacity(0.2 + 0.7 * Double(level))))
                }
                let width = dot * (0.45 + 0.55 * CGFloat(frame.beat))
                canvas.fill(Path(ellipseIn: CGRect(x: size.width - dot / 2 - width / 2, y: size.height / 2 - width / 2, width: width, height: width)),
                            with: .color(.white.opacity(0.12 + 0.88 * Double(frame.beat))))
            }
        }
        .accessibilityHidden(true)
    }
}

struct SoundMeterPlace: View {
    let model: RoomModel
    let debug: DebugValues

    var body: some View {
        GeometryReader { area in
            let unit = area.size.height / 720
            if debug.isShown, case .item = model.state {
                SoundMeter { [sound = model.sound] in sound.frame }
                    .frame(width: max(0, area.size.width - 192 * unit), height: 110 * unit)
                    .position(x: area.size.width / 2, y: 605 * unit)
            }
        }
    }
}
