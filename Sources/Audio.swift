import Foundation
import AVFoundation
import Darwin

struct PartMix: Equatable {
    var muted = false
    var solo = false
    var volume: Float = 1
}

struct Mix: Equatable {
    var parts: [PartMix]
    var playLow = true
    var playHigh = true
    var solos: Bool { parts.contains { $0.solo } }
    init(count: Int) { parts = Array(repeating: PartMix(), count: count) }

    func audible(_ part: Int, soloActive: Bool) -> Bool {
        let p = parts[part]
        return !p.muted && (!soloActive || p.solo) && p.volume > 0
    }

    func includes(_ note: Tone, in score: Score, soloActive: Bool) -> Bool {
        guard audible(note.part, soloActive: soloActive) else { return false }
        if score.splitByPitch && score.parts[note.part].keyboard {
            return note.pitch < 60 ? playLow : playHigh
        }
        return true
    }
}

struct Routing {
    struct Route: Hashable {
        let voice: Voice
        let channel: Int
    }
    let routes: [Route]
    let partRoutes: [Int]
    let channelRoutes: [[Int]]

    init(score: Score, voices: [Voice]) {
        // Identical instruments without independent channel automation can
        // share one sampler, even for scores split into many piano tracks.
        let automated = Set(score.controls.compactMap { e -> Int? in
            if (e.kind == 128 && e.value == 8192) || (e.kind == 10 && e.value == 64) ||
                ((e.kind == 7 || e.kind == 11) && e.value == 127) || e.kind == 121 { return nil }
            return e.channel
        })
        var routes = [Route](), map = [Int]()
        var channels = Array(repeating: [Int](), count: 16)
        for (i, voice) in voices.enumerated() {
            let channel = score.parts[i].channel
            let route = Route(voice: voice, channel: automated.contains(channel) ? channel : -1)
            let id = routes.firstIndex(of: route) ?? routes.count
            if id == routes.count {
                routes.append(route)
                if route.channel >= 0 { channels[channel].append(id) }
            }
            map.append(id)
        }
        self.routes = routes
        partRoutes = map
        channelRoutes = channels
    }
}

struct Timeline {
    struct Edge {
        let time: Double
        let index: Int
        let kind: Int  // key up, channel change, key down
    }
    let score: Score
    let edges: [Edge]
    let routing: Routing
    init(_ score: Score, voices: [Voice]) {
        self.score = score
        self.routing = Routing(score: score, voices: voices)
        var values = [Edge]()
        values.reserveCapacity(score.notes.count * 2 + score.controls.count)
        for (i,n) in score.notes.enumerated() {
            values.append(Edge(time: n.start, index: i, kind: 2))
            values.append(Edge(time: n.release, index: i, kind: 0))
        }
        for (i,e) in score.controls.enumerated() {
            values.append(Edge(time: e.time, index: i, kind: 1))
        }
        values.sort { ($0.time, $0.kind, $0.index) < ($1.time, $1.kind, $1.index) }
        self.edges = values
    }
}

struct ChannelState {
    var volume: Float = 1
    var expression: Float = 1
    var pan: Float = 0
    var bend: UInt16 = 8192
    mutating func change(_ event: Expression) {
        switch event.kind {
        case 7: volume = Float(event.value) / 127
        case 10: pan = Float(event.value - 64) / (event.value >= 64 ? 63 : 64)
        case 11: expression = Float(event.value) / 127
        case 121: expression = 1; bend = 8192
        case 128: bend = UInt16(event.value)
        default: break
        }
    }
}

struct VoiceLoadError: LocalizedError {
    let voice:Voice
    let reason:Error
    var errorDescription:String? { reason.localizedDescription }
}

protocol NoteSink: AnyObject {
    func begin(_ key: Int, velocity: Int, route: Int)
    func end(_ key: Int, route: Int)
    func apply(_ state: ChannelState, route: Int)
    func silence()
}

// All note events and transport mutations after preparation use a single
// serial playback queue. No parsing or file access on the audio callback.
final class SamplerRack: NoteSink {
    // Finder launches can inherit a 256-file soft limit. One factory piano
    // streams 477 files, and a switch briefly keeps both racks alive. Change
    // only this process's soft limit, never the hard limit or system defaults.
    private static let allowStreamingFiles: Void = {
        var limits = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &limits) == 0 else { return }
        var requested = min(limits.rlim_max, rlim_t(8192))
        while requested > limits.rlim_cur {
            var candidate = rlimit(rlim_cur:requested, rlim_max:limits.rlim_max)
            if setrlimit(RLIMIT_NOFILE, &candidate) == 0 { return }
            requested /= 2
        }
    }()

    let engine = AVAudioEngine()
    private(set) var nodes = [AVAudioUnitSampler]()
    let routes: [Routing.Route]
    // Keep a route marked after note-off, since it can still have a release tail.
    private var needsSilence: [Bool]
    private var master: Float = 0.8
    private let headroom: Float

    init(routes: [Routing.Route], library: LogicLibrary, offline: Bool = false,
         cancelled: () -> Bool = { false }) throws {
        if routes.contains(where: { $0.voice.gmProgram == nil }) { _ = Self.allowStreamingFiles }
        self.routes = routes
        needsSilence = Array(repeating: false, count: routes.count)
        headroom = min(0.86, 1.15 / sqrt(Float(max(1, routes.count))))
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let mixer = engine.mainMixerNode
        for _ in routes {
            if cancelled() { throw CancellationError() }
            let node = AVAudioUnitSampler()
            engine.attach(node)
            if #available(macOS 27, *) {
                try engine.connectNode(node, to: mixer, format: format)
            } else {
                engine.connect(node, to: mixer, format: format)
            }
            nodes.append(node)
        }
        if offline {
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
        }
        for (i, route) in routes.enumerated() {
            if cancelled() { throw CancellationError() }
            do { try library.load(route.voice, into: nodes[i]) }
            catch { throw VoiceLoadError(voice:route.voice,reason:error) }
        }
        setVolume(master)
        engine.prepare()
        // The large, consolidated Studio Piano CAFs are streamed by AUSampler.
        // Leave its first read on this background loading queue before playback.
        let warmup = routes.contains { $0.voice.isLarge } ? 0.85 : 0.09
        Thread.sleep(forTimeInterval: warmup)
    }

    func start() throws {
        if !engine.isRunning { try engine.start() }
    }

    func setVolume(_ value: Float) {
        master = value
        engine.mainMixerNode.outputVolume = value * headroom
    }

    func begin(_ key: Int, velocity: Int, route: Int) {
        needsSilence[route] = true
        nodes[route].startNote(UInt8(key), withVelocity: UInt8(clamping: min(127, velocity)), onChannel: 0)
    }
    func end(_ key: Int, route: Int) {
        nodes[route].stopNote(UInt8(key), onChannel: 0)
    }
    func apply(_ state: ChannelState, route: Int) {
        let node = nodes[route]
        node.volume = state.volume * state.expression
        node.pan = state.pan
        node.sendPitchBend(state.bend, onChannel: 0)
    }
    func silence() {
        // Resetting the AU from the transport queue can race the render thread
        // as it releases voices. Send All Sound Off through the same MIDI path
        // as note-on instead. Pedal durations are already resolved in Score.
        for i in nodes.indices where needsSilence[i] {
            nodes[i].sendController(120, withValue: 0, onChannel: 0)
            needsSilence[i] = false
        }
    }
    deinit { engine.stop() }
}

final class Performance {
    let timeline: Timeline
    let sink: NoteSink
    private(set) var mix: Mix
    private var soloActive = false
    private(set) var cursor = 0
    private var active = [Int: Int]()
    private var channels = Array(repeating: ChannelState(), count: 16)
    private var manual = [Int:Int]()
    private var score: Score { timeline.score }
    private var routing: Routing { timeline.routing }

    init(_ timeline: Timeline, sink: NoteSink, mix: Mix) {
        self.timeline = timeline
        self.sink = sink
        self.mix = mix
        soloActive = mix.solos
    }

    func clear() {
        sink.silence()
        active.removeAll(keepingCapacity: true)
        manual.removeAll(keepingCapacity: true)
    }

    func setMix(_ value: Mix) {
        mix = value
        soloActive = value.solos
    }

    func jump(to time: Double, soundHeld: Bool) {
        clear()
        let controls = score.controls
        channels = Array(repeating: ChannelState(), count: 16)
        let before = controls.firstPosition { $0.time >= time }
        for c in controls.prefix(before) { channels[c.channel].change(c) }
        for (route, target) in routing.routes.enumerated() {
            sink.apply(target.channel >= 0 ? channels[target.channel] : ChannelState(), route: route)
        }
        cursor = timeline.edges.firstPosition { $0.time >= time }
        if soundHeld {
            let held = score.notes(in: time...time, sustaining: true)
            for i in held.indices {
                let n = score.notes[i]
                if n.start < time && n.release > time && !score.parts[n.part].drums {
                    playNote(i, chasing: true)
                }
            }
        }
    }

    private func playNote(_ index: Int, chasing: Bool = false) {
        let n = score.notes[index]
        guard mix.includes(n, in: score, soloActive: soloActive) else { return }
        let route = routing.partRoutes[n.part]
        let key = routing.routes[route].voice.soundingKey(n.pitch)
        let id = route * 128 + key
        let level = mix.parts[n.part].volume
        let decay: Float = chasing ? 0.65 : 1
        let v = max(1, min(127, Int((Float(n.velocity) * level * decay).rounded())))
        if active[id] != nil || manual[id] != nil { sink.end(key, route: route) }
        active[id] = index
        sink.begin(key, velocity: v, route: route)
    }

    func advance(to time: Double) {
        while cursor < timeline.edges.count && timeline.edges[cursor].time <= time {
            let e = timeline.edges[cursor]
            cursor += 1
            if e.kind == 2 {
                playNote(e.index)
            } else if e.kind == 0 {
                let n = score.notes[e.index]
                let route = routing.partRoutes[n.part]
                let key = routing.routes[route].voice.soundingKey(n.pitch)
                let id = route * 128 + key
                // A former sustain/same-key note must not stop a retrigger.
                if active[id] == e.index {
                    active[id] = nil
                    if manual[id] == nil { sink.end(key, route: route) }
                }
            } else {
                let c = score.controls[e.index]
                channels[c.channel].change(c)
                for route in routing.channelRoutes[c.channel] { sink.apply(channels[c.channel], route: route) }
            }
        }
    }

    func audition(pitch: Int, velocity: Int, part: Int) {
        guard routing.partRoutes.indices.contains(part) else { return }
        let route = routing.partRoutes[part]
        let key = routing.routes[route].voice.soundingKey(pitch)
        let id = route * 128 + key
        if velocity > 0 {
            if manual[id] != nil || active[id] != nil { sink.end(key, route: route) }
            manual[id] = pitch
            sink.begin(key, velocity: min(127, velocity), route: route)
        } else if manual[id] == pitch {
            manual[id] = nil
            if active[id] == nil { sink.end(key, route: route) }
        }
    }
}
