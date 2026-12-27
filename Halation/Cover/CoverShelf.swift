import CoreGraphics
import Foundation
import OSLog

/// Gets covers for the song that's playing, and hands them out by address, so a slow one can never land on the wrong song.
@MainActor final class CoverShelf {
    enum Answer { case loading, none, ready(CoverArt) }

    private let store: CoverStore, finder: OtherCovers
    private var covers: [URL: CoverArt] = [:], order: [URL] = []
    private var failed: [URL: TimeInterval] = [:]
    private var arrived: [URL: TimeInterval] = [:]
    private var others: [OtherCovers.Album: [URL]] = [:]
    private var getting: (url: URL, work: Task<Void, Never>)?, looking: (album: OtherCovers.Album, work: Task<Void, Never>)?
    /// A cover waits this long for its cut-out before it appears without one.
    static let patience: TimeInterval = 1.6

    init(store: CoverStore = CoverStore(), finder: OtherCovers = OtherCovers()) { self.store = store; self.finder = finder }

    /// Spotify's own cover for this song.
    func cover(of item: NowPlaying) -> Answer {
        guard let url = item.coverURL.map(Self.secure) else { stop(); return .none }
        if let art = covers[url] {
            if art.findings == nil { get(url) }
            let waited = MacClock.now() - (arrived[url] ?? 0)
            return art.findings == nil && waited < Self.patience ? .loading : .ready(art)
        }
        if let time = failed[url] { if MacClock.now() - time > 20 { failed[url] = nil } else { return .none } }
        get(url)
        return .loading
    }

    /// Known as soon as the cover has downloaded, before its cut-out.
    func colors(of item: NowPlaying) -> AlbumColors? {
        guard let url = item.coverURL.map(Self.secure) else { return ColorPicker.noCover }
        return covers[url]?.colors ?? (failed[url] == nil ? nil : ColorPicker.noCover)
    }

    /// Other covers of the same album that are downloaded and ready.
    func otherCovers(of item: NowPlaying) -> [CoverArt] {
        guard Settings.shared.showsOtherCovers, item.kind == .song, let url = item.coverURL.map(Self.secure), let main = covers[url], main.findings != nil else { return [] }
        let album = Self.album(item), hidden = Settings.shared.hiddenCovers
        if others[album] == nil { look(for: album, main) }
        return (others[album] ?? []).filter { !hidden.contains($0.absoluteString) }.compactMap { covers[$0] }
    }

    static func album(_ item: NowPlaying) -> OtherCovers.Album { .init(artist: item.albumArtist.isEmpty ? item.artist : item.albumArtist, title: item.album) }

    func stopLooking() { looking?.work.cancel(); looking = nil }
    private func stop() { getting?.work.cancel(); getting = nil; stopLooking() }

    private func get(_ url: URL) {
        guard getting?.url != url else { return }
        stop()
        getting = (url, Task { [store, weak self] in
            do {
                var art: CoverArt
                if let have = self?.covers[url] { art = have } else { art = try await store.load(url); if !Task.isCancelled { self?.keep(art, url) } }
                if art.findings == nil { art = await store.study(art, from: url); if !Task.isCancelled { self?.keep(art, url) } }
            } catch { if !Task.isCancelled { self?.failed[url] = MacClock.now() } }
            if !Task.isCancelled { self?.getting = nil }
        })
    }

    private func look(for album: OtherCovers.Album, _ main: CoverArt) {
        guard looking?.album != album else { return }
        looking?.work.cancel()
        looking = (album, Task(priority: .utility) { [store, finder, weak self] in
            // Skipping through songs shouldn't send a request for each one.
            try? await Task.sleep(for: .seconds(4))
            if Task.isCancelled { return }
            let found = await finder.find(album, spotify: main.picture)
            for url in found where !Task.isCancelled {
                // Spotify's own covers are 640 wide. Anything much smaller looks blurred at full screen.
                guard let art = try? await store.load(url, atLeast: 600), !Task.isCancelled else { continue }
                let done = await store.study(art, from: url)
                if !Task.isCancelled { self?.keep(done, url) }
            }
            if !Task.isCancelled { self?.others[album] = found }
        })
    }

    private func keep(_ art: CoverArt, _ url: URL) {
        if arrived[url] == nil { arrived[url] = MacClock.now() }
        covers[url] = art
        order.removeAll { $0 == url }; order.append(url)
        // Each cover is about 13 MB in memory, so only a few recent ones stay.
        while order.count > 8 { let old = order.removeFirst(); covers[old] = nil; arrived[old] = nil; others = others.filter { !$0.value.contains(old) } }
    }

    private static func secure(_ url: URL) -> URL {
        guard url.scheme == "http", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.scheme = "https"
        return parts.url ?? url
    }
}
