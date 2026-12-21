import AppKit

enum Sidebar { case mixer, voices, settings, help }

private final class GroupLabel: Flipped {
    var title:String
    var value = "" { didSet { if value != oldValue { needsDisplay = true } } }
    init(_ text:String) { title = text; super.init(frame:.zero); setAccessibilityLabel(text) }
    required init?(coder:NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) {
        drawLabel(title,bounds,12.5,Paint.secondary,.medium)
        drawLabel(value,bounds,12.5,Paint.primary,.semibold,align:.right,mono:true)
    }
}

private final class PanelPage: Flipped {
    struct Row {
        let views:[NSView]
        let top:CGFloat
        let height:CGFloat
    }
    private var rows = [Row]()
    private(set) var height:CGFloat = 0

    func row(_ views:[NSView],size:CGFloat = 32,gap:CGFloat = 5) {
        rows.append(.init(views:views,top:height,height:size))
        height += size+gap
        views.forEach { addSubview($0) }
    }
    @discardableResult func heading(_ title:String) -> GroupLabel {
        height += 5
        let text = GroupLabel(title)
        row([text],size:24,gap:3)
        return text
    }
    override func layout() {
        super.layout()
        for row in rows {
            let count = CGFloat(row.views.count)
            let width = (bounds.width-24-(count-1)*5)/count
            for (i,v) in row.views.enumerated() {
                v.frame = NSRect(x:12+round(CGFloat(i)*(width+5)),y:row.top,width:max(1,floor(width)),height:row.height)
            }
        }
    }
}

private func scrollArea() -> NSScrollView {
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay
    scroll.borderType = .noBorder
    return scroll
}

final class SettingsPane: Flipped {
    let close = Pill("xmark",style:.tool,help:"收起设置（Esc）")
    let reset = Pill("","还原",style:.tag,help:"恢复默认外观和工具栏")
    let keyboard = Pill("pianokeys","选择 MIDI 键盘",style:.filled,help:"外接 MIDI 键盘输入")
    let defaultPlayer = Pill("music.note","设为默认 MIDI 播放器…",style:.filled,help:"双击 .mid 和 .midi 文件时用 Keyfall 打开")
    let practice = Pill("hand.raised","等待跟弹",style:.filled,help:"等待弹对后继续（W）")
    let focus = Pill("viewfinder","专注模式",style:.filled,help:"隐藏工具栏和侧栏（F）")
    let save = Pill("square.and.arrow.up","导出方案",help:"将当前外观存成 JSON 文件")
    let apply = Pill("square.and.arrow.down","导入方案",help:"读取其他 Keyfall 外观方案")
    var onEdit:((VisualSettings)->Void)?
    var onColor:((Int)->Void)?
    var onTab:(()->Void)?
    private let scroll = scrollArea()
    private let tabs = ["显示与练习","外观","工具栏"].map { Pill("",$0,style:.small,help:$0) }
    private var page = 0
    private let pages = [PanelPage(),PanelPage(),PanelPage()]
    private var sync = [(VisualSettings)->Void]()
    private var look = VisualSettings()

    override init(frame:NSRect) {
        super.init(frame:frame)
        [close,reset,scroll,save,apply].forEach { addSubview($0) }
        close.size = 12
        save.size = 12; apply.size = 12
        keyboard.chevron = true
        for (i,p) in tabs.enumerated() {
            p.onClick = { [weak self] in self?.show(i) }
            addSubview(p)
        }
        let a = pages[0], b = pages[1], c = pages[2]
        a.heading("键盘范围")
        a.row(["88 键","适合曲目","128 键"].enumerated().map { index,title in
            option(title,checked:{ $0.range == index },edit:{ $0.range = index })
        })
        slider(a,"预览时长",\.horizon,1.5...12,step:0.1) { String(format:"%.1f 秒",$0) }
        a.heading("标记")
        a.row([toggle("音符名称",\.names),toggle("八度标记",\.showOctaves),toggle("小节线",\.measures)])
        slider(a,"琴键高度",\.keyHeight,0.6...1.5)
        a.heading("演奏与输入")
        a.row([practice,focus])
        a.row([keyboard],size:36)
        a.heading("文件打开方式  ·  .mid / .midi")
        a.row([defaultPlayer],size:36)
        b.heading("配色方案")
        b.row(Skin.presets.map { name,skin in
            option(name,checked:{ $0.skin == skin },edit:{ $0.skin = skin })
        })
        b.heading("点击色块自定义")
        let swatches = Skin.fields.enumerated().map { i,field -> Pill in
            let p = Pill("",field.0,style:.swatch,help:"自定义"+field.0)
            p.onClick = { [weak self] in self?.onColor?(i) }
            sync.append { v in
                let color = v.skin[keyPath:field.1]
                p.dot = NSColor(rgb:color)
                p.setAccessibilityLabel(field.0+String(format:" #%06X",color))
            }
            return p
        }
        for i in stride(from:0,to:swatches.count,by:2) { b.row([swatches[i],swatches[i+1]],size:44) }
        slider(b,"音符宽度",\.noteWidth,0.5...1)
        slider(b,"音符圆角",\.rounding,0...0.5,step:0.005) { "\(Int(round($0*200)))%" }
        slider(b,"击键光晕",\.glow,0...1.6)
        c.heading("工具栏位置")
        c.row([option("顶部",checked:{ !$0.tools.bottom },edit:{ $0.tools.bottom = false }),
               option("底部",checked:{ $0.tools.bottom },edit:{ $0.tools.bottom = true })])
        c.heading("显示的控件")
        let tools = ToolbarOptions.fields.map { title,path in
            option(title,checked:{ $0.tools[keyPath:path] },edit:{ $0.tools[keyPath:path].toggle() })
        }
        for i in stride(from:0,to:tools.count,by:2) { c.row([tools[i],tools[i+1]],size:34) }
        c.heading("小窗口会自动收起放不下的控件。")
        let defaults = Pill("arrow.counterclockwise","恢复默认工具栏",style:.filled,help:"仅还原工具栏，不改变配色")
        defaults.onClick = { [weak self] in self?.edit { $0.tools = ToolbarOptions() } }
        c.row([defaults])
        show(0)
    }
    required init?(coder:NSCoder) { fatalError() }

    private func edit(_ block:(inout VisualSettings)->Void) {
        var next = look; block(&next); look = next
        onEdit?(next)
    }

    private func option(_ title:String, checked:@escaping (VisualSettings)->Bool, edit:@escaping(inout VisualSettings)->Void) -> Pill {
        let p = Pill("",title,style:.small,help:title)
        p.onClick = { [weak self] in self?.edit(edit) }
        sync.append { v in
            p.active = checked(v)
            p.setAccessibilityLabel(title+(p.active ? "，已选" : ""))
        }
        return p
    }
    private func toggle(_ text:String,_ key:WritableKeyPath<VisualSettings,Bool>) -> Pill {
        option(text,checked:{ $0[keyPath:key] },edit:{ $0[keyPath:key].toggle() })
    }

    private func slider(_ container:PanelPage,_ title:String,_ key:WritableKeyPath<VisualSettings,Double>,
                        _ range:ClosedRange<Double>,step:Double=0.01,
                        label:@escaping(Double)->String = { "\(Int(round($0*100)))%" }) {
        let heading = container.heading(title)
        let slider = Slider()
        let delta = range.upperBound - range.lowerBound
        slider.defaultValue = (VisualSettings()[keyPath:key]-range.lowerBound)/delta
        slider.toolTip = title+" · 双击恢复默认值"
        slider.onChange = { [weak self] value in
            let next = ((range.lowerBound+value*delta)/step).rounded()*step
            self?.edit { $0[keyPath:key] = min(range.upperBound,max(range.lowerBound,next)) }
        }
        sync.append { value in
            heading.value = label(value[keyPath:key])
            slider.setAccessibilityLabel(title+"  "+heading.value)
            slider.value = (value[keyPath:key]-range.lowerBound)/delta
        }
        container.row([slider],size:21,gap:2)
    }

    func show(_ index:Int) {
        if page != index { onTab?() }
        page = index
        for (i,p) in tabs.enumerated() { p.active = i == page }
        scroll.documentView = pages[index]
        pages[index].scroll(.zero)
        needsLayout = true
    }
    func configure(_ value:VisualSettings,wait:Bool) {
        look = value
        for f in sync { f(value) }
        practice.active = wait
        practice.caption = wait ? "跟弹已开启" : "等待跟弹"
    }
    func setKeyboard(_ name:String?) {
        keyboard.caption = name ?? "选择 MIDI 键盘"
        keyboard.active = name != nil
        keyboard.setAccessibilityLabel("MIDI 键盘输入，"+(name ?? "关闭"))
    }
    override func layout() {
        super.layout()
        let w = bounds.width,h = bounds.height
        let width = (w-34)/3
        close.frame = .init(x:w-44,y:0,width:44,height:Paint.strip)
        reset.frame = .init(x:w-108,y:7,width:60,height:34)
        for (i,p) in tabs.enumerated() { p.frame = .init(x:12+CGFloat(i)*(width+5),y:60,width:width,height:32) }
        scroll.frame = .init(x:0,y:95,width:w,height:max(1,h-95-Paint.footer))
        let body = pages[page]
        body.frame.size = .init(width:scroll.contentSize.width,height:body.height+12)
        save.frame = .init(x:5,y:h-39,width:w/2-9,height:34)
        apply.frame = .init(x:w/2+4,y:h-39,width:w/2-9,height:34)
    }
    override func draw(_ dirtyRect:NSRect) {
        drawPanel(bounds,title:"设置",detail:"修改会自动保存",actions:122)
    }
}

final class HelpPane: Flipped {
    let close = Pill("xmark",style:.tool,help:"收起帮助（Esc）")
    let settings = Pill("gearshape","打开设置",help:"打开设置（⌘,）")
    private let scroll = scrollArea()
    private let body = PanelPage()
    override init(frame:NSRect) {
        super.init(frame:frame)
        close.size = 12; settings.size = 12
        [scroll,close,settings].forEach { addSubview($0) }
        let guides:[(String,[(String,String)])] = [
            ("播放与曲目",[("打开 MIDI 或拖入窗口","⌘ O"),("曲目与分手练习","⌘ B"),("播放或暂停","空格"),("回到开头","0"),
                         ("跳转 10 秒","←  /  →"),("跳转 1 秒","⇧ + ←  /  →"),("减速或加速","−  /  +"),("恢复原速","1"),("音量与静音","↑ ↓  /  M")]),
            ("循环与练习",[("选取 A–B 区间","⇧ 拖动进度条"),("标记起点与终点","[  /  ]"),("循环开关","L"),("清除循环区间","\\"),
                        ("跟随琴键圆点弹奏","W"),("选择 MIDI 键盘","设置 → 显示与练习")]),
            ("音源与乐器",[("选择乐器","⌘ I"),("逐轨静音、独奏与换乐器","⌘ T"),("优先使用 Logic Pro","⌘ 1"),
                        ("内置通用乐器","⌘ 2"),("仅用 Logic Pro","⌘ 3")]),
            ("显示与外观",[("显示音名","N"),("预览时长","捏合或 ⌘ 滚动"),("专注模式","F"),("切换全屏","⌃ ⌘ F"),
                       ("自定义配色和工具栏","⌘ ,"),("关闭面板或返回","Esc")])
        ]
        for (group,entries) in guides {
            body.heading(group)
            for (title,key) in entries {
                let t = GroupLabel(title); t.value = key
                t.setAccessibilityLabel(title+"  "+key)
                body.row([t],size:22,gap:1)
            }
        }
        scroll.documentView = body
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        close.frame = .init(x:w-44,y:0,width:44,height:Paint.strip)
        scroll.frame = .init(x:0,y:Paint.strip,width:w,height:max(1,h-Paint.strip-Paint.footer))
        body.frame.size = .init(width:scroll.contentSize.width,height:body.height+12)
        settings.frame = .init(x:12,y:h-39,width:w-24,height:34)
    }
    override func draw(_ dirtyRect:NSRect) {
        drawPanel(bounds,title:"操作指南",detail:"播放和练习快捷键")
    }
}
