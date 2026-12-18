import Foundation
import CoreMIDI
import AVFoundation

func expect(_ predicate: @autoclosure ()->Bool, _ label:String, line: Int = #line) throws {
    guard predicate() else { throw KeyfallError("FAIL at \(line): \(label)") }
}
private func chunk(_ data:[UInt8]) -> [UInt8] {
    [0x4d,0x54,0x72,0x6b,0,0,UInt8(data.count/256),UInt8(data.count%256)] + data
}
private func midi(_ tracks:[[UInt8]],division:UInt16=96) -> Data {
    Data([0x4d,0x54,0x68,0x64,0,0,0,6,0,tracks.count == 1 ? 0 : 1,0,UInt8(tracks.count),UInt8(division>>8),UInt8(division&255)] + tracks.flatMap(chunk))
}

final class Recorder: NoteSink {
    var changes:[String]=[]
    var states=[Int:ChannelState]()
    var active=Set<Int>()
    func begin(_ key:Int,velocity:Int,route:Int) {
        changes.append("+\(key)"); active.insert(key+route*128)
    }
    func end(_ key:Int,route:Int) {
        changes.append("-\(key)"); active.remove(key+route*128)
    }
    func apply(_ state:ChannelState,route:Int){ states[route]=state }
    func silence(){ active=[]; changes=[] }
}

@main
struct Check {
    static func main() throws {
        let tempo: [UInt8] = [0,255,81,3,7,161,32,0,255,88,4,3,2,24,8,
                              96,255,81,3,15,66,64,96,255,47,0]
        let treble: [UInt8] = [0,0xc0,0,0,0xb0,7,255,0,11,100,0,64,127,
                               0,0x90,60,90,48,60,0,48,60,98,48,60,0,48,0xb0,64,0,
                               0,0xc0,73,0,0x90,72,100,96,0x80,72,0,0,255,47,0]
        let kit: [UInt8] = [0,0x99,36,99,20,36,0,0,255,47,0]
        let sfx: [UInt8] = [0,0xc3,125,0,0x93,46,99,80,46,0,0,255,47,0]
        let data = midi([tempo,treble,kit,sfx])
        let score = try Score(data:data,title:"MidiChecks")
        try expect(score.parts.map(\.program)==[0,128,73],"program changes, drums and effects")
        try expect(score.notes.count == 4,"correct note count")
        try expect(score.notes[0].end == 0.25 && score.notes[0].release == 1.5,"pedal and note-off")
        try expect(score.notes[2].start == 0.5 && score.notes[2].end == 1,"tempo map")
        try expect(score.notes[3].end == 2.5,"tempo time")
        try expect(score.grid[3].downbeat && score.grid[3].time == 2.5,"meter")
        try expect(score.controls[0].value == 127,"legacy volume")
        let smpte = try Score(data:midi([kit], division:0xe728),title:"SMPTE")
        try expect(abs(smpte.notes[0].end-0.02)<0.00001,"SMPTE time")
        let rmid = Data("RIFF".utf8)+Data([UInt8(data.count+12),0,0,0])+Data("RMIDdata".utf8)+Data([UInt8(data.count),0,0,0])+data
        let wrapper = try Score(data:rmid,title:"RMID")
        try expect(wrapper.notes.count == 4,"RIFF RMID")
        for bad in [Data(),Data("not really midi".utf8),data.dropLast(10),midi([sfx]),midi([kit],division:0),midi([[0,144,65,150]])] {
            do {
                _ = try Score(data:bad,title:"invalid")
                throw KeyfallError("FAIL accepted invalid track")
            } catch let error as KeyfallError {
                if error.message.hasPrefix("FAIL") { throw error }
            }
        }
        let mix=Mix(count:score.parts.count)
        let plan=Timeline(score,voices:score.parts.map { Voice.gm($0.program) })
        let recorder=Recorder()
        let p=Performance(plan,sink:recorder,mix:mix)
        p.jump(to:0,soundHeld:true)
        p.advance(to:0)
        try expect(recorder.changes==["+60","+36"],"first chord")
        p.advance(to:0.51)
        try expect(recorder.changes==["+60","+36","-36","-60","+60"],"retrigger")
        p.advance(to:1.55)
        try expect(recorder.active == [328],"new timbre is audible at same tick")
        p.advance(to:score.duration)
        try expect(recorder.active.isEmpty,"no stuck notes after end")
        p.jump(to:0.3,soundHeld:true)
        try expect(recorder.active == [60],"seek restores pedal without retriggering drums")
        try expect(abs((recorder.states[0]?.expression ?? 0) - 100/127) < 0.00001,"expression is restored")
        p.audition(pitch:60,velocity:85,part:0)
        p.audition(pitch:60,velocity:0,part:0)
        try expect(recorder.changes == ["+60","-60","+60"],"manual retrigger replaces the sounding voice")
        p.advance(to:score.duration)
        try expect(recorder.active.isEmpty,"no stuck notes after a manual retrigger")
        p.jump(to:0,soundHeld:false)
        p.audition(pitch:60,velocity:85,part:0)
        p.advance(to:0)
        try expect(recorder.changes == ["+60","-60","+60","+36"],"score retrigger replaces a manually held note")
        p.advance(to:score.duration)
        try expect(recorder.active == [60],"manual hold outlasts score note-off")
        p.audition(pitch:60,velocity:0,part:0)
        try expect(recorder.active.isEmpty,"manual release silences the last owner")
        var changed=mix
        changed.parts[1].solo=true
        p.setMix(changed)
        p.jump(to:0,soundHeld:true);p.advance(to:0)
        try expect(recorder.changes==["+36"],"solo")
        try expect(PracticeGroup.make(score:score,mix:changed).isEmpty,"practice skips drums")
        changed=mix
        changed.playHigh=false
        p.setMix(changed);p.jump(to:0,soundHeld:true);p.advance(to:0)
        try expect(recorder.changes==["+36"],"C4 boundary")
        try expect(Voice.general.count==113,"embedded library instrument count")
        try expect(!Voice.general.contains { (96...103).contains($0.gmProgram ?? -1) || (120...127).contains($0.gmProgram ?? -1) },"no FX")
        for mode in 0...2 {
            for keys in [21...108,0...127,1...3,60...60,126...127,36...82] {
                let g=PianoGeometry(size:CGSize(width:1178,height:580),pitches:keys,mode:mode)
                try expect(g.range.contains(keys.lowerBound) && g.range.contains(keys.upperBound),"range")
                for pitch in g.range {
                    let r=g.rect(pitch)
                    let down=CGPoint(x:r.midX,y:r.maxY-4)
                    try expect(g.hit(down)==pitch,"key center \(pitch)")
                }
            }
        }

        // Exercise the same parser, routing and state restoration on arbitrary local files.
        for path in CommandLine.arguments.dropFirst() {
            let file=URL(fileURLWithPath:path)
            let s=try Score(url:file)
            let perf=Performance(Timeline(s,voices:s.parts.map { Voice.gm($0.program) }),sink:recorder,mix:Mix(count:s.parts.count))
            try expect(s.notes.allSatisfy{ $0.end > $0.start && $0.release >= $0.end && $0.release < s.duration },"valid durations")
            for fraction in [0.0,0.3,0.77] {
                let t=s.duration*fraction
                perf.jump(to:t,soundHeld:true)
                perf.advance(to:s.duration)
                try expect(recorder.active.isEmpty,"\(file.lastPathComponent) end silence")
            }
        }
        print("PASS parser, timing, controllers, sustain, repeated notes, routing, practice, geometry and \(CommandLine.arguments.count-1) file(s)")
    }
}
