import SwiftUI
import XCTest
@testable import Halation

private func item(_ position: TimeInterval, at time: TimeInterval, id: String = "spotify:track:a", state: PlayState = .playing, length: TimeInterval = 240, title: String = "Soft Heat") -> NowPlaying {
    NowPlaying(id: id, title: title, artist: "Odd Marrow", album: "KILN", albumArtist: "Odd Marrow", length: length, coverURL: nil, state: state, position: position, readAt: time)
}

final class SongClockTests: XCTestCase {
    private func started() -> SongClock { var clock = SongClock(); XCTAssertEqual(clock.read(item(10, at: 100)), .started); return clock }

    func testRunsBetweenReadings() { XCTAssertEqual(started().position(at: 100.75), 10.75, accuracy: 1e-9) }

    func testIgnoresSmallErrors() {
        var clock = started()
        XCTAssertEqual(clock.read(item(11.02, at: 101)), .ignored)
        XCTAssertEqual(clock.position(at: 101), 11, accuracy: 1e-9)
    }

    func testEasesMediumErrorsWithoutAJump() {
        for error in [0.2, -0.35, 0.05] {
            var clock = started()
            guard case .eased(let amount) = clock.read(item(11 + error, at: 101)) else { return XCTFail("\(error) should ease") }
            XCTAssertEqual(amount, error, accuracy: 1e-9)
            XCTAssertEqual(clock.position(at: 101), 11, accuracy: 1e-9, "nothing moves at the moment of reading")
            var last = clock.position(at: 101)
            for step in 1...120 {
                let next = clock.position(at: 101 + Double(step) / 60)
                XCTAssertGreaterThan(next, last, "never goes backwards")
                XCTAssertLessThan(next - last, 1.0 / 60 * 1.41)
                last = next
            }
            XCTAssertEqual(clock.position(at: 102), 12 + error, accuracy: 1e-9, "caught up after a second")
        }
    }

    func testJumpsOnLargeErrors() {
        var clock = started()
        guard case .jumped = clock.read(item(95, at: 101)) else { return XCTFail() }
        XCTAssertEqual(clock.position(at: 101.5), 95.5, accuracy: 1e-9)
    }

    func testPauseHoldsStillAndResumes() {
        var clock = started()
        _ = clock.read(item(11, at: 101, state: .paused))
        XCTAssertEqual(clock.position(at: 160), 11, accuracy: 1e-9)
        _ = clock.read(item(11, at: 161))
        XCTAssertEqual(clock.position(at: 162), 12, accuracy: 1e-9)
    }

    func testDraggingWhilePausedIsFollowed() {
        var clock = started()
        _ = clock.read(item(11, at: 101, state: .paused)); _ = clock.read(item(80, at: 104, state: .paused))
        XCTAssertEqual(clock.position(at: 105), 80, accuracy: 1e-9)
    }

    func testNewSongStartsFresh() {
        var clock = started()
        XCTAssertEqual(clock.read(item(0.1, at: 101, id: "spotify:track:b")), .started)
        XCTAssertEqual(clock.position(at: 101), 0.1, accuracy: 1e-9)
    }

    func testStopsAtTheEnd() { XCTAssertEqual(started().position(at: 9999), 240) }

    /// A 4-minute song, read once a second with uneven delays and a player that runs 0.02% fast.
    func testStaysWithin50Milliseconds() {
        var clock = SongClock(), worst = 0.0, random = SystemRandomNumberGenerator()
        for second in 0..<238 {
            let time = 500 + Double(second) + Double.random(in: 0...0.04, using: &random), truth = (time - 500) * 1.0002
            _ = clock.read(item(truth + Double.random(in: -0.008...0.008, using: &random), at: time))
            for part in 0..<20 { let t = time + Double(part) / 20; worst = max(worst, abs(clock.position(at: t) - (t - 500) * 1.0002)) }
        }
        XCTAssertLessThan(worst, 0.050)
    }
}

final class SpotifyLinkTests: XCTestCase {
    func testKindsComeFromTheID() {
        XCTAssertEqual(ItemKind(id: "spotify:track:123"), .song)
        XCTAssertEqual(ItemKind(id: "spotify:ad:123"), .advert)
        XCTAssertEqual(ItemKind(id: "spotify:episode:123"), .podcast)
        XCTAssertEqual(ItemKind(id: "spotify:local:Artist:Album:Song:200"), .localFile)
        XCTAssertEqual(ItemKind(id: ""), .song)
    }

    func testMessageAsksForThePropertyOfTheTrack() {
        let ask = SpotifyMessenger.property("pnam", of: SpotifyMessenger.track)
        XCTAssertEqual(ask.descriptorType, SpotifyMessenger.code("obj "))
        XCTAssertEqual(ask.forKeyword(SpotifyMessenger.code("seld"))?.typeCodeValue, SpotifyMessenger.code("pnam"))
        XCTAssertEqual(ask.forKeyword(SpotifyMessenger.code("from"))?.forKeyword(SpotifyMessenger.code("seld"))?.typeCodeValue, SpotifyMessenger.code("pTrk"))
    }

    func testErrorsAreSortedIntoStates() {
        XCTAssertEqual(SpotifyMessenger.failure(-1743), .refused)
        XCTAssertEqual(SpotifyMessenger.failure(-600), .gone)
        XCTAssertEqual(SpotifyMessenger.failure(-1728), .nothingLoaded)
        XCTAssertEqual(SpotifyMessenger.failure(-1712), .other(-1712))
    }

    func testPretendSpotifyFollowsEveryCommand() async throws {
        let link = FakeSpotifyLink(songs: [.init(id: "spotify:track:1", title: "One", artist: "A", album: "", albumArtist: "", length: 60), .init(id: "spotify:track:2", title: "Two", artist: "B", album: "", albumArtist: "", length: 60)])
        var readings = link.readings.makeAsyncIterator()
        func after(_ command: SpotifyCommand) async throws -> NowPlaying {
            link.send(command)
            guard case .item(let item)? = await readings.next() else { throw XCTSkip("no item") }
            return item
        }
        var now = try await after(.jump(30)); XCTAssertEqual(now.position, 30, accuracy: 0.1)
        now = try await after(.pause); XCTAssertEqual(now.state, .paused)
        now = try await after(.play); XCTAssertEqual(now.state, .playing)
        now = try await after(.next); XCTAssertEqual(now.title, "Two")
        now = try await after(.previous); XCTAssertEqual(now.title, "One")
    }
}

@MainActor final class RoomModelTests: XCTestCase {
    func testSaysWhenMacOSIsAsking() {
        let model = RoomModel(link: FakeSpotifyLink(songs: []), listensToSound: false)
        var calls: [Bool] = []
        model.onAsking = { calls.append($0) }
        for state in [SpotifyState.closed, .asking, .refused, .item(item(1, at: MacClock.now()))] { model.take(state) }
        XCTAssertEqual(calls, [true, false])
    }

    func testTimeText() {
        XCTAssertEqual(RoomText.time(64.9), "1:04")
        XCTAssertEqual(RoomText.time(3725), "1:02:05")
        XCTAssertEqual(RoomText.time(-1), "0:00")
    }
}
