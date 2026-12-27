import SwiftUI

/// Marks which word a piece of drawn text belongs to.
private struct WordNumber: TextAttribute { let index: Int }

/// Draws each word of a line in its own state. The line is laid out once, so no word ever moves sideways.
private struct WordRenderer: TextRenderer {
    var words: [WordLook], blur: Double, unit: Double, glow: Color, size: Double

    /// Room for blur, lift and glow outside the letters.
    var displayPadding: EdgeInsets { let p = 110 * unit; return EdgeInsets(top: p, leading: p, bottom: p, trailing: p) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        // One word can be several pieces, for example when a letter needs another font.
        var pieces: [Int: [Text.Layout.Run]] = [:]
        for line in layout { for run in line { if let n = run[WordNumber.self]?.index { pieces[n, default: []].append(run) } } }
        for (n, look) in words.enumerated() {
            guard let runs = pieces[n], look.opacity > 0.002 else { continue }
            let box = runs.dropFirst().reduce(runs[0].typographicBounds.rect) { $0.union($1.typographicBounds.rect) }
            var c = context
            c.opacity *= look.opacity * look.bright
            c.translateBy(x: 0, y: look.lift * unit)
            if look.scale != 1 { c.translateBy(x: box.midX, y: box.midY); c.scaleBy(x: look.scale, y: look.scale); c.translateBy(x: -box.midX, y: -box.midY) }
            let soft = (look.blur + blur) * unit
            if soft > 0.05 { c.addFilter(.blur(radius: soft)) }
            func write(_ c: GraphicsContext) { for run in runs { c.draw(run, options: .disablesSubpixelQuantization) } }
            if look.glow > 0.004 {
                for (radius, strength) in [(0.34, 1.0), (0.16, 0.8), (0.06, 1.0)] {
                    var light = c
                    light.addFilter(.shadow(color: glow.opacity(strength * look.glow), radius: radius * size, options: .shadowOnly))
                    write(light)
                }
            }
            guard let sweep = look.sweep, sweep < 1 else { write(c); continue }
            var dim = c; dim.opacity *= WordMotion.unsung; write(dim)
            guard sweep > 0 else { continue }
            let isBack = runs[0].layoutDirection == .rightToLeft, edge = min(0.5, 0.35 * size / max(1, box.width)), at = sweep * (1 + edge)
            let a = CGPoint(x: isBack ? box.maxX : box.minX, y: 0), b = CGPoint(x: isBack ? box.minX : box.maxX, y: 0)
            var lit = c
            lit.clipToLayer { mask in
                mask.fill(Path(box.insetBy(dx: -4 * unit, dy: -size)), with: .linearGradient(Gradient(stops: [.init(color: .white, location: max(0, at - edge)), .init(color: .clear, location: min(1, max(0.0001, at)))]), startPoint: a, endPoint: b))
            }
            write(lit)
        }
    }
}

/// The words being sung, with older lines above them on their way out.
struct LyricLines: View {
    let lines: [LineLook], layout: RoomLayout, glow: Color

    var body: some View {
        let unit = layout.scale
        ZStack(alignment: .bottomLeading) {
            Color.clear
            ForEach(lines) { line in
                let size = Self.size(line.phrase), small = min(50, 0.56 * size) / size, next = Self.size(line.nextText, line.nextSize)
                LineText(phrase: line.phrase, size: size * unit).equatable()
                    .textRenderer(WordRenderer(words: line.words, blur: line.blur / (1 + (small - 1) * line.up), unit: unit, glow: glow, size: size * unit))
                    .scaleEffect(1 + (small - 1) * line.up, anchor: .bottomLeading)
                    .offset(y: -((1.2 * next + 6) * line.up + 44 * line.pushed) * unit)
                    .opacity(line.opacity)
                    // VoiceOver can read the line being sung, but nothing is announced by itself.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(line.phrase.text)
                    .accessibilityHidden(!line.isCurrent)
            }
        }
        .frame(width: 1000 * unit, height: (layout.height - 296) * unit)
        .offset(x: 96 * unit)
    }

    private static var sizes: [String: Double] = [:]
    static func size(_ phrase: Phrase) -> Double { size(phrase.text, phrase.size) }
    /// Shrunk just enough that a long line never reaches the cut-out. Measured once.
    private static func size(_ text: String, _ kind: PhraseSize) -> Double {
        let key = "\(kind.rawValue) \(text)", full = kind.rawValue
        if let known = sizes[key] { return known }
        guard let font = Figtree.ctFont(full, weight: 700) else { return full }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .kern: -0.02 * full]))
        let size = full * min(1, 710 / max(1, CTLineGetTypographicBounds(line, nil, nil, nil)))
        if sizes.count > 2000 { sizes = [:] }
        sizes[key] = size
        return size
    }
}

/// Only laid out again when the words or their size change.
private struct LineText: View, Equatable {
    let phrase: Phrase, size: Double
    nonisolated static func == (a: Self, b: Self) -> Bool { a.size == b.size && a.phrase == b.phrase }

    var body: some View {
        phrase.words.enumerated().reduce(Text("")) { all, word in
            let space = word.element.joinsNext || word.offset == phrase.words.count - 1 ? "" : " "
            return Text("\(all)\(Text(word.element.text + space).customAttribute(WordNumber(index: word.offset)))")
        }
        .font(Figtree.font(size, weight: 700)).tracking(-0.02 * size).foregroundStyle(.white)
        .lineLimit(1).fixedSize()
        // Arabic and Hebrew run the other way, but still start from the same left line on screen.
        .writingDirection(strategy: .contentBased)
    }
}
