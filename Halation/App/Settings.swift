import Foundation
import Observation

enum MarksAmount: String, CaseIterable, Sendable {
    case full = "Full", light = "Light", off = "Off"
    var share: Double { self == .full ? 1 : self == .light ? 0.5 : 0 }
}

/// Choices that are remembered between launches. No account data.
@MainActor @Observable final class Settings {
    static let shared = Settings()
    @ObservationIgnored private let store: UserDefaults
    /// Goes up with every change, so the Tune panel follows the menu and the keyboard.
    private var changes = 0
    private var values: UserDefaults { _ = changes; return store }
    private func save(_ value: Any?, forKey key: String) { store.set(value, forKey: key); kept[key] = nil; changes += 1 }
    /// Some of these are needed for every frame, and asking macOS each time adds up. Only `save` changes them while Halation runs.
    @ObservationIgnored private var kept: [String: Any] = [:]
    private func keep<T>(_ key: String, _ read: (UserDefaults) -> T) -> T {
        _ = changes
        if let have = kept[key] as? T { return have }
        let new = read(store); kept[key] = new
        return new
    }

    init(store: UserDefaults = .standard) { self.store = store }

    /// The display you picked. `nil` means automatic.
    var displayID: String? {
        get { values.string(forKey: "displayID") }
        set { save(newValue, forKey: "displayID") }
    }

    /// Opens as the desktop's wallpaper instead of full screen.
    var isWallpaper: Bool {
        get { values.bool(forKey: "isWallpaper") }
        set { save(newValue, forKey: "isWallpaper") }
    }

    var lightMode: LightMode {
        get { keep("lightMode") { $0.string(forKey: "lightMode").flatMap(LightMode.init) ?? .lap } }
        set { save(newValue.rawValue, forKey: "lightMode") }
    }

    /// How much chalk is drawn on top.
    var marks: MarksAmount {
        get { keep("marks") { $0.string(forKey: "marks").flatMap(MarksAmount.init) ?? .full } }
        set { save(newValue.rawValue, forKey: "marks") }
    }

    /// Looks up other covers of the album. When it's off, nothing is sent.
    var showsOtherCovers: Bool {
        get { keep("otherCovers") { $0.object(forKey: "otherCovers") as? Bool ?? true } }
        set { save(newValue, forKey: "otherCovers") }
    }
    /// Addresses of covers you never want to see again.
    var hiddenCovers: [String] {
        get { keep("hiddenCovers") { $0.stringArray(forKey: "hiddenCovers") ?? [] } }
        set { save(newValue, forKey: "hiddenCovers") }
    }
    /// Colours you picked yourself, by album.
    var albumColors: [String: Int] {
        get { keep("albumColors") { $0.dictionary(forKey: "albumColors") as? [String: Int] ?? [:] } }
        set { save(newValue, forKey: "albumColors") }
    }

    /// Asks LRCLIB for a song's words. When it's off, nothing is sent.
    var looksUpLyrics: Bool {
        get { values.object(forKey: "looksUpLyrics") as? Bool ?? true }
        set { save(newValue, forKey: "looksUpLyrics") }
    }
    /// How words arrive.
    var lyricStyle: LyricStyle {
        get { keep("lyricStyle") { $0.string(forKey: "lyricStyle").flatMap(LyricStyle.init) ?? .rise } }
        set { save(newValue.rawValue, forKey: "lyricStyle") }
    }
    /// Seconds to show a song's words later, or sooner when below zero. By song.
    var lyricNudges: [String: Double] {
        get { values.dictionary(forKey: "lyricNudges") as? [String: Double] ?? [:] }
        set { save(newValue, forKey: "lyricNudges") }
    }
    /// The lyrics you switched to, by song.
    var lyricChoices: [String: Int] {
        get { values.dictionary(forKey: "lyricChoices") as? [String: Int] ?? [:] }
        set { save(newValue, forKey: "lyricChoices") }
    }

    /// Lets the thin bright line go past normal white on an XDR display.
    var brighterCore: Bool {
        get { keep("brighterCore") { $0.bool(forKey: "brighterCore") } }
        set { save(newValue, forKey: "brighterCore") }
    }

    /// How strong the soft light is. 1 is the normal look.
    static let mostGlow = 1.5
    var glow: Double {
        get { keep("glow") { $0.object(forKey: "glow") as? Double ?? 1 } }
        set { save(min(Self.mostGlow, max(0, newValue)), forKey: "glow") }
    }

    /// Whether the first-time setup is behind you.
    var hasSetUp: Bool {
        get { values.bool(forKey: "hasSetUp") }
        set { save(newValue, forKey: "hasSetUp") }
    }
    /// Listens to Spotify's sound for the beat. Stays off until you allow it.
    var followsBeat: Bool {
        get { values.bool(forKey: "followsBeat") }
        set { save(newValue, forKey: "followsBeat") }
    }
}
