import AppKit

/// A connected display. `id` stays the same when it's unplugged and plugged back in.
struct Display: Equatable {
    var id: String
    var name: String
    var isBuiltIn: Bool
    var frame: CGRect
}

enum DisplayChooser {
    /// The display you picked, if it's connected. Otherwise the Sceptre, then the MacBook, then whatever is there.
    static func pick(saved: String?, from displays: [Display]) -> Display? {
        displays.first { $0.id == saved }
            ?? displays.first { $0.name.localizedCaseInsensitiveContains("sceptre") }
            ?? displays.first { $0.isBuiltIn }
            ?? displays.first
    }
}

@MainActor enum Displays {
    #if DEBUG
    /// For testing only: displays to treat as unplugged.
    static var pretendUnplugged: Set<String> = []
    #endif

    static func connected() -> [Display] {
        let all = NSScreen.screens.compactMap { screen -> Display? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
                  let id = CFUUIDCreateString(nil, uuid) as String? else { return nil }
            return Display(id: id, name: screen.localizedName, isBuiltIn: CGDisplayIsBuiltin(number) != 0, frame: screen.frame)
        }
        #if DEBUG
        return all.filter { !pretendUnplugged.contains($0.id) }
        #else
        return all
        #endif
    }
}
