import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import OSLog
import UniformTypeIdentifiers

/// One cover, ready to draw. Never changes once it's made.
final class CoverArt: Sendable {
    let key: String
    let picture, soft: CGImage          // 1280 across, and a small blurred copy
    let colors: AlbumColors
    let findings: CoverFindings?        // nil until the cut-out has been looked for
    let cutout: CGImage?
    let isPaper: Bool

    init(key: String, picture: CGImage, soft: CGImage, colors: AlbumColors, findings: CoverFindings? = nil, cutout: CGImage? = nil, isPaper: Bool = false) {
        self.key = key; self.picture = picture; self.soft = soft; self.colors = colors
        self.findings = findings; self.cutout = cutout; self.isPaper = isPaper
    }

    /// Plain cream paper, for a song with no cover.
    static let paper: CoverArt = {
        let c = Textures.canvas(1280, 1280), area = CGRect(x: 0, y: 0, width: 1280, height: 1280)
        c.setFillColor(RoomColors.color(0xEBE1CC)); c.fill(area)
        c.setBlendMode(.multiply); c.setAlpha(0.22)
        c.draw(Textures.fibre, in: CGRect(x: 0, y: 0, width: 512, height: 512), byTiling: true)
        let soft = Textures.canvas(8, 8)
        soft.setFillColor(RoomColors.color(0x5E584C)); soft.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return CoverArt(key: "paper", picture: c.makeImage()!, soft: soft.makeImage()!, colors: ColorPicker.noCover, findings: CoverFindings(), isPaper: true)
    }()
}

/// Downloads covers, works out what's on them, and saves both. The same cover is only ever studied once.
final class CoverStore: Sendable {
    enum Failure: Error { case notAPicture, tooSmall, badAnswer(Int) }
    /// Raise this when the rules change, so old results are worked out again.
    private static let version = 3
    private struct Look: Codable { var version: Int, colors: AlbumColors, findings: CoverFindings? }

    let folder: URL
    private let limit: Int
    private let fetch: @Sendable (URL) async throws -> Data
    private static let log = Logger(subsystem: "local.halation.app", category: "covers")

    init(folder: URL = URL.cachesDirectory.appending(path: "Halation/covers"), limit: Int = 500_000_000, fetch: @escaping @Sendable (URL) async throws -> Data = CoverStore.download) {
        self.folder = folder; self.limit = limit; self.fetch = fetch
    }

    static let session: URLSession = {
        let about = URLSessionConfiguration.ephemeral
        about.timeoutIntervalForRequest = 15; about.httpCookieStorage = nil
        return URLSession(configuration: about)
    }()
    static func download(_ url: URL) async throws -> Data {
        if url.isFileURL { return try Data(contentsOf: url) }
        var request = URLRequest(url: url)
        request.setValue("Halation/0.1", forHTTPHeaderField: "User-Agent")
        let (data, answer) = try await session.data(for: request)
        if let code = (answer as? HTTPURLResponse)?.statusCode, code != 200 { throw Failure.badAnswer(code) }
        return data
    }

    static func name(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() }
    private func place(_ url: URL) -> URL { folder.appending(path: Self.name(url.absoluteString)) }

    /// The picture and its colour. A saved cover comes back complete, with its cut-out.
    /// `atLeast` is for other covers. Spotify's own cover is always used, whatever its size.
    @concurrent func load(_ url: URL, atLeast: Int = 0) async throws -> CoverArt {
        let place = place(url), file = place.appending(path: "cover"), began = MacClock.now()
        let saved = try? Data(contentsOf: file), data: Data
        if let saved { data = saved } else { data = try await fetch(url) }
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width > 40, image.height > 40,
              let pixels = Pixels(image), let picture = pixels.image(), let small = Pixels(image, side: 320), let soft = small.blurred(8.5).image() else {
            try? FileManager.default.removeItem(at: file)
            throw Failure.notAPicture
        }
        guard image.width >= atLeast else { throw Failure.tooSmall }
        if saved == nil {
            try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            tidy()
        } else { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: place.path) }
        let look = (try? Data(contentsOf: place.appending(path: "look.json"))).flatMap { try? JSONDecoder().decode(Look.self, from: $0) }
        Self.log.notice("cover \(image.width, privacy: .public) wide, \(saved == nil ? "downloaded" : "saved", privacy: .public), in \((MacClock.now() - began) * 1000, format: .fixed(precision: 0), privacy: .public) ms")
        guard let look, look.version == Self.version else {
            guard let dots = Pixels(image, side: 64) else { throw Failure.notAPicture }
            return CoverArt(key: url.absoluteString, picture: picture, soft: soft, colors: ColorPicker.pick(dots))
        }
        let cut = look.findings?.cutout == nil ? nil : CGImageSourceCreateWithURL(place.appending(path: "cutout.heic") as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
        // A missing cut-out file means it has to be made again.
        let isWhole = look.findings?.cutout == nil || cut != nil
        return CoverArt(key: url.absoluteString, picture: picture, soft: soft, colors: look.colors, findings: isWhole ? look.findings : nil, cutout: cut)
    }

    /// Looks for the subject, its title and any faces. Takes about a second, the first time only.
    @concurrent func study(_ art: CoverArt, from url: URL) async -> CoverArt {
        guard art.findings == nil, !Task.isCancelled, let pixels = Pixels(art.picture) else { return art }
        let began = MacClock.now(), (findings, cut) = CoverReader.read(art.picture, pixels), place = place(url)
        if let cut, let file = CGImageDestinationCreateWithURL(place.appending(path: "cutout.heic") as CFURL, UTType.heic.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(file, cut, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
            CGImageDestinationFinalize(file)
        }
        if let data = try? JSONEncoder().encode(Look(version: Self.version, colors: art.colors, findings: findings)) { try? data.write(to: place.appending(path: "look.json"), options: .atomic) }
        Self.log.notice("studied in \((MacClock.now() - began) * 1000, format: .fixed(precision: 0), privacy: .public) ms: \(findings.reason ?? "cut-out", privacy: .public), \(findings.cutout?.letters.count ?? 0, privacy: .public) letters, face \(findings.face != nil, privacy: .public)")
        return CoverArt(key: art.key, picture: art.picture, soft: art.soft, colors: art.colors, findings: findings, cutout: cut)
    }

    /// Removes the covers you haven't seen for longest, once they pass the limit. Only ever touches folders this app made.
    func tidy() {
        let files = FileManager.default, keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let all = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var items = all.filter { $0.lastPathComponent.count == 32 }.compactMap { place -> (url: URL, date: Date, size: Int)? in
            guard let about = try? place.resourceValues(forKeys: Set(keys)), about.isDirectory == true else { return nil }
            let inside = (try? files.contentsOfDirectory(at: place, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return (place, about.contentModificationDate ?? .distantPast, inside.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) })
        }
        var total = items.reduce(0) { $0 + $1.size }
        items.sort { $0.date < $1.date }
        while total > limit, items.count > 1 { let old = items.removeFirst(); try? files.removeItem(at: old.url); total -= old.size }
    }
}
