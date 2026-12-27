import CoreAudio
import Foundation
import Synchronization

/// A fixed-size, lock-free buffer. The sound callback writes, the analysis queue reads. Nothing is saved.
final class Ring: @unchecked Sendable {
    let size = 1 << 16; let data: UnsafeMutablePointer<Float>
    let written = Atomic<Int>(0), calls = Atomic<Int>(0), loud = Atomic<Int>(0); private var read = 0
    init() { data = .allocate(capacity: 1 << 16); data.initialize(repeating: 0, count: 1 << 16) }
    deinit { data.deallocate() }
    func take() -> [Float] { let w = written.load(ordering: .acquiring); if w - read > size / 2 { read = w - 4096 }; let n = w - read; guard n > 0 else { return [] }
        let out = (0..<n).map { data[(read + $0) & (size - 1)] }; read = w; return out }
}

/// Listens to Spotify, and only Spotify. Spotify still plays normally.
final class SpotifyTap {
    enum Way: String { case tapOnly = "tap only", withOutput = "tap with speakers" }
    private(set) var ring = Ring(), rate = 0.0, way = Way.tapOnly, running = false, rebuilds = 0
    private var tap = AudioObjectID(0), device = AudioObjectID(0), proc: AudioDeviceIOProcID?, tapped: [AudioObjectID] = []
    var say: (String) -> Void = { _ in }
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func get<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ d: T) -> T {
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain); var v = d, n = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(o, &a, 0, nil, &n, $0) } == noErr ? v : d }
    static func text(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> String { get(o, s, "" as CFString) as String }
    static func processes() -> [AudioObjectID] {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain); var n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / 4); return AudioObjectGetPropertyData(system, &a, 0, nil, &n, &ids) == noErr ? Array(ids.prefix(Int(n) / 4)) : [] }
    static func isSpotify(_ p: AudioObjectID) -> Bool { text(p, kAudioProcessPropertyBundleID).hasPrefix("com.spotify.client") }
    static func isPlaying(_ p: AudioObjectID) -> Bool { get(p, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1 }
    static var output: AudioObjectID { Self.get(system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) }

    /// Starts, or starts again if Spotify was reopened. Does nothing when already listening to the right process.
    func refresh(force: Bool = false) {
        let now = Self.processes().filter(Self.isSpotify).sorted()
        if !force, running, now == tapped { return }
        if !running, now.isEmpty { return }
        stop(); guard !now.isEmpty else { say("Spotify closed"); return }
        start(now)
    }
    func swapWay() { way = way == .tapOnly ? .withOutput : .tapOnly; refresh(force: true) }

    private func check(_ e: OSStatus, _ what: String) -> Bool { say("\(what): \(e == noErr ? "ok" : "error \(e)")"); return e == noErr }

    private func start(_ who: [AudioObjectID]) {
        rebuilds += 1; tapped = who
        let d = CATapDescription(stereoMixdownOfProcesses: who); d.name = "Halation sound test"; d.isPrivate = true; d.muteBehavior = .unmuted
        guard check(AudioHardwareCreateProcessTap(d, &tap), "make tap on \(who.count) Spotify process") else { stop(); return }
        let f = Self.get(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription()); rate = f.mSampleRate
        say("tap format: \(Int(f.mSampleRate)) Hz, \(f.mChannelsPerFrame) channels, \(f.mBitsPerChannel) bit")
        guard rate > 8000, f.mFormatFlags & kAudioFormatFlagIsFloat != 0, f.mBitsPerChannel == 32 else { say("unexpected format"); stop(); return }
        let out = Self.text(Self.output, kAudioDevicePropertyDeviceUID)
        var about: [String: Any] = [kAudioAggregateDeviceNameKey: "Halation sound test", kAudioAggregateDeviceUIDKey: UUID().uuidString, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: false, kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: way == .withOutput]]]
        if way == .withOutput { about[kAudioAggregateDeviceMainSubDeviceKey] = out; about[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: out]] }
        guard check(AudioHardwareCreateAggregateDevice(about as CFDictionary, &device), "make private device (\(way.rawValue))") else { stop(); return }
        ring = Ring(); let r = ring, data = r.data, mask = r.size - 1
        // runs on the sound thread: copy only, no memory requests, no locks
        guard check(AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil, { _, input, _, _, _ in
            r.calls.add(1, ordering: .relaxed)
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)); guard let b = list.last, let p = b.mData?.assumingMemoryBound(to: Float.self) else { return }
            let ch = max(1, Int(b.mNumberChannels)), n = Int(b.mDataByteSize) / 4 / ch; var w = r.written.load(ordering: .relaxed), hot = false
            for i in 0..<n { var v: Float = 0; for c in 0..<ch { v += p[i * ch + c] }; v /= Float(ch); if v != 0 { hot = true }; data[w & mask] = v; w += 1 }
            r.written.store(w, ordering: .releasing); if hot { r.loud.add(1, ordering: .relaxed) }
        }), "add sound callback") else { stop(); return }
        guard check(AudioDeviceStart(device, proc), "start listening") else { stop(); return }
        running = true
    }

    func stop() {
        if let p = proc { AudioDeviceStop(device, p); AudioDeviceDestroyIOProcID(device, p) }; proc = nil
        if device != 0 { AudioHardwareDestroyAggregateDevice(device); device = 0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
        running = false; tapped = []
    }
}
