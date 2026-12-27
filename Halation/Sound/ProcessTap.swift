import CoreAudio
import Foundation

/// Small readers for Core Audio's objects.
enum AudioObjects {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, or fallback: T) -> T {
        var address = address(selector), value = fallback, size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) } == noErr ? value : fallback
    }

    /// Spotify's sound comes from its main app. Any helper that starts with the same ID counts too.
    static func spotify() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &all) == noErr else { return [] }
        return all.filter { (value($0, kAudioProcessPropertyBundleID, or: "" as CFString) as String).hasPrefix("com.spotify.client") }.sorted()
    }

    static func isPlaying(_ process: AudioObjectID) -> Bool { value(process, kAudioProcessPropertyIsRunningOutput, or: UInt32(0)) == 1 }
}

/// Hears the given processes and nothing else. They still play normally. Letting go of it stops listening.
final class ProcessTap {
    struct Failure: Error { var step: String, code: OSStatus }
    let ring = SoundRing(), processes: [AudioObjectID], rate: Double
    private var tap = AudioObjectID(0), device = AudioObjectID(0), callback: AudioDeviceIOProcID?

    /// Can wait several seconds the first time, while macOS asks for permission. Never call it on the main thread.
    init(processes: [AudioObjectID]) throws {
        self.processes = processes
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "Halation"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var tap = AudioObjectID(0)
        try Self.check(AudioHardwareCreateProcessTap(description, &tap), "tap")
        self.tap = tap
        let format = AudioObjects.value(tap, kAudioTapPropertyFormat, or: AudioStreamBasicDescription())
        rate = format.mSampleRate
        do {
            guard rate > 8000, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else { throw Failure(step: "format", code: 0) }
            // The device holds only the tap, so a headset's microphone is never involved.
            let about: [String: Any] = [kAudioAggregateDeviceNameKey: "Halation", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceIsPrivateKey: true,
                                        kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]]]
            try Self.check(AudioHardwareCreateAggregateDevice(about as CFDictionary, &device), "device")
            let ring = ring
            try Self.check(AudioDeviceCreateIOProcIDWithBlock(&callback, device, nil) { _, input, _, _, _ in
                let buffer = input.pointee.mBuffers
                guard input.pointee.mNumberBuffers > 0, let data = buffer.mData else { return }
                let channels = max(1, Int(buffer.mNumberChannels))
                ring.write(data.assumingMemoryBound(to: Float.self), frames: Int(buffer.mDataByteSize) / 4 / channels, channels: channels)
            }, "callback")
            try Self.check(AudioDeviceStart(device, callback), "start")
        } catch { release(); throw error }
    }

    deinit { release() }

    /// The rate can change when you switch speakers.
    var currentRate: Double { AudioObjects.value(tap, kAudioTapPropertyFormat, or: AudioStreamBasicDescription()).mSampleRate }

    private static func check(_ code: OSStatus, _ step: String) throws { if code != noErr { throw Failure(step: step, code: code) } }

    private func release() {
        if let callback { AudioDeviceStop(device, callback); AudioDeviceDestroyIOProcID(device, callback) }
        callback = nil
        if device != 0 { AudioHardwareDestroyAggregateDevice(device); device = 0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
    }
}
