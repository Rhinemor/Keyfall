import AppKit

enum Paint {
    static private(set) var blue = NSColor(rgb:0x057EAF)
    static private(set) var blueDark = NSColor(rgb:0x006997)
    static private(set) var blueLight = NSColor(rgb:0x0C8DC6)
    static private(set) var base = NSColor(rgb:0x303133)
    static private(set) var bar = NSColor(rgb:0x242527)
    static private(set) var panel = NSColor(rgb:0x27292C)
    static private(set) var raised = NSColor(rgb:0x3D4044)
    static private(set) var track = NSColor(rgb:0x515459)
    static let border = NSColor(white:1,alpha:0.115)
    static let secondary = NSColor(rgb:0xBEC4CA)
    static let soft = NSColor(rgb:0x92979E)
    static let primary = NSColor(rgb:0xF5F7F9)
    static private(set) var accent = NSColor(rgb:0x7DD4FF)
    static let orange = NSColor(rgb:0xFFBD73)
    static let radius: CGFloat = 5
    static let panelWidth:CGFloat = 358
    static let strip:CGFloat = 48
    static let footer:CGFloat = 44
    static private(set) var headerText = NSColor.white
    static private(set) var skin = Skin.presets[0].1

    static func use(_ next:Skin) {
        guard skin != next else { return }
        skin = next
        let a = NSColor(rgb:next.accent)
        blue = a
        blueDark = a.mixed(with:.black,amount:0.18)
        blueLight = a.mixed(with:.white,amount:0.091)
        headerText = a.ink
        accent = a.mixed(with:.white,amount:0.54)
        let tint = NSColor(rgb:next.lanes)
        let tintAmount:CGFloat = next.lanes == 0x303133 ? 0 : 0.28
        base = NSColor(rgb:0x303133).mixed(with:tint,amount:tintAmount)
        bar = NSColor(rgb:0x242527).mixed(with:tint,amount:tintAmount*0.68)
        panel = NSColor(rgb:0x27292C).mixed(with:tint,amount:tintAmount*0.68)
        raised = NSColor(rgb:0x3D4044).mixed(with:tint,amount:tintAmount)
        track = NSColor(rgb:0x515459).mixed(with:tint,amount:tintAmount)
    }

}

extension NSColor {
    var rgbValue:Int {
        guard let c = usingColorSpace(.sRGB) else { return 0 }
        func byte(_ value:CGFloat) -> Int { min(255,max(0,Int(round(value*255)))) }
        return (byte(c.redComponent)<<16) | (byte(c.greenComponent)<<8) | byte(c.blueComponent)
    }
    var ink:NSColor {
        guard let c = usingColorSpace(.sRGB) else { return .white }
        let luma = c.redComponent*0.24+c.greenComponent*0.65+c.blueComponent*0.11
        return luma > 0.52 ? NSColor(rgb:0x0F1519) : .white
    }
    func mixed(with other:NSColor,amount:CGFloat) -> NSColor {
        guard let a = usingColorSpace(.sRGB),let b = other.usingColorSpace(.sRGB) else { return self }
        return NSColor(srgbRed:a.redComponent*(1-amount)+b.redComponent*amount,
                       green:a.greenComponent*(1-amount)+b.greenComponent*amount,
                       blue:a.blueComponent*(1-amount)+b.blueComponent*amount,alpha:1)
    }
    convenience init(rgb: Int, alpha: CGFloat = 1) {
        self.init(srgbRed:CGFloat(rgb>>16 & 255)/255, green:CGFloat(rgb>>8 & 255)/255,
                  blue:CGFloat(rgb & 255)/255, alpha:alpha)
    }
    convenience init(_ vector: RGBA) {
        self.init(srgbRed:CGFloat(vector.x), green:CGFloat(vector.y), blue:CGFloat(vector.z),alpha:CGFloat(vector.w))
    }
}

extension NSRect {
    func roundFill(_ color: NSColor, radius: CGFloat) {
        color.setFill()
        NSBezierPath(roundedRect:self,xRadius:radius,yRadius:radius).fill()
    }
    func line(_ color: NSColor) {
        color.setFill()
        fill()
    }
    func vertical(_ top: NSColor,_ bottom: NSColor) {
        guard width > 0, height > 0 else { return }
        NSGradient(starting:top,ending:bottom)?.draw(in:self,angle:90)
    }
    func headerBand() { vertical(Paint.blueLight,Paint.blue) }
    func controlFace(selected:Bool,pressed:Bool,hovered:Bool,enabled:Bool,flat:Bool = false) {
        var bg = selected ? Paint.blue : (flat ? .clear : Paint.raised)
        if enabled && (pressed || hovered) {
            if selected { bg = pressed ? Paint.blueDark : Paint.blueLight }
            else if flat { bg = NSColor(white:1,alpha:pressed ? 0.19 : 0.1) }
            else { bg = bg.blended(withFraction:pressed ? 0.18 : 0.09,of:.white) ?? bg }
        }
        if !enabled { bg = bg.withAlphaComponent(flat ? 0 : 0.4) }
        roundFill(bg,radius:Paint.radius)
        if !flat { outline(selected ? Paint.accent.withAlphaComponent(0.65) : Paint.border,radius:Paint.radius) }
    }
    func outline(_ color:NSColor, radius:CGFloat) {
        color.setStroke()
        let p = NSBezierPath(roundedRect:insetBy(dx:0.5,dy:0.5),xRadius:radius,yRadius:radius)
        p.lineWidth = 1
        p.stroke()
    }
}

func drawLabel(_ s:String, _ frame: NSRect, _ size:CGFloat, _ color:NSColor = Paint.primary,
               _ weight:NSFont.Weight = .regular, align:NSTextAlignment = .left, mono:Bool = false) {
    guard frame.width > 0 else { return }
    let f = mono ? NSFont.monospacedDigitSystemFont(ofSize:size,weight:weight) : NSFont.systemFont(ofSize:size,weight:weight)
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byTruncatingTail
    paragraph.alignment = align
    let attr: [NSAttributedString.Key:Any] = [.font:f,.foregroundColor:color,.paragraphStyle:paragraph]
    let h = ceil((s as NSString).size(withAttributes:attr).height)
    (s as NSString).draw(in:NSRect(x:frame.minX,y:round(frame.midY-h/2),width:frame.width,height:h+1),withAttributes:attr)
}

func symbol(_ name:String, size:CGFloat, color:NSColor, weight:NSFont.Weight = .medium) -> NSImage? {
    guard let icon = NSImage(systemSymbolName:name,accessibilityDescription:nil) else { return nil }
    let spec = NSImage.SymbolConfiguration(pointSize:size,weight:weight)
        .applying(NSImage.SymbolConfiguration(paletteColors:[color]))
    return icon.withSymbolConfiguration(spec)
}

func drawSymbol(_ name:String, in rect:NSRect, size:CGFloat, color:NSColor, weight:NSFont.Weight = .medium) {
    guard let icon = symbol(name,size:size,color:color,weight:weight) else { return }
    let imageSize = icon.size
    let target = NSRect(x:round(rect.midX-imageSize.width/2),y:round(rect.midY-imageSize.height/2),
                        width:imageSize.width,height:imageSize.height)
    icon.draw(in:target,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
}

func drawPanel(_ bounds:NSRect,title:String,detail:String? = nil,actions:CGFloat = 52) {
    bounds.line(Paint.panel)
    let w = bounds.width
    NSRect(x:0,y:0,width:w,height:Paint.strip).headerBand()
    NSRect(x:0,y:0,width:1,height:bounds.height).line(NSColor(white:0,alpha:0.3))
    NSRect(x:0,y:bounds.height-Paint.footer,width:w,height:1).line(Paint.border)
    let textWidth = w-16-actions
    if let detail {
        drawLabel(title,.init(x:15,y:3,width:textWidth,height:23),15,Paint.headerText,.semibold)
        drawLabel(detail,.init(x:15,y:24,width:textWidth,height:20),11,Paint.headerText.withAlphaComponent(0.88),.medium)
    } else {
        drawLabel(title,.init(x:15,y:0,width:textWidth,height:Paint.strip),15,Paint.headerText,.semibold)
    }
}

class Flipped: NSView {
    override var isFlipped: Bool { true }
}

final class Pill: NSButton {
    enum Style { case flat, filled, small, tool, nav, tempo, source, tag, voice, swatch }
    var glyph: String { didSet { if glyph != oldValue { needsDisplay = true } } }
    var caption: String { didSet { if caption != oldValue { needsDisplay = true } } }
    var subtitle = "" { didSet { if subtitle != oldValue { needsDisplay = true } } }
    var size: CGFloat = 14
    var style: Style
    var tint: NSColor? { didSet { needsDisplay = true } }
    var dot: NSColor? { didSet { needsDisplay = true } }
    var active = false { didSet { if active != oldValue { needsDisplay = true } } }
    var inactive = false { didSet { if inactive != oldValue { needsDisplay = true } } }
    var chevron = false
    var onClick: (() -> Void)?
    var onAltClick: (() -> Void)?
    private var hover = false
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    init(_ icon: String = "", _ text: String = "", style:Style = .flat, help:String) {
        self.glyph = icon
        self.caption = text
        self.style = style
        super.init(frame:.zero)
        isBordered = false
        title = ""
        imagePosition = .noImage
        focusRingType = .none
        toolTip = help
        setAccessibilityLabel(help)
        target = self
        action = #selector(trigger)
        setButtonType(.momentaryChange)
        refusesFirstResponder = true
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func trigger() {
        if let onAltClick, NSApp.currentEvent?.modifierFlags.contains(.option) == true { onAltClick() }
        else { onClick?() }
    }
    override func rightMouseDown(with event:NSEvent) {
        if let onAltClick { onAltClick() } else { super.rightMouseDown(with:event) }
    }
    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let a = NSTrackingArea(rect:bounds,options:[.activeInKeyWindow,.mouseEnteredAndExited,.inVisibleRect],owner:self,userInfo:nil)
        tracking = a
        addTrackingArea(a)
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event:NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event:NSEvent) { hover = false; needsDisplay = true }
    private func toolbarFace(_ r:NSRect) {
        let over = hover && isEnabled
        let selected = active || isHighlighted
        let text = Paint.headerText.withAlphaComponent(isEnabled ? (inactive ? 0.53 : 1) : 0.42)
        let bg = (Paint.headerText == NSColor.white ? NSColor.black : NSColor.white).withAlphaComponent(selected ? 0.35 : over ? 0.23 : 0.12)
        if style == .nav || style == .tag {
            let path = NSBezierPath()
            let left:CGFloat = style == .nav ? 12 : 0
            let box = r.insetBy(dx:0.5,dy:0.5)
            if style == .nav {
                path.move(to:.init(x:box.minX,y:box.midY))
                path.line(to:.init(x:box.minX+left,y:box.minY))
                path.line(to:.init(x:box.maxX-3,y:box.minY))
                path.line(to:.init(x:box.maxX,y:box.minY+3))
                path.line(to:.init(x:box.maxX,y:box.maxY-3))
                path.line(to:.init(x:box.maxX-3,y:box.maxY))
                path.line(to:.init(x:box.minX+left,y:box.maxY))
                path.close()
            } else { path.appendRoundedRect(box,xRadius:4,yRadius:4) }
            bg.setFill()
            path.fill()
            NSColor(white:1,alpha:0.22).setStroke()
            path.lineWidth = 0.8; path.stroke()
            drawLabel(caption,r.offsetBy(dx:left*0.36,dy:0),15,text,.medium,align:.center)
            return
        }
        if selected || over { bounds.line(bg) }
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 1.6
        shadow.shadowColor = NSColor(white:0,alpha:Paint.headerText == NSColor.white ? 0.48 : 0)
        shadow.shadowOffset = .init(width:0,height:-0.8)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if style == .tempo {
            drawLabel(caption,.init(x:0,y:r.midY-21,width:r.width,height:25),17,text,.medium,align:.center,mono:true)
            drawLabel(subtitle,.init(x:0,y:r.midY+1,width:r.width,height:19),10.5,text,.medium,align:.center,mono:true)
        } else if style == .source && r.width >= 110 {
            if r.width >= 153 {
                drawSymbol(glyph,in:.init(x:6,y:0,width:26,height:bounds.height),size:17,color:text)
            }
            let x:CGFloat = r.width >= 153 ? 39 : 8
            let w = r.width - x - 19
            drawLabel(caption,.init(x:x,y:r.midY-18,width:w,height:20),13.5,text,.semibold)
            drawLabel(subtitle,.init(x:x,y:r.midY,width:w,height:18),11,text.withAlphaComponent(isEnabled ? 0.88 : 0.45),.medium)
            drawSymbol("chevron.down",in:NSRect(x:r.maxX-17,y:r.minY,width:11,height:r.height),size:9,color:text,weight:.bold)
        } else if let dot {
            let c = inactive ? text.withAlphaComponent(0.28) : dot
            NSRect(x:r.midX-5,y:r.midY-15,width:10,height:10).roundFill(c,radius:5)
            drawLabel(caption,.init(x:0,y:r.midY-1,width:r.width,height:19),11,text,.semibold,align:.center)
        } else if !glyph.isEmpty {
            drawSymbol(glyph,in:r,size:size,color:text,weight:.semibold)
        } else {
            drawLabel(caption,r,size,text,.semibold,align:.center)
        }
    }

    override func draw(_ dirtyRect:NSRect) {
        let r = bounds.insetBy(dx:0.5,dy:0.5)
        switch style {
        case .tool,.nav,.tempo,.source,.tag: toolbarFace(r); return
        default: break
        }
        let flat = style == .flat
        let fg: NSColor = !isEnabled || inactive ? Paint.soft : (active ? Paint.headerText : tint ?? Paint.primary)
        r.controlFace(selected:active,pressed:isHighlighted,hovered:hover,enabled:isEnabled,flat:flat)
        if style == .swatch, let dot {
            let square = NSRect(x:10,y:r.midY-11,width:22,height:22)
            square.roundFill(dot,radius:4)
            square.outline(NSColor(white:1,alpha:0.26),radius:4)
            let labelWidth = r.width-42
            drawLabel(caption,.init(x:40,y:r.midY-18,width:labelWidth,height:20),12.5,fg,.medium)
            drawLabel(String(format:"#%06X",dot.rgbValue),.init(x:40,y:r.midY,width:labelWidth,height:18),11,Paint.secondary,.medium,mono:true)
            return
        }
        if style == .voice {
            let width = r.width - (active ? 43 : 23)
            drawLabel(caption,.init(x:11,y:r.midY-18,width:width,height:20),13.5,fg,.semibold)
            drawLabel(subtitle,.init(x:11,y:r.midY,width:width,height:18),11,active ? Paint.headerText : Paint.secondary,.medium)
            if active { drawSymbol("checkmark",in:.init(x:r.maxX-28,y:r.minY,width:20,height:r.height),size:13,color:Paint.headerText,weight:.bold) }
            return
        }
        let fontSize: CGFloat = style == .small ? 12.5 : 13
        let textWidth:CGFloat = caption.isEmpty ? 0 : ceil((caption as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:fontSize,weight:.medium)]).width)
        let iconWidth:CGFloat = dot != nil ? 8 : (glyph.isEmpty ? 0 : size + 3)
        let space:CGFloat = iconWidth > 0 && textWidth > 0 ? 7 : 0
        let arrowWidth:CGFloat = chevron ? 17 : 0
        let width = min(r.width - 6, iconWidth + space + textWidth + arrowWidth)
        var x = r.midX-width/2
        if let dot {
            NSRect(x:x,y:r.midY-3.5,width:7,height:7).roundFill(inactive ? Paint.soft : dot,radius:3.5)
        } else if !glyph.isEmpty {
            let frame = NSRect(x:x + (glyph == "play.fill" ? 1:0),y:r.minY,width:iconWidth,height:r.height)
            drawSymbol(glyph,in:frame,size:size,color:fg,weight:.medium)
        }
        x += iconWidth + space
        if !caption.isEmpty {
            drawLabel(caption, NSRect(x:x,y:r.minY,width:width-iconWidth-space-arrowWidth+2,height:r.height),
                      fontSize,fg,.medium,align:.left,mono:caption.hasSuffix("×"))
        }
        if chevron {
            drawSymbol("chevron.down",in:NSRect(x:r.midX+width/2-9,y:r.minY,width:9,height:r.height),size:9,color:Paint.secondary,weight:.semibold)
        }
    }
}

final class Slider: Flipped {
    var value: CGFloat = 1 { didSet { if oldValue != value { needsDisplay = true } } }
    var track: NSColor?
    var accent: NSColor?
    var onChange: ((CGFloat) -> Void)?
    var onFinish: ((CGFloat) -> Void)?
    var defaultValue: CGFloat = 0.8
    private var dragging = false
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityValue() -> Any? { Double(value) }
    override func accessibilityMinValue() -> Any? { 0.0 }
    override func accessibilityMaxValue() -> Any? { 1.0 }
    override func setAccessibilityValue(_ newValue: Any?) {
        guard let v = (newValue as? NSNumber)?.doubleValue, v.isFinite else { return }
        value = min(1,max(0,v))
        onChange?(value); onFinish?(value)
    }
    override func accessibilityPerformIncrement() -> Bool { setAccessibilityValue(Double(value)+0.05); return true }
    override func accessibilityPerformDecrement() -> Bool { setAccessibilityValue(Double(value)-0.05); return true }

    override func draw(_ dirtyRect:NSRect) {
        let r = bounds.insetBy(dx:5,dy:0)
        let t = NSRect(x:r.minX,y:r.midY-1.8,width:r.width,height:3.6)
        t.roundFill(track ?? Paint.track,radius:2)
        let x = r.minX + r.width*value
        NSRect(x:t.minX,y:t.minY,width:r.width*value,height:t.height).roundFill(accent ?? Paint.accent,radius:2)
        let radius:CGFloat = dragging ? 5.3 : 4.3
        NSRect(x:x-radius,y:t.midY-radius,width:radius*2,height:radius*2).roundFill(.white,radius:radius)
    }
    private func move(_ event:NSEvent) {
        let x = convert(event.locationInWindow,from:nil).x
        value = event.clickCount == 2 ? defaultValue : max(0,min(1,(x-5)/max(1,bounds.width-10)))
        onChange?(value)
    }
    override func mouseDown(with event:NSEvent) { dragging = true; move(event) }
    override func mouseDragged(with event:NSEvent) { move(event) }
    override func mouseUp(with event:NSEvent) { dragging = false; needsDisplay = true; onFinish?(value) }
    override func scrollWheel(with event:NSEvent) {
        guard event.modifierFlags.contains(.option) else { super.scrollWheel(with:event); return }
        value = min(1,max(0,value+event.scrollingDeltaY*0.01))
        onChange?(value)
        onFinish?(value)
    }
}

final class ActionItem: NSMenuItem {
    private var handler: () -> Void
    init(_ title:String, key:String = "", modifiers:NSEvent.ModifierFlags = [.command], checked:Bool = false,
         enabled:Bool = true, _ handler:@escaping () -> Void) {
        self.handler = handler
        super.init(title:title,action:#selector(run),keyEquivalent:key)
        target = self
        if !key.isEmpty { keyEquivalentModifierMask = modifiers }
        if checked { state = .on }
        isEnabled = enabled
    }
    required init(coder:NSCoder) { fatalError() }
    @objc func run() { handler() }
}

extension NSMenu {
    func group(_ title:String) -> NSMenu {
        let child = NSMenu(title:title)
        child.autoenablesItems = false
        let item = NSMenuItem(title:title,action:nil,keyEquivalent:"")
        item.submenu = child
        addItem(item)
        return child
    }
    func heading(_ text:String) {
        let item = NSMenuItem.sectionHeader(title:text)
        addItem(item)
    }
    func display(at view:NSView) {
        autoenablesItems = false
        popUp(positioning:nil,at:NSPoint(x:0,y:view.bounds.maxY+5),in:view)
    }
}
