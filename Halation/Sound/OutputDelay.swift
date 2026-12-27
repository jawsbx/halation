import CoreAudio
import Foundation

/// How long the current speakers or headphones take to make sound, as they report it. Bluetooth is the slow one.
@MainActor final class OutputDelay {
    private(set) var seconds = 0.0
    private var checkedAt = -Double.infinity

    /// Reads it again every two seconds, which is soon enough after switching speakers.
    func now() -> TimeInterval {
        let time = MacClock.now()
        if time - checkedAt > 2 { checkedAt = time; Task.detached(priority: .utility) { let new = Self.read(); await MainActor.run { self.seconds = new } } }
        return seconds
    }

    nonisolated static func read() -> TimeInterval {
        let device = AudioObjects.value(AudioObjects.system, kAudioHardwarePropertyDefaultOutputDevice, or: AudioObjectID(0))
        guard device != 0 else { return 0 }
        let rate = AudioObjects.value(device, kAudioDevicePropertyNominalSampleRate, or: 0.0)
        guard rate > 8000 else { return 0 }
        func frames(_ object: AudioObjectID, _ what: AudioObjectPropertySelector) -> Double {
            var address = AudioObjectPropertyAddress(mSelector: what, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain), value = UInt32(0), size = UInt32(4)
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? Double(value) : 0
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain), stream = AudioObjectID(0), size = UInt32(4)
        let hasStream = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &stream) == noErr
        let all = frames(device, kAudioDevicePropertyLatency) + frames(device, kAudioDevicePropertySafetyOffset) + (hasStream ? frames(stream, kAudioStreamPropertyLatency) : 0)
        // Anything longer is a mistake in what the device reports.
        return min(0.5, all / rate)
    }
}
