import AppKit
import MetalKit
import UniformTypeIdentifiers
import AVFoundation

@main
final class KeyfallApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        let controller = KeyfallApp()
        app.setActivationPolicy(.regular)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }

    var window: NSWindow!
    var ui: PlayerView!
    var displayLink: CADisplayLink?
    var keyMonitor: Any?
    var defaultPlayerItem: NSMenuItem?
    var changingDefaultPlayer = false
    var audioObserver: NSObjectProtocol?
    let transport = Transport()
    let input = MIDIInput()
    let loader = DispatchQueue(label:"app.keyfall.loading",qos:.userInitiated)
    var ticket: LoadTicket?
    var loading: Bool { ticket != nil }
    var score: Score?
    var url: URL?
    var pendingURL: URL?
    var mix = Mix(count:0)
    var voices = [Voice]()
    var selected = 0
    var look = VisualSettings()
    var library: LogicLibrary!
    var source = SoundSource.automatic
    var speed = 1.0
    var volume:CGFloat = 0.8
    var lastVolume:CGFloat = 0.8
    var waiting = false
    var resumeFromSongs = false
    var returnToMixer = false
    var editingColor:Int?
    var colorObserver:NSObjectProtocol?
    var saveWork:DispatchWorkItem?
    var practiceMode: PlayMode = .automatic
    var markerA:Double?
    var markerB:Double?
    var loop = false
    var cycle: ClosedRange<Double>? {
        guard loop, let score else { return nil }
        return (markerA ?? 0)...(markerB ?? score.duration)
    }
    var dragging = false
    var resumeAfterSeek = false
    var seekToken = 0
    var lastWait = Set<Int>()
    var lastHeaderUpdate = -1.0
    var defaultSong: URL { Bundle.main.url(forResource:"Glimmer",withExtension:"mid")! }
    var ensemble: URL { Bundle.main.url(forResource:"Nocturne",withExtension:"mid")! }
    var defaults: UserDefaults { .standard }

    func applicationDidFinishLaunching(_ notification:Notification) {
        NSApp.appearance = NSAppearance(named:.darkAqua)
        buildMenus()
        do {
            guard let device = MTLCreateSystemDefaultDevice(),
                  let path = Bundle.main.url(forResource:"Waterfall",withExtension:"metal") else {
                throw KeyfallError("当前设备无法启动 Metal 画面。")
            }
            let renderer = try WaterfallRenderer(device:device,shader:path)
            let available = NSScreen.main?.visibleFrame.size ?? CGSize(width:1440,height:880)
            let size = CGSize(width:min(1360,available.width*0.9),height:min(820,available.height*0.89))
            window = NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.miniaturizable,.resizable,.closable],
                              backing:.buffered,defer:false)
            window.title = "Keyfall"
            window.titlebarAppearsTransparent = false
            window.titlebarSeparatorStyle = .none
            window.backgroundColor = Paint.bar
            window.isReleasedWhenClosed = false
            window.contentMinSize = CGSize(width:790,height:490)
            window.collectionBehavior = [.fullScreenPrimary]
            window.tabbingMode = .disallowed
            window.delegate = self
            ui = PlayerView(renderer:renderer)
            window.contentView = ui
            window.center()
            window.setFrameAutosaveName("Keyfall.Main")
            restorePreferences()
            bind()
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(ui.roll)
            NSApp.activate(ignoringOtherApps:true)
            let link = ui.roll.displayLink(target:self,selector:#selector(refresh))
            link.preferredFrameRateRange = CAFrameRateRange(minimum:30, maximum:120, preferred:120)
            link.add(to:.main,forMode:.common)
            link.isPaused = true
            displayLink = link
            load(pendingURL ?? defaultSong)
            pendingURL = nil
        } catch {
            let alert = NSAlert(error:error)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func restorePreferences() {
        let choices = [
            defaults.string(forKey:"logicRoot").map { URL(fileURLWithPath:$0) },
            LogicLibrary.standardURL,
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Logic Pro Library.bundle")
        ].compactMap { $0 }
        let candidate = choices.first { FileManager.default.fileExists(atPath:$0.appendingPathComponent("Plug-In Settings/Sampler").path) }
        library = LogicLibrary(root:candidate ?? LogicLibrary.standardURL)
        source = SoundSource(rawValue:defaults.integer(forKey:"source")) ?? .automatic
        if source == .logic && library.voices.isEmpty { source = .automatic }
        if let saved = defaults.data(forKey:"visualSettings"), let decoded = try? VisualSettings.decode(saved) {
            look = decoded
        } else {
            look.horizon = min(12,max(1.5,defaults.object(forKey:"horizon") as? Double ?? 5))
            look.names = defaults.bool(forKey:"names")
            look.range = max(0,min(2,defaults.integer(forKey:"range")))
            let preset = [0,3,2][max(0,min(2,defaults.integer(forKey:"palette")))]
            if preset != 0 {
                look.skin.left = Skin.presets[preset].1.left
                look.skin.right = Skin.presets[preset].1.right
            }
            look.measures = !defaults.bool(forKey:"hideMeasures")
            look.showOctaves = !defaults.bool(forKey:"hideOctaves")
        }
        let v = min(1.0,max(0,defaults.object(forKey:"volume") as? Double ?? 0.8))
        changeVolume(v)
        ui.apply(look)
    }

    func bind() {
        let bar = ui.bar
        ui.onDrop = { [weak self] url in self?.load(url) }
        bar.open.onClick = { [weak self] in self?.chooseFile() }
        bar.open.onAltClick = { [weak self] in self?.showFiles() }
        bar.home.onClick = { [weak self] in self?.toggleSongs() }
        bar.helpButton.onClick = { [weak self] in self?.guide() }
        bar.zoom.onClick = { [weak self] in self?.zoomMenu() }
        bar.names.onClick = { [weak self] in guard let self else { return }; look.names.toggle(); updateLook() }
        bar.slower.onClick = { [weak self] in guard let self else { return }; setSpeed(speed-0.05) }
        bar.faster.onClick = { [weak self] in guard let self else { return }; setSpeed(speed+0.05) }
        bar.speed.onAltClick = { [weak self] in self?.setSpeed(1) }
        bar.tracks.onClick = { [weak self] in self?.toggleMixer() }
        bar.sounds.onClick = { [weak self] in self?.showSounds() }
        bar.options.onClick = { [weak self] in self?.showSettings() }
        bar.play.onClick = { [weak self] in self?.playPause() }
        bar.back.onClick = { [weak self] in self?.skip(-10) }
        bar.forward.onClick = { [weak self] in self?.skip(10) }
        bar.repeatButton.onClick = { [weak self] in self?.toggleLoop() }
        bar.repeatButton.onAltClick = { [weak self] in self?.loopMenu() }
        bar.speed.onClick = { [weak self] in self?.speedMenu() }
        bar.mute.onClick = { [weak self] in self?.mute() }
        bar.volume.onChange = { [weak self] v in self?.changeVolume(v) }
        bar.expand.onClick = { [weak self] in self?.window.toggleFullScreen(nil) }
        bar.seek.onSeek = { [weak self] t,finished in self?.scrub(t,finish:finished) }
        bar.seek.onRange = { [weak self] a,b in self?.setLoop(a,b) }
        bar.low.onClick = { [weak self] in self?.toggleHand(low:true) }
        bar.high.onClick = { [weak self] in self?.toggleHand(low:false) }
        bar.practice.onClick = { [weak self] in self?.changePractice() }
        bindSongs()
        bindSettings()
        ui.roll.onSeek = bar.seek.onSeek
        ui.roll.onScale = { [weak self] val in self?.setHorizon(val) }
        ui.roll.onKey = { [weak self] p,v in self?.keyInput(p,v) }
        input.onNote = ui.roll.onKey
        input.disconnected = { [weak self] in self?.transport.clearKeys(); self?.ui.settings.setKeyboard(nil); self?.ui.show("MIDI 键盘已断开"); self?.drawNow() }
        ui.mixer.close.onClick = bar.tracks.onClick
        ui.mixer.onSelect = { [weak self] id in
            guard let self, !loading, voices.indices.contains(id) else { return }
            selected = id
            updateMixer()
            ui.show("试奏乐器  ·  \(voices[id].displayName)")
        }
        ui.mixer.onEdit = { [weak self] id,m in
            guard let self, mix.parts.indices.contains(id) else { return }
            guard !loading else { updateMixer(); return }
            mix.parts[id] = m
            changeMix()
        }
        ui.mixer.reset.onClick = { [weak self] in self?.resetMix() }
        ui.mixer.onVoice = { [weak self] index,_ in self?.showChooser(part:index) }
        ui.chooser.close.onClick = { [weak self] in self?.closeChooser() }
        ui.chooser.chooseFolder.onClick = { [weak self] in self?.closeChooser(); self?.chooseLibrary() }
        ui.chooser.showTracks.onClick = { [weak self] in
            guard let self else { return }
            closeChooser()
            if ui.sidebar != .mixer { toggleMixer() }
        }
        ui.chooser.onMode = { [weak self] mode in self?.applySource(mode) }
        ui.chooser.onVoice = { [weak self] voice,part in self?.closeChooser(); self?.assign(voice,part:part) }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, event.window == self.window, self.window.attachedSheet == nil else { return event }
            return self.handle(event) ? nil : event
        }
        transport.onError = { [weak self] message in self?.errorAlert(message) }
        audioObserver = NotificationCenter.default.addObserver(forName:.AVAudioEngineConfigurationChange,object:nil,queue:nil) { [weak self] note in
            guard let engine = note.object as? AVAudioEngine else { return }
            // Leave the engine's notification queue before working with the graph.
            DispatchQueue.main.async { [weak self, weak engine] in
                guard let self, let engine, !loading else { return }
                transport.recoverOutput(engine)
                drawNow()
            }
        }
    }

    func application(_ application:NSApplication, open urls:[URL]) {
        guard let file = urls.first(where: { $0.isFileURL }) else { return }
        guard let ui else { pendingURL = file; return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if !ui.songs.isHidden { closeSongs(play:false) }
        load(file)
    }
    func applicationDidBecomeActive(_ notification:Notification) {
        refreshDefaultPlayer()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification:Notification) {
        saveWork?.cancel()
        persistLook()
        stopColorEdit()
        displayLink?.invalidate()
        ticket?.cancel()
        input.stop()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let audioObserver { NotificationCenter.default.removeObserver(audioObserver) }
        transport.shutdown()
    }
    func windowDidResignKey(_ notification:Notification) { transport.clearKeys(); drawNow() }
    func windowDidEnterFullScreen(_ notification:Notification) { ui.bar.expand.glyph = "arrow.down.right.and.arrow.up.left" }
    func windowDidExitFullScreen(_ notification:Notification) { ui.bar.expand.glyph = "arrow.up.left.and.arrow.down.right" }

    func errorAlert(_ message:String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Keyfall"
        alert.informativeText = message
        alert.addButton(withTitle:"好")
        alert.beginSheetModal(for:window)
    }
}
