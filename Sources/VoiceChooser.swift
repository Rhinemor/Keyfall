import AppKit

// Two independently scrollable columns keep the entire factory and GM catalog
// within one click of the player, with no global source change while browsing.
final class VoiceChooser: Flipped {
    let close = Pill("xmark",style:.tool,help:"收起音色选择")
    let chooseFolder = Pill("folder","选择音色库",help:"选择本机或外置磁盘中的 Logic Pro Library.bundle")
    let showTracks = Pill("slider.horizontal.3","音轨",help:"逐轨选择乐器")
    private let families = NSScrollView()
    private let items = NSScrollView()
    private let categoryView = Flipped()
    private let voiceView = Flipped()
    private let auto = [Pill("","Logic 优先",style:.small,help:"优先使用 Logic Pro，缺少的乐器由内置 GM 补齐"),
                        Pill("","仅用 GM",style:.small,help:"只用内置 GM 乐器"),
                        Pill("","仅用 Logic",style:.small,help:"只用 Logic Pro，缺少的乐器以其它原版采样近似替代")]
    private let restore = Pill("arrow.counterclockwise","恢复此声部的自动配器",style:.small,help:"按 MIDI 中的乐器编号配器")
    private let banks = [Pill("","Logic Pro",style:.small,help:"浏览本机 Logic Pro 乐器"),
                         Pill("","内置 GM",style:.small,help:"浏览内置通用乐器")]
    private var categories = [Pill]()
    private var choices = [Pill]()
    private var family:Family = .piano
    private var bank = 0
    private var collections = [[Voice](),Voice.general]
    private var title = "旋律乐器"
    private var active:Voice?
    private var details = ""
    private(set) var part:Int?
    var onMode:((SoundSource)->Void)?
    var onVoice:((Voice,Int?)->Void)?
    private let start:CGFloat = 186
    private let catWidth:CGFloat = 108

    override init(frame:NSRect) {
        super.init(frame:frame)
        [close,chooseFolder,showTracks,restore].forEach { addSubview($0); $0.size = 12 }
        for (i,p) in auto.enumerated() {
            addSubview(p)
            p.onClick = { [weak self] in if let mode = SoundSource(rawValue:i) { self?.onMode?(mode) } }
        }
        for (i,p) in banks.enumerated() {
            addSubview(p)
            p.onClick = { [weak self] in
                guard let self else { return }
                bank = i
                reloadCategories()
            }
        }
        for (scroller,content) in [(families,categoryView),(items,voiceView)] {
            addSubview(scroller)
            scroller.drawsBackground = false
            scroller.hasVerticalScroller = true
            scroller.autohidesScrollers = true
            scroller.scrollerStyle = .overlay
            scroller.documentView = content
            scroller.borderType = .noBorder
        }
    }

    required init?(coder:NSCoder) { fatalError() }

    func configure(_ score:Score,voices:[Voice],library:LogicLibrary,source:SoundSource,part:Int?) {
        self.part = part
        collections[0] = library.voices
        let automatic = score.parts.map { library.selection(program:$0.program,source:source) }
        let targets = score.parts.indices.filter { !score.parts[$0].drums }
        let selected = (targets.isEmpty ? Array(voices.indices) : targets).map { voices[$0] }
        active = part.map { voices[$0] } ?? (Set(selected).count == 1 ? selected.first : nil)
        title = part.map { score.parts[$0].title } ?? (targets.isEmpty ? "所有声部" : "所有旋律声部")
        details = active.map { $0.sourceLabel+"  ·  "+$0.displayName } ?? "按声部配器"
        for (i,p) in auto.enumerated() {
            p.isHidden = part != nil
            p.isEnabled = i != 2 || !library.voices.isEmpty
            p.active = i == source.rawValue && automatic == voices
        }
        restore.isHidden = part == nil
        if let part {
            let item = automatic[part]
            restore.caption = "自动  ·  "+item.displayName
            restore.active = active == item
            restore.onClick = { [weak self] in self?.onVoice?(item,part) }
        }
        banks[0].caption = "Logic Pro  ·  \(library.voices.count)"
        banks[1].caption = "内置 GM  ·  \(Voice.general.count)"
        banks[0].isEnabled = !library.voices.isEmpty
        banks[0].toolTip = library.voices.isEmpty ? "选择音色库以启用本机乐器" : library.root.path
        bank = library.voices.isEmpty || active?.gmProgram != nil || (active == nil && source == .portable) ? 1 : 0
        family = active?.family ?? .piano
        reloadCategories()
        needsDisplay = true
    }

    private func reloadCategories() {
        for (i,p) in banks.enumerated() { p.active = bank == i }
        categories.forEach { $0.removeFromSuperview() }; categories = []
        let available = Family.allCases.filter { f in collections[bank].contains { $0.family == f } }
        if !available.contains(family), let first = available.first { family = first }
        for f in available {
            let p = Pill("",f.rawValue,style:.small,help:f.rawValue)
            p.onClick = { [weak self] in self?.family = f; self?.reloadChoices() }
            categoryView.addSubview(p)
            categories.append(p)
        }
        reloadChoices()
        needsLayout = true
        layoutSubtreeIfNeeded()
        if let p = categories.first(where:{ $0.active }) { categoryView.scrollToVisible(p.frame) }
    }
    private func reloadChoices() {
        for p in categories { p.active = p.caption == family.rawValue }
        choices.forEach { $0.removeFromSuperview() }; choices = []
        for v in collections[bank] where v.family == family {
            let suffix = v.gmProgram.map { $0 == 128 ? "通道 10" : "GM "+String(format:"%03d",$0+1) } ?? v.displayName
            let p = Pill("",v.label,style:.voice,help:v.label+"  ·  "+suffix)
            p.subtitle = suffix
            p.active = active == v
            p.size = 11
            p.setAccessibilityLabel(v.label+"，"+v.sourceLabel+(p.active ? "，已选择" : ""))
            p.onClick = { [weak self] in
                guard let self else { return }
                onVoice?(v,part)
            }
            voiceView.addSubview(p)
            choices.append(p)
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
        voiceView.scroll(.zero)
        if let p = choices.first(where:{ $0.active }) { voiceView.scrollToVisible(p.frame) }
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height, space = (w-34)/3
        close.frame = .init(x:w-44,y:0,width:44,height:Paint.strip)
        for (i,p) in auto.enumerated() { p.frame = .init(x:12+CGFloat(i)*(space+5),y:79,width:space,height:31) }
        restore.frame = .init(x:12,y:79,width:w-24,height:31)
        let half = (w-29)/2
        for (i,p) in banks.enumerated() { p.frame = .init(x:12+CGFloat(i)*(half+5),y:143,width:half,height:32) }
        families.frame = .init(x:10,y:start,width:catWidth,height:max(1,h-start-47))
        items.frame = .init(x:catWidth+17,y:start,width:max(1,w-catWidth-27),height:max(1,h-start-47))
        for (buttons,content,scroll) in [(categories,categoryView,families),(choices,voiceView,items)] {
            let step:CGFloat = content === voiceView ? 50 : 34
            content.frame.size = .init(width:scroll.contentSize.width,height:step*CGFloat(buttons.count))
            for (i,p) in buttons.enumerated() {
                p.frame = .init(x:0,y:CGFloat(i)*step,width:max(1,content.bounds.width-3),height:step-3)
            }
        }
        chooseFolder.frame = .init(x:4,y:h-40,width:132,height:34)
        showTracks.frame = .init(x:w-96,y:h-40,width:92,height:34)
    }
    override func draw(_ dirtyRect:NSRect) {
        let w = bounds.width
        drawPanel(bounds,title:title,detail:details)
        drawLabel("自动配器",.init(x:15,y:52,width:w-30,height:26),12,Paint.secondary,.medium)
        drawLabel("手动选择乐器",.init(x:15,y:115,width:w-30,height:26),12,Paint.secondary,.medium)
    }
}
