import CoreText
import SwiftUI

/// Figtree, always loaded from inside the app, whether or not it's installed on the Mac.
enum Figtree {
    // Never changes once loaded, so sharing it between threads is safe.
    nonisolated(unsafe) private static let descriptor: CTFontDescriptor? = {
        guard let url = Bundle.main.url(forResource: "Figtree", withExtension: "ttf") else { return nil }
        return (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first
    }()

    /// The words are laid out many times a second, so each font is made only once. Fonts never change, and the lock guards the list.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var made: [[CGFloat]: CTFont] = [:]

    /// `weight` runs from 300 (light) to 900 (black).
    static func ctFont(_ size: CGFloat, weight: CGFloat) -> CTFont? {
        guard let descriptor else { return nil }
        lock.lock(); defer { lock.unlock() }
        let key = [size, weight]
        if let font = made[key] { return font }
        let weightAxis = 0x77676874   // 'wght'
        let varied = CTFontDescriptorCreateCopyWithVariation(descriptor, weightAxis as CFNumber, weight)
        let font = CTFontCreateWithFontDescriptor(varied, size, nil)
        if made.count > 100 { made = [:] }
        made[key] = font
        return font
    }

    static func font(_ size: CGFloat, weight: CGFloat = 500) -> Font {
        ctFont(size, weight: weight).map { Font($0) } ?? .system(size: size)
    }
}
