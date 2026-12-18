import Foundation
import CoreGraphics

typealias RGBA = SIMD4<Float>

func rgba(_ color: Int, alpha: Float = 1) -> RGBA {
    RGBA(Float((color >> 16) & 255) / 255, Float((color >> 8) & 255) / 255, Float(color & 255) / 255, alpha)
}
extension SIMD4 where Scalar == Float {
    func opacity(_ alpha: Float) -> Self { Self(x,y,z,alpha) }
    func brighten(_ amount: Float) -> Self { Self(x+(1-x)*amount, y+(1-y)*amount, z+(1-z)*amount, w) }
    func dim(_ amount: Float) -> Self { Self(x*amount,y*amount,z*amount,w) }
}

struct Skin: Codable, Equatable {
    var accent:Int
    var lanes:Int
    var left:Int
    var right:Int
    var elapsed:Int
    var felt:Int
    var harmony:Int
    static let presets:[(String,Skin)] = [
        ("经典", Skin(accent:0x057EAF, lanes:0x303133, left:0x8AB9EE, right:0xA6EE58, elapsed:0x4FA23F, felt:0xB62237, harmony:0)),
        ("深海", Skin(accent:0x146B86, lanes:0x0F1D2D, left:0x62B7FF, right:0x52E3C0, elapsed:0x149782, felt:0x4ABDA9, harmony:1)),
        ("暮紫", Skin(accent:0x6C4FAA, lanes:0x211C30, left:0xB498FF, right:0xFF91B5, elapsed:0x9969CE, felt:0xDB6697, harmony:2)),
        ("琥珀", Skin(accent:0x9E552A, lanes:0x282421, left:0x7FCFFF, right:0xFFB660, elapsed:0xCF7C24, felt:0xCA4842, harmony:1))
    ]
    static let fields:[(String,WritableKeyPath<Skin,Int>)] = [
        ("主题色", \.accent),("瀑布背景", \.lanes),("左手音符", \.left),("右手音符", \.right),
        ("进度条", \.elapsed),("击键线", \.felt)
    ]
    var valid:Bool { (0...2).contains(harmony) && Self.fields.allSatisfy { (0...0xFFFFFF).contains(self[keyPath:$0.1]) } }
}

struct ToolbarOptions: Codable, Equatable {
    var bottom = false
    var timeline = true
    var help = true
    var level = true
    var hands = true
    var repeatMode = true
    var practice = true
    var labels = true
    var zoom = true
    var expand = true
    var source = true
    static let fields:[(String,WritableKeyPath<ToolbarOptions,Bool>)] = [
        ("进度条",\.timeline),("音源选择",\.source),("音量滑块",\.level),("左右手",\.hands),
        ("循环",\.repeatMode),("等待跟弹",\.practice),("音符名称",\.labels),("缩放",\.zoom),
        ("帮助",\.help),("全屏",\.expand)
    ]
}

struct VisualSettings: Equatable, Codable {
    var horizon = 5.0
    var names = false
    var measures = true
    var range = 0           // full piano, fit, MIDI
    var showOctaves = true
    var keyHeight = 1.0
    var noteWidth = 1.0
    var rounding = 0.235
    var glow = 1.0
    var skin = Skin.presets[0].1
    var tools = ToolbarOptions()
    static let schemes = [
        [0xFFA768,0xCC9EFF,0xF785AD,0x5DD9D9,0xFDD369,0xE0AD8A],
        [0xB898FF,0x62E8CE,0xFF7C99,0xDEE578,0xEE88D5,0x88EEA0],
        [0x60D6CC,0xFFD06B,0x67B6FF,0xFF814A,0x98E683,0xEC81FD]
    ]
    func color(_ i:Int) -> RGBA {
        if i%8 == 0 { return rgba(skin.left) }
        if i%8 == 1 { return rgba(skin.right) }
        return rgba(Self.schemes[skin.harmony][i%8-2])
    }
    static func decode(_ data:Data) throws -> Self {
        guard data.count <= 64*1024,
              let v = try? JSONDecoder().decode(Self.self,from:data),
              v.skin.valid, (0...2).contains(v.range), (1.5...12).contains(v.horizon),
              (0.6...1.5).contains(v.keyHeight), (0.5...1).contains(v.noteWidth),
              (0...0.5).contains(v.rounding), (0...1.6).contains(v.glow) else {
            throw KeyfallError("外观方案格式无效。请使用 Keyfall 导出的 JSON 文件。")
        }
        return v
    }
}

struct PianoGeometry {
    static func black(_ value: Int) -> Bool {
        switch value % 12 { case 1,3,6,8,10: return true; default: return false }
    }
    let size: CGSize
    let range: ClosedRange<Int>
    let keyWidth: CGFloat
    let height: CGFloat
    let strike: CGFloat
    let centers: [CGFloat]
    let white: [Int]
    let black: [Int]

    init(size: CGSize, pitches: ClosedRange<Int>, mode: Int, heightScale:Double = 1) {
        self.size = size
        var lo = 21, hi = 108
        if mode == 1 {
            lo = max(0, pitches.lowerBound - 3)
            hi = min(127, pitches.upperBound + 3)
            while hi - lo < 35 && (lo > 0 || hi < 127) {
                lo = max(0,lo-1)
                hi = min(127,hi+1)
            }
        } else if mode == 2 {
            lo = 0; hi = 127
        } else {
            lo = min(lo, pitches.lowerBound)
            hi = max(hi, pitches.upperBound)
        }
        if Self.black(lo) { lo -= 1 }
        if Self.black(hi) { hi += 1 }
        range = lo...hi
        white = range.filter { !Self.black($0) }
        black = range.filter(Self.black)
        let step = max(1, size.width) / CGFloat(white.count)
        keyWidth = step
        let keyHeight = min(size.height * 0.40, min(size.height * 0.26, max(82, min(190, step * 5.85))) * heightScale)
        height = keyHeight
        strike = max(1, size.height - keyHeight)
        var x = [CGFloat](repeating: 0, count: 128)
        var count = 0
        for key in range {
            if Self.black(key) {
                let offset: CGFloat
                switch key % 12 { case 1,6: offset = -0.07; case 3,10: offset = 0.07; default: offset = 0 }
                x[key] = (CGFloat(count) + offset) * step
            } else {
                x[key] = (CGFloat(count) + 0.5) * step
                count += 1
            }
        }
        centers = x
    }

    func rect(_ pitch: Int) -> CGRect {
        let b = Self.black(pitch)
        let w = b ? keyWidth * 0.63 : keyWidth - min(1.7, max(1.15, keyWidth * 0.056))
        return CGRect(x: centers[pitch] - w / 2, y: strike + (b ? 0 : 1), width: w, height: b ? height * 0.625 : height - 1)
    }

    func hit(_ p: CGPoint) -> Int? {
        guard p.y >= strike, p.y < size.height, p.x >= 0, p.x < size.width else { return nil }
        if p.y < strike + height * 0.625, let k = black.first(where: { rect($0).contains(p) }) { return k }
        return white[min(white.count-1, Int(p.x/keyWidth))]
    }
}
