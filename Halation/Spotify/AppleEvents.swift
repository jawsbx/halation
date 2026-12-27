import AppKit

/// The few messages Halation sends to Spotify. Each one waits for an answer, so never call these from drawing code.
struct SpotifyMessenger {
    enum Failure: Error, Equatable { case refused, gone, nothingLoaded, other(Int) }
    private let target: NSAppleEventDescriptor

    /// Aimed at a running copy of Spotify, so a message can never launch it.
    init(pid: pid_t) { target = NSAppleEventDescriptor(processIdentifier: pid) }

    /// `ask` shows macOS's permission question if you haven't answered it yet. It waits until you do.
    func permission(ask: Bool) -> Permission {
        switch AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask) {
        case noErr: .allowed
        case OSStatus(errAEEventNotPermitted): .refused
        case -1744: .notAsked     // errAEEventWouldRequireUserConsent
        default: .unknown
        }
    }
    enum Permission: Equatable { case allowed, refused, notAsked, unknown }

    // MARK: Reading

    static var track: NSAppleEventDescriptor { property("pTrk", of: .null()) }

    func text(_ code: String, of parent: NSAppleEventDescriptor = track) throws -> String { try get(code, of: parent).stringValue ?? "" }
    func number(_ code: String, of parent: NSAppleEventDescriptor = .null()) throws -> Double { try get(code, of: parent).doubleValue }

    /// `nil` when stopped.
    func playState() throws -> PlayState? {
        switch try get("pPlS", of: .null()).enumCodeValue {
        case Self.code("kPSP"): .playing
        case Self.code("kPSp"): .paused
        default: nil
        }
    }

    private func get(_ code: String, of parent: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        let event = make("core", "getd")
        event.setParam(Self.property(code, of: parent), forKeyword: Self.code("----"))
        let reply = try send(event)
        guard let answer = reply.paramDescriptor(forKeyword: Self.code("----")) else { throw Failure.nothingLoaded }
        return answer
    }

    // MARK: Controls

    func send(_ command: SpotifyCommand) throws {
        switch command {
        case .playPause: _ = try send(make("spfy", "PlPs"))
        case .play: _ = try send(make("spfy", "Play"))
        case .pause: _ = try send(make("spfy", "Paus"))
        case .next: _ = try send(make("spfy", "Next"))
        case .previous: _ = try send(make("spfy", "Prev"))
        case .jump(let position):
            let event = make("core", "setd")
            event.setParam(Self.property("pPos", of: .null()), forKeyword: Self.code("----"))
            event.setParam(NSAppleEventDescriptor(double: max(0, position)), forKeyword: Self.code("data"))
            _ = try send(event)
        }
    }

    // MARK: Building messages

    static func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }

    static func property(_ name: String, of parent: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code("prop")), forKeyword: code("want"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code("prop")), forKeyword: code("form"))
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(name)), forKeyword: code("seld"))
        record.setDescriptor(parent, forKeyword: code("from"))
        return record.coerce(toDescriptorType: code("obj ")) ?? record
    }

    private func make(_ group: String, _ name: String) -> NSAppleEventDescriptor {
        NSAppleEventDescriptor(eventClass: Self.code(group), eventID: Self.code(name), targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    }

    private func send(_ event: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        do {
            let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 2)
            if let error = reply.paramDescriptor(forKeyword: Self.code("errn"))?.int32Value, error != 0 { throw Self.failure(Int(error)) }
            return reply
        } catch let error as Failure { throw error } catch { throw Self.failure((error as NSError).code) }
    }

    static func failure(_ code: Int) -> Failure {
        switch code {
        case -1743, -1744: .refused
        case -600, -609: .gone                 // not running, or it quit mid-message
        case -1728, -1700, -10000: .nothingLoaded
        default: .other(code)
        }
    }
}
