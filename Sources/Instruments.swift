import Foundation
import AVFoundation

enum Family: String, CaseIterable {
    case piano = "钢琴", guitar = "吉他", bass = "贝斯", strings = "弦乐"
    case winds = "管乐", mallets = "键盘打击乐", drums = "鼓组"
    case organ = "风琴", ensemble = "合奏与合唱", brass = "铜管", reeds = "簧管"
    case lead = "合成主音", pad = "合成音垫", world = "民族乐器", percussion = "打击乐"
    var symbol: String {
        switch self {
        case .piano: return "pianokeys"
        case .guitar, .bass: return "guitars"
        case .strings: return "music.quarternote.3"
        case .winds: return "wind"
        case .mallets: return "music.note.list"
        case .drums, .percussion: return "drum"
        default: return "music.note"
        }
    }
}

struct Voice: Hashable {
    let name: String
    let label: String
    let family: Family
    let gain: Float
    let gmProgram: Int?
    init(_ name: String, _ label: String, _ family: Family, _ gain: Float = 0, gmProgram: Int? = nil) {
        self.name = name
        self.label = label
        self.family = family
        self.gain = gain
        self.gmProgram = gmProgram
    }

    var isLarge: Bool { ["Studio Grand Piano", "Concert Grand Piano", "Vintage Upright Piano"].contains(name) }

    // Only installed Logic sampler instruments, no synthesized SFX or system GM bank.
    static let known: [Voice] = [
        .init("Grand Piano", "三角钢琴", .piano, 1),
        .init("Classical Grand", "古典三角钢琴", .piano, -6),
        .init("Yamaha Grand Piano", "雅马哈三角钢琴", .piano, -4),
        .init("Classical Piano", "古典钢琴", .piano, -12),
        .init("Studio Grand Piano", "录音室三角钢琴", .piano, 6),
        .init("Concert Grand Piano", "音乐会三角钢琴", .piano, 2),
        .init("Vintage Upright Piano", "复古立式钢琴", .piano, 5),
        .init("Classical Acoustic Guitar", "古典吉他", .guitar, 9),
        .init("Acoustic Guitar", "原声吉他", .guitar, 3),
        .init("Steel String Acoustic", "钢弦吉他", .guitar, 3),
        .init("Vintage Strat KB", "电吉他", .guitar, 2),
        .init("Warm Electric KB", "暖音电吉他", .guitar, 2),
        .init("Acoustic Harmonics", "吉他泛音", .guitar, 0),
        .init("Upright Ballad Bass", "原声贝斯", .bass, -7),
        .init("Fingerstyle Electric Bass", "指弹电贝斯", .bass, -15),
        .init("Picked Rock Bass", "拨片电贝斯", .bass, -12),
        .init("Fretless Electric Bass", "无品电贝斯", .bass, -15),
        .init("Thumbstroke Bass", "击弦贝斯", .bass, -14),
        .init("Muted Electric Bass", "闷音电贝斯", .bass, -15),
        .init("Strings Sustain iOS KB", "弦乐长奏", .strings, 1),
        .init("Strings Pizzicato iOS KB", "弦乐拨奏", .strings, 1),
        .init("Strings Staccato iOS KB", "弦乐断奏", .strings, 1),
        .init("Hollywood Strings", "管弦乐团弦乐", .strings, 6),
        .init("Strings", "弦乐合奏", .strings, -10),
        .init("Double Bass", "低音提琴", .strings, 0),
        .init("Flute iOS KB", "长笛", .winds, 4),
        .init("Oboe iOS KB", "双簧管", .winds, 5),
        .init("Clarinet iOS KB", "单簧管", .winds, 2),
        .init("Bassoon iOS KB", "巴松管", .winds, 1),
        .init("French Horn iOS KB", "圆号", .winds, 0),
        .init("Brass Ensemble iOS KB", "铜管合奏", .winds, 1),
        .init("Glockenspiel", "钟琴", .mallets, 1),
        .init("Vibraphone", "颤音琴", .mallets, 0),
        .init("African Marimba", "马林巴琴", .mallets, -14),
        .init("Classic Studio Kit", "录音室鼓组", .drums, 4),
        .init("Live Rock Kit", "摇滚鼓组", .drums, 4),
        .init("Vintage Kit", "复古鼓组", .drums, 0)
    ]

    // GM programs are zero-based. The visible voice is always the actual EXS patch.
    static func matchedName(_ p: Int) -> String {
        switch p {
        case 0: return "Grand Piano"
        case 1, 2, 4, 5: return "Yamaha Grand Piano"
        case 3: return "Classical Piano"
        case 6, 7: return "Classical Grand"
        case 8...10, 14, 112: return "Glockenspiel"
        case 11, 15, 114, 118, 119: return "Vibraphone"
        case 12, 13, 113, 115...117: return "African Marimba"
        case 16...20: return "Strings Sustain iOS KB"
        case 21...23: return "Clarinet iOS KB"
        case 24, 104: return "Classical Acoustic Guitar"
        case 25, 105...107: return "Steel String Acoustic"
        case 26, 28: return "Warm Electric KB"
        case 27, 29, 30, 80...83: return "Vintage Strat KB"
        case 31, 46: return "Acoustic Harmonics"
        case 32: return "Upright Ballad Bass"
        case 33, 38, 39, 87: return "Fingerstyle Electric Bass"
        case 34: return "Picked Rock Bass"
        case 35: return "Fretless Electric Bass"
        case 36, 37: return "Thumbstroke Bass"
        case 40...42, 44, 49, 50, 51, 52...54, 84...86, 88...95, 110: return "Strings Sustain iOS KB"
        case 43: return "Double Bass"
        case 45, 108: return "Strings Pizzicato iOS KB"
        case 47, 128: return "Classic Studio Kit"
        case 48, 55: return "Hollywood Strings"
        case 60, 109: return "French Horn iOS KB"
        case 56...63: return "Brass Ensemble iOS KB"
        case 64...67, 71: return "Clarinet iOS KB"
        case 68, 69, 111: return "Oboe iOS KB"
        case 70: return "Bassoon iOS KB"
        case 72...79: return "Flute iOS KB"
        default: return "Grand Piano"
        }
    }

    func soundingKey(_ key: Int) -> Int {
        guard family == .drums, gmProgram == nil else { return key }
        // Logic kits vary in their GM percussion coverage. Keep the original key
        // in the roll and only remap the missing kit pieces on the audio side.
        switch key {
        case 35: return 36
        case 36...42, 44...46, 48, 49, 51, 53, 54, 70: return key
        case 43: return 41
        case 47: return 45
        case 50: return 48
        case 52, 55, 57, 58: return name == "Classic Studio Kit" ? (key == 52 ? 52 : 57) : 49
        case 56: return name == "Live Rock Kit" ? 56 : 53
        case 59: return 51
        case 60...64: return name == "Classic Studio Kit" ? max(key, 62) : 45
        case 65, 66, 78, 79: return 48
        case 69, 74: return 70
        case 67, 68, 75...77: return 37
        case 80, 81: return 53
        case 0...34: return 41
        default: return 42
        }
    }
}

struct LogicLibrary {
    let root: URL
    let bankFolder: URL
    let files: [String: URL]
    let voices: [Voice]
    var preferred: Voice? { voices.first(where: { $0.family == .piano }) ?? voices.first }

    static var standardURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/Logic Pro Library.bundle")
    }

    init(root: URL = standardURL, bankFolder: URL? = nil) {
        self.bankFolder = bankFolder ?? (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("Banks")
        self.root = root.standardizedFileURL
        let folder = self.root.appendingPathComponent("Plug-In Settings/Sampler")
        let scan = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        var files: [String: URL] = [:]
        while let f = scan?.nextObject() as? URL {
            if f.pathExtension.lowercased() == "exs" { files[f.deletingPathExtension().lastPathComponent] = f }
        }
        self.files = files
        voices = Voice.known.filter { files[$0.name] != nil }
    }

    func match(_ program: Int) -> Voice? {
        let name = Voice.matchedName(program)
        if let voice = voices.first(where: { $0.name == name }) { return voice }
        let family = Voice.known.first { $0.name == name }?.family
        return voices.first { $0.family == family } ?? preferred
    }

    func load(_ voice: Voice, into sampler: AVAudioUnitSampler) throws {
        if let number = voice.gmProgram { return try loadGM(number, into: sampler) }
        guard let source = files[voice.name] else { throw KeyfallError("缺少 \(voice.name) 采样乐器。") }
        let data = try relocatedInstrument(source: source)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("Keyfall-\(UUID().uuidString).exs")
        try data.write(to: temp, options: [.atomic])
        defer { try? FileManager.default.removeItem(at: temp) }
        do { try sampler.loadInstrument(at: temp) }
        catch {
            let code = (error as NSError).code
            if code == Int(tmfoErr) {
                throw KeyfallError("\(voice.name) 需要同时打开更多采样文件。请改用内置 GM 乐器，或选择其他原厂乐器。")
            }
            throw KeyfallError("\(voice.name) 加载失败（\(code)）。请检查 Logic Pro 音色库中是否已下载完整采样。")
        }
        sampler.overallGain = voice.gain
    }

    // Some factory instruments still reference Logic's old installation paths.
    // Rebase just the fixed-length directory field in a transient EXS copy.
    // Zone tables, velocity layers and all original files are left untouched.
    func relocatedInstrument(source: URL) throws -> Data {
        var b = [UInt8](try Data(contentsOf: source))
        func read32(_ start: Int) -> Int {
            Int(b[start]) | Int(b[start+1]) << 8 | Int(b[start+2]) << 16 | Int(b[start+3]) << 24
        }
        func string(_ start: Int, _ length: Int) -> String {
            String(decoding: b[start..<(start+length)].prefix { $0 != 0 }, as: UTF8.self)
        }
        var offset = 0, referenced = 0
        let sampleRoot = root.appendingPathComponent("Samples").standardizedFileURL
        while offset + 84 <= b.count {
            guard b[offset + 16 ..< offset + 20].elementsEqual("TBOS".utf8) else { break }
            let length = 84 + read32(offset + 4)
            guard length <= b.count - offset else { throw KeyfallError("采样乐器文件不完整。") }
            if b[offset+3] & 15 == 3 && length >= 420 {
                let folder = string(offset+164, 256)
                let file = length >= 676 ? string(offset+420, 256) : string(offset+20, 64)
                guard let range = (folder + "/").range(of:"/Samples/"),
                      !file.isEmpty, !file.contains("/"), file != ".", file != ".." else {
                    throw KeyfallError("乐器没有指向原版资源库中的有效采样。")
                }
                let relative = String((folder + "/")[range.upperBound...])
                let target = sampleRoot.appendingPathComponent(relative).standardizedFileURL
                let full = target.appendingPathComponent(file).standardizedFileURL
                guard full.path.hasPrefix(sampleRoot.path+"/"), FileManager.default.isReadableFile(atPath:full.path) else {
                    throw KeyfallError("\(source.deletingPathExtension().lastPathComponent) 缺少采样。请检查原版 Logic Pro 资源库。")
                }
                referenced += 1
                if target.path != folder {
                    let path = Array(target.path.utf8)
                    guard path.count < 256 else { throw KeyfallError("音色库路径过长，请选择路径较短的 Logic Pro Library.bundle。") }
                    b.replaceSubrange((offset+164)..<(offset+420), with: path + Array(repeating: 0, count: 256 - path.count))
                }
            }
            offset += length
        }
        guard referenced > 0 else { throw KeyfallError("没有找到可读取的原版采样。") }
        return Data(b)
    }
}
