import SwiftUI
import XCTest
@testable import Halation

/// Sound made here, so the right answer is known.
private enum MadeUp {
    static func song(bpm: Double, rate: Double, seconds: Double = 16, gain: Float = 0.5, soft: Bool = false) -> (samples: [Float], beats: [Double]) {
        let gap = 60 / bpm, beats = Array(stride(from: 0, to: seconds, by: gap))
        var seed: UInt32 = 7
        func noise() -> Double { seed = seed &* 1664525 &+ 1013904223; return Double(seed) / Double(UInt32.max) * 2 - 1 }
        let samples = (0..<Int(seconds * rate)).map { i -> Float in
            let t = Double(i) / rate, p = t.truncatingRemainder(dividingBy: gap), h = t.truncatingRemainder(dividingBy: gap / 2)
            let kick = sin(2 * .pi * (52 * p + 5 * (1 - exp(-p * 38)))) * exp(-p * (soft ? 9 : 13)) * (soft ? min(1, p / 0.012) : 1)
            let bass = sin(2 * .pi * 82 * t) * 0.15 + sin(2 * .pi * 164 * t) * 0.075, pad = sin(2 * .pi * 330 * t) * 0.06 + sin(2 * .pi * 495 * t) * 0.05
            return gain * Float(kick * 0.9 + bass + pad + noise() * exp(-h * 70) * 0.16)
        }
        return (samples, beats)
    }
    static func tone(_ frequency: Double, seconds: Double = 3) -> [Float] { (0..<Int(48000 * seconds)).map { Float(0.3 * sin(2 * .pi * frequency * Double($0) / 48000)) } }
}

final class SoundAnalyzerTests: XCTestCase {
    private func check(_ bpm: Double, _ rate: Double, soft: Bool = false) {
        let song = MadeUp.song(bpm: bpm, rate: rate, soft: soft), analyzer = SoundAnalyzer(rate: rate)
        analyzer.feed(song.samples)
        let truth = song.beats.filter { $0 > 2 }, found = analyzer.beatTimes.filter { $0 > 1.9 }
        let late = truth.compactMap { beat in found.first { $0 - beat > -0.02 && $0 - beat < 0.08 }.map { $0 - beat } }
        XCTAssertGreaterThan(Double(late.count), Double(truth.count) * 0.95, "\(bpm) at \(rate): missed beats")
        XCTAssertLessThan(Double(found.count - late.count), Double(truth.count) * 0.08, "\(bpm) at \(rate): false beats")
        XCTAssertLessThan(late.sorted()[late.count / 2], 0.03, "\(bpm) at \(rate): too late")
        let gaps = zip(analyzer.strongBeats.dropFirst(), analyzer.strongBeats).map { $0 - $1 }
        XCTAssertGreaterThanOrEqual(gaps.min() ?? 1, 1.0 / 3, "no more than three strong pulses a second")
    }
    func testSlowSong() { check(72, 48000) }
    func testUnusualRate() { check(92, 44100) }
    func testFastOutput() { check(128, 96000) }
    func testFastSong() { check(174, 48000) }
    func testSoftDrum() { check(100, 48000, soft: true) }

    func testVeryQuietSongStillMoves() {
        let analyzer = SoundAnalyzer(rate: 48000)
        analyzer.feed(MadeUp.song(bpm: 96, rate: 48000, gain: 0.005).samples)
        XCTAssertGreaterThan(analyzer.frame.bands.max()!, 0.3)
        XCTAssertGreaterThan(analyzer.beats, 15)
    }
    func testSilenceDoesNothing() {
        let analyzer = SoundAnalyzer(rate: 48000)
        analyzer.feed([Float](repeating: 0, count: 48000 * 4))
        XCTAssertEqual(analyzer.beats, 0)
        XCTAssertEqual(analyzer.frame.bands.max(), 0)
    }
    func testTonesLandInTheRightPlace() {
        for (frequency, expected) in [(50.0, 0...2), (440, 8...11), (3000, 16...19), (12000, 22...23)] {
            let analyzer = SoundAnalyzer(rate: 48000)
            analyzer.feed(MadeUp.tone(frequency))
            XCTAssertGreaterThan(analyzer.frame.bands[expected].max()!, 0.95, "\(frequency) Hz")
        }
    }
    func testFastEnough() {
        let samples = MadeUp.song(bpm: 120, rate: 48000, seconds: 10).samples, analyzer = SoundAnalyzer(rate: 48000), began = MacClock.now()
        analyzer.feed(samples)
        // Debug builds are far slower than the finished app, and this still leaves plenty of room.
        XCTAssertLessThan((MacClock.now() - began) / 10, 0.25, "share of one processor core")
    }
}

final class BeatFinderTests: XCTestCase {
    private struct Recording: Decodable { var loudness: [Float]; var bands: [[Float]]; var strong: [Int] }

    /// Real music, stored as numbers only. If the beats change, this says so.
    func testFindsTheSameBeatsInARealSong() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "RealSong", withExtension: "json"))
        let song = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
        var finder = BeatFinder(), found: [Int] = []
        for i in song.loudness.indices where finder.step(bands: song.bands[i], loudness: song.loudness[i], time: Double(i) * 512 / 48000) == .strong { found.append(i) }
        let expected = song.strong.filter { $0 > 150 }, matched = expected.filter { beat in found.contains { abs($0 - beat) <= 1 } }
        XCTAssertGreaterThan(expected.count, 15)
        XCTAssertGreaterThan(Double(matched.count), Double(expected.count) * 0.9, "\(matched.count) of \(expected.count)")
        XCTAssertLessThan(Double(found.count), Double(song.strong.count) * 1.15)
    }
}

final class SoundRingTests: XCTestCase {
    func testMixesToMonoAndKeepsOrder() {
        let ring = SoundRing()
        ring.write([0.2, 0.4, -1, 1, 0.5, 0.5], frames: 3, channels: 2)
        XCTAssertEqual(ring.take(), [0.3, 0, 0.5].map { Float($0) })
        XCTAssertEqual(ring.take(), [])
        ring.write([1], frames: 1, channels: 1)
        XCTAssertEqual(ring.take(), [1])
    }
    func testASlowReaderSkipsToThePresent() {
        let ring = SoundRing(), block = [Float](repeating: 0.5, count: 512)
        for _ in 0..<200 { ring.write(block, frames: 512, channels: 1) }
        XCTAssertEqual(ring.take().count, 4096)
    }
}

@MainActor final class SoundMeterTests: XCTestCase {
    func testPicture() throws {
        var frame = SoundFrame()
        frame.bands = (0..<24).map { 0.15 + 0.8 * abs(sin(Float($0) * 0.7)) }; frame.beat = 0.9
        let renderer = ImageRenderer(content: ZStack { Color.black; SoundMeter { frame }.frame(width: 1088, height: 110).position(x: 640, y: 605) }.frame(width: 1280, height: 720))
        let image = try XCTUnwrap(renderer.cgImage)
        if let folder = ProcessInfo.processInfo.environment["SNAPSHOT_FOLDER"] { try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/meter.png")) }
    }
}
