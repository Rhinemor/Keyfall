import Foundation
import AVFoundation

@main
struct ResourceTests {
    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let bank = root.appendingPathComponent("Banks")
        let m = FileManager.default
        let missing = root.appendingPathComponent("NotInstalled.bundle")
        let demo = root.appendingPathComponent("Nocturne.mid")
        let fallback = LogicLibrary(root:missing,bankFolder:bank)
        let standalone = try PreparedSong.prepare(url:demo,reuse:nil,override:nil,library:fallback,source:.automatic,ticket:LoadTicket())
        guard standalone.voices.allSatisfy({ $0.gmProgram != nil }), standalone.voices.count == 5 else {
            throw KeyfallError("Standalone bank failed")
        }
        print("PASS 5-part song loaded in automatic mode without an installed Logic library")
        if CommandLine.arguments.contains("--logic") {
            let folder = m.temporaryDirectory.appendingPathComponent("KeyfallTest-"+UUID().uuidString)
            let samplers = folder.appendingPathComponent("Plug-In Settings/Sampler")
            try m.createDirectory(at:samplers,withIntermediateDirectories:true)
            defer { try? m.removeItem(at:folder) }
            let real = LogicLibrary(bankFolder:bank)
            guard let guitar = real.files["Classical Acoustic Guitar"] else { throw KeyfallError("Need Logic instruments for this check") }
            // One valid symlink and one deliberately incomplete dummy patch.
            // No samples or original instrument files are copied.
            try m.createSymbolicLink(at:samplers.appendingPathComponent("Classical Acoustic Guitar.exs"),withDestinationURL:guitar)
            try m.createSymbolicLink(at:folder.appendingPathComponent("Samples"),withDestinationURL:real.root.appendingPathComponent("Samples"))
            try Data().write(to:samplers.appendingPathComponent("Flute iOS KB.exs"))
            let partial = LogicLibrary(root:folder,bankFolder:bank)
            let hybrid = try PreparedSong.prepare(url:demo,reuse:nil,override:nil,library:partial,source:.automatic,ticket:LoadTicket())
            guard hybrid.fallback != nil, hybrid.voices.contains(where:{ $0.gmProgram == 73 }),
                  hybrid.voices.contains(where:{ $0.name == "Classical Acoustic Guitar" }) else { throw KeyfallError("Selective fallback failed") }
            print("PASS incomplete EXS falls back to GM flute, working Logic guitar retained")
            if CommandLine.arguments.count > 3 {
                let paths = CommandLine.arguments.dropFirst(3).map { URL(fileURLWithPath:$0) }
                var large = [URL]()
                for url in paths {
                    guard let score = try? Score(url:url) else { continue }
                    if score.parts.count >= 20 || score.notes.count > 25000 { large.append(url) }
                }
                for url in large {
                    try autoreleasepool {
                        let song = try PreparedSong.prepare(url:url,reuse:nil,override:nil,library:real,source:.automatic,ticket:LoadTicket())
                        let score = song.timeline.score
                        let t = Transport()
                        t.setVolume(0)
                        t.install(song.timeline,rack:song.rack,mix:Mix(count:score.parts.count),at:score.duration*0.49,autoplay:true,loop:nil,wait:false)
                        Thread.sleep(forTimeInterval:0.36)
                        let s = t.read()
                        guard s.playing, s.position > score.duration*0.49+0.22 else { throw KeyfallError("Transport stalled") }
                        t.shutdown()
                        print("PASS local score, \(score.notes.count) notes, \(score.parts.count) parts, \(song.rack.nodes.count) sampler routes")
                    }
                }
            }
        }
    }
}
