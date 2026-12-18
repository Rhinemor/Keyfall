import AppKit
import MetalKit

final class RollView: MTKView {
    var renderer: WaterfallRenderer!
    var score: Score?
    var state = PlayState()
    var mix = Mix(count:0)
    var look = VisualSettings()
    var onKey: ((Int,Int) -> Void)?
    var onSeek: ((Double, Bool) -> Void)?
    var onScale: ((Double) -> Void)?
    private var dragStart: (point:CGPoint,time:Double)?
    private var dragPitch: Int?
    private var magnificationStart: Double?
    private var cachedGeometry: PianoGeometry?
    private var lastRange = 0
    private var lastHeight = 1.0
    private var lastPitches: ClosedRange<Int>?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    init(renderer: WaterfallRenderer) {
        self.renderer = renderer
        super.init(frame:.zero,device:renderer.device)
        colorPixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name:CGColorSpace.sRGB)
        isPaused = true
        enableSetNeedsDisplay = true
        autoResizeDrawable = true
        framebufferOnly = true
        setAccessibilityLabel("MIDI 瀑布流与钢琴键盘")
    }
    required init(coder:NSCoder) { fatalError() }

    var piano: PianoGeometry {
        let p = score?.keyRange ?? 21...108
        if let cachedGeometry, cachedGeometry.size == bounds.size, lastRange == look.range, lastHeight == look.keyHeight, lastPitches == p {
            return cachedGeometry
        }
        let updated = PianoGeometry(size:bounds.size,pitches:p,mode:look.range,heightScale:look.keyHeight)
        cachedGeometry = updated
        lastPitches = p
        lastRange = look.range
        lastHeight = look.keyHeight
        return updated
    }

    func scene() -> Scene {
        var scene = Scene(geometry:piano,look:look)
        scene.build(score,time:state.position,mix:mix,state:state)
        return scene
    }

    override func draw(_ dirtyRect:NSRect) {
        guard bounds.width > 0, bounds.height > 0, let drawable = currentDrawable else { return }
        renderer.render(scene(),into:drawable.texture,drawable:drawable)
    }

    private func keyAt(_ point:CGPoint) {
        let k = piano.hit(point)
        if k != dragPitch {
            if let dragPitch { onKey?(dragPitch,0) }
            dragPitch = k
            if let k {
                let v = min(117, max(48, Int(60 + 56 * (point.y-piano.strike)/piano.rect(k).height)))
                onKey?(k,v)
            }
        }
    }

    override func mouseDown(with event:NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow,from:nil)
        if p.y >= piano.strike { keyAt(p) }
        else { dragStart = (p,state.position) }
    }
    override func mouseDragged(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        if let start = dragStart {
            let time = start.time + (p.y - start.point.y) * look.horizon / piano.strike
            onSeek?(time,false)
        } else { keyAt(p) }
    }
    override func mouseUp(with event:NSEvent) {
        if let dragPitch { onKey?(dragPitch,0); self.dragPitch = nil }
        if dragStart != nil {
            onSeek?(state.position,true)
            dragStart = nil
        }
    }
    override func magnify(with event:NSEvent) {
        if magnificationStart == nil { magnificationStart = look.horizon }
        onScale?(look.horizon / max(0.1,1+event.magnification))
        if event.phase == .ended || event.phase == .cancelled { magnificationStart = nil }
    }
    override func scrollWheel(with event:NSEvent) {
        let amount = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 14)
        if event.modifierFlags.contains(.command) {
            onScale?(look.horizon * exp(-amount*0.004))
        } else if abs(amount) > 0 {
            onSeek?(state.position + amount * look.horizon / piano.strike,false)
        }
    }
}

final class SeekView: Flipped {
    var position = 0.0 { didSet { if oldValue != position { needsDisplay = true } } }
    var duration = 1.0
    var a: Double?
    var b: Double?
    var loop = false
    private var bars = [Double]()
    var onSeek: ((Double,Bool) -> Void)?
    var onRange: ((Double,Double) -> Void)?
    private var startSelection:Double?
    private var endSelection:Double?
    private var hover:Double?
    private var tracking:NSTrackingArea?
    var lineRect: NSRect { bounds }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { "播放位置" }
    override func accessibilityValue() -> Any? { position }
    override func accessibilityMinValue() -> Any? { 0.0 }
    override func accessibilityMaxValue() -> Any? { duration }
    override func accessibilityValueDescription() -> String? { "\(clockString(position)) / \(clockString(duration))" }
    override func setAccessibilityValue(_ newValue: Any?) {
        guard let v = (newValue as? NSNumber)?.doubleValue, v.isFinite else { return }
        let t = min(duration,max(0,v))
        onSeek?(t,false); onSeek?(t,true)
    }
    override func accessibilityPerformIncrement() -> Bool { setAccessibilityValue(position+5); return true }
    override func accessibilityPerformDecrement() -> Bool { setAccessibilityValue(position-5); return true }
    func load(_ score: Score) {
        duration = max(0.001,score.duration)
        position = 0
        bars = score.grid.compactMap { $0.downbeat ? $0.time : nil }
        needsDisplay = true
    }
    private func fraction(_ event:NSEvent) -> Double {
        min(1,max(0,(convert(event.locationInWindow,from:nil).x - lineRect.minX) / lineRect.width))
    }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let a = NSTrackingArea(rect:bounds,options:[.activeInKeyWindow,.mouseEnteredAndExited,.mouseMoved,.inVisibleRect],owner:self,userInfo:nil)
        tracking = a; addTrackingArea(a); super.updateTrackingAreas()
    }
    override func mouseMoved(with event:NSEvent) { hover = fraction(event); needsDisplay = true }
    override func mouseExited(with event:NSEvent) { hover = nil; needsDisplay = true }
    override func mouseDown(with event:NSEvent) {
        let t = fraction(event)*duration
        if event.modifierFlags.contains(.shift) {
            startSelection = t
            endSelection = t
        } else { onSeek?(t,false) }
        needsDisplay = true
    }
    override func mouseDragged(with event:NSEvent) {
        hover = fraction(event)
        if startSelection != nil { endSelection = hover!*duration }
        else { onSeek?(hover!*duration,false) }
        needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        let t = fraction(event)*duration
        if let startSelection {
            if abs(t-startSelection) >= 0.15 { onRange?(min(t,startSelection),max(t,startSelection)) }
            self.startSelection = nil
            endSelection = nil
        } else { onSeek?(t,true) }
        needsDisplay = true
    }

    private func stamp(_ t:Double) -> String {
        clockString(t) + "." + String(Int(t*10)%10)
    }
    override func draw(_ dirtyRect:NSRect) {
        let w = bounds.width, h = bounds.height
        let x = w*min(1.0,max(0.0,position/duration))
        bounds.vertical(NSColor(rgb:0x505153),NSColor(rgb:0x28292A))
        let fill = NSColor(rgb:Paint.skin.elapsed)
        NSRect(x:0,y:0,width:x,height:h).vertical(fill.mixed(with:.white,amount:0.12),fill.mixed(with:.black,amount:0.18))
        let stripe = NSColor(white:1,alpha:0.14)
        let step = max(1,Int(ceil(CGFloat(bars.count)*6/max(w,1))))
        if bars.count > 1 {
            for i in stride(from:0,to:bars.count,by:step) {
                let px = round(w*bars[i]/duration)
                NSRect(x:px-1,y:0,width:1,height:h).line(NSColor(white:0,alpha:0.16))
                NSRect(x:px,y:0,width:1,height:h).line(stripe)
            }
        }
        NSRect(x:0,y:0,width:w,height:h*0.42).vertical(NSColor(white:1,alpha:0.18),NSColor(white:1,alpha:0.035))
        NSRect(x:0,y:0,width:w,height:1).line(NSColor(white:0,alpha:0.47))
        NSRect(x:0,y:h-1,width:w,height:1).line(NSColor(white:0,alpha:0.40))
        let left = startSelection ?? a, right = endSelection ?? b
        if let left {
            let l = left/duration*w
            let color = loop || startSelection != nil || right == nil ? Paint.orange : Paint.secondary
            if let right {
                let r = right/duration*w
                NSRect(x:min(l,r),y:0,width:abs(r-l),height:h).line(color.withAlphaComponent(0.2))
                NSRect(x:r-2,y:0,width:2,height:h).line(color)
                NSRect(x:min(l,r),y:1,width:abs(r-l),height:2).line(color)
            }
            NSRect(x:l,y:0,width:2,height:h).line(color)
        }
        if position > 0 { NSRect(x:x-1,y:0,width:1,height:h).line(NSColor(white:0.88,alpha:0.57)) }
        let sh = NSShadow()
        sh.shadowBlurRadius = 2.5
        sh.shadowColor = NSColor(white:0,alpha:0.95)
        sh.shadowOffset = .init(width:0,height:-1)
        NSGraphicsContext.saveGraphicsState()
        sh.set()
        drawLabel(stamp(position) + "   +" + stamp(max(0,duration-position)),
                  NSRect(x:8,y:4,width:212,height:h-5),12,.white,.medium,mono:true)
        drawLabel(clockString(duration),NSRect(x:w-96,y:4,width:87,height:h-5),12,.white,.medium,align:.right,mono:true)
        NSGraphicsContext.restoreGraphicsState()
        if let hover {
            let px = w*hover
            NSRect(x:px-0.6,y:0,width:1.2,height:h).line(Paint.primary)
            let index = bars.firstPosition { $0 > hover*duration }
            let label = stamp(hover*duration) + (index > 0 ? "    第 \(index) 小节" : "")
            let box = NSRect(x:min(w-140,max(1,px-69)),y:2,width:138,height:h-4)
            box.roundFill(Paint.bar.withAlphaComponent(0.96),radius:Paint.radius)
            drawLabel(label,box,12,.white,.semibold,align:.center,mono:true)
        }
    }
}

final class PlaybackBar: Flipped {
    static let strip = Paint.strip
    var tools = ToolbarOptions() { didSet { if tools != oldValue { needsLayout = true } } }
    var height:CGFloat { Self.strip + (tools.timeline ? 32 : 0) }
    var toolY:CGFloat { tools.bottom && tools.timeline ? 32 : 0 }

    let home = Pill("","返回",style:.nav,help:"返回曲目与练习方式（Esc）")
    let helpButton = Pill("","帮助",style:.tag,help:"播放与练习帮助")
    let open = Pill("folder.fill",style:.tool,help:"打开 MIDI 文件（⌘O） · 右键查看最近打开")
    let tracks = Pill("slider.horizontal.3",style:.tool,help:"音轨与乐器（⌘T）")
    let options = Pill("gearshape.fill",style:.tool,help:"显示与练习设置（⌘,）")
    let sounds = Pill("pianokeys","选择音源",style:.source,help:"选择音源与乐器（⌘I）")
    let zoom = Pill("magnifyingglass",style:.tool,help:"键盘范围与预览时长")
    let names = Pill("textformat",style:.tool,help:"音符名称（N）")
    let seek = SeekView()
    let play = Pill("play.fill",style:.tool,help:"播放或暂停（空格）")
    let back = Pill("backward.end.fill",style:.tool,help:"后退 10 秒（←）")
    let forward = Pill("forward.end.fill",style:.tool,help:"前进 10 秒（→）")
    let repeatButton = Pill("repeat",style:.tool,help:"循环（L） · 右键设置 A–B 区间")
    let slower = Pill("minus",style:.tool,help:"减速 5%（−）")
    let faster = Pill("plus",style:.tool,help:"加速 5%（+）")
    let speed = Pill("","100%",style:.tempo,help:"选择播放速度（− / +） · 右键恢复原速")
    let volume = Slider()
    let mute = Pill("speaker.wave.2.fill",style:.tool,help:"静音（M）")
    let expand = Pill("arrow.up.left.and.arrow.down.right",style:.tool,help:"切换全屏（⌃⌘F）")
    let low = Pill("","左手",style:.tool,help:"切换低音声部")
    let high = Pill("","右手",style:.tool,help:"切换高音声部")
    let practice = Pill("hand.raised.fill",style:.tool,help:"等待弹对后继续（W）")
    var showHands = true { didSet { if showHands != oldValue { needsLayout = true } } }
    var sourceLabel = "Logic Pro" { didSet { if !loading { sounds.subtitle = sourceLabel } } }
    var loading = false { didSet { sounds.subtitle = loading ? "正在加载…" : sourceLabel } }
    private var dividers = [CGFloat]()

    override init(frame:NSRect) {
        super.init(frame:frame)
        let buttons = [home,helpButton,open,sounds,play,back,forward,slower,speed,faster,
                       repeatButton,low,high,practice,tracks,names,zoom,options,mute,expand]
        for button in buttons { addSubview(button); button.size = 17 }
        [seek,volume].forEach { addSubview($0) }
        play.size = 20; slower.size = 19; faster.size = 19
        back.size = 15; forward.size = 15
        repeatButton.size = 16; mute.size = 16; expand.size = 15
        names.size = 15; practice.size = 17
        volume.toolTip = "音量 · 双击恢复 80% · 上下键微调"
        volume.track = NSColor(white:0,alpha:0.37)
        volume.accent = .white
        seek.toolTip = "拖动定位 · 按住 ⇧ 拖动选择循环区间"
        setAccessibilityLabel("播放控制")
    }
    required init?(coder:NSCoder) { fatalError() }
    override var mouseDownCanMoveWindow: Bool { true }

    override func layout() {
        super.layout()
        let w = bounds.width, h = Self.strip
        let narrow = w < 940, wide = w >= 1160
        let unit:CGFloat = narrow ? 34 : (wide ? 43 : 38)
        let middle = w/2
        let playWidth:CGFloat = narrow ? 41 : 49
        let speedWidth:CGFloat = narrow ? 62 : 71
        let group = playWidth + 4*unit + speedWidth
        let start = floor(middle-group/2)
        var x = start
        dividers = [start]
        func put(_ v:NSView,_ width:CGFloat,_ inset:CGFloat=0) {
            v.isHidden = width <= 0
            v.frame = NSRect(x:x,y:toolY+inset,width:max(0,width),height:h-2*inset)
            x += width
        }
        put(play,playWidth)
        dividers.append(x)
        put(back,unit); put(forward,unit)
        dividers.append(x)
        put(slower,unit); put(speed,speedWidth); put(faster,unit)
        dividers.append(x)
        let end = x
        x = 6
        put(home,narrow ? 56 : 68,7)
        x += 6
        put(helpButton,narrow || !tools.help ? 0 : 53,7)
        x += 6
        put(open,unit)
        dividers.append(x)
        let left = start-x-6
        let reserved:CGFloat = tools.source ? 166 : 0
        let volWidth:CGFloat = tools.level ? min(104,max(0,left-unit-reserved)) : 0
        let soundWidth:CGFloat = tools.source ? min(214,left-unit-volWidth) : 0
        put(sounds,soundWidth)
        if tools.source { dividers.append(x) }
        let slideWidth = volWidth >= 48 ? volWidth : 0
        x += max(0,start-x-unit-slideWidth-8)
        put(mute,unit); put(volume,slideWidth,10)
        let available = Int(floor((w-end-5)/unit))
        let fixed = 2 + [tools.repeatMode,tools.practice,tools.zoom,tools.expand].filter { $0 }.count
        let hands = tools.hands && showHands && available >= fixed+2
        let labels = tools.labels && available > fixed+(hands ? 2 : 0)
        let count = fixed+(hands ? 2 : 0)+(labels ? 1 : 0)
        x = w-5-CGFloat(count)*unit
        put(repeatButton,tools.repeatMode ? unit : 0)
        put(practice,tools.practice ? unit : 0)
        put(low,hands ? unit : 0); put(high,hands ? unit : 0)
        dividers.append(x)
        put(tracks,unit)
        put(names,labels ? unit : 0)
        put(zoom,tools.zoom ? unit : 0)
        put(options,unit)
        if tools.expand { dividers.append(x) }
        put(expand,tools.expand ? unit : 0)
        seek.frame = NSRect(x:0,y:tools.bottom ? 0 : h,width:w,height:32)
        seek.isHidden = !tools.timeline
        needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        let h = Self.strip
        NSRect(x:0,y:toolY,width:bounds.width,height:h).headerBand()
        for x in dividers {
            NSRect(x:x,y:toolY,width:1,height:h).line(NSColor(white:0,alpha:0.18))
            NSRect(x:x+1,y:toolY,width:1,height:h).line(NSColor(white:1,alpha:0.12))
        }
    }
}
