import AppKit

extension KeyfallApp {
    func buildMenus() {
        let bar = NSMenu()
        let main = bar.group("Keyfall")
        main.addItem(ActionItem("关于 Keyfall") { [weak self] in self?.about() })
        main.addItem(ActionItem("显示与练习设置…",key:",") { [weak self] in self?.showSettings() })
        let player = ActionItem("设为默认 MIDI 播放器…") { [weak self] in self?.setDefaultPlayer() }
        defaultPlayerItem = player
        main.addItem(player)
        main.addItem(.separator())
        let services = main.group("服务")
        NSApp.servicesMenu = services
        main.addItem(.separator())
        main.addItem(withTitle:"隐藏 Keyfall",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        main.addItem(withTitle:"隐藏其他",action:#selector(NSApplication.hideOtherApplications(_:)),keyEquivalent:"h").keyEquivalentModifierMask = [.option,.command]
        main.addItem(withTitle:"全部显示",action:#selector(NSApplication.unhideAllApplications(_:)),keyEquivalent:"")
        main.addItem(.separator())
        main.addItem(withTitle:"退出 Keyfall",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")

        let file = bar.group("文件")
        file.addItem(ActionItem("曲目与练习方式",key:"b") { [weak self] in self?.toggleSongs() })
        file.addItem(ActionItem("打开 MIDI…",key:"o") { [weak self] in self?.chooseFile() })
        file.addItem(ActionItem("最近打开…",key:"o",modifiers:[.command,.shift]) { [weak self] in self?.showFiles() })
        file.addItem(.separator())
        file.addItem(ActionItem("钢琴示范曲 · 微光练习曲") { [weak self] in guard let self else { return }; load(defaultSong) })
        file.addItem(ActionItem("合奏示范曲 · 林间小夜曲") { [weak self] in guard let self else { return }; load(ensemble) })
        file.addItem(.separator())
        file.addItem(ActionItem("选择 Logic Pro 音色库…") { [weak self] in self?.chooseLibrary() })
        file.addItem(.separator())
        file.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")

        let play = bar.group("播放")
        func shortcut(_ label:String,_ key:String,_ command:@escaping ()->Void) {
            play.addItem(ActionItem(label,key:key,modifiers:[],command))
        }
        shortcut("播放或暂停"," ") { [weak self] in self?.playPause() }
        shortcut("回到开头","0") { [weak self] in self?.seek(0) }
        shortcut("静音","m") { [weak self] in self?.mute() }
        shortcut("等待跟弹","w") { [weak self] in self?.changePractice() }
        play.addItem(.separator())
        shortcut("速度降低 5%","-") { [weak self] in guard let self else { return }; setSpeed(speed-0.05) }
        shortcut("速度提高 5%","=") { [weak self] in guard let self else { return }; setSpeed(speed+0.05) }
        shortcut("恢复原速","1") { [weak self] in self?.setSpeed(1) }
        play.addItem(.separator())
        shortcut("开关循环","l") { [weak self] in self?.toggleLoop() }
        shortcut("设置循环起点","[") { [weak self] in self?.markStart() }
        shortcut("设置循环终点","]") { [weak self] in self?.markEnd() }
        shortcut("清除循环区间","\\") { [weak self] in self?.clearLoop() }

        let audio = bar.group("音源")
        audio.addItem(ActionItem("选择乐器…",key:"i") { [weak self] in self?.showSounds() })
        audio.addItem(.separator())
        for mode in SoundSource.allCases {
            audio.addItem(ActionItem(mode.title,key:String(mode.rawValue+1)) { [weak self] in self?.applySource(mode) })
        }
        audio.addItem(.separator())
        audio.addItem(ActionItem("选择 Logic Pro 音色库…") { [weak self] in self?.chooseLibrary() })
        let view = bar.group("显示")
        view.addItem(ActionItem("自定义外观…",key:",",modifiers:[.command,.shift]) { [weak self] in self?.showSettings(page:1) })
        view.addItem(ActionItem("音轨与乐器",key:"t") { [weak self] in self?.toggleMixer() })
        view.addItem(ActionItem("专注模式",key:"f",modifiers:[]) { [weak self] in self?.focus() })
        view.addItem(ActionItem("音符名称",key:"n",modifiers:[]) { [weak self] in guard let self else { return }; look.names.toggle(); updateLook() })
        view.addItem(.separator())
        view.addItem(ActionItem("切换全屏",key:"f",modifiers:[.control,.command]) { [weak self] in self?.window.toggleFullScreen(nil) })
        let windowMenu = bar.group("窗口")
        windowMenu.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windowMenu.addItem(withTitle:"缩放",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        NSApp.windowsMenu = windowMenu
        let help = bar.group("帮助")
        help.addItem(ActionItem("使用指南") { [weak self] in self?.guide() })
        help.addItem(ActionItem("内置音色许可") {
            if let url = Bundle.main.resourceURL?.appendingPathComponent("Banks/MuseScore_General_License.md") {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        })
        NSApp.mainMenu = bar
    }
    func about() {
        let text = "MIDI 瀑布流与钢琴练习\n\n内置乐器基于 MuseScore General 0.2（MIT）\n可选用本机 Logic Pro 采样乐器"
        NSApp.orderFrontStandardAboutPanel(options:[.credits:NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:12)])])
    }
    func guide() {
        if !ui.songs.isHidden { closeSongs(play:false) }
        ui.focus = false
        ui.sidebar = ui.sidebar == .help ? nil : .help
    }
    func handle(_ event:NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command,.control,.option]).isEmpty else { return false }
        let fine = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 123: skip(fine ? -1 : -10)
        case 124: skip(fine ? 1 : 10)
        case 125: changeVolume(max(0,volume-0.05))
        case 126: changeVolume(min(1,volume+0.05))
        case 115: seek(0)
        case 53:
            if !ui.songs.isHidden { toggleSongs() }
            else if ui.focus { focus() }
            else if ui.sidebar == .voices { closeChooser() }
            else if ui.sidebar != nil { ui.sidebar = nil }
            else { toggleSongs() }
        case 116: setHorizon(look.horizon/1.1)
        case 121: setHorizon(look.horizon*1.1)
        case 49: if !event.isARepeat { playPause() }
        default:
            if event.charactersIgnoringModifiers == "+" { setSpeed(speed+0.05) }
            else { return false }
        }
        return true
    }

    private func popup(_ menu:NSMenu,anchor:NSView) {
        if ui.focus || anchor.isHiddenOrHasHiddenAncestor { menu.autoenablesItems = false; menu.popUp(positioning:nil,at:.init(x:20,y:20),in:ui) }
        else { menu.display(at:anchor) }
    }

    func showFiles() {
        let m = NSMenu()
        let recent = NSDocumentController.shared.recentDocumentURLs.filter { FileManager.default.isReadableFile(atPath:$0.path) }
        if !recent.isEmpty {
            m.heading("最近打开")
            for file in recent.prefix(10) {
                let item = ActionItem(String(file.lastPathComponent.prefix(60)),checked:file == url) { [weak self] in self?.load(file) }
                item.toolTip = file.path
                m.addItem(item)
            }
            m.addItem(.separator())
        }
        m.heading("内置示范曲")
        m.addItem(ActionItem("微光练习曲  ·  双手钢琴",checked:url == defaultSong) { [weak self] in guard let self else { return }; load(defaultSong) })
        m.addItem(ActionItem("林间小夜曲  ·  五声部合奏",checked:url == ensemble) { [weak self] in guard let self else { return }; load(ensemble) })
        popup(m,anchor:ui.bar.open)
    }

    func showSounds() {
        if ui.sidebar != .voices || ui.focus { showChooser(part:nil) }
        else { closeChooser() }
    }

    func applySource(_ mode:SoundSource) {
        guard !loading,let url else { return }
        if mode == .logic && library.voices.isEmpty { chooseLibrary(); return }
        closeChooser()
        load(url,keeping:true,newSource:mode)
    }

    func showChooser(part:Int?) {
        guard let score,!loading else { return }
        if let part, !voices.indices.contains(part) { return }
        if !ui.songs.isHidden { closeSongs(play:false) }
        ui.focus = false
        returnToMixer = ui.sidebar == .mixer
        ui.sidebar = .voices
        ui.layoutSubtreeIfNeeded()
        ui.chooser.configure(score,voices:voices,library:library,source:source,part:part)
    }
    func closeChooser() {
        guard ui.sidebar == .voices else { return }
        ui.sidebar = returnToMixer ? .mixer : nil
        ui.layoutSubtreeIfNeeded()
        if returnToMixer { updateMixer() }
        returnToMixer = false
    }

    func assign(_ voice: Voice, part:Int?) {
        guard let url,let score,!loading else { return }
        var array = voices
        if let part {
            guard array.indices.contains(part) else { return }
            array[part] = voice
            selected = part
        } else {
            let hasMelody = score.parts.contains(where:{ !$0.drums })
            for i in array.indices where !score.parts[i].drums || !hasMelody { array[i] = voice }
        }
        if voices != array { load(url,keeping:true,overrides:array) }
    }

    func loopMenu() {
        let m = NSMenu()
        m.addItem(ActionItem("启用循环",checked:loop) { [weak self] in self?.toggleLoop() })
        m.addItem(ActionItem("设置起点 A     [") { [weak self] in self?.markStart() })
        m.addItem(ActionItem("设置终点 B     ]") { [weak self] in self?.markEnd() })
        m.addItem(ActionItem("清除区间",enabled:markerA != nil) { [weak self] in self?.clearLoop() })
        popup(m,anchor:ui.bar.repeatButton)
    }
    func speedMenu() {
        let m = NSMenu()
        m.heading("播放速度")
        for v in [0.25,0.5,0.65,0.75,0.85,0.9,1,1.1,1.25,1.5,1.75,2] {
            m.addItem(ActionItem(String(format:"%.2f×",v),checked:v == speed) { [weak self] in self?.setSpeed(v) })
        }
        m.addItem(.separator())
        m.addItem(ActionItem("减速 5%     −") { [weak self] in guard let self else { return }; setSpeed(speed-0.05) })
        m.addItem(ActionItem("加速 5%     +") { [weak self] in guard let self else { return }; setSpeed(speed+0.05) })
        popup(m,anchor:ui.bar.speed)
    }
    func addRanges(_ range:NSMenu) {
        for (i,s) in ["标准 88 键（必要时扩展）","适合曲目音域","全部 128 键"].enumerated() {
            range.addItem(ActionItem(s,checked:look.range == i) { [weak self] in self?.look.range = i; self?.updateLook() })
        }
    }
    func addHorizons(_ horizon:NSMenu) {
        for v in [1.5,2,3,4,5,6,8,10,12] {
            horizon.addItem(ActionItem(String(format:"%g 秒",v),checked:abs(look.horizon-v)<0.05) { [weak self] in self?.setHorizon(v) })
        }
    }
    func zoomMenu() {
        let m = NSMenu()
        m.heading("键盘范围")
        addRanges(m)
        m.addItem(.separator())
        m.heading("预览时长")
        addHorizons(m)
        popup(m,anchor:ui.bar.zoom)
    }

    func keyboardMenu() {
        let keyboard = NSMenu()
        keyboard.heading("MIDI 键盘输入")
        keyboard.addItem(ActionItem("关闭",checked:input.source == 0) { [weak self] in
            self?.transport.clearKeys(); self?.input.stop(); self?.ui.settings.setKeyboard(nil); self?.drawNow()
        })
        let choices = input.choices
        if choices.isEmpty { keyboard.addItem(ActionItem("未检测到 MIDI 键盘",enabled:false) {}) }
        for (id,name) in choices {
            keyboard.addItem(ActionItem(name,checked:input.source == id) { [weak self] in
                guard let self else { return }
                transport.clearKeys()
                do { try input.connect(id); ui.settings.setKeyboard(name); ui.show("已连接 \(name)") }
                catch { ui.settings.setKeyboard(nil); errorAlert(error.localizedDescription) }
            })
        }
        popup(keyboard,anchor:ui.settings.keyboard)
    }
}
