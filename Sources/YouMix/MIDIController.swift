import Foundation
import CoreMIDI

/// Connects to any MIDI source/destination whose name contains "DJC" (the Stanton DJC.4).
final class MIDIController {
    private var client = MIDIClientRef()
    private var inPort = MIDIPortRef()
    private var outPort = MIDIPortRef()
    private var connected: Set<MIDIEndpointRef> = []
    private var destination: MIDIEndpointRef = 0
    private(set) var deviceName: String?

    /// status, data1, data2 — delivered on the main thread.
    var onMessage: ((UInt8, UInt8, UInt8) -> Void)?
    var onConnectionChange: ((String?) -> Void)?

    func start() {
        MIDIClientCreateWithBlock("YouMix" as CFString, &client) { [weak self] note in
            if note.pointee.messageID == .msgSetupChanged {
                DispatchQueue.main.async { self?.connect() }
            }
        }
        MIDIInputPortCreateWithProtocol(client, "in" as CFString, ._1_0, &inPort) { [weak self] list, _ in
            var messages: [(UInt8, UInt8, UInt8)] = []
            for packet in list.unsafeSequence() {
                let count = Int(packet.pointee.wordCount)
                withUnsafeBytes(of: packet.pointee.words) { raw in
                    let words = raw.bindMemory(to: UInt32.self)
                    var i = 0
                    while i < min(count, words.count) {
                        let w = words[i]
                        let mt = w >> 28
                        if mt == 0x2 {
                            messages.append((UInt8((w >> 16) & 0xFF), UInt8((w >> 8) & 0x7F), UInt8(w & 0x7F)))
                        }
                        switch mt { case 0x3, 0x4: i += 2; case 0x5: i += 4; default: i += 1 }
                    }
                }
            }
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async { messages.forEach { self?.onMessage?($0.0, $0.1, $0.2) } }
        }
        MIDIOutputPortCreate(client, "out" as CFString, &outPort)
        connect()
    }

    private func name(_ e: MIDIEndpointRef) -> String {
        var s: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(e, kMIDIPropertyDisplayName, &s)
        return (s?.takeRetainedValue() as String?) ?? ""
    }

    private func connect() {
        connected.forEach { MIDIPortDisconnectSource(inPort, $0) }
        connected.removeAll()
        deviceName = nil
        for i in 0..<MIDIGetNumberOfSources() {
            let src = MIDIGetSource(i)
            let n = name(src)
            if n.range(of: "DJC", options: .caseInsensitive) != nil {
                MIDIPortConnectSource(inPort, src, nil)
                connected.insert(src)
                deviceName = n
            }
        }
        destination = 0
        for i in 0..<MIDIGetNumberOfDestinations() {
            let d = MIDIGetDestination(i)
            if name(d).range(of: "DJC", options: .caseInsensitive) != nil { destination = d; break }
        }
        onConnectionChange?(deviceName)
    }

    func send(_ status: UInt8, _ d1: UInt8, _ d2: UInt8) {
        guard destination != 0 else { return }
        var list = MIDIEventList()
        let packet = MIDIEventListInit(&list, ._1_0)
        var word = UInt32(0x2000_0000) | UInt32(status) << 16 | UInt32(d1 & 0x7F) << 8 | UInt32(d2 & 0x7F)
        _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, packet, 0, 1, &word)
        MIDISendEventList(outPort, destination, &list)
    }
}
