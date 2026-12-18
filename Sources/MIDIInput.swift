import Foundation
import CoreMIDI

/// Optional, input only. Never creates a virtual source or sends to another app.
final class MIDIInput {
    private var client: MIDIClientRef = 0
    private var port: MIDIPortRef = 0
    private(set) var source: MIDIEndpointRef = 0
    var onNote: ((Int,Int) -> Void)?
    var disconnected: (() -> Void)?

    var choices: [(MIDIEndpointRef,String)] {
        ensureClient()
        return (0..<MIDIGetNumberOfSources()).compactMap { i in
            let endpoint = MIDIGetSource(i)
            guard endpoint != 0 else { return nil }
            var value: Unmanaged<CFString>?
            MIDIObjectGetStringProperty(endpoint,kMIDIPropertyDisplayName,&value)
            return (endpoint, (value?.takeRetainedValue() as String?) ?? "MIDI \(i+1)")
        }
    }

    private func ensureClient() {
        guard client == 0 else { return }
        MIDIClientCreateWithBlock("Keyfall" as CFString, &client) { [weak self] notification in
            guard notification.pointee.messageID == .msgObjectRemoved else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, source != 0, !choices.contains(where: { $0.0 == self.source }) else { return }
                stop()
                disconnected?()
            }
        }
    }

    func connect(_ id: MIDIEndpointRef) throws {
        stop()
        guard id != 0 else { return }
        ensureClient()
        let status = MIDIInputPortCreateWithProtocol(client,"Keyfall 键盘" as CFString,._1_0,&port) { [weak self] list,_ in
            guard let self else { return }
            MIDIEventListForEachEvent(list, { opaque,_,msg in
                guard let opaque, msg.type == .channelVoice1 else { return }
                let voice = msg.channelVoice1
                guard voice.status == .noteOn || voice.status == .noteOff else { return }
                let object = Unmanaged<MIDIInput>.fromOpaque(opaque).takeUnretainedValue()
                let pitch = Int(voice.note.number)
                let velocity = voice.status == .noteOn ? Int(voice.note.velocity) : 0
                DispatchQueue.main.async { [weak object] in
                    guard let object, object.source != 0 else { return }
                    object.onNote?(pitch,velocity)
                }
            },Unmanaged.passUnretained(self).toOpaque())
        }
        guard status == noErr, MIDIPortConnectSource(port,id,nil) == noErr else {
            stop()
            throw KeyfallError("无法连接 MIDI 键盘。请确认设备已接入。")
        }
        source = id
    }

    func stop() {
        if source != 0 && port != 0 { MIDIPortDisconnectSource(port,source) }
        if port != 0 { MIDIPortDispose(port) }
        source = 0
        port = 0
    }
    deinit { stop(); if client != 0 { MIDIClientDispose(client) } }
}
