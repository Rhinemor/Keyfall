import Foundation

final class LoadTicket {
    private let lock = NSLock()
    private var stopped = false
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
}

struct PreparedSong {
    let url: URL
    let timeline: Timeline
    let voices: [Voice]
    let rack: SamplerRack
    let fallback: String?

    static func prepare(url: URL, reuse: Score?, override:[Voice]?, library:LogicLibrary,
                        source:SoundSource, ticket:LoadTicket) throws -> PreparedSong {
        let score = try reuse ?? Score(url:url)
        var voices = override ?? score.parts.map { library.selection(program:$0.program,source:source) }
        guard !ticket.cancelled else { throw CancellationError() }
        func make(_ voices:[Voice], reason:String?) throws -> PreparedSong {
            let plan = Timeline(score,voices:voices)
            let rack = try SamplerRack(routes:plan.routing.routes,library:library,cancelled:{ ticket.cancelled })
            return PreparedSong(url:url,timeline:plan,voices:voices,rack:rack,fallback:reason)
        }
        var reason:String?
        while !ticket.cancelled {
            do { return try make(voices,reason:reason) }
            catch let failure as VoiceLoadError {
                guard source == .automatic, override == nil, failure.voice.gmProgram == nil,
                      voices.contains(failure.voice) else { throw failure }
                reason = failure.localizedDescription
                // Only replace the failed sampler. Other original instruments
                // stay on Logic even when one pack is missing from the bundle.
                for i in voices.indices where voices[i] == failure.voice {
                    voices[i] = Voice.gm(score.parts[i].program)
                }
                if !FileManager.default.fileExists(atPath:library.root.path) {
                    voices = score.parts.map { Voice.gm($0.program) }
                }
            }
        }
        throw CancellationError()
    }
}
