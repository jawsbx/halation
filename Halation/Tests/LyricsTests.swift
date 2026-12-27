import XCTest
@testable import Halation

// Every title, name and lyric here is invented.

private func file(_ lines: String, head: String = "version: '1.0'\nmetadata:\n  title: Kiln\n") -> String { head + "lines:\n" + lines }
private func word(_ text: String, _ start: Double, _ end: Double, joins: Bool = false, guess: Bool = false) -> LyricWord { LyricWord(text: text, start: start, end: end, isEstimated: guess, endIsKnown: !guess, joinsNext: joins) }
private func evenly(_ text: String, from: Double = 0, each: Double = 0.4) -> [LyricWord] { text.split(separator: " ").enumerated().map { word(String($1), from + Double($0) * each, from + Double($0 + 1) * each) } }
private func said(_ p: Phrase) -> String { p.words.map { $0.text + ($0.joinsNext ? "" : " ") }.joined().trimmingCharacters(in: .whitespaces) }

final class LyricsReaderTests: XCTestCase {
    func testWordTimes() {
        let lines = LyricsReader.lyricsfile(file("""
        - text: 'Leave the door, it''s open'
          start_ms: 1200
          end_ms: 3900
          words:
          - text: 'Leave '
            start_ms: 1200
          - text: 'the '
            start_ms: 1500
            end_ms: 1600
          - text: "door, "
            start_ms: 1700
          - text: 'it''s '
            start_ms: 2500
          - text: open
            start_ms: 2900
        - text: On
          start_ms: 4000
        plain: |
          lines:
          - text: not this
            start_ms: 1
        """))
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].text, "Leave the door, it's open"); XCTAssertEqual(lines[0].start, 1.2); XCTAssertEqual(lines[0].end, 3.9)
        XCTAssertEqual(lines[0].parts.map(\.text), ["Leave ", "the ", "door, ", "it's ", "open"])
        XCTAssertEqual(lines[0].parts[1].end, 1.6); XCTAssertNil(lines[0].parts[2].end)
        XCTAssertEqual(lines[1].text, "On"); XCTAssertNil(lines[1].end)
    }

    func testOtherWaysOfWritingIt() {
        let lines = LyricsReader.lyricsfile(file("""
          - start_ms: 1000
            text: "Caf\\u00e9 \\"lights\\" \\ud83c\\udf19 \\x41"
          - text: 'a line that runs
              over two rows'
            start_ms: 2000
            words: []
          - text: |-
              a block
            start_ms: 3000   # a note
          - start_ms: 4000
            text: ''
        """, head: "# made by hand\r\nversion: \"1.0\"\r\n"))
        XCTAssertEqual(lines.map(\.text), ["Café \"lights\" 🌙 A", "a line that runs over two rows", "a block", ""])
        XCTAssertEqual(lines.map(\.start), [1, 2, 3, 4])
    }

    func testBrokenFilesGiveNothing() {
        for text in ["", "lines:", "lines: []", "]]]", "version: '2.0'\nlines:\n- text: a\n  start_ms: 1\n", file("- text: no time\n"), file("- text: 'never closed\n  start_ms: 5\n"), file("- text: bad\n  start_ms: -5\n"), String(repeating: "- ", count: 5000), "lines:\n- text: \"\\ud83c\\u\n  start_ms: 1"] {
            XCTAssertTrue(LyricsReader.lyricsfile(text).allSatisfy { $0.text.isEmpty }, text)
        }
        // One bad word time drops that line's words, not the line.
        let lines = LyricsReader.lyricsfile(file("- text: a b\n  start_ms: 10\n  words:\n  - text: 'a '\n    start_ms: 10\n  - text: b\n    start_ms: x\n"))
        XCTAssertEqual(lines.count, 1); XCTAssertTrue(lines[0].parts.isEmpty)
    }

    func testLRC() {
        let lines = LyricsReader.lrc("[ti:Kiln]\r\n[00:10.50]Leave the door\n[00:05]first\n[01:02.345][00:20.1] again\n\n[00:12.00]\nno time\n[offset:+500]")
        XCTAssertEqual(lines.map(\.text), ["first", "Leave the door", "", "again", "again"])
        for (a, b) in zip(lines.map(\.start), [4.5, 10, 11.5, 19.6, 61.845]) { XCTAssertEqual(a, b, accuracy: 0.001) }
        let words = LyricsReader.lrc("[00:01.00] <00:01.00> Leave <00:01.40> the <00:01.70> door <00:02.50>")
        XCTAssertEqual(words[0].parts.map(\.start), [1, 1.4, 1.7]); XCTAssertEqual(words[0].parts.last?.end, 2.5); XCTAssertEqual(words[0].text, "Leave  the  door")
    }
}

final class WordTimerTests: XCTestCase {
    func testEstimatesFillTheLine() {
        let (timing, lines) = WordTimer.words([.init(text: "Remember a harbour", start: 10), .init(text: "", start: 12), .init(text: "later", start: 30)], length: 200)
        XCTAssertEqual(timing, .lines)
        let w = lines[0]
        XCTAssertEqual(w.map(\.text), ["Remember", "a", "harbour"]); XCTAssertEqual(w[0].start, 10); XCTAssertEqual(w[2].end, 12, accuracy: 0.001)
        XCTAssertTrue(w.allSatisfy { $0.isEstimated && !$0.endIsKnown })
        XCTAssertGreaterThan(w[0].end - w[0].start, w[2].end - w[2].start); XCTAssertGreaterThan(w[2].end - w[2].start, w[1].end - w[1].start)
        // With a long wait before the next line, each word only takes a normal length.
        XCTAssertEqual(lines[1][0].end, 30 + 2 * 0.45, accuracy: 0.001)
    }

    func testShortestWordAndCrowdedLines() {
        let long = WordTimer.share([("extraordinarily", false), ("a", false)], from: 0, to: 0.7)
        XCTAssertEqual(long[1].end - long[1].start, 0.12, accuracy: 0.0001); XCTAssertEqual(long[1].end, 0.7, accuracy: 0.0001)
        let crowded = WordTimer.share([("one", false), ("two", false), ("three", false)], from: 5, to: 5.1)
        XCTAssertEqual(crowded.map { ($0.end - $0.start) }.max()!, 0.1 / 3, accuracy: 0.0001)
    }

    func testJoinedPartsAndEnds() {
        let line = TimedLine(text: "la-la low", start: 1, end: 5, parts: [.init(text: "la", start: 1), .init(text: "-la ", start: 1.5), .init(text: "low", start: 2)])
        let (timing, lines) = WordTimer.words([line, .init(text: "next", start: 5.01, parts: [.init(text: "next", start: 5.01)])], length: 60)
        XCTAssertEqual(timing, .words); XCTAssertEqual(lines[0].map(\.joinsNext), [true, false, false])
        XCTAssertFalse(lines[0][1].endIsKnown, "the next word starting doesn't say when this one stopped")
        // The line's own end touches the next line, so it says nothing about where the note stops.
        XCTAssertFalse(lines[0][2].endIsKnown); XCTAssertEqual(lines[0][2].end, 2.45, accuracy: 0.001)
        var held = line; held.end = 4
        XCTAssertTrue(WordTimer.words([held, .init(text: "next", start: 5.01)], length: 60).lines[0][2].endIsKnown)
    }

    func testBunchedWordTimesAreIgnored() {
        let bunched = TimedLine(text: "all at once here", start: 1, end: 3, parts: ["all ", "at ", "once ", "here"].enumerated().map { .init(text: $1, start: 1 + Double($0) * 0.01) })
        let (timing, lines) = WordTimer.words([bunched], length: 60)
        XCTAssertEqual(timing, .lines); XCTAssertTrue(lines[0].allSatisfy(\.isEstimated))
    }

    func testOtherAlphabetsAndNotes() {
        XCTAssertEqual(WordTimer.pieces("静かな波が歌う").map(\.text).joined(), "静かな波が歌う"); XCTAssertGreaterThan(WordTimer.pieces("静かな波が歌う").count, 2)
        XCTAssertEqual(WordTimer.syllables("море"), 2); XCTAssertEqual(WordTimer.syllables("사랑"), 2); XCTAssertEqual(WordTimer.syllables("glide"), 1); XCTAssertEqual(WordTimer.syllables("little"), 2)
        for text in ["♪", "[Chorus]", "...", "作曲：静かな波", "Written by: Odd Marrow"] { XCTAssertFalse(WordTimer.isSung(text), text) }
        for text in ["(ooh)", "Written in the sand", "1, 2, 3", "أمواج"] { XCTAssertTrue(WordTimer.isSung(text), text) }
    }
}

final class PhraseCutterTests: XCTestCase {
    func testCutsAtThePause() {
        var words = evenly("leave the door open for me")
        for i in 3..<6 { words[i].start += 1; words[i].end += 1 }
        XCTAssertEqual(PhraseCutter.cut(words).map(said), ["leave the door", "open for me"])
    }

    func testNeverLosesWordsOrLeavesOneLetterAlone() {
        for text in ["I want a little of the light you carry home with you", "a b c d e f g h i j k l m", "extraordinarily I incomprehensible a", "go"] {
            for each in [0.12, 0.4, 1.3] {
                let words = evenly(text, each: each), cut = PhraseCutter.cut(words)
                XCTAssertEqual(cut.flatMap(\.words), words)
                if text.count > 2 { XCTAssertFalse(cut.contains { $0.words.count == 1 && $0.words[0].text.count == 1 }, "\(cut.map(said))") }
            }
        }
        XCTAssertTrue(PhraseCutter.cut(evenly("I want a little of the light you carry home")).allSatisfy { said($0).count <= 17 })
    }

    func testNeverInsideAWordButAnywhereInJapanese() {
        let la = (0..<9).map { word("la", Double($0), Double($0) + 1, joins: $0 < 8) }
        XCTAssertEqual(PhraseCutter.cut(la).count, 1)
        let words = WordTimer.words([.init(text: "静かな波が歌っている夜の海で待っている", start: 0)], length: 60).lines[0], cut = PhraseCutter.cut(words)
        XCTAssertGreaterThan(cut.count, 1); XCTAssertTrue(cut.allSatisfy { PhraseCutter.width(said($0)) <= 20 }, "\(cut.map(said))")
    }

    func testSizes() {
        func size(_ w: [LyricWord]) -> PhraseSize { PhraseCutter.cut(w)[0].size }
        XCTAssertEqual(size([word("glow", 0, 1.4)]), .held); XCTAssertEqual(size([word("glow", 0, 0.8)]), .short)
        XCTAssertEqual(size([word("glow", 0, 1.4, guess: true)]), .short, "an estimate is never a held note")
        XCTAssertEqual(size(evenly("so low")), .short); XCTAssertEqual(size(evenly("leave the door")), .normal)
    }
}

final class LyricSheetTests: XCTestCase {
    private let sheet = LyricSheet(timing: .words, phrases: [Phrase(words: evenly("leave the door", from: 10)), Phrase(words: evenly("open", from: 11.3)), Phrase(words: evenly("so low", from: 30))])

    func testTheRightWordAtEachMoment() {
        XCTAssertNil(sheet.moment(at: 0)); XCTAssertNil(sheet.moment(at: 9.85))
        let early = sheet.moment(at: 9.95); XCTAssertEqual(early?.started, 0); XCTAssertEqual(early?.isSinging, false)
        XCTAssertEqual(sheet.moment(at: 10.001)?.started, 1); XCTAssertEqual(sheet.moment(at: 10.399)?.started, 1); XCTAssertEqual(sheet.moment(at: 10.401)?.started, 2)
        let next = sheet.moment(at: 11.4)
        XCTAssertEqual(next.map { said($0.phrase) }, "open"); XCTAssertEqual(next?.previous.map(said), "leave the door")
        XCTAssertNil(sheet.moment(at: 12.9)?.previous); XCTAssertEqual(sheet.moment(at: 12.9)?.isSinging, false)
        XCTAssertNil(sheet.moment(at: 20), "the title comes back in a long gap"); XCTAssertNil(sheet.moment(at: 30.2)?.previous, "the old line left long ago"); XCTAssertNil(sheet.moment(at: 60))
    }

    func testGaps() {
        let gaps = sheet.gaps(length: 100)
        XCTAssertEqual(gaps.count, 3); XCTAssertEqual(gaps[0], 0...10); XCTAssertEqual(gaps[1].lowerBound, 11.7, accuracy: 0.001); XCTAssertEqual(gaps[1].upperBound, 30); XCTAssertEqual(gaps[2].upperBound, 100)
        XCTAssertEqual(sheet.gaps(length: 32).count, 2)
    }
}

final class WordMotionTests: XCTestCase {
    private let word = LyricWord(text: "glow", start: 10, end: 12, endIsKnown: true)
    /// Fast, slow and with a long gap, all invented.
    private let sheet = LyricSheet(timing: .words, phrases: [Phrase(words: evenly("leave the door", from: 8)), Phrase(words: evenly("open", from: 9.4)), Phrase(words: evenly("so low", from: 9.75, each: 0.12)), Phrase(words: evenly("and on", from: 10, each: 0.12)), Phrase(words: evenly("again", from: 10.25, each: 0.2)), Phrase(words: evenly("the way it glows", from: 14)), Phrase(words: evenly("home", from: 30, each: 1.5))])

    func testRiseAndPopFollowTheDesign() {
        func rise(_ t: Double) -> WordLook { WordMotion.look(word, at: t, style: .rise, isCalm: false) }
        XCTAssertEqual(rise(9.919), WordLook(opacity: 0, blur: 10, lift: 26)); XCTAssertEqual(rise(10.341).blur, 0); XCTAssertEqual(rise(10.341).lift, 0); XCTAssertEqual(rise(10.341).opacity, 1)
        XCTAssertGreaterThan(rise(10.02).opacity, 0.5)
        func pop(_ t: Double) -> WordLook { WordMotion.look(word, at: t, style: .pop, isCalm: false) }
        XCTAssertEqual(pop(9.95).scale, 0.8, accuracy: 0.001); XCTAssertEqual(pop(10.106).scale, 1.04, accuracy: 0.001); XCTAssertEqual(pop(10.21).scale, 1, accuracy: 0.001); XCTAssertEqual(pop(10.061).opacity, 1)
        let half = WordMotion.look(word, at: 10.9, style: .sweep, isCalm: false).sweep
        XCTAssertEqual(half ?? 0, 0.5, accuracy: 0.001)
    }

    func testSungWordsSettleAndHeldNotesGlow() {
        func look(_ t: Double) -> WordLook { WordMotion.look(word, at: t, style: .rise, isCalm: false) }
        XCTAssertEqual(look(11.9).bright, 1); XCTAssertEqual(look(12.46).bright, 0.7, accuracy: 0.001)
        XCTAssertEqual(look(10).glow, 0); XCTAssertEqual(look(10.61).glow, 1); XCTAssertEqual(look(12).glow, 1); XCTAssertEqual(look(12.71).glow, 0)
        var other = word; other.isEstimated = true; XCTAssertFalse(WordMotion.isHeld(other))
        other = word; other.endIsKnown = false; XCTAssertFalse(WordMotion.isHeld(other)); other = word; other.end = 10.8; XCTAssertFalse(WordMotion.isHeld(other))
    }

    func testNothingEverJumps() {
        for style in LyricStyle.allCases { for calm in [false, true] {
            var last: [Int: LineLook] = [:]
            for step in 0..<Int(32 / 0.002) {
                let t = Double(step) * 0.002, lines = Dictionary(uniqueKeysWithValues: sheet.lines(at: t, style: style, isCalm: calm).map { ($0.id, $0) })
                // What someone would see of a line: its own opacity times its brightest word.
                func seen(_ l: LineLook) -> Double { l.opacity * (l.words.map(\.opacity).max() ?? 0) }
                for (id, line) in lines {
                    if let old = last[id] {
                        XCTAssertLessThan(abs(line.opacity - old.opacity), 0.05, "\(style) \(t)")
                        if !calm || seen(line) > 0.05 { XCTAssertLessThan(abs(line.up - old.up), 0.05, "\(style) \(t)") }
                        for (a, b) in zip(line.words, old.words) { XCTAssertLessThan(abs(a.opacity * a.bright - b.opacity * b.bright), 0.08); XCTAssertLessThan(abs(a.glow - b.glow), 0.02) }
                    } else { XCTAssertLessThan(seen(line), 0.08, "appeared, \(style) \(t)") }
                }
                for (id, old) in last where lines[id] == nil { XCTAssertLessThan(seen(old), 0.05, "vanished, \(style) \(t)") }
                XCTAssertLessThanOrEqual(lines.values.filter { seen($0) > 0.05 }.count, 3)
                last = lines
            }
        } }
    }

    func testTitleAndWordsNeverShareTheScreen() {
        XCTAssertEqual(sheet.title(at: 0), 1); XCTAssertEqual(sheet.title(at: 9), 0); XCTAssertEqual(sheet.title(at: 13), 0, "a short gap keeps the words"); XCTAssertEqual(sheet.title(at: 20), 1); XCTAssertEqual(sheet.title(at: 40), 1)
        for step in 0..<4000 { let t = Double(step) * 0.01; XCTAssertTrue(sheet.title(at: t) < 0.05 || sheet.lines(at: t, style: .sweep, isCalm: false).allSatisfy { $0.opacity < 0.3 }, "\(t)") }
        XCTAssertEqual(LyricSheet(timing: .words, phrases: []).title(at: 5), 1)
    }

    func testReduceMotionOnlyFades() {
        for style in LyricStyle.allCases { for step in 0..<1600 { for line in sheet.lines(at: Double(step) * 0.02, style: style, isCalm: true) {
            XCTAssertEqual(line.blur, 0); XCTAssertEqual(line.pushed, 0); XCTAssertTrue(line.words.allSatisfy { $0.blur == 0 && $0.lift == 0 && $0.scale == 1 })
        } } }
    }
}

final class LyricMatchTests: XCTestCase {
    private let song = LyricSong(id: "spotify:track:1", title: "Kiln (feat. Paper Lanterns) - 2011 Remaster", artist: "Odd Marrow", album: "Soft Heat (Deluxe)", length: 200.4)
    private func record(_ id: Int, _ title: String = "Kiln", _ artist: String = "Odd Marrow", album: String = "", length: Double? = 200, words: Bool = false, at: Int = 1000, text: String = "leave the door") -> LyricRecord {
        var lines = "- text: \(text)\n  start_ms: \(at)\n  end_ms: \(at + 1500)\n"
        if words { lines += "  words:\n" + text.split(separator: " ").enumerated().map { "  - text: '\($1) '\n    start_ms: \(at + $0 * 400)\n" }.joined() }
        return LyricRecord(id: id, trackName: title, artistName: artist, albumName: album, duration: length, instrumental: false, hasWordSync: words, syncedLyrics: nil, lyricsfile: file(lines))
    }
    private func ids(_ r: [LyricRecord], exact: Int? = nil) -> [Int] { LyricMatch.rank(r, exact: exact, for: song).map(\.record) }

    func testWordTimingWinsOnlyWhenTheLengthIsRight() {
        XCTAssertEqual(ids([record(1), record(2, words: true)], exact: 1), [2, 1])
        XCTAssertEqual(ids([record(1), record(2, length: 202, words: true, at: 1300)], exact: 1), [1, 2])
        XCTAssertEqual(ids([record(1, length: 201.2, words: true, at: 1300), record(2, words: true)]), [2, 1], "the closest length first")
        XCTAssertEqual(ids([record(1, length: 203), record(2, length: nil)]), [])
    }

    func testCopiesCountAsVotesAndAppearOnce() {
        XCTAssertEqual(ids([record(1, words: true, at: 1500), record(2, words: true), record(3, words: true), record(3, words: true)]), [2, 1])
    }

    func testPlainWordsAreNotEnough() {
        var plain = record(1); plain.lyricsfile = "version: '1.0'\nplain: |\n  leave the door\n"
        XCTAssertEqual(ids([plain], exact: 1), [])
        plain.syncedLyrics = "[00:01.00] leave the door"
        XCTAssertEqual(LyricMatch.rank([plain], exact: 1, for: song).first?.isLRC, true)
    }

    func testOtherVersionsAndOtherSongs() {
        for title in ["Kiln (Live)", "Kiln - Live at the Pier", "Kiln (Night Ferry Remix)", "Kiln (Acoustic)", "Kiln (Sped Up)", "Kiln (Karaoke Version)", "Kilns", "Kiln Two"] { XCTAssertEqual(ids([record(1, title)]), [], title) }
        for title in ["KILN", "Kiln (Remastered)", "Kiln ft. Paper Lanterns", "Kiln [Explicit]", "kiln - Single Version"] { XCTAssertEqual(ids([record(1, title)]), [1], title) }
        XCTAssertEqual(ids([record(1, album: "Live at the Pier")]), []); XCTAssertEqual(ids([record(1, "Kiln", "Night Ferry")]), [])
        var live = song; live.title = "Kiln - Live"
        XCTAssertEqual(LyricMatch.rank([record(1), record(2, "Kiln (Live)")], exact: nil, for: live).map(\.record), [2])
        XCTAssertEqual(LyricMatch.versions("Live Forever", ""), []); XCTAssertEqual(LyricMatch.versions("Kiln", "Alive"), [])
        XCTAssertEqual(LyricMatch.clean("(Sittin' by) The Kiln"), "(Sittin' by) The Kiln"); XCTAssertEqual(LyricMatch.clean("Kiln (feat. A) [Bonus]"), "Kiln")
    }

    func testArtists() {
        for (a, b) in [("Odd Marrow, Night Ferry", "Odd Marrow"), ("The Lanterns", "Lanterns"), ("Oslo, The Baker", "Oslo, The Baker"), ("Oslo, The Baker feat. Odd Marrow", "Oslo, The Baker"), ("Night Ferry", "Night Ferry & Odd Marrow"), ("Søren", "Soren")] { XCTAssertTrue(LyricMatch.sameArtist(a, b), "\(a) / \(b)") }
        for (a, b) in [("Nick Marrow", "Marrow"), ("Odd Marrowbone", "Odd Marrow"), ("", "Odd Marrow")] { XCTAssertFalse(LyricMatch.sameArtist(a, b), "\(a) / \(b)") }
    }
}

final class LyricsFinderTests: XCTestCase {
    private actor Server {
        var asked: [(url: URL, at: ContinuousClock.Instant)] = [], replies: [LyricsFinder.Answer], open = 0, most = 0
        init(_ replies: [LyricsFinder.Answer]) { self.replies = replies }
        func answer(_ url: URL) async throws -> LyricsFinder.Answer {
            open += 1; most = max(most, open); defer { open -= 1 }
            try await Task.sleep(for: .milliseconds(5))
            asked.append((url, .now))
            guard !replies.isEmpty else { throw URLError(.notConnectedToInternet) }
            return replies.removeFirst()
        }
        var paths: [String] { asked.map { $0.url.lastPathComponent } }
    }
    private let song = LyricSong(id: "spotify:track:1", title: "Kiln + Ash (feat. A)", artist: "Odd Marrow", album: "", length: 200.4)
    private let none = LyricsFinder.Answer(data: Data("{}".utf8), code: 404, retryAfter: nil)
    private func reply(_ text: String) -> LyricsFinder.Answer { .init(data: Data(text.utf8), code: 200, retryAfter: nil) }
    private let good = #"{"id":7,"trackName":"Kiln + Ash","artistName":"Odd Marrow","albumName":null,"duration":200,"instrumental":false,"hasWordSync":false,"syncedLyrics":"[00:01.00] leave the door","lyricsfile":""}"#
    private func place() -> URL { let url = FileManager.default.temporaryDirectory.appending(path: "halation-tests-\(UUID().uuidString)"); addTeardownBlock { try? FileManager.default.removeItem(at: url) }; return url }

    func testFindsSavesAndNeverAsksTwice() async throws {
        let server = Server([none, reply("[\(good),{\"id\":\"broken\"},{\"id\":9,\"trackName\":\"Kiln + Ash\",\"duration\":null}]")]), folder = place(), finder = LyricsFinder(folder: folder, gap: .milliseconds(40)) { try await server.answer($0) }
        let found = try await finder.find(song), asked = await server.asked
        XCTAssertEqual(found.choices.map(\.record), [7])
        XCTAssertEqual(asked.count, 2); XCTAssertGreaterThanOrEqual(asked[1].at - asked[0].at, .milliseconds(40))
        XCTAssertTrue(asked[1].url.absoluteString.contains("track_name=Kiln%20%2B%20Ash&"), "\(asked[1].url)")
        XCTAssertTrue(asked[0].url.absoluteString.contains("duration=200.400"))
        let again = await finder.saved(song); XCTAssertEqual(again?.choices, found.choices)
    }

    func testMissesAreSavedButFailuresAreNot() async throws {
        let empty = reply("[]"), folder = place()
        let offline = Server([none]), first = LyricsFinder(folder: folder, gap: .zero) { try await offline.answer($0) }
        do { _ = try await first.find(song); XCTFail() } catch {}
        let nothing = await first.saved(song); XCTAssertNil(nothing)
        let server = Server([none, empty, empty]), second = LyricsFinder(folder: folder, gap: .zero) { try await server.answer($0) }
        let miss = try await second.find(song); XCTAssertTrue(miss.choices.isEmpty)
        let saved = await second.saved(song), paths = await server.paths; XCTAssertEqual(saved?.choices.count, 0); XCTAssertEqual(paths, ["get", "search", "search"])
    }

    func testWaitsAsLongAsItsTold() async throws {
        let server = Server([.init(data: Data(), code: 429, retryAfter: 0.3), reply(good), reply("[]")]), finder = LyricsFinder(folder: place(), gap: .zero) { try await server.answer($0) }
        _ = try await finder.find(song)
        let asked = await server.asked; XCTAssertGreaterThanOrEqual(asked[1].at - asked[0].at, .milliseconds(300))
        // Told to wait a minute, it gives up at once and stays quiet.
        let busy = Server([.init(data: Data(), code: 503, retryAfter: 60)]), other = LyricsFinder(folder: place(), gap: .zero) { try await busy.answer($0) }
        for _ in 0..<3 { do { _ = try await other.find(song); XCTFail() } catch {} }
        let count = await busy.asked.count; XCTAssertEqual(count, 1)
    }

    func testOneRequestAtATime() async throws {
        let server = Server([LyricsFinder.Answer](repeating: none, count: 40)), finder = LyricsFinder(folder: place(), gap: .zero) { try await server.answer($0) }, song = song
        await withTaskGroup(of: Void.self) { g in for i in 0..<8 { g.addTask { var s = song; s.id = "\(i)"; _ = try? await finder.find(s) } } }
        let most = await server.most; XCTAssertEqual(most, 1)
    }

    func testOldestSongsGoFirst() async throws {
        let server = Server((0..<4).flatMap { _ in [reply(good), reply("[]")] }), folder = place(), finder = LyricsFinder(folder: folder, limit: 400, gap: .zero) { try await server.answer($0) }
        for i in 0..<4 { var s = song; s.id = "\(i)"; _ = try await finder.find(s); try await Task.sleep(for: .milliseconds(20)) }
        var newest = song, oldest = song; newest.id = "3"; oldest.id = "0"
        let a = await finder.saved(newest), b = await finder.saved(oldest); XCTAssertNotNil(a); XCTAssertNil(b)
    }
}

@MainActor final class LyricShelfTests: XCTestCase {
    private func item(_ i: Int, id: String = "spotify:track:") -> NowPlaying { NowPlaying(id: "\(id)\(i)", title: "Kiln", artist: "Odd Marrow", album: "", albumArtist: "", length: 200, coverURL: nil, state: .playing, position: 0, readAt: 0) }
    private func choice(_ record: Int, _ at: Int) -> LyricMatch.Choice { .init(record: record, timing: .lines, isLRC: true, text: "[00:0\(at).00] leave the door") }
    private var stores = 0
    /// The same few names each time, so tests never pile up files in Preferences.
    private func fresh() -> Settings { stores += 1; let name = "halation-tests-lyrics-\(stores)"; UserDefaults.standard.removePersistentDomain(forName: name); addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }; return Settings(store: UserDefaults(suiteName: name)!) }
    private func until(_ done: () -> Bool) async throws { for _ in 0..<300 { if done() { return }; try await Task.sleep(for: .milliseconds(5)) }; XCTFail("timed out") }

    func testSkippingQuicklyAsksOnlyForTheLast() async throws {
        var asked: [String] = []
        let shelf = LyricShelf(wait: .milliseconds(60), settings: fresh(), saved: { _ in nil }, find: { asked.append($0.id); return .init(choices: [self.choice(1, 1)]) })
        for i in 0..<10 { shelf.follow(item(i)); XCTAssertNil(shelf.sheet); try await Task.sleep(for: .milliseconds(10)) }
        try await until { shelf.sheet != nil }
        XCTAssertEqual(asked, ["spotify:track:9"])
    }

    func testAdvertsAndPodcastsAskNothing() async throws {
        var asked = 0
        let shelf = LyricShelf(wait: .zero, settings: fresh(), saved: { _ in asked += 1; return nil }, find: { _ in asked += 1; return .init() })
        for id in ["spotify:ad:", "spotify:episode:"] { shelf.follow(item(1, id: id)); try await Task.sleep(for: .milliseconds(30)) }
        XCTAssertEqual(asked, 0); XCTAssertEqual(shelf.state, .none)
    }

    func testSwitchedOffSendsNothingButKeepsWhatIsSaved() async throws {
        var asked = 0
        let settings = fresh(); settings.looksUpLyrics = false
        let shelf = LyricShelf(wait: .zero, settings: settings, saved: { $0.id.hasSuffix("2") ? .init(choices: [self.choice(1, 1)]) : nil }, find: { _ in asked += 1; return .init(choices: [self.choice(1, 1)]) })
        shelf.follow(item(1)); try await until { shelf.state == .off }
        for _ in 0..<20 { shelf.follow(item(1)); try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(asked, 0)
        shelf.follow(item(2)); try await until { shelf.sheet != nil }; XCTAssertEqual(asked, 0)
        shelf.follow(item(1)); try await until { shelf.state == .off }
        settings.looksUpLyrics = true; shelf.lookUpChanged(); try await until { shelf.sheet != nil }; XCTAssertEqual(asked, 1)
    }

    func testLosingTheConnectionKeepsTheWordsYouHave() async throws {
        let shelf = LyricShelf(wait: .zero, settings: fresh(), saved: { _ in nil }, find: { if $0.id.hasSuffix("1") { return .init(choices: [self.choice(1, 1)]) }; throw URLError(.notConnectedToInternet) })
        shelf.follow(item(1)); try await until { shelf.sheet != nil }
        for _ in 0..<10 { shelf.follow(item(1)) }; XCTAssertEqual(shelf.state, .ready)
        shelf.follow(item(2)); XCTAssertNil(shelf.sheet); try await until { shelf.state == .noAnswer }
    }

    func testTryOtherGoesRoundAndIsRemembered() async throws {
        let settings = fresh(), make = { LyricShelf(wait: .zero, settings: settings, saved: { _ in .init(choices: [self.choice(11, 1), self.choice(12, 2)]) }, find: { _ in .init() }) }
        let shelf = make(); shelf.follow(item(1)); try await until { shelf.sheet != nil }
        XCTAssertEqual(shelf.sheet?.phrases[0].start, 1); shelf.tryOther(); XCTAssertEqual(shelf.sheet?.phrases[0].start, 2)
        let next = make(); next.follow(item(1)); try await until { next.sheet != nil }; XCTAssertEqual(next.picked, 1)
        next.tryOther(); XCTAssertEqual(next.picked, 0); XCTAssertTrue(settings.lyricChoices.isEmpty)
    }

    func testNudgeBelongsToOneSong() async throws {
        let settings = fresh(), songs = [1, 2].map { FakeSpotifyLink.Song(id: "spotify:track:\($0)", title: "Kiln", artist: "Odd Marrow", album: "", albumArtist: "", length: 200, cover: nil) }
        let link = FakeSpotifyLink(songs: songs), model = RoomModel(link: link, listensToSound: false, lyrics: LyricShelf(wait: .zero, settings: settings, saved: { _ in .init(choices: [self.choice(1, 1)]) }, find: { _ in .init() }))
        func isOn(_ i: Int) -> Bool { if case .item(let item) = model.state { return item.id == songs[i].id && model.lyrics.sheet != nil }; return false }
        model.start(); defer { model.stop() }
        try await until { isOn(0) }
        link.send(.pause); try await until { if case .item(let item) = model.state { return item.state == .paused }; return false }
        let before = model.lyricTime + model.delay.seconds
        try await Task.sleep(for: .milliseconds(60)); XCTAssertEqual(model.lyricTime + model.delay.seconds, before, accuracy: 0.000001, "a pause freezes the words exactly")
        for _ in 0..<3 { model.nudgeLyrics(1) }
        XCTAssertEqual(model.nudge, 0.3, accuracy: 0.0001); XCTAssertEqual(before - model.lyricTime - model.delay.seconds, 0.3, accuracy: 0.05, "later words wait longer")
        link.send(.next); try await until { isOn(1) }; XCTAssertEqual(model.nudge, 0)
        model.nudgeLyrics(-1); XCTAssertEqual(model.nudge, -0.1, accuracy: 0.0001)
        link.send(.next); try await until { isOn(0) }; XCTAssertEqual(model.nudge, 0.3, accuracy: 0.0001)
        for _ in 0..<3 { model.nudgeLyrics(-1) }
        XCTAssertEqual(settings.lyricNudges, ["spotify:track:2": -0.1], "none left behind once it's back to zero")
    }

    func testPretendLyricsAreReadable() throws {
        let all = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "PretendLyrics", withExtension: "json"))))
        XCTAssertEqual(all.count, 3)
        for text in all.values.joined() { XCTAssertNotNil(LyricSheet(LyricsReader.lyricsfile(text), length: 14)) }
    }
}
