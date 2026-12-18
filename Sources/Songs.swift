import AppKit

enum PlayMode: Int, CaseIterable {
    case automatic, guided, slow, full
    var name: String {
        switch self {
        case .automatic: return "自动演奏"
        case .guided: return "旋律练习"
        case .slow: return "慢速练习"
        case .full: return "原速练习"
        }
    }
    var detail: String {
        switch self {
        case .automatic: return "听完整曲目"
        case .guided: return "等你弹对再继续"
        case .slow: return "以 65% 速度练习"
        case .full: return "跟随原曲速度"
        }
    }
}

enum Hands: Int, CaseIterable { case low, high, both }

extension Score {
    var keyboardParts: [Int] {
        parts.indices.filter { parts[$0].keyboard }.sorted { parts[$0].center < parts[$1].center }
    }
    var supportsHands: Bool {
        (1...2).contains(parts.count) && parts.allSatisfy(\.keyboard)
    }
    func name(for hands:Hands) -> String {
        if !supportsHands { return "所有声部" }
        switch hands {
        case .low: return splitByPitch ? "低音" : "左手"
        case .high: return splitByPitch ? "高音" : "右手"
        case .both: return "双手"
        }
    }
}

extension Mix {
    mutating func select(_ hands:Hands, in score:Score) {
        playLow = true; playHigh = true
        for i in parts.indices {
            parts[i].solo = false
            parts[i].muted = false
            if parts[i].volume == 0 { parts[i].volume = 1 }
        }
        guard score.supportsHands, hands != .both else { return }
        if score.splitByPitch {
            playLow = hands == .low
            playHigh = hands == .high
        } else {
            parts[score.keyboardParts[hands == .low ? 1 : 0]].muted = true
        }
    }
    func hands(in score:Score) -> Hands? {
        guard score.supportsHands else { return .both }
        let ids = score.keyboardParts
        let lo = audible(ids[0],soloActive:solos) && playLow
        let hi = audible(ids[ids.count-1],soloActive:solos) && playHigh
        if lo && hi { return .both }
        return lo ? .low : (hi ? .high : nil)
    }
}

private final class OptionTile: NSButton {
    var label = "" { didSet { setAccessibilityLabel(label); needsDisplay = true } }
    var hint = ""
    var badge: NSColor?
    var picked = false { didSet { needsDisplay = true } }
    var glyph = ""
    var invoke: (() -> Void)?
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    init() {
        super.init(frame:.zero)
        isBordered = false; title = ""
        imagePosition = .noImage; focusRingType = .none
        setButtonType(.momentaryChange)
        refusesFirstResponder = true
        target = self; action = #selector(run)
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func run() { invoke?() }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect:bounds,options:[.activeInKeyWindow,.mouseEnteredAndExited,.inVisibleRect],owner:self,userInfo:nil)
        tracking = t; addTrackingArea(t); super.updateTrackingAreas()
    }
    override func mouseEntered(with event:NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event:NSEvent) { hover = false; needsDisplay = true }
    override func draw(_ dirtyRect:NSRect) {
        let r = bounds.insetBy(dx:0.5,dy:0.5)
        r.controlFace(selected:picked,pressed:isHighlighted,hovered:hover,enabled:isEnabled)
        if picked {
            drawSymbol("checkmark",in:.init(x:r.maxX-24,y:5,width:18,height:16),size:11,color:Paint.headerText,weight:.bold)
        }
        let foreground = picked ? Paint.headerText : (isEnabled ? Paint.primary : Paint.soft)
        let compact = r.height < 69 || r.width < 104
        let size:CGFloat = compact ? 14 : 16
        if !glyph.isEmpty {
            let offset = compact ? 0 : 13
            if !compact { drawSymbol(glyph,in:.init(x:0,y:r.midY-24,width:bounds.width,height:23),size:18,color:foreground) }
            drawLabel(label,bounds.offsetBy(dx:0,dy:CGFloat(offset)),size,foreground,.medium,align:.center)
        } else {
            let center = r.midY-(compact ? 8 : 10)
            let labelWidth = CGFloat(label.count)*size
            if let badge {
                NSRect(x:r.midX-labelWidth/2-9,y:center-4,width:9,height:9).roundFill(badge,radius:4.5)
            }
            drawLabel(label,.init(x:badge == nil ? 0 : 6,y:center-11,width:bounds.width,height:22),size,foreground,.semibold,align:.center)
            drawLabel(hint,.init(x:0,y:r.midY+(compact ? 0 : 4),width:bounds.width,height:20),compact ? 11 : 13,
                      picked ? Paint.headerText : (isEnabled ? Paint.secondary : Paint.soft),.regular,align:.center,mono:true)
        }
    }
}

private final class SongTab: NSButton {
    var current = false { didSet { needsDisplay = true } }
    var invoke:(() -> Void)?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    init(_ text:String) {
        super.init(frame:.zero)
        title = text; isBordered = false; focusRingType = .none
        target = self; action = #selector(run)
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func run() { invoke?() }
    override func draw(_ dirtyRect:NSRect) {
        bounds.line(current || isHighlighted ? Paint.blue : Paint.base)
        NSRect(x:0,y:bounds.height-1,width:bounds.width,height:1).line(Paint.border)
        let icon = ["曲目信息":"music.note.list","最近打开":"clock","同一文件夹":"folder","示范曲":"pianokeys"][title] ?? "music.note"
        drawSymbol(icon,in:.init(x:13,y:0,width:20,height:bounds.height),size:14,color:current ? Paint.headerText : isEnabled ? Paint.secondary : Paint.soft)
        drawLabel(title,.init(x:43,y:0,width:bounds.width-48,height:bounds.height),14,
                  current || isHighlighted ? Paint.headerText : (isEnabled ? Paint.primary : Paint.secondary.withAlphaComponent(0.65)),.medium)
    }
}

private final class SongList: Flipped {
    typealias Entry = (file:URL, title:String, detail:String)
    var entries = [Entry]()
    var current:URL?
    var onSelect:((URL)->Void)?
    var emptyLabel = ""
    let height:CGFloat = 48
    private var hover:Int?
    private var tracking:NSTrackingArea?

    func set(_ entries:[Entry], current:URL?, empty:String) {
        self.entries = entries; self.current = current
        emptyLabel = empty; hover = nil
        frame.size.height = max(60,height * CGFloat(entries.count))
        scroll(.zero)
        needsDisplay = true
        setAccessibilityLabel("曲目列表，共 \(entries.count) 首")
    }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect:bounds,options:[.activeInKeyWindow,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect],owner:self,userInfo:nil)
        tracking = t; addTrackingArea(t); super.updateTrackingAreas()
    }
    private func row(_ event:NSEvent) -> Int { Int(floor(convert(event.locationInWindow,from:nil).y/height)) }
    override func mouseMoved(with event:NSEvent) { hover = row(event); needsDisplay = true }
    override func mouseExited(with event:NSEvent) { hover = nil; needsDisplay = true }
    override func mouseDown(with event:NSEvent) {
        let i = row(event)
        guard entries.indices.contains(i) else { return }
        onSelect?(entries[i].file)
    }
    override func draw(_ dirtyRect:NSRect) {
        if entries.isEmpty {
            drawLabel(emptyLabel,.init(x:24,y:12,width:bounds.width-48,height:40),15,Paint.secondary)
            return
        }
        let lo = max(0,Int(floor(dirtyRect.minY/height)))
        let hi = min(entries.count,Int(ceil(dirtyRect.maxY/height)))
        guard lo < hi else { return }
        for i in lo..<hi {
            let (file,title,detail) = entries[i]
            let box = CGRect(x:0,y:height*CGFloat(i),width:bounds.width,height:height)
            let selected = file == current
            let ink = selected ? Paint.headerText : Paint.primary
            let bg = selected ? Paint.blue : NSColor(white:1,alpha:hover == i ? 0.13 : (i%2 == 0 ? 0.05 : 0.015))
            box.line(bg)
            drawSymbol(selected ? "checkmark.circle.fill" : "music.note",
                       in:box.insetBy(dx:6,dy:4).divided(atDistance:42,from:.minXEdge).slice,size:17,color:selected ? ink : Paint.accent)
            drawLabel(title,.init(x:54,y:box.minY,width:box.width-222,height:height),16,ink,.medium)
            drawLabel(detail,.init(x:box.maxX-160,y:box.minY,width:132,height:height),13,
                      selected ? ink : Paint.secondary,align:.right)
            NSRect(x:0,y:box.maxY-1,width:box.width,height:1).line(Paint.border.withAlphaComponent(0.48))
        }
    }
}

final class SongHub: Flipped {
    let open = Pill("","打开 MIDI",style:.tag,help:"打开 MIDI 文件（⌘O）")
    let resume = Pill("","继续",style:.tag,help:"回到播放器（Esc）")
    var onMode:((PlayMode,Hands)->Void)?
    var onMixer:(()->Void)?
    var onFile:((URL)->Void)?
    var onSeek:((Double)->Void)?
    private let tiles = (0..<11).map { _ in OptionTile() }
    private let tabs = ["曲目信息","最近打开","同一文件夹","示范曲"].map { SongTab($0) }
    private let scroll = NSScrollView()
    private let list = SongList()
    private var score:Score?
    private var file:URL?
    private var demos = [URL]()
    private var position = 0.0
    private var mode:PlayMode = .automatic
    private var hands:Hands?
    private var source = ""
    private var tab = 0
    private var palette = VisualSettings()
    private var overview = NSRect.zero
    private var cells = [NSRect]()
    private var folderTicket = 0
    private var sectionY:CGFloat { max(254, min(344, round(bounds.height*0.43))) }
    private var sectionHeight:CGFloat { bounds.height >= 655 ? 48 : 40 }
    private var sideWidth:CGFloat { bounds.width >= 960 ? 178 : 135 }
    private let top = Paint.strip

    override init(frame:NSRect) {
        super.init(frame:frame)
        [open,resume,scroll].forEach { addSubview($0) }
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = list
        scroll.isHidden = true
        list.onSelect = { [weak self] url in self?.onFile?(url) }
        for (i,t) in tabs.enumerated() {
            t.invoke = { [weak self] in self?.selectTab(i) }
            addSubview(t)
        }
        for (i,option) in tiles.enumerated() {
            addSubview(option)
            option.invoke = { [weak self] in
                guard let self else { return }
                if i == 1 { onMixer?() }
                else if i == 0 { onMode?(.automatic,.both) }
                else if let mode = PlayMode(rawValue:1+(i-2)/3), let hands = Hands(rawValue:(i-2)%3) {
                    onMode?(mode,hands)
                }
            }
        }
        tiles[0].label = "观看与聆听"; tiles[0].glyph = "play.fill"
        tiles[1].label = "音轨与乐器"; tiles[1].glyph = "slider.horizontal.3"
    }
    required init?(coder:NSCoder) { fatalError() }

    func configure(_ score:Score,file:URL,demos:[URL],mode:PlayMode,hands:Hands?,source:String,
                   position:Double,look:VisualSettings) {
        self.score = score; self.file = file; self.demos = demos
        self.mode = mode; self.hands = hands; self.source = source; self.position = position
        palette = look
        let separate = score.supportsHands
        var totals = [0,0,0]
        if separate {
            for n in score.notes { totals[score.colorIndex(n)] += 1 }
        }
        totals[2] = score.notes.count
        let hasMelody = score.parts.contains { !$0.drums }
        tiles[0].picked = mode == .automatic
        for i in 2..<tiles.count {
            let item = tiles[i], hand = Hands(rawValue:(i-2)%3)!
            let type = PlayMode(rawValue:1+(i-2)/3)!
            item.isHidden = !separate && hand != .both
            item.isEnabled = totals[hand.rawValue] > 0 && (type != .guided || hasMelody)
            item.picked = mode == type && hands == hand
            item.label = score.name(for:hand)
            item.badge = hand == .both ? nil : NSColor(look.color(hand.rawValue))
            let count = type == .guided && hand == .both ? score.parts.filter { !$0.drums }.reduce(0) { $0 + $1.count } : totals[hand.rawValue]
            item.hint = count > 0 ? "\(count) 音符" : "无音符"
            item.setAccessibilityLabel(type.name + " · " + item.label + " · " + item.hint)
            item.toolTip = type.detail + "  ·  " + item.label
        }
        tabs[2].isEnabled = !demos.contains(file)
        selectTab(0)
        needsDisplay = true
        needsLayout = true
    }

    private func selectTab(_ i:Int) {
        guard tabs.indices.contains(i), tabs[i].isEnabled else { return }
        folderTicket += 1
        let ticket = folderTicket
        tab = i
        for (j,t) in tabs.enumerated() { t.current = j == i }
        scroll.isHidden = i == 0
        needsDisplay = true
        switch i {
        case 1:
            let urls = NSDocumentController.shared.recentDocumentURLs.filter { FileManager.default.isReadableFile(atPath:$0.path) }
            list.set(urls.map { ($0,$0.deletingPathExtension().lastPathComponent,$0.deletingLastPathComponent().lastPathComponent) },
                     current:file,empty:"拖入或打开一首 MIDI，最近播放的曲目会显示在这里。")
        case 2:
            guard let file else { return }
            let folder = file.deletingLastPathComponent()
            list.set([],current:file,empty:"正在读取文件夹…")
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                let urls = (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.isRegularFileKey],
                    options:[.skipsHiddenFiles]))?.filter {
                        ["mid","midi","rmi"].contains($0.pathExtension.lowercased()) &&
                        (try? $0.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true
                    }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending } ?? []
                let entries = urls.map { ($0,$0.deletingPathExtension().lastPathComponent,$0.pathExtension.uppercased()) }
                DispatchQueue.main.async { [weak self] in
                    guard let self, folderTicket == ticket, !isHidden else { return }
                    list.set(entries,current:file,empty:"此文件夹中没有可读取的 MIDI。")
                }
            }
        case 3:
            guard demos.count == 2 else { return }
            list.set([(demos[0],"微光练习曲","双手钢琴"),(demos[1],"林间小夜曲","五声部合奏")],current:file,empty:"")
        default: break
        }
    }

    override func layout() {
        super.layout()
        open.frame = NSRect(x:8,y:7,width:104,height:34)
        resume.frame = NSRect(x:bounds.width-78,y:7,width:70,height:34)
        let pad = max(15,min(110,bounds.width*0.065))
        let gap = max(14,min(55,round(bounds.width*0.032)))
        let w = floor((bounds.width-2*pad-3*gap)/4)
        let inset = (bounds.width-4*w-3*gap)/2
        let topY = top + (bounds.height >= 632 ? 66 : 53)
        let block = floor((sectionY-topY-20)/2)
        cells.removeAll(keepingCapacity:true)
        for col in 0..<4 {
            let x = inset+CGFloat(col)*(w+gap)
            let r = NSRect(x:x,y:topY,width:w,height:block)
            cells.append(r)
            if col == 0 {
                tiles[0].frame = r
                tiles[1].frame = r.offsetBy(dx:0,dy:block+5)
            } else {
                let i = 2+(col-1)*3
                let half = (w-5)/2
                tiles[i].frame = NSRect(x:x,y:topY,width:half,height:block)
                tiles[i+1].frame = tiles[i].frame.offsetBy(dx:half+5,dy:0)
                tiles[i+2].frame = tiles[i].isHidden ? NSRect(x:x,y:topY,width:w,height:2*block+5) : r.offsetBy(dx:0,dy:block+5)
            }
        }
        let y = sectionY+sectionHeight
        let tabHeight = min(50,max(38,floor((bounds.height-y)/4)))
        for (i,t) in tabs.enumerated() {
            t.frame = NSRect(x:0,y:y+CGFloat(i)*tabHeight,width:sideWidth,height:tabHeight)
        }
        let region = NSRect(x:sideWidth,y:y,width:max(1,bounds.width-sideWidth),height:max(1,bounds.height-y))
        scroll.frame = region
        list.frame.size.width = scroll.contentSize.width
        let chartWidth = round(region.width*0.45)
        let chartHeight = min(278,region.height-44)
        overview = NSRect(x:region.maxX-chartWidth-24,y:y+22,width:chartWidth,height:chartHeight)
        needsDisplay = true
    }

    override func mouseDown(with event:NSEvent) {
        let p = convert(event.locationInWindow,from:nil)
        if tab == 0, let score,overview.contains(p) {
            onSeek?((p.x-overview.minX)/overview.width*score.duration)
        }
    }

    private func drawOverview(_ score:Score) {
        let r = overview
        guard r.width > 0, r.height > 0 else { return }
        r.roundFill(Paint.base,radius:Paint.radius)
        for i in 1..<8 {
            NSRect(x:r.minX+round(r.width*CGFloat(i)/8),y:r.minY,width:1,height:r.height).line(Paint.border)
        }
        let chart = r.insetBy(dx:4,dy:6)
        let span = max(12,score.keyRange.count)
        let scale = chart.width/max(0.001,score.duration)
        let unit = chart.height/CGFloat(span)
        let skip = max(1,score.notes.count/8500)
        let colors = (0..<8).map { NSColor(palette.color($0)) }
        for i in stride(from:0,to:score.notes.count,by:skip) {
            let n = score.notes[i]
            let px = chart.minX + n.start*scale
            let py = chart.minY + CGFloat(score.keyRange.upperBound-n.pitch)*unit
            NSRect(x:px,y:py,width:max(1.3,(n.end-n.start)*scale),height:max(1.1,unit*0.9)).line(colors[score.colorIndex(n)])
        }
        let x = chart.minX + position*scale
        NSRect(x:x,y:r.minY,width:1.75,height:r.height).line(.white)
        r.outline(Paint.border,radius:Paint.radius)
    }

    override func draw(_ dirtyRect:NSRect) {
        bounds.line(Paint.base)
        guard let score else { return }
        let w = bounds.width
        let band = NSRect(x:0,y:sectionY,width:w,height:sectionHeight)
        NSRect(x:0,y:0,width:w,height:top).headerBand()
        drawLabel(score.title,NSRect(x:130,y:0,width:w-260,height:top),21,Paint.headerText,.medium,align:.center)
        for (i,r) in cells.enumerated() {
            let mode = PlayMode(rawValue:i)!
            let small = bounds.height < 632 || w < 940
            drawLabel(mode.name,.init(x:r.minX,y:r.minY-(small ? 46 : 54),width:r.width,height:25),
                      small ? 17 : 20,Paint.primary,.semibold,align:.center)
            drawLabel(mode.detail,.init(x:r.minX,y:r.minY-(small ? 24 : 30),width:r.width,height:21),
                      small ? 12 : 14,Paint.secondary,.regular,align:.center)
        }
        band.headerBand()
        let heading = mode.name + (mode == .automatic ? "" : hands.map { "  ·  " + score.name(for:$0) } ?? "")
        drawLabel(heading,band,20,Paint.headerText,.medium,align:.center)
        NSRect(x:sideWidth,y:band.maxY,width:w-sideWidth,height:bounds.height-band.maxY).line(Paint.panel)
        guard tab == 0 else { return }
        let x = sideWidth+24
        let infoWidth = overview.minX-x-20
        let y = band.maxY+18
        let spacing = max(24,min(36,floor((bounds.height-y-24)/5)))
        let small = spacing < 30 || infoWidth < 390
        let meter = score.tempo.meter(at:0)
        let bpm = Int(score.tempo.bpm(at:0).rounded())
        let summary = "\(clockString(score.duration))    ·    \(bpm) BPM    ·    \(meter.numerator)/\(meter.denominator)    ·    \(score.grid.last?.measure ?? 1) 小节"
        let details = "\(score.parts.count) 个声部    ·    \(score.notes.count) 个音符    ·    \(noteName(score.keyRange.lowerBound)) – \(noteName(score.keyRange.upperBound))"
        let foot = mode == .guided ? "按琴键上的圆点弹奏和弦，弹齐后继续。" : "点按右侧曲谱可跳到相应位置。"
        for (i,s) in [score.title,summary,details,source,foot].enumerated() {
            let size:CGFloat = i == 0 ? (small ? 17 : 21) : (small ? 13 : 15)
            drawLabel(s,.init(x:x,y:y+CGFloat(i)*spacing,width:infoWidth,height:spacing),size,i == 4 ? Paint.secondary : Paint.primary,
                      i == 0 ? .semibold : .regular,mono:true)
        }
        drawOverview(score)
    }
}
