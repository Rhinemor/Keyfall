import Foundation
import CoreMIDI

@main
struct TestInput {
    static func main() throws {
        var client:MIDIClientRef = 0, source:MIDIEndpointRef = 0
        guard MIDIClientCreateWithBlock("Keyfall QA" as CFString,&client,nil)==noErr else { throw KeyfallError("No client") }
        defer { MIDIClientDispose(client) }
        guard MIDISourceCreateWithProtocol(client,"Keyfall Test Keyboard" as CFString,._1_0,&source) == noErr else { throw KeyfallError("No port") }
        defer { MIDIEndpointDispose(source) }
        let input=MIDIInput()
        let options=input.choices
        guard options.contains(where:{ $0.0==source }) else { throw KeyfallError("Keyboard not discovered") }
        var values=[Int]()
        input.onNote = { key,value in values.append(key); values.append(value) }
        try input.connect(source)
        let packet = [MIDI1UPNoteOn(0,0,60,99),MIDI1UPNoteOn(0,0,64,86),MIDI1UPNoteOff(0,0,60,50),MIDI1UPNoteOn(0,0,64,0)]
        var messages=MIDIEventList()
        let ok=withUnsafeMutablePointer(to:&messages) { list -> OSStatus in
            let first = MIDIEventListInit(list,._1_0)
            let _ = MIDIEventListAdd(list,MemoryLayout<MIDIEventList>.size,first,0,packet.count,packet)
            return MIDIReceivedEventList(source,list)
        }
        let deadline=Date().addingTimeInterval(2)
        while values.count < 8 && deadline > Date() { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        input.stop()
        guard ok==noErr,values == [60,99,64,86,60,0,64,0],input.source==0 else { throw KeyfallError("MIDI callback failed: \(ok) \(values)") }
        print("PASS CoreMIDI input, note-on, note-off, note-on with zero velocity and disconnect")
    }
}
