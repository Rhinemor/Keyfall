import Foundation
import AVFoundation

enum SoundSource: Int, CaseIterable {
    case automatic, portable, logic
    var title: String {
        switch self {
        case .automatic: return "优先使用 Logic Pro"
        case .portable: return "只用内置 GM 乐器"
        case .logic: return "只用 Logic Pro 乐器"
        }
    }
}

extension Voice {
    static let general: [Voice] = {
        let groups: [(Int,Family,String)] = [
            (0,.piano,"大钢琴 明亮钢琴 电子三角钢琴 酒吧钢琴 电钢琴Ⅰ 电钢琴Ⅱ 羽管键琴 击弦古钢琴"),
            (8,.mallets,"钢片琴 钟琴 八音盒 颤音琴 马林巴琴 木琴 管钟 扬琴"),
            (16,.organ,"音栓风琴 敲击风琴 摇滚风琴 管风琴 簧风琴 手风琴 口琴 班多钮琴"),
            (24,.guitar,"尼龙弦吉他 钢弦吉他 爵士电吉他 清音电吉他 闷音电吉他 过载吉他 失真吉他 吉他泛音"),
            (32,.bass,"原声贝斯 指弹电贝斯 拨片电贝斯 无品贝斯 击弦贝斯Ⅰ 击弦贝斯Ⅱ 合成贝斯Ⅰ 合成贝斯Ⅱ"),
            (40,.strings,"小提琴 中提琴 大提琴 低音提琴 弦乐颤奏 弦乐拨奏 竖琴 定音鼓"),
            (48,.ensemble,"弦乐合奏Ⅰ 弦乐合奏Ⅱ 合成弦乐Ⅰ 合成弦乐Ⅱ 合唱啊声 合唱呜声 合成人声 管弦乐齐奏"),
            (56,.brass,"小号 长号 大号 弱音小号 圆号 铜管合奏 合成铜管Ⅰ 合成铜管Ⅱ"),
            (64,.reeds,"高音萨克斯 中音萨克斯 次中音萨克斯 上低音萨克斯 双簧管 英国管 巴松管 单簧管"),
            (72,.winds,"短笛 长笛 竖笛 排箫 瓶笛 尺八 哨笛 陶笛"),
            (80,.lead,"方波主音 锯齿波主音 汽笛主音 吹管主音 吉他主音 人声主音 五度主音 贝斯与主音"),
            (88,.pad,"新世纪音垫 温暖音垫 复音合成音垫 合唱音垫 弓弦音垫 金属音垫 光环音垫 扫弦音垫"),
            (104,.world,"西塔琴 班卓琴 三味线 日本筝 卡林巴 风笛 民间提琴 舍奈管"),
            (112,.percussion,"叮当铃 阿哥哥鼓 钢鼓 木鱼 太鼓 旋律通鼓 合成鼓 反向镲"),
            (128,.drums,"标准鼓组")
        ]
        return groups.flatMap { start, family, text in
            text.split(separator:" ").enumerated().map { n,s in
                let p = start + n
                return Voice("GM · " + s, String(s), family, 0, gmProgram: p)
            }
        }
    }()

    static func gm(_ p: Int) -> Voice {
        general.first { $0.gmProgram == p } ?? general[0]
    }

    var sourceLabel: String { gmProgram == nil ? "Logic Pro" : "内置 GM" }
    var displayName: String {
        gmProgram == nil ? name.replacingOccurrences(of: " iOS KB", with: "").replacingOccurrences(of: " KB", with: "") : label
    }
}

extension LogicLibrary {
    func selection(program: Int, source: SoundSource) -> Voice {
        if source == .portable || voices.isEmpty { return Voice.gm(program) }
        if source == .automatic {
            // Use the exact embedded GM timbre when the factory library does
            // not have an equivalent, e.g. a harp, saxophone or pipe organ.
            switch program {
            case 0...3, 9, 11...13, 24...28, 31...37, 43, 45, 48, 49, 60, 61, 68, 70, 71, 73, 128:
                break
            default: return Voice.gm(program)
            }
        }
        let name = Voice.matchedName(program)
        if let voice = voices.first(where: { $0.name == name }) { return voice }
        return source == .logic ? (match(program) ?? Voice.gm(program)) : Voice.gm(program)
    }

    func loadGM(_ number: Int, into sampler: AVAudioUnitSampler) throws {
        let filename = (4...7).contains(number) ? "GM00b.sf2" : String(format: "GM%02d.sf2", number / 8)
        let path = bankFolder.appendingPathComponent(filename)
        guard FileManager.default.isReadableFile(atPath: path.path) else {
            throw KeyfallError("缺少内置乐器文件 \(path.lastPathComponent)。请从安装包重新拷贝 Keyfall。")
        }
        try sampler.loadSoundBankInstrument(at: path, program: UInt8(number % 128),
                                           bankMSB: number == 128 ? 0x78 : 0x79, bankLSB: 0)
    }
}
