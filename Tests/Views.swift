import AppKit
import MetalKit
import UniformTypeIdentifiers

@main
struct ViewTests {
    static func main() throws {
        let app = NSApplication.shared
        app.appearance = NSAppearance(named:.darkAqua)
        let res = URL(fileURLWithPath:CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
        let out = URL(fileURLWithPath:CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ".build")
        // Verify the actual packaged document declarations without changing Finder preferences.
        let info = res.lastPathComponent == "Resources" && res.deletingLastPathComponent().lastPathComponent == "Contents"
            ? res.deletingLastPathComponent().appendingPathComponent("Info.plist") : res.appendingPathComponent("Info.plist")
        let plist = try PropertyListSerialization.propertyList(from:Data(contentsOf:info),format:nil) as? [String:Any]
        let docs = plist?["CFBundleDocumentTypes"] as? [[String:Any]] ?? []
        for ext in ["mid","midi"] {
            guard UTType(filenameExtension:ext) == .midi,
                  docs.contains(where: {
                      ($0["LSItemContentTypes"] as? [String])?.contains(UTType.midi.identifier) == true &&
                      ($0["CFBundleTypeExtensions"] as? [String])?.contains(ext) == true &&
                      $0["CFBundleTypeRole"] as? String == "Viewer"
                  }) else { throw KeyfallError("Missing .\(ext) document support") }
        }
        let render = try WaterfallRenderer(device:MTLCreateSystemDefaultDevice()!,shader:res.appendingPathComponent("Waterfall.metal"))
        let view = PlayerView(renderer:render)
        let demos = ["Glimmer.mid","Nocturne.mid"].map{res.appendingPathComponent($0)}
        let win = NSWindow(contentRect:NSRect(x:0,y:0,width:1280,height:720),styleMask:[.borderless],backing:.buffered,defer:false)
        win.contentView = view
        let library = LogicLibrary(bankFolder:res.appendingPathComponent("Banks"))
        let bar = view.bar
        func setup(_ i:Int, at t:Double) throws {
            let score = try Score(data:Data(contentsOf:demos[i]),title:["微光练习曲","林间小夜曲"][i])
            let voices = score.parts.map { library.selection(program:$0.program,source:.automatic) }
            let mix = Mix(count:score.parts.count)
            view.roll.score = score
            view.roll.mix = mix
            view.roll.state = PlayState(position:t,playing:true)
            view.roll.look = VisualSettings()
            bar.speed.subtitle = "\(Int(score.tempo.bpm(at:t).rounded())) BPM"
            bar.seek.load(score); bar.seek.position = t
            bar.showHands = score.supportsHands
            bar.low.dot = NSColor(view.roll.look.color(0))
            bar.high.dot = NSColor(view.roll.look.color(1))
            bar.sourceLabel = voices.first!.sourceLabel
            bar.sounds.caption = i == 0 ? voices.first!.displayName : "\(Set(voices).count) 种乐器"
            bar.sounds.glyph = i == 0 ? "pianokeys" : "music.note.list"
            bar.volume.value = 0.8
            bar.play.glyph = "pause.fill"
            view.mixer.reload(score,voices:voices,mix:mix,look:view.roll.look,selected:0)
            view.songs.configure(score,file:demos[i],demos:demos,mode:.automatic,hands:.both,
                                 source:bar.sourceLabel+"    ·    "+bar.sounds.caption,position:t,look:view.roll.look)
        }
        func arrange(_ w:Int,_ h:Int, songs:Bool = false,mixer:Bool = false) {
            win.setContentSize(NSSize(width:w,height:h))
            view.songs.isHidden = !songs
            view.sidebar = mixer ? .mixer : nil
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
        }
        func capture(_ name:String) throws {
            let size = view.bounds.size
            let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width),pixelsHigh:Int(size.height),
                                          bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                                          bytesPerRow:0,bitsPerPixel:0)!
            bitmap.size = size
            view.cacheDisplay(in:view.bounds,to:bitmap)
            if view.songs.isHidden, let image = render.capture(view.roll.scene(),scale:1) {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)
                image.draw(in:NSRect(origin:NSPoint(x:view.roll.frame.minX,y:size.height-view.roll.frame.maxY),size:view.roll.bounds.size))
                NSGraphicsContext.restoreGraphicsState()
            }
            try bitmap.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name+".png"))
        }
        var triggered = 0
        let menu = NSMenu()
        menu.addItem(ActionItem("测试"){triggered += 1})
        menu.performActionForItem(at:0)
        guard triggered == 1 else { throw KeyfallError("Menu action not delivered") }
        try setup(0,at:29.10)
        for width in stride(from:790,through:1620,by:10) {
            arrange(width,640)
            let controls = bar.subviews.filter { !$0.isHidden }
            for (i,c) in controls.enumerated() {
                if c.frame.minX < 0 || c.frame.maxX > bar.bounds.maxX { throw KeyfallError("Toolbar overflow at \(width) \(c.frame)") }
                for d in controls.prefix(i) where c.frame.intersects(d.frame) {
                    throw KeyfallError("Overlapping controls at \(width): \(c.frame) \(d.frame)")
                }
            }
        }
        arrange(1360,820); try capture("Keyfall")
        arrange(1360,820)
        view.sidebar = .voices
        view.layoutSubtreeIfNeeded()
        let s = view.roll.score!
        let voices = s.parts.map { library.selection(program:$0.program,source:.automatic) }
        view.chooser.configure(s,voices:voices,library:library,source:.automatic,part:nil)
        try capture("Voices")
        view.sidebar = nil
        arrange(1360,820,songs:true); try capture("Songs")
        arrange(790,490); try capture("Small")
        arrange(790,490,songs:true); try capture("SmallSongs")
        arrange(1200,734)
        view.sidebar = .settings
        view.settings.configure(VisualSettings(),wait:false)
        view.layoutSubtreeIfNeeded()
        let button = view.settings.defaultPlayer
        guard button.isEnabled, !button.isHiddenOrHasHiddenAncestor,
              button.frame.width > 200, button.visibleRect.height > 30 else {
            throw KeyfallError("MIDI default player button is not visible")
        }
        try capture("Settings")
        var custom = VisualSettings()
        custom.skin = Skin.presets[2].1
        custom.tools.bottom = true
        custom.tools.zoom = false; custom.tools.expand = false
        custom.keyHeight = 1.15
        custom.noteWidth = 0.875
        custom.names = true
        custom.rounding = 0.35
        custom.glow = 0.65
        let serialized = try JSONEncoder().encode(custom)
        guard try VisualSettings.decode(serialized) == custom else { throw KeyfallError("Appearance round trip failed") }
        var invalid = custom; invalid.keyHeight = 100
        guard (try? VisualSettings.decode(JSONEncoder().encode(invalid))) == nil else { throw KeyfallError("Extreme scale accepted") }
        view.apply(custom)
        bar.low.dot = NSColor(custom.color(0))
        bar.high.dot = NSColor(custom.color(1))
        view.settings.configure(custom,wait:false)
        view.settings.show(1)
        view.layoutSubtreeIfNeeded()
        try capture("Appearance")
        view.settings.show(2)
        view.layoutSubtreeIfNeeded()
        try capture("Toolbar")
        view.sidebar = .help
        view.layoutSubtreeIfNeeded()
        try capture("Help")
        for (i,preset) in Skin.presets.enumerated() {
            custom.skin = preset.1
            custom.tools.timeline = i.isMultiple(of:2)
            custom.tools.bottom = i > 1
            custom.tools.source = i % 2 == 0
            custom.tools.hands = i % 2 == 0
            custom.tools.level = i > 0
            view.apply(custom)
            for w in [790,816,920,940,1024,1130,1160,1290,1390,1512] {
                arrange(w,490)
                let buttons = bar.subviews.filter { !$0.isHidden }
                for (i,c) in buttons.enumerated() {
                    guard bar.bounds.contains(c.frame) else { throw KeyfallError("Control outside toolbar at \(w)") }
                    for d in buttons.prefix(i) where c.frame.intersects(d.frame) {
                        throw KeyfallError("Custom layout overlap at \(w)")
                    }
                }
                guard !bar.frame.intersects(view.roll.frame) else { throw KeyfallError("Roll intersects toolbar") }
            }
        }
        view.apply(VisualSettings())
        try setup(1,at:7.8)
        arrange(1260,740,mixer:true)
        try capture("Ensemble")
        arrange(1032,648,songs:true)
        try capture("EnsembleSongs")
        print("PASS AppKit menu action, toolbar bounds, Metal graphics and player/track/practice page layouts")
    }
}
