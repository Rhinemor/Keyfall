import Foundation
import AVFoundation

private final class Level {
    private let lock = NSLock()
    private var peaks = [Float]()
    func add(_ pcm: AVAudioPCMBuffer) {
        guard let data=pcm.floatChannelData, pcm.frameLength>0 else { return }
        var highest:Float = 0
        for n in 0..<Int(pcm.frameLength) { highest=max(highest,abs(data[0][n])) }
        lock.lock()
        peaks.append(highest)
        lock.unlock()
    }
    var data:[Float] { lock.lock(); defer { lock.unlock() }; return peaks }
}

@main
struct PlaybackTest {
    static func main() throws {
        let res = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let portable = !CommandLine.arguments.contains("--logic")
        let folder=res.appendingPathComponent("Banks")
        let library=LogicLibrary(root:portable ? res.appendingPathComponent("Missing.bundle") : LogicLibrary.standardURL,bankFolder:folder)
        if portable { try check(library.voices.isEmpty,"No Logic library available") }
        for file in ["Glimmer","Nocturne"] {
            let score=try Score(url:res.appendingPathComponent(file+".mid"))
            let voices=score.parts.map { library.selection(program:$0.program,source:.automatic) }
            try check(voices.allSatisfy{ ($0.gmProgram != nil)==portable },"Incorrect routing")
            let timeline=Timeline(score,voices:voices)
            let mix=Mix(count:score.parts.count)
            let rack=try SamplerRack(routes:timeline.routing.routes,library:library)
            let transport=Transport()
            let levels=rack.nodes.map { node -> Level in
                let level=Level()
                node.installTap(onBus:0,bufferSize:512,format:nil){ buffer,_ in level.add(buffer) }
                return level
            }
            transport.setVolume(0) // Observe only the sampler buses. The hardware mixer stays silent.
            transport.install(timeline,rack:rack,mix:mix,at:0,autoplay:false,loop:nil,wait:false)
            try check(rack.engine.mainMixerNode.outputVolume == 0,"Test output must be muted")
            transport.play()
            Thread.sleep(forTimeInterval:1.55)
            let t=transport.read().position
            try check(t>1.3 && t<1.88,"Real time scheduling \(t)")
            let peaks=levels.map { $0.data.max() ?? 0 }
            print("  \(file): \(voices.map(\.name)) l/r tap peaks \(peaks)")
            try check(peaks.allSatisfy{$0>0.00001},"A silent part in \(file)")
            transport.pause()
            let a=transport.read().position
            let before = levels.map { $0.data.count }
            Thread.sleep(forTimeInterval:0.45)
            try check(transport.read().position==a,"Pause")
            for (i,level) in levels.enumerated() {
                let buffers = level.data.dropFirst(before[i])
                try check(buffers.count >= 2 && buffers.suffix(2).allSatisfy { $0 < 0.000001 },
                          "A sampler still sounds after pause in \(file), route \(i)")
            }
            let paused = levels.map { $0.data.count }
            transport.seek(2.2);transport.setSpeed(0.5);transport.play()
            Thread.sleep(forTimeInterval:0.4)
            try check(abs(transport.read().position-2.4)<0.05,"Seek and rate")
            try check(levels.enumerated().contains { i, level in
                level.data.dropFirst(paused[i]).contains { $0 > 0.00001 }
            }, "Playback remained silent after seek and resume")
            transport.setLoop(0.0...0.32); transport.seek(0.25);transport.setSpeed(1)
            Thread.sleep(forTimeInterval:0.2)
            try check(transport.read().playing && abs(transport.read().position-0.13)<0.07,"Loop")
            transport.pause();transport.setLoop(nil)
            transport.setPractice(true);transport.seek(0);transport.play()
            Thread.sleep(forTimeInterval:0.12)
            let keys=transport.read().waiting
            try check(!keys.isEmpty && transport.read().position==0,"First practice chord")
            for key in keys {
                transport.key(key,velocity:89,part:0)
                transport.key(key,velocity:0,part:0)
            }
            Thread.sleep(forTimeInterval:0.09)
            try check(transport.read().position>0.06,"Practice resume")
            transport.setLoop(0...0.18)
            transport.seek(0.13)
            Thread.sleep(forTimeInterval:0.11)
            try check(transport.read().waiting == keys && transport.read().position == 0,"Loop must wait for its first chord")
            transport.setLoop(nil)
            transport.setPractice(false)
            Thread.sleep(forTimeInterval:0.09)
            try check(transport.read().position > 0.06,"Leaving practice resumes the clock")
            transport.key(60,velocity:84,part:0)
            transport.recoverOutput(AVAudioEngine())
            transport.recoverOutput(rack.engine)
            try check(transport.read().pressed.contains(60),"Stale or duplicate engine notification disturbed live notes")
            transport.key(60,velocity:0,part:0)
            rack.engine.pause()
            transport.recoverOutput(rack.engine)
            try check(rack.engine.isRunning && transport.read().playing,"Audio output recovery")
            transport.seek(score.duration - 0.06)
            Thread.sleep(forTimeInterval:0.14)
            try check(!transport.read().playing && transport.read().position==score.duration,"End of song")
            for node in rack.nodes { node.removeTap(onBus:0) }
            transport.shutdown()
            print("PASS \(file) \(portable ? "portable" : "Logic") realtime transport, silent mixer, nonzero sampler taps")
        }
    }

    private static func check(_ cond:Bool,_ label:String)throws {
        if !cond { throw KeyfallError(label) }
    }
}
