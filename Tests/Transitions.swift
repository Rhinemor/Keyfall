import Foundation
import AVFoundation

// Exercise the real render thread. A stopped clock alone cannot detect an AU
// reset racing voices that wind down while the next instrument is being built.
@main
struct TransitionChecks {
    static func main() throws {
        let args = CommandLine.arguments
        let resources = URL(fileURLWithPath:args[1], isDirectory:true)
        let library = LogicLibrary(bankFolder:resources.appendingPathComponent("Banks"))
        let count = max(1, Int(ProcessInfo.processInfo.environment["KEYFALL_TRANSITIONS"] ?? "") ?? 20)
        let files = args.count > 2 ? args.dropFirst(2).map { URL(fileURLWithPath:$0) } :
            ["Glimmer.mid", "Nocturne.mid"].map { resources.appendingPathComponent($0) }
        let transport = Transport()
        transport.setVolume(0)
        defer { transport.shutdown() }
        var rounds = 0, installs = 0
        let sources: [SoundSource] = library.voices.isEmpty ? [.portable, .automatic] : [.automatic, .portable, .logic]
        for file in files {
            let score = try Score(url:file)
            var setups: [(SoundSource, [Voice]?)] = sources.map { ($0, nil) }
            if let keyboard = score.parts.firstIndex(where:{ $0.keyboard }),
               let yamaha = library.voices.first(where:{ $0.name == "Yamaha Grand Piano" }) {
                var manual = score.parts.map { library.selection(program:$0.program,source:.automatic) }
                manual[keyboard] = yamaha
                setups.insert((.automatic,manual),at:1)
            }
            for (source,manual) in setups {
                try autoreleasepool {
                    // Same order as a UI instrument switch. Keep all output muted.
                    let state = transport.read()
                    transport.pause()
                    let song = try PreparedSong.prepare(url:file, reuse:score, override:manual,
                        library:library, source:source, ticket:LoadTicket())
                    if let manual, song.voices != manual { throw KeyfallError("Manual instrument was lost") }
                    var mix = Mix(count:score.parts.count)
                    transport.install(song.timeline, rack:song.rack, mix:mix, at:state.position,
                                      autoplay:state.playing, loop:nil, wait:false)
                    guard song.rack.engine.mainMixerNode.outputVolume == 0,
                          transport.read().playing == state.playing else {
                        throw KeyfallError("Failed to restore playback after switching instruments")
                    }
                    installs += 1
                    for i in 0..<count {
                        // Vary the phase of pause relative to both the MIDI attacks
                        // and the audio callback, including long sustained chords.
                        let time = score.duration * Double((i * 643 + 23) % 797) / 800
                        transport.seek(time)
                        transport.play()
                        let part = i % score.parts.count
                        if i % 3 == 1 {
                            for key in 48..<60 { transport.key(key,velocity:85,part:part) }
                        } else if i % 3 == 2 {
                            mix.parts[part].muted.toggle()
                            transport.setMix(mix)
                        }
                        usleep(22000 + UInt32(i * 307 % 19000))
                        guard song.rack.engine.isRunning else { throw KeyfallError("Audio engine stopped") }
                        transport.pause()
                        let paused = transport.read()
                        guard paused.pressed.isEmpty, !paused.playing else {
                            throw KeyfallError("Notes still held after pause")
                        }
                        usleep(28000)
                        rounds += 1
                    }
                    transport.seek(0)
                    transport.play()
                    transport.key(60,velocity:92,part:0)
                    usleep(60000)
                    guard transport.read().playing else { throw KeyfallError("Failed to restart before swap") }
                    let label = manual == nil ? source.title : "Yamaha Grand Piano on one track"
                    print("  Checked \(score.notes.count) notes, \(score.parts.count) parts, \(label)")
                    fflush(stdout)
                }
            }
        }
        print("PASS \(rounds) realtime seek/play/pause cycles and \(installs) instrument loads with muted output")
    }
}
