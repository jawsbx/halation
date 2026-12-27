import Foundation

/// Stops the display from sleeping, but only while it's told to.
@MainActor final class KeepAwake {
    private var activity: NSObjectProtocol?
    var isOn: Bool {
        get { activity != nil }
        set {
            guard newValue != isOn else { return }
            if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil } else { activity = ProcessInfo.processInfo.beginActivity(options: .idleDisplaySleepDisabled, reason: "Halation is showing music") }
        }
    }
}
