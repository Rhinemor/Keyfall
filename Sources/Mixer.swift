import AppKit

final class TrackRow: Flipped {
    let patch = Pill("", "", style:.filled,help:"为此音轨选择乐器")
    let mute = Pill("", "M",style:.small,help:"静音")
    let solo = Pill("", "S",style:.small,help:"独奏")
    let level = Slider()
    var color = Paint.accent
    var index = 0
    var detail = ""
    var label = ""
    var selected = false
    var onSelect: ((Int)->Void)?
    var onEdit: ((Int,PartMix)->Void)?
    var onVoice: ((Int,NSView)->Void)?
    var mix = PartMix()
    override init(frame:NSRect) {
        super.init(frame:frame)
        [patch,mute,solo,level].forEach { addSubview($0) }
        patch.chevron = true
        level.defaultValue = 1
        level.toolTip = "音轨力度 · 双击恢复 100%"
        mute.onClick = { [weak self] in
            guard let self else { return }
            mix.muted.toggle()
            if mix.muted { mix.solo = false }
            onEdit?(index,mix)
        }
        solo.onClick = { [weak self] in
            guard let self else { return }
            mix.solo.toggle()
            if mix.solo { mix.muted = false }
            onEdit?(index,mix)
        }
        patch.onClick = { [weak self] in
            guard let self else { return }
            onVoice?(index,patch)
        }
        level.onChange = { [weak self] value in
            guard let self else { return }
            mix.volume = Float(value)
            needsDisplay = true
        }
        level.onFinish = { [weak self] _ in
            guard let self else { return }
            onEdit?(index,mix)
        }
    }
    required init?(coder:NSCoder) { fatalError() }
    override func mouseDown(with event:NSEvent) { onSelect?(index) }
    override func layout() {
        super.layout()
        let w = bounds.width
        patch.frame = NSRect(x:15,y:33,width:w-30,height:30)
        mute.frame = NSRect(x:w-78,y:4,width:28,height:26)
        solo.frame = NSRect(x:w-44,y:4,width:28,height:26)
        level.frame = NSRect(x:15,y:67,width:w-83,height:21)
    }
    override func draw(_ dirtyRect:NSRect) {
        let w = bounds.width
        if selected {
            bounds.roundFill(Paint.blue.withAlphaComponent(0.17),radius:Paint.radius)
            NSRect(x:0,y:5,width:3,height:bounds.height-10).roundFill(Paint.blueLight,radius:1.5)
        }
        NSRect(x:15,y:13,width:8,height:8).roundFill(color,radius:4)
        drawLabel(label,NSRect(x:31,y:4,width:w-116,height:26),13,Paint.primary,.semibold)
        drawLabel("\(Int((mix.volume*100).rounded()))%",NSRect(x:w-62,y:67,width:45,height:21),11,Paint.secondary,.medium,align:.right,mono:true)
        drawLabel(detail,NSRect(x:15,y:89,width:w-30,height:18),10.5,Paint.secondary,.regular,mono:true)
        NSRect(x:15,y:bounds.height-1,width:w-30,height:1).line(Paint.border)
    }
}

final class MixerPane: Flipped {
    let close = Pill("xmark",style:.tool,help:"收起音轨")
    let reset = Pill("","重置",style:.tag,help:"还原自动配器、静音和独奏")
    let scroll = NSScrollView()
    let content = Flipped()
    var score: Score?
    var voices = [Voice]()
    var mix = Mix(count:0)
    var look = VisualSettings()
    var selected = 0
    var onSelect: ((Int)->Void)?
    var onEdit: ((Int,PartMix)->Void)?
    var onVoice: ((Int,NSView)->Void)?
    private var displayed = [Int:TrackRow]()
    private let rowHeight:CGFloat = 114
    private var observer: NSObjectProtocol?

    override init(frame:NSRect) {
        super.init(frame:frame)
        [close,reset,scroll].forEach { addSubview($0) }
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        scroll.documentView = content
        scroll.contentView.postsBoundsChangedNotifications = true
        close.size = 12
        reset.size = 11
        observer = NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,
            object:scroll.contentView,queue:.main) { [weak self] _ in self?.updateRows() }
    }
    required init?(coder:NSCoder) { fatalError() }
    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    override func draw(_ dirtyRect:NSRect) {
        drawPanel(bounds,title:"音轨与乐器",detail:"\(score?.parts.count ?? 0) 个声部",actions:122)
        drawLabel("点按轨名选择试奏乐器",NSRect(x:16,y:bounds.height-Paint.footer,width:bounds.width-24,height:Paint.footer),12,Paint.secondary)
    }
    override func layout() {
        super.layout()
        close.frame = NSRect(x:bounds.width-44,y:0,width:44,height:Paint.strip)
        reset.frame = NSRect(x:bounds.width-108,y:7,width:60,height:34)
        scroll.frame = NSRect(x:5,y:Paint.strip+4,width:bounds.width-10,height:max(0,bounds.height-Paint.strip-Paint.footer-8))
        content.frame.size = CGSize(width:scroll.contentSize.width,height:CGFloat(score?.parts.count ?? 0)*rowHeight)
        updateRows()
    }

    func reload(_ score: Score, voices:[Voice], mix:Mix, look:VisualSettings, selected:Int, resetScroll:Bool = false) {
        self.score = score
        self.voices = voices
        self.mix = mix
        self.look = look
        self.selected = selected
        if resetScroll { content.scroll(.zero) }
        needsLayout = true
        needsDisplay = true
        updateRows()
    }

    private func updateRows() {
        guard !isHidden, let score, voices.count == score.parts.count else { return }
        let visible = scroll.documentVisibleRect
        let first = min(score.parts.count, max(0,Int(visible.minY/rowHeight)-2))
        let end = max(first,min(score.parts.count,Int(visible.maxY/rowHeight)+2))
        for id in Array(displayed.keys) where id < first || id >= end {
            displayed.removeValue(forKey:id)?.removeFromSuperview()
        }
        for i in first..<end {
            let item = score.parts[i]
            let row = displayed[i] ?? TrackRow()
            if displayed[i] == nil {
                displayed[i] = row
                content.addSubview(row)
            }
            row.frame = NSRect(x:1,y:CGFloat(i)*rowHeight,width:max(20,content.bounds.width-2),height:rowHeight)
            row.index = i
            row.onVoice = onVoice
            row.onSelect = onSelect
            row.onEdit = onEdit
            row.color = NSColor(look.color(score.colors[i]))
            row.selected = i == selected
            row.label = item.title
            row.toolTip = "\(item.title)  ·  \(Voice.gm(item.program).label)  ·  \(item.count) 个音符"
            row.detail = "\(voices[i].sourceLabel)    ·    通道 \(item.channel+1)    ·    \(noteName(item.range.lowerBound)) – \(noteName(item.range.upperBound))"
            row.patch.caption = voices[i].label
            row.patch.toolTip = "\(voices[i].sourceLabel)  ·  \(voices[i].name)"
            row.patch.setAccessibilityLabel("为\(item.title)选择音色，当前使用\(voices[i].label)")
            row.mix = mix.parts[i]
            row.mute.active = row.mix.muted
            row.solo.active = row.mix.solo
            row.level.accent = Paint.accent
            row.level.setAccessibilityLabel(item.title+" 的音量")
            row.level.value = CGFloat(row.mix.volume)
            row.needsDisplay = true
        }
    }
}

final class Toast: Flipped {
    var text = "" { didSet { needsDisplay = true } }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect:NSRect) {
        bounds.insetBy(dx:0.5,dy:0.5).roundFill(Paint.bar.withAlphaComponent(0.97),radius:Paint.radius)
        bounds.outline(Paint.border,radius:Paint.radius)
        drawLabel(text,bounds.insetBy(dx:11,dy:0),13,Paint.primary,.medium,align:.center)
    }
}

final class PlayerView: Flipped {
    let bar = PlaybackBar()
    let songs = SongHub()
    let mixer = MixerPane()
    let chooser = VoiceChooser()
    let settings = SettingsPane()
    let helpPane = HelpPane()
    var sidebar: Sidebar? { didSet {
        if oldValue == .settings && sidebar != .settings { settings.onTab?() }
        bar.tracks.active = sidebar == .mixer
        bar.sounds.active = sidebar == .voices
        bar.options.active = sidebar == .settings
        bar.helpButton.active = sidebar == .help
        needsLayout = true
    } }
    private var panels:[(Sidebar,NSView)] { [(.mixer,mixer),(.voices,chooser),(.settings,settings),(.help,helpPane)] }
    let roll: RollView
    let toast = Toast()
    var onDrop: ((URL)->Void)?
    var focus = false { didSet { needsLayout = true } }
    private var highlight = false
    private var toastVersion = 0
    var mixerWidth: CGFloat {
        if focus || sidebar == nil || !songs.isHidden { return 0 }
        return min(Paint.panelWidth,max(322,bounds.width*0.28))
    }
    init(renderer:WaterfallRenderer) {
        roll = RollView(renderer:renderer)
        super.init(frame:.zero)
        [bar,roll,mixer,chooser,settings,helpPane,songs,toast].forEach { addSubview($0) }
        panels.forEach { $0.1.isHidden = true }
        songs.isHidden = true
        toast.isHidden = true
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let barHeight = focus || !songs.isHidden ? 0 : bar.height
        let top:CGFloat = bar.tools.bottom ? 0 : barHeight
        let mw = mixerWidth, rw = bounds.width - mw
        songs.frame = bounds
        bar.isHidden = focus || !songs.isHidden
        roll.isHidden = !songs.isHidden
        let y = bar.tools.bottom ? bounds.height-bar.height : 0
        bar.frame = NSRect(x:0,y:y,width:bounds.width,height:bar.height)
        roll.frame = NSRect(x:0,y:top,width:max(1,rw),height:max(1,bounds.height-barHeight))
        for (page,panel) in panels {
            panel.isHidden = mw == 0 || page != sidebar
            if !panel.isHidden { panel.frame = NSRect(x:rw,y:top,width:mw,height:roll.frame.height) }
        }
        let width = min(rw-30,max(118,ceil((toast.text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:13,weight:.medium)]).width)+43))
        toast.frame = NSRect(x:(rw-width)/2,y:top+16,width:width,height:36)
        roll.needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) { bounds.line(Paint.base) }

    func apply(_ value:VisualSettings) {
        let changedSkin = Paint.skin != value.skin
        Paint.use(value.skin)
        let changedLayout = bar.tools != value.tools
        bar.tools = value.tools
        bar.names.active = value.names
        roll.look = value
        roll.needsDisplay = true
        if changedSkin {
            func refresh(_ view:NSView) {
                view.needsDisplay = true
                for child in view.subviews { refresh(child) }
            }
            refresh(self)
            window?.backgroundColor = Paint.bar
        }
        if changedLayout { needsLayout = true }
    }
    func show(_ text:String, seconds:Double = 1.65) {
        toastVersion += 1
        let version = toastVersion
        toast.text = text
        toast.isHidden = text.isEmpty
        needsLayout = true
        if seconds > 0 {
            DispatchQueue.main.asyncAfter(deadline:.now()+seconds) { [weak self] in
                guard let self, toastVersion == version else { return }
                toast.isHidden = true
            }
        }
    }
    private func droppedURL(_ sender:NSDraggingInfo) -> URL? {
        let objects = sender.draggingPasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL]
        return objects?.first { ["mid","midi","rmi"].contains($0.pathExtension.lowercased()) }
    }
    override func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation {
        if let url = droppedURL(sender) {
            highlight = true
            show("松开以载入  \(url.lastPathComponent)",seconds:0)
            return .copy
        }
        return []
    }
    override func draggingExited(_ sender:NSDraggingInfo?) { if highlight { show(""); highlight = false } }
    override func performDragOperation(_ sender:NSDraggingInfo) -> Bool {
        guard let url = droppedURL(sender) else { return false }
        highlight = false
        onDrop?(url)
        return true
    }
}
