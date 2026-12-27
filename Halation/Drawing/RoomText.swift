import SwiftUI

/// What the words on screen should show right now. It follows the picture, never the song, so the two always change together.
@MainActor @Observable final class RoomWords {
    var content: RoomContent?
    var scene = RoomScene.cover
    var opacity = 0.0
    var isPaper = false
    var shape = ArtShape(nil)
    var isPaused = false
    var labelWidth = 0.0
    /// The lyric lines to draw, and how much of the title shows while nobody sings.
    var lines: [LineLook] = []
    var title = 1.0
    /// How much of the title's paper scrap shows in the Words scene.
    var scrap = 0.0
    /// 0 while playing, 1 once a pause has settled.
    var rest = 0.0
    var glow = Color.white
    /// The line that says there are no lyrics. The bar takes its place while it shows.
    var note = 0.0
    var isBarShown = false
}

/// The clock, the song's title and artist, and the words being sung.
struct RoomText: View {
    let words: RoomWords
    private static let voice = Color.white, quiet = Color(red: 0xB4 / 255, green: 0xBC / 255, blue: 0xCF / 255)
    private static let time = Color(red: 0xC3 / 255, green: 0xCA / 255, blue: 0xD9 / 255), ink = Color(red: 0x1D / 255, green: 0x1A / 255, blue: 0x18 / 255)

    /// 12 or 24 hours, whichever your Mac uses, without AM or PM.
    private static let clockTime = { let f = DateFormatter(); f.dateStyle = .none; f.timeStyle = .short; f.amSymbol = ""; f.pmSymbol = ""; return f }()

    var body: some View {
        GeometryReader { area in
            let layout = RoomLayout(pixels: area.size), unit = layout.scale
            ZStack(alignment: .topLeading) {
                Color.clear
                if let content = words.content, content != .setup {
                    clock(layout, unit)
                    switch content {
                    case .setup: EmptyView()
                    case .message(let title, let help, _): message(title, help, layout, unit)
                    case .song(_, let title, let artist):
                        if words.scene == .words {
                            Fading(words: words) { large(title, artist, layout, unit) }
                            Singing(words: words, layout: layout)
                            if words.scrap > 0 { label(title, artist, layout, unit).opacity(words.scrap) }
                        } else if words.scene == .collage && !words.isPaper { label(title, artist, layout, unit) } else { large(title, artist, layout, unit) }
                        if words.note > 0, words.scene == .cover { note(layout, unit) }
                    }
                }
            }
            .opacity(words.opacity)
        }
    }

    private var isOnPaper: Bool { words.scene == .collage && words.content?.isSong == true }

    private func clock(_ layout: RoomLayout, _ unit: Double) -> some View {
        TimelineView(.everyMinute) { now in
            Text(Self.clockTime.string(from: now.date).trimmingCharacters(in: .whitespaces))
                .font(Figtree.font(26 * unit, weight: 600)).monospacedDigit()
                .foregroundStyle(isOnPaper ? Self.ink : Self.time)
                .frame(width: 98 * unit, height: 48 * unit)
        }
        .offset(x: 72 * unit, y: (isOnPaper && layout.clockIsLow(words.shape) ? layout.clockLow : layout.clockTop) * unit)
    }

    private func large(_ title: String, _ artist: String, _ layout: RoomLayout, _ unit: Double) -> some View {
        // With no cover, the title is printed on the torn paper itself.
        let onPrint = words.isPaper && words.scene == .cover, onPaper = words.isPaper && words.scene != .words
        let left = onPrint ? layout.tear + 72 : 96, width = onPrint ? layout.width - left - 72 : words.isPaper || words.scene == .words ? 640 : layout.tear - 164
        return VStack(alignment: .leading, spacing: 22 * unit) {
            Text(title)
                .font(Figtree.font(100 * unit, weight: 800)).tracking(-3.5 * unit)
                .lineHeight(.multiple(factor: 0.95))
                .lineLimit(4).minimumScaleFactor(0.44)
                .foregroundStyle(onPaper ? Self.ink : Self.voice)
            if !artist.isEmpty {
                Text(artist).font(Figtree.font(28 * unit, weight: 500)).lineLimit(2).minimumScaleFactor(0.8).foregroundStyle(onPaper ? Self.ink.opacity(0.75) : Self.quiet)
            }
        }
        .opacity(words.isPaused ? 0.6 : 1)
        .frame(width: width * unit, height: (layout.height - layout.titleTop - 90) * unit, alignment: .topLeading)
        .offset(x: left * unit, y: layout.titleTop * unit)
    }

    /// On its paper scrap, over the full picture.
    private func label(_ title: String, _ artist: String, _ layout: RoomLayout, _ unit: Double) -> some View {
        VStack(alignment: .leading, spacing: 1 * unit) {
            Text(title).font(Figtree.font(30 * unit, weight: 800)).tracking(-0.6 * unit)
            if !artist.isEmpty { Text(artist).font(Figtree.font(21 * unit, weight: 500)) }
        }
        .lineLimit(1)
        .foregroundStyle(Self.ink)
        .frame(width: max(0, words.labelWidth - 36) * unit, height: 82 * unit, alignment: .leading)
        .offset(x: 96 * unit, y: layout.labelTop * unit)
    }

    private func note(_ layout: RoomLayout, _ unit: Double) -> some View {
        Text("No synced lyrics for this one.").font(Figtree.font(23 * unit)).foregroundStyle(Self.time)
            .offset(x: 96 * unit, y: (layout.height - 80) * unit)
            .opacity(words.isBarShown ? 0 : words.note).animation(.easeOut(duration: 0.25), value: words.isBarShown)
    }

    private func message(_ title: String, _ help: String, _ layout: RoomLayout, _ unit: Double) -> some View {
        VStack(alignment: .leading, spacing: 14 * unit) {
            Text(title).font(Figtree.font(84 * unit, weight: 800)).tracking(-2.8 * unit).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(Self.voice)
            Text(help).font(Figtree.font(26 * unit, weight: 500)).foregroundStyle(Self.quiet)
        }
        .frame(width: 1080 * unit, height: 160 * unit, alignment: .bottomLeading)
        .offset(x: 96 * unit, y: (layout.height / 2 - 118) * unit)
    }

    static func time(_ seconds: TimeInterval) -> String {
        let whole = Int(max(0, seconds)), h = whole / 3600, m = whole / 60 % 60, s = whole % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// The title while nobody sings. Apart from its fade, nothing here changes, so nothing is worked out again.
private struct Fading<Title: View>: View {
    let words: RoomWords
    @ViewBuilder let title: () -> Title
    var body: some View { if words.title > 0 { title().opacity(words.title) } }
}

/// The only part that changes with every frame of singing. On its own, so the clock and title aren't laid out again each time.
private struct Singing: View {
    let words: RoomWords, layout: RoomLayout
    var body: some View { LyricLines(lines: words.lines, layout: layout, glow: words.glow).opacity(1 - 0.4 * words.rest) }
}

extension RoomContent { var isSong: Bool { if case .song = self { true } else { false } } }
