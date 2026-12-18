import Foundation

struct KeyfallError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension RandomAccessCollection where Index == Int {
    func firstPosition(_ matches: (Element) -> Bool) -> Int {
        var lo = startIndex, hi = endIndex
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if matches(self[mid]) { hi = mid } else { lo = mid + 1 }
        }
        return lo
    }
}

func clockString(_ seconds: Double) -> String {
    let t = Int(max(0, seconds))
    return String(format: "%d:%02d", t / 60, t % 60)
}

func noteName(_ pitch: Int, octave: Bool = true) -> String {
    let base = ["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"][pitch % 12]
    return octave ? "\(base)\(pitch / 12 - 1)" : base
}

struct Part {
    let track: Int
    let channel: Int
    let program: Int
    let title: String
    let count: Int
    let range: ClosedRange<Int>
    let center: Double
    var drums: Bool { program == 128 }
    var keyboard: Bool { (0...7).contains(program) }
}

struct Tone {
    var start: Double
    var end: Double            // Key up, for the keyboard and falling notes.
    var release: Double        // Includes the sustain pedal.
    let pitch: Int
    let velocity: Int
    let part: Int
}

struct Expression {
    let time: Double
    let channel: Int
    let kind: Int             // 128 represents the pitch wheel.
    let value: Int
}

struct TempoMap {
    struct Tempo {
        var tick: Int
        var seconds: Double
        var micros: Int
    }
    struct Meter {
        var tick: Int
        var numerator: Int
        var denominator: Int
    }
    struct Beat {
        let time: Double
        let measure: Int
        let downbeat: Bool
    }

    let division: Int
    let tempos: [Tempo]
    let meters: [Meter]
    let secondsPerTick: Double?

    init(division: Int, tempo: [Int: Int], meter: [Int: Meter]) throws {
        if division & 0x8000 != 0 {
            let fpsCode = 256 - (division >> 8)
            let sub = division & 255
            guard [24,25,29,30].contains(fpsCode), sub > 0 else { throw KeyfallError("SMPTE 帧率无效。") }
            let fps = fpsCode == 29 ? 30000.0 / 1001.0 : Double(fpsCode)
            secondsPerTick = 1.0 / (Double(sub) * fps)
            self.division = 480
        } else {
            guard division > 0 else { throw KeyfallError("MIDI 的时间分辨率无效。") }
            secondsPerTick = nil
            self.division = division
        }
        var entries = [Tempo]()
        var last = Tempo(tick: 0, seconds: 0, micros: tempo[0] ?? 500000)
        entries.append(last)
        for t in tempo.keys.sorted() where t > 0 {
            let delta = Double(t - last.tick) * (secondsPerTick ?? (Double(last.micros) / 1e6 / Double(self.division)))
            last = Tempo(tick: t, seconds: last.seconds + delta, micros: tempo[t]!)
            entries.append(last)
        }
        tempos = entries
        var meters = meter
        if meters[0] == nil { meters[0] = Meter(tick: 0, numerator: 4, denominator: 4) }
        self.meters = meters.values.sorted { $0.tick < $1.tick }
    }

    func seconds(_ tick: Double) -> Double {
        if let secondsPerTick { return tick * secondsPerTick }
        let p = tempos[max(0, tempos.firstPosition { Double($0.tick) > tick } - 1)]
        return p.seconds + (tick - Double(p.tick)) * Double(p.micros) / 1e6 / Double(division)
    }

    func bpm(at time: Double) -> Double {
        60000000 / Double(tempos[max(0, tempos.firstPosition { $0.seconds > time } - 1)].micros)
    }

    func meter(at time: Double) -> Meter {
        meters[max(0, meters.firstPosition { seconds(Double($0.tick)) > time } - 1)]
    }

    func beats(until duration: Double) -> [Beat] {
        var result = [Beat]()
        var measure = 1
        for (i, meter) in meters.enumerated() {
            let nextTick = i + 1 < meters.count ? Double(meters[i + 1].tick) : Double.infinity
            let step = Double(division) * 4 / Double(meter.denominator)
            var tick = Double(meter.tick), number = 0
            while tick < nextTick - 0.00001 {
                let t = seconds(tick)
                guard t <= duration + 0.001, result.count < 250000 else { return result }
                result.append(Beat(time: t, measure: measure, downbeat: number == 0))
                number = (number + 1) % meter.numerator
                if number == 0 { measure += 1 }
                if let secondsPerTick {
                    tick += 60 / bpm(at: t) * 4 / Double(meter.denominator) / secondsPerTick
                } else { tick += step }
            }
            if number != 0 { measure += 1 }
        }
        return result
    }
}

struct Score {
    let title: String
    let parts: [Part]
    let notes: [Tone]
    let controls: [Expression]
    let tempo: TempoMap
    let grid: [TempoMap.Beat]
    let duration: Double
    let keyRange: ClosedRange<Int>
    private let latestEnd: [Double]
    private let latestRelease: [Double]
    let splitByPitch: Bool
    let colors: [Int]

    init(url: URL) throws {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 64 * 1024 * 1024 else { throw KeyfallError("文件超过 64 MB，无法载入。") }
        let name = url.deletingPathExtension().lastPathComponent
        let demo = url.deletingLastPathComponent().standardizedFileURL == Bundle.main.resourceURL?.standardizedFileURL
        let localized = ["Glimmer": "微光练习曲", "Nocturne": "林间小夜曲"]
        try self.init(data: Data(contentsOf: url), title: (demo ? localized[name] : nil) ?? name)
    }

    init(data: Data, title: String) throws {
        var file = try SMF(data)
        let (parts, notes, controls, map, duration) = try file.decode()
        self.title = title
        self.parts = parts
        self.notes = notes
        self.controls = controls
        self.tempo = map
        self.duration = duration
        grid = map.beats(until: duration)
        var ends = [Double](), releases = [Double]()
        var last = 0.0, tail = 0.0
        ends.reserveCapacity(notes.count)
        releases.reserveCapacity(notes.count)
        for n in notes {
            last = max(last, n.end)
            tail = max(tail, n.release)
            ends.append(last)
            releases.append(tail)
        }
        latestEnd = ends
        latestRelease = releases
        keyRange = (parts.map(\.range.lowerBound).min() ?? 21)...(parts.map(\.range.upperBound).max() ?? 108)
        let keyboards = parts.indices.filter { parts[$0].keyboard }
        splitByPitch = keyboards.count == 1
        var hues = parts.indices.map { ($0 + 1) % 8 }
        if keyboards.count == 2 {
            let ids = keyboards.sorted { parts[$0].center < parts[$1].center }
            hues[ids[0]] = 0
            hues[ids[1]] = 1
        }
        if parts.count > 2 {
            let ordered = parts.indices.sorted {
                if parts[$0].keyboard != parts[$1].keyboard { return parts[$0].keyboard }
                return parts[$0].center < parts[$1].center
            }
            var other = splitByPitch ? 2 : 0
            for i in ordered {
                if splitByPitch && parts[i].keyboard { continue }
                hues[i] = other % 8
                other += 1
            }
        }
        colors = hues
    }

    func colorIndex(_ n: Tone) -> Int {
        if splitByPitch && parts[n.part].keyboard { return n.pitch < 60 ? 0 : 1 }
        return colors[n.part]
    }

    func notes(in interval: ClosedRange<Double>, sustaining: Bool = false) -> ArraySlice<Tone> {
        let first = (sustaining ? latestRelease : latestEnd).firstPosition { $0 >= interval.lowerBound }
        let end = notes.firstPosition { $0.start > interval.upperBound }
        return notes[first..<max(first, end)]
    }

    func beats(in interval: ClosedRange<Double>) -> ArraySlice<TempoMap.Beat> {
        let first = grid.firstPosition { $0.time >= interval.lowerBound }
        let end = grid.firstPosition { $0.time > interval.upperBound }
        return grid[first..<end]
    }
}

// Read standard MIDI data directly to keep original tracks, channel setup, meter,
// program changes and the difference between held keys and sustained notes.
private struct SMF {
    private struct Event {
        let tick: Int
        let track: Int
        let order: Int
        let status: Int
        let a: Int
        let b: Int
        var channel: Int { status & 15 }
        var code: Int { status & 0xf0 }
    }
    private struct Lane: Hashable {
        let track: Int
        let channel: Int
        let program: Int
    }
    private struct Reader {
        let bytes: [UInt8]
        var offset: Int
        let limit: Int
        var remaining: Int { limit - offset }
        mutating func byte() throws -> Int {
            guard offset < limit else { throw KeyfallError("MIDI 数据提前结束，文件可能不完整。") }
            defer { offset += 1 }
            return Int(bytes[offset])
        }
        mutating func number(_ count: Int) throws -> Int {
            var n = 0
            for _ in 0..<count { n = try n * 256 + byte() }
            return n
        }
        mutating func variable() throws -> Int {
            var n = 0
            for _ in 0..<4 {
                let b = try byte()
                n = (n << 7) + (b & 127)
                if b < 128 { return n }
            }
            throw KeyfallError("MIDI 中的变长数据格式无效。")
        }
        mutating func skip(_ count: Int) throws {
            guard count >= 0, count <= remaining else { throw KeyfallError("MIDI 区块长度超出文件。") }
            offset += count
        }
    }
    private var input: Reader
    private var events = [Event]()
    private var trackNames = [Int: String]()
    private var tempos = [Int: Int]()
    private var meters = [Int: TempoMap.Meter]()
    private var lastTick = 0

    init(_ data: Data) throws {
        var bytes = [UInt8](data)
        if bytes.starts(with: "RIFF".utf8), bytes.count >= 12, bytes[8..<12].elementsEqual("RMID".utf8) {
            var pos = 12
            while pos + 8 <= bytes.count {
                let n = (0..<4).reduce(0) { $0 | (Int(bytes[pos + 4 + $1]) << ($1 * 8)) }
                guard n <= bytes.count - pos - 8 else { break }
                if bytes[pos..<pos+4].elementsEqual("data".utf8) {
                    bytes = Array(bytes[(pos+8)..<(pos+8+n)])
                    break
                }
                pos += 8 + n + n % 2
            }
        }
        guard bytes.starts(with: "MThd".utf8) else { throw KeyfallError("找不到标准 MIDI 文件头。请选择有效的 .mid、.midi 或 .rmi 文件。") }
        input = Reader(bytes: bytes, offset: 4, limit: bytes.count)
    }

    private mutating func track(_ index: Int, length: Int) throws {
        var r = Reader(bytes: input.bytes, offset: input.offset, limit: input.offset + length)
        try input.skip(length)
        var tick = 0, running = 0
        while r.remaining > 0 {
            tick += try r.variable()
            lastTick = max(tick, lastTick)
            var status = try r.byte()
            if status < 0x80 {
                guard running >= 0x80 else { throw KeyfallError("第 \(index + 1) 轨缺少 MIDI 状态字节。") }
                r.offset -= 1
                status = running
            }
            if status == 0xff {
                let type = try r.byte(), len = try r.variable()
                guard len <= r.remaining else { throw KeyfallError("MIDI 元事件不完整。") }
                if type == 0x2f { break }
                if type == 0x51 && len == 3 {
                    let micros = try r.number(3)
                    if micros > 0 { tempos[tick] = micros }
                } else if type == 0x58 && len >= 2 {
                    let n = try r.byte(), d = try r.byte()
                    if n > 0 && d <= 7 { meters[tick] = .init(tick: tick, numerator: n, denominator: 1 << d) }
                    try r.skip(len - 2)
                } else {
                    if type == 3 && len < 4096 {
                        let data = Data(r.bytes[r.offset..<(r.offset+len)])
                        let name = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS)
                        let clean = name?.components(separatedBy: .controlCharacters).joined(separator: " ").trimmingCharacters(in: .whitespaces)
                        if let clean, !clean.isEmpty { trackNames[index] = String(clean.prefix(80)) }
                    }
                    try r.skip(len)
                }
            } else if status == 0xf0 || status == 0xf7 {
                let len = try r.variable()
                try r.skip(len)
                running = 0
            } else if status < 0xf0 {
                running = status
                let code = status & 0xf0
                let a = try r.byte(), raw = (code == 0xc0 || code == 0xd0) ? 0 : try r.byte()
                // Some legacy exporters encode maximum channel volume as FF.
                let b = code == 0xb0 && a == 7 && raw == 255 ? 127 : raw
                guard a < 128, b < 128 else { throw KeyfallError("第 \(index + 1) 轨包含无效数据。") }
                if [0x80,0x90,0xb0,0xc0,0xe0].contains(code) {
                    guard events.count < 2_000_000 else { throw KeyfallError("MIDI 事件过多，无法载入。") }
                    events.append(Event(tick: tick, track: index, order: events.count, status: status, a: a, b: b))
                }
            } else { throw KeyfallError("MIDI 包含无法解析的系统事件。") }
        }
    }

    mutating func decode() throws -> ([Part], [Tone], [Expression], TempoMap, Double) {
        let headerSize = try input.number(4)
        guard headerSize >= 6 else { throw KeyfallError("MIDI 文件头不完整。") }
        let format = try input.number(2), tracks = try input.number(2), division = try input.number(2)
        guard format == 0 || format == 1 else { throw KeyfallError("请导出为标准 MIDI 格式 0 或 1。") }
        guard tracks > 0 else { throw KeyfallError("文件没有音轨。") }
        try input.skip(headerSize - 6)
        var trackIndex = 0
        while trackIndex < tracks && input.remaining >= 8 {
            let code = try input.number(4), length = try input.number(4)
            if code == 0x4d54726b {
                try track(trackIndex, length: length)
                trackIndex += 1
            } else { try input.skip(length) }
        }
        guard trackIndex == tracks else { throw KeyfallError("部分 MIDI 音轨缺失。") }
        let map = try TempoMap(division: division, tempo: tempos, meter: meters)
        let until = map.seconds(Double(lastTick))
        guard until <= 24 * 3600 else { throw KeyfallError("MIDI 时间超出可播放范围。") }
        events.sort { ($0.tick, $0.order) < ($1.tick, $1.order) }

        var programs = Array(repeating: 0, count: 16)
        var localPrograms = [Int:Int]()
        var pedal = Array(repeating: false, count: 16)
        var pending = Array(repeating: [Int](), count: 16)
        var held = [Int: [Int]]()
        var lanes = [Lane](), ids = [Lane:Int]()
        var tones = [Tone](), controls = [Expression]()
        var ignored = 0

        func releasePedal(_ ch: Int, at t: Double) {
            for id in pending[ch] { tones[id].release = max(t, tones[id].end) }
            pending[ch].removeAll(keepingCapacity: true)
            pedal[ch] = false
        }
        func endNote(_ id: Int, _ ch: Int, at t: Double) {
            guard id >= 0 else { return }
            tones[id].end = max(tones[id].start + 0.012, t)
            tones[id].release = tones[id].end
            if pedal[ch] && ch != 9 { pending[ch].append(id) }
        }
        for e in events {
            let ch = e.channel, source = e.track * 16 + ch, key = source * 128 + e.a
            let time = map.seconds(Double(e.tick))
            switch e.code {
            case 0xc0:
                programs[ch] = e.a
                localPrograms[source] = e.a
            case 0x90 where e.b > 0:
                let program = ch == 9 ? 128 : (localPrograms[source] ?? programs[ch])
                // Bound overlaps even in the two excluded effects families.
                if (held[key]?.count ?? 0) >= 128 { endNote(held[key]!.removeFirst(), ch, at: time) }
                if (96...103).contains(program) || (120...127).contains(program) {
                    ignored += 1
                    held[key, default: []].append(-1)
                    continue
                }
                let lane = Lane(track: e.track, channel: ch, program: program)
                let id = ids[lane] ?? lanes.count
                if id == lanes.count {
                    guard id < 4096 else { throw KeyfallError("文件包含过多独立声部。") }
                    ids[lane] = id
                    lanes.append(lane)
                }
                held[key, default: []].append(tones.count)
                tones.append(Tone(start: time, end: 0, release: 0, pitch: e.a, velocity: e.b, part: id))
            case 0x80, 0x90:
                if held[key]?.isEmpty == false {
                    let id = held[key]!.removeFirst()
                    endNote(id, ch, at: time)
                    if held[key]!.isEmpty { held[key] = nil }
                }
            case 0xb0:
                if e.a == 64 {
                    if e.b < 64 { releasePedal(ch, at: time) } else { pedal[ch] = true }
                } else if e.a == 120 || e.a == 123 {
                    if e.a == 120 { releasePedal(ch, at: time) }
                    let keys = held.keys.filter { ($0 >> 7) % 16 == ch }
                    for key in keys {
                        for id in held.removeValue(forKey: key) ?? [] { endNote(id, ch, at: time) }
                    }
                } else if [7,10,11,121].contains(e.a) {
                    if e.a == 121 { releasePedal(ch, at: time) }
                    controls.append(Expression(time: time, channel: ch, kind: e.a, value: e.b))
                }
            case 0xe0:
                controls.append(Expression(time: time, channel: ch, kind: 128, value: e.b * 128 + e.a))
            default: break
            }
        }
        guard !tones.isEmpty else {
            throw KeyfallError(ignored > 0 ? "这份 MIDI 只有音效声部，没有可演奏的通用乐器。" : "文件里没有可演奏的音符。")
        }
        for (key, values) in held {
            for id in values where id >= 0 {
                endNote(id, (key >> 7) % 16, at: max(until, tones[id].start + 0.25))
            }
        }
        for ch in 0..<16 { releasePedal(ch, at: until) }
        var counts = Array(repeating: 0, count: lanes.count)
        var lo = Array(repeating: 127, count: lanes.count)
        var hi = counts, sums = counts
        var lastSound = 0.0
        for n in tones {
            counts[n.part] += 1
            sums[n.part] += n.pitch
            lo[n.part] = min(lo[n.part], n.pitch)
            hi[n.part] = max(hi[n.part], n.pitch)
            lastSound = max(lastSound, n.release)
        }
        let parts = lanes.enumerated().map { id, lane in
            Part(track: lane.track, channel: lane.channel, program: lane.program,
                 title: trackNames[lane.track] ?? "音轨 \(lane.track + 1)",
                 count: counts[id], range: lo[id]...hi[id],
                 center: Double(sums[id]) / Double(counts[id]))
        }
        // Keep short rests at the end but discard long, empty DAW timelines.
        let duration = max(lastSound + 0.65, min(lastSound + 3, until))
        return (parts, tones, controls, map, duration)
    }
}
