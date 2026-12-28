import SwiftUI

private enum Paint {
    static func hex(_ v: Int) -> Color { Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
    static let panel = hex(0x15161C), button = hex(0x20222B), quiet = hex(0xB4BCCF), time = hex(0xC3CAD9), allowed = hex(0xC6D0FF)
}

/// A white ring just outside whatever the keyboard is on, with a dark gap so it shows on white too.
private struct Ring: ViewModifier {
    let isOn: Bool, radius: Double, unit: Double
    func body(content: Content) -> some View {
        content.overlay {
            if isOn {
                RoundedRectangle(cornerRadius: (radius + 6) * unit).strokeBorder(.white, lineWidth: 3 * unit).padding(-6 * unit)
                RoundedRectangle(cornerRadius: (radius + 3) * unit).strokeBorder(.black, lineWidth: 3 * unit).padding(-3 * unit)
            }
        }
    }
}

/// Darkens a little while it's held down. Nothing else, so it never looks like a system button.
private struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.contentShape(.rect).opacity(configuration.isPressed ? 0.7 : 1) }
}

private struct SpotButton<Content: View>: View {
    let controls: Controls, spot: Spot, label: String, radius: Double, unit: Double
    @ViewBuilder let content: Content
    var body: some View {
        Button { controls.press(spot) } label: { content }
            .buttonStyle(Press()).focusable(false)
            .modifier(Ring(isOn: controls.focus == spot, radius: radius, unit: unit))
            .accessibilityLabel(label)
    }
}

/// The white button used by setup and by messages.
struct WhiteButton: View {
    let controls: Controls, spot: Spot, title: String, unit: Double
    var body: some View {
        SpotButton(controls: controls, spot: spot, label: title, radius: 28, unit: unit) {
            Text(title).font(Figtree.font(21 * unit, weight: 700)).foregroundStyle(.black).lineLimit(1).fixedSize()
                .padding(.horizontal, 29 * unit).frame(height: 54 * unit).background(.white, in: .capsule)
        }
    }
}

/// The bar, the Tune panel and the first-time setup, over the room.
struct ControlsView: View {
    let controls: Controls, words: RoomWords
    /// The bar and the Tune panel, next to the size they were first designed at.
    static let size = 0.65

    var body: some View {
        GeometryReader { area in
            let layout = RoomLayout(pixels: area.size), unit = layout.scale
            ZStack(alignment: .topLeading) {
                Color.clear.allowsHitTesting(false)
                if controls.isShown {
                    ControlBar(controls: controls, unit: unit * Self.size).offset(x: 80 * unit, y: (layout.height - 32 - 68 * Self.size) * unit).transition(.opacity)
                }
                // Follows the message on screen, so the button and its words always change together.
                if case .message(_, _, let fix?) = words.content, words.opacity > 0.3, !controls.isWallpaper, !controls.model.isSettingUp {
                    WhiteButton(controls: controls, spot: .message, title: fix.title, unit: unit)
                        .offset(x: 96 * unit, y: (layout.height / 2 + 72) * unit).opacity(words.opacity)
                }
                if controls.isTuning, !controls.isWallpaper, !controls.model.isSettingUp {
                    TunePanel(controls: controls, unit: unit * Self.size).offset(x: (layout.width - 40 - 352 * Self.size) * unit, y: 20 * unit).transition(.opacity)
                }
                if controls.showsSetup { SetupView(controls: controls, unit: unit, height: layout.height).transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.25), value: controls.isShown)
            .animation(.easeOut(duration: 0.2), value: controls.isTuning)
            .animation(.easeOut(duration: 0.6), value: controls.showsSetup)
        }
    }
}

private struct ControlBar: View {
    let controls: Controls, unit: Double

    var body: some View {
        let isPlaying = controls.model.shownState == .playing
        HStack(spacing: 10 * unit) {
            round(.previous, "Previous song", "backward.end")
            round(.play, isPlaying ? "Pause" : "Play", isPlaying ? "pause" : "play")
            round(.next, "Next song", "forward.end")
            round(.tune, "Tune the look", "slider.horizontal.3")
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                let clock = controls.model.clock
                Text("\(RoomText.time(clock.position(at: MacClock.now()))) of \(RoomText.time(clock.length))")
                    .font(Figtree.font(20 * unit, weight: 600)).monospacedDigit().foregroundStyle(Paint.time).lineLimit(1).fixedSize()
            }
            .padding(.leading, 15 * unit).padding(.trailing, 7 * unit)
        }
        .padding(.horizontal, 14 * unit).frame(height: 68 * unit)
        .background(.black, in: .capsule)
        .accessibilityElement(children: .contain).accessibilityLabel("Playback")
    }

    private func round(_ spot: Spot, _ label: String, _ icon: String) -> some View {
        SpotButton(controls: controls, spot: spot, label: label, radius: 24, unit: unit) {
            Image(systemName: icon).font(.system(size: 18 * unit, weight: .medium)).foregroundStyle(.white)
                .frame(width: 48 * unit, height: 48 * unit).background(Paint.button, in: .circle)
        }
    }
}

struct TunePanel: View {
    let controls: Controls, unit: Double

    var body: some View {
        let rows = controls.rows
        VStack(alignment: .leading, spacing: 10 * unit) {
            HStack {
                Text("Tune").font(Figtree.font(27 * unit, weight: 800)).tracking(-0.7 * unit).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
                Spacer()
                SpotButton(controls: controls, spot: .close, label: "Close", radius: 24, unit: unit) {
                    Image(systemName: "xmark").font(.system(size: 17 * unit, weight: .medium)).foregroundStyle(.white).frame(width: 48 * unit, height: 48 * unit).background(Paint.button, in: .circle)
                }
            }
            .padding(.bottom, -3 * unit)
            ForEach(rows.filter { ![.covers, .display, .showAs].contains($0.spot) }, id: \.spot) { row($0) }
            HStack(alignment: .top, spacing: 17 * unit) {
                VStack(alignment: .leading, spacing: 5 * unit) { label("Glow"); GlowSlider(controls: controls, unit: unit) }
                if let covers = rows.first(where: { $0.spot == .covers }) { row(covers).frame(width: 146 * unit) }
            }
            if let display = rows.first(where: { $0.spot == .display }), !display.options.isEmpty { row(display) }
            if let place = rows.first(where: { $0.spot == .showAs }) { row(place) }
            HStack(spacing: 6 * unit) {
                VStack(alignment: .leading, spacing: 0) {
                    label("Lyric timing")
                    Text(controls.timing).font(Figtree.font(19 * unit)).foregroundStyle(.white)
                }
                Spacer(minLength: 0)
                small(.earlier, "Earlier").accessibilityHint("Moves the lyrics a tenth of a second")
                small(.later, "Later").accessibilityHint("Moves the lyrics a tenth of a second")
            }
            if let fix = controls.beatHelp {
                HStack(spacing: 10 * unit) {
                    Text("Beat is off. Allow system audio to turn it on.").font(Figtree.font(15 * unit)).foregroundStyle(Paint.quiet).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    SpotButton(controls: controls, spot: .beat, label: fix.title, radius: 9, unit: unit) { smallText(fix == .allowAudio ? "Allow" : "Settings") }
                }
            }
        }
        .padding(.horizontal, 22 * unit).padding(.vertical, 14 * unit)
        .frame(width: 352 * unit)
        .background(Paint.panel, in: .rect(cornerRadius: 20 * unit))
        .contentShape(.rect)
        .accessibilityElement(children: .contain).accessibilityLabel("Tune")
    }

    private func label(_ text: String) -> some View { Text(text).font(Figtree.font(16 * unit)).foregroundStyle(Paint.quiet) }

    private func row(_ row: Choice) -> some View {
        VStack(alignment: .leading, spacing: 5 * unit) {
            label(row.title).accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(Array(row.options.enumerated()), id: \.offset) { i, option in
                    let isPicked = i == row.selected
                    Button { row.pick(i); controls.touch() } label: {
                        Text(option).font(Figtree.font(16 * unit, weight: 700)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(isPicked ? .black : .white)
                            .padding(.horizontal, 3 * unit)
                            .frame(maxWidth: .infinity).frame(height: 38 * unit)
                            .background(isPicked ? Color.white : .clear, in: .rect(cornerRadius: 7 * unit))
                    }
                    .buttonStyle(Press()).focusable(false)
                    .accessibilityLabel("\(row.title), \(option)").accessibilityAddTraits(isPicked ? .isSelected : [])
                }
            }
            .padding(4 * unit).background(.black, in: .rect(cornerRadius: 10 * unit))
            .modifier(Ring(isOn: controls.focus == row.spot, radius: 10, unit: unit))
        }
    }

    private func small(_ spot: Spot, _ title: String) -> some View {
        SpotButton(controls: controls, spot: spot, label: title == "Earlier" ? "Lyrics earlier" : "Lyrics later", radius: 9, unit: unit) { smallText(title) }
            .disabled(!controls.canNudge).opacity(controls.canNudge ? 1 : 0.4)
    }
    private func smallText(_ title: String) -> some View {
        Text(title).font(Figtree.font(16 * unit, weight: 600)).foregroundStyle(.white).lineLimit(1).fixedSize()
            .padding(.horizontal, 14 * unit).frame(height: 42 * unit).background(Paint.button, in: .rect(cornerRadius: 9 * unit))
    }
}

/// 0 to 150%. Today's look is 100%.
private struct GlowSlider: View {
    let controls: Controls, unit: Double

    var body: some View {
        let share = controls.settings.glow / Settings.mostGlow
        GeometryReader { area in
            let knob = 16 * unit, room = max(1, area.size.width - knob)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.27)).frame(height: 7 * unit)
                Capsule().fill(.white).frame(width: knob + room * share, height: 7 * unit)
                Circle().fill(.white).frame(width: knob, height: knob).offset(x: room * share)
            }
            .frame(maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { controls.setGlow((($0.location.x - knob / 2) / room) * Settings.mostGlow) })
        }
        .frame(height: 30 * unit)
        .modifier(Ring(isOn: controls.focus == .glow, radius: 8, unit: unit))
        .accessibilityElement().accessibilityLabel("Glow").accessibilityValue("\(Int((controls.settings.glow * 100).rounded())) percent")
        .accessibilityAdjustableAction { controls.adjust(.glow, $0 == .increment ? 1 : -1) }
    }
}

/// Asks for nothing by itself. macOS only asks after a button is pressed.
private struct SetupView: View {
    let controls: Controls, unit: Double, height: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Two permissions,\nthen press play").font(Figtree.font(72 * unit, weight: 800)).tracking(-2.2 * unit).lineHeight(.multiple(factor: 0.94)).foregroundStyle(.white)
                .fixedSize().padding(.bottom, 34 * unit).accessibilityAddTraits(.isHeader)
            line
            row("Spotify", "Reads the song, artist, cover and position. Also lets you play, pause and skip from here.", controls.setupSpotify, .allowSpotify)
            line
            row("System audio", "Hears what Spotify is playing so the light can follow the beat. Nothing is recorded or saved.", controls.setupAudio, .allowAudio)
            Text("Without audio access, the light still tracks the song but won’t react to the beat.").font(Figtree.font(21 * unit)).foregroundStyle(Paint.quiet).padding(.top, 2 * unit)
            if let title = controls.finishTitle { WhiteButton(controls: controls, spot: .finish, title: title, unit: unit).padding(.top, 24 * unit) }
        }
        .frame(width: 820 * unit, alignment: .leading)
        .offset(x: 96 * unit, y: (80 + (height - 720) / 2) * unit)
    }

    private var line: some View { Rectangle().fill(Color(white: 0.2)).frame(height: max(1, unit)) }

    private func row(_ title: String, _ help: String, _ state: Controls.Permission, _ spot: Spot) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 6 * unit) {
                Text(title).font(Figtree.font(27 * unit, weight: 700)).foregroundStyle(.white)
                Text(help).font(Figtree.font(21 * unit)).lineSpacing(3 * unit).foregroundStyle(Paint.quiet).frame(width: 510 * unit, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let fix = state.button { WhiteButton(controls: controls, spot: spot, title: fix.title, unit: unit) } else {
                Text(state.status).font(Figtree.font(21 * unit, weight: 700)).foregroundStyle(state.status == "Allowed" ? Paint.allowed : Paint.quiet)
                    .accessibilityLabel("\(title): \(state.status)")
            }
        }
        .padding(.vertical, 22 * unit)
    }
}
