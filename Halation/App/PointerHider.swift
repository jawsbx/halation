import AppKit

/// Hides the pointer after 3 seconds without movement. macOS brings it back the moment the mouse moves.
@MainActor final class PointerHider {
    private var timer: Timer?
    private var lastPlace = NSEvent.mouseLocation
    private var restingSince = Date()
    private var isHidden = false
    private var moved: @MainActor (CGPoint) -> Void = { _ in }, everyTime: @MainActor () -> Void = {}

    /// `area` returns where the pointer may be hidden, or nil when it shouldn't be.
    /// `moved` hears about every movement, and `everyTime` runs ten times a second.
    func start(moved: @escaping @MainActor (CGPoint) -> Void = { _ in }, everyTime: @escaping @MainActor () -> Void = {}, area: @escaping @MainActor () -> CGRect?) {
        self.moved = moved; self.everyTime = everyTime
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check(area()) }
        }
    }

    private func check(_ area: CGRect?) {
        let place = NSEvent.mouseLocation
        if place != lastPlace { moved(place) }
        everyTime()
        if place != lastPlace || area == nil { lastPlace = place; restingSince = Date(); isHidden = false; return }
        guard !isHidden, let area, area.contains(place), Date().timeIntervalSince(restingSince) >= 3 else { return }
        NSCursor.setHiddenUntilMouseMoves(true)
        isHidden = true
    }
}
