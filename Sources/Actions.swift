import AppKit
import UniformTypeIdentifiers

extension KeyfallApp {
    func load(_ file:URL, keeping:Bool = false, overrides:[Voice]? = nil, newSource:SoundSource? = nil,
              resetMix:Bool = false, newLibrary:LogicLibrary? = nil) {
        closeChooser()
        let local = newLibrary ?? library!
        let choice = newSource ?? source
        let now = transport.read()
        let cached = keeping ? score : nil
        let time = keeping ? now.position : 0
        let shouldResume = keeping && now.playing
        ticket?.cancel()
        let job = LoadTicket()
        ticket = job
        dragging = false
        transport.pause()
        drawNow()
        ui.bar.loading = true
        ui.bar.sounds.isEnabled = false
        ui.bar.play.isEnabled = false
        ui.show(keeping ? "正在准备乐器…" : "正在载入 MIDI 与乐器…",seconds:0)
        loader.async { [weak self] in
            guard !job.cancelled else { return }
            let result = Result {
                try PreparedSong.prepare(url:file,reuse:cached,override:overrides,library:local,source:choice,ticket:job)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, ticket === job, !job.cancelled else { return }
                ticket = nil
                ui.bar.loading = false
                ui.bar.sounds.isEnabled = true
                ui.show("")
                switch result {
                case .failure(let error):
                    if score == nil && choice == .logic {
                        load(file,newSource:.automatic)
                        return
                    }
                    ui.bar.play.isEnabled = score != nil
                    if shouldResume && score != nil { transport.play(); drawNow() }
                    errorAlert(error.localizedDescription)
                case .success(let ready):
                    self.library = local
                    source = choice
                    if newSource != nil { defaults.set(source.rawValue,forKey:"source") }
                    if newLibrary != nil { defaults.set(local.root.path,forKey:"logicRoot") }
                    let data = ready.timeline.score
                    score = data
                    url = ready.url
                    voices = ready.voices
                    if !keeping || resetMix {
                        mix = Mix(count:data.parts.count)
                        selected = data.parts.firstIndex(where:{ $0.keyboard }) ?? data.parts.firstIndex(where:{ !$0.drums }) ?? 0
                    }
                    if !keeping {
                        markerA = nil; markerB = nil; loop = false
                        resumeFromSongs = false
                        practiceMode = .automatic
                        waiting = false
                        ui.bar.practice.active = false
                        setSpeed(1)
                        ui.bar.seek.load(data)
                        lastWait = []
                        if ready.url != defaultSong && ready.url != ensemble {
                            NSDocumentController.shared.noteNewRecentDocumentURL(ready.url)
                        }
                    }
                    transport.install(ready.timeline,rack:ready.rack,mix:mix,at:time,autoplay:shouldResume,loop:cycle,wait:waiting)
                    ui.roll.score = data
                    ui.roll.mix = mix
                    window.title = data.title + "  —  Keyfall"
                    ui.bar.home.toolTip = "返回曲目与练习方式  ·  " + ready.url.lastPathComponent
                    ui.bar.play.isEnabled = true
                    updateSounds()
                    ui.settings.configure(look,wait:waiting)
                    updateMixUI(resetScroll:!keeping)
                    updateSongs()
                    updateCycle()
                    lastHeaderUpdate = -1
                    window.makeFirstResponder(ui.roll)
                    drawNow()
                    if let reason = ready.fallback {
                        ui.show("部分 Logic 采样不可用，已由内置 GM 补齐",seconds:4)
                        ui.bar.sounds.toolTip = reason
                    }
                }
            }
        }
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["mid","midi","rmi"].compactMap { UTType(filenameExtension:$0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "打开标准 MIDI 文件"
        panel.prompt = "打开"
        if let url, url != defaultSong, url != ensemble { panel.directoryURL = url.deletingLastPathComponent() }
        else { panel.directoryURL = FileManager.default.urls(for:.musicDirectory,in:.userDomainMask).first }
        panel.beginSheetModal(for:window) { [weak self] answer in
            if answer == .OK, let url = panel.url { self?.load(url) }
        }
    }

    func chooseLibrary() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = LogicLibrary.standardURL.deletingLastPathComponent()
        panel.message = "选择原版 Logic Pro Library.bundle，可从外置磁盘读取。"
        panel.prompt = "使用音色库"
        panel.beginSheetModal(for:window) { [weak self] answer in
            guard let self, answer == .OK, let chosen = panel.url else { return }
            let root = chosen.pathExtension == "bundle" ? chosen : chosen.appendingPathComponent("Logic Pro Library.bundle")
            let next = LogicLibrary(root:root)
            guard !next.voices.isEmpty else { errorAlert("这个位置没有可读取的 Logic Pro 常用乐器。"); return }
            load(url ?? defaultSong,keeping:score != nil,newSource:.automatic,newLibrary:next)
        }
    }

    func updateSounds() {
        let unique = Set(voices)
        let sources = Set(voices.map(\.sourceLabel))
        ui.bar.sourceLabel = sources.count == 1 ? sources.first! : "混合音源"
        ui.bar.sounds.caption = unique.count == 1 ? voices[0].displayName : "\(unique.count) 种乐器"
        ui.bar.sounds.glyph = unique.count == 1 ? voices[0].family.symbol : "music.note.list"
        ui.bar.sounds.toolTip = "\(ui.bar.sourceLabel) · 选择音源与乐器"
        ui.bar.sounds.setAccessibilityLabel("\(ui.bar.sourceLabel)，\(ui.bar.sounds.caption)，选择音源与乐器")
        ui.bar.needsLayout = true
        ui.bar.needsDisplay = true
    }

    func updateMixer(resetScroll:Bool = false) {
        guard let score else { return }
        ui.mixer.reload(score,voices:voices,mix:mix,look:look,selected:selected,resetScroll:resetScroll)
    }
    func updateMixUI(resetScroll:Bool = false) {
        guard let score else { return }
        ui.roll.mix = mix
        let keys = score.keyboardParts
        let d = ui.bar
        d.showHands = score.supportsHands
        if d.showHands {
            d.low.caption = keys.count == 1 ? "低音" : "左手"
            d.high.caption = keys.count == 1 ? "高音" : "右手"
            d.low.inactive = keys.count == 1 ? !mix.playLow : !mix.audible(keys[0],soloActive:mix.solos)
            d.high.inactive = keys.count == 1 ? !mix.playHigh : !mix.audible(keys[1],soloActive:mix.solos)
            d.low.dot = NSColor(look.color(0))
            d.high.dot = NSColor(look.color(1))
            d.low.toolTip = keys.count == 1 ? "切换 C4 以下音符" : "切换左手声部（按平均音高识别）"
            d.high.toolTip = keys.count == 1 ? "切换 C4 及以上音符" : "切换右手声部（按平均音高识别）"
        }
        updateMixer(resetScroll:resetScroll)
    }
    func changeMix() {
        guard !loading else { updateMixer(); return }
        transport.setMix(mix)
        updateMixUI()
        drawNow()
    }

    func toggleHand(low:Bool) {
        guard let score, !loading else { return }
        let keys = score.keyboardParts
        if keys.count == 1 {
            if low { mix.playLow.toggle() } else { mix.playHigh.toggle() }
        } else if keys.count == 2 {
            let id = keys[low ? 0 : 1]
            let audible = mix.audible(id,soloActive:mix.solos)
            mix.parts[id].muted = audible
            mix.parts[id].solo = !audible && mix.solos
            if !audible && mix.parts[id].volume == 0 { mix.parts[id].volume = 1 }
        }
        changeMix()
    }
    func resetMix() {
        guard let score,let url,!loading else { return }
        let instruments = score.parts.map { library.selection(program:$0.program,source:source) }
        if instruments != voices { load(url,keeping:true,resetMix:true) }
        else { mix = Mix(count:score.parts.count); changeMix() }
    }

    func playPause() {
        if !ui.songs.isHidden { closeSongs(play:true); return }
        guard score != nil, !loading else { return }
        if dragging { endScrub(resume:false) }
        transport.toggle()
        drawNow()
    }
    func skip(_ delta:Double) { seek(transport.read().position + delta) }
    func seek(_ t:Double) {
        guard let score, !loading else { return }
        let time = min(score.duration,max(0,t))
        if let cycle, !cycle.contains(time) { loop = false; updateCycle() }
        transport.seek(time)
        lastHeaderUpdate = -1
        drawNow()
    }

    func scrub(_ time: Double, finish:Bool) {
        guard !loading, score != nil else { return }
        if !dragging && finish { return }
        if !dragging {
            resumeAfterSeek = transport.read().playing
            transport.pause()
            dragging = true
        }
        seekToken += 1
        let token = seekToken
        seek(time)
        if finish { endScrub(resume:resumeAfterSeek) }
        else if NSApp.currentEvent?.type == .scrollWheel {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.16) { [weak self] in
                guard let self, token == seekToken, dragging else { return }
                endScrub(resume:resumeAfterSeek)
            }
        }
    }
    func endScrub(resume:Bool) {
        dragging = false
        if resume { transport.play() }
        drawNow()
    }
    func setSpeed(_ value:Double) {
        speed = max(0.25,min(2,(value*100).rounded()/100))
        transport.setSpeed(speed)
        ui.bar.speed.caption = "\(Int(round(speed*100)))%"
        ui.bar.slower.isEnabled = speed > 0.25
        ui.bar.faster.isEnabled = speed < 2
        lastHeaderUpdate = -1
        drawNow()
    }
    func changeVolume(_ value:CGFloat) {
        volume = value
        if volume > 0 { lastVolume = value }
        transport.setVolume(Float(value))
        ui.bar.volume.value = value
        ui.bar.mute.glyph = value == 0 ? "speaker.slash.fill" : (value < 0.4 ? "speaker.wave.1.fill" : "speaker.wave.2.fill")
        ui.bar.mute.toolTip = value == 0 ? "取消静音（M）" : "静音（M）"
        ui.bar.mute.setAccessibilityLabel(ui.bar.mute.toolTip)
        ui.bar.volume.setAccessibilityLabel("音量 \(Int(value*100))%")
        defaults.set(Double(value),forKey:"volume")
    }
    func mute() { changeVolume(volume == 0 ? lastVolume : 0) }

    func toggleLoop() {
        guard !loading, score != nil else { return }
        loop.toggle()
        updateCycle()
        if let cycle, !cycle.contains(transport.read().position) { seek(cycle.lowerBound) }
        ui.show(loop ? (markerA == nil ? "单曲循环" : "区间循环") : "已关闭循环")
    }
    func setLoop(_ a:Double,_ b:Double) {
        guard let score, a >= 0, b <= score.duration, b-a >= 0.15 else { ui.show("循环区间至少需要 0.15 秒"); return }
        markerA = a
        markerB = b
        loop = true
        updateCycle()
        seek(a)
        ui.show("区间循环  ·  \(clockString(a)) – \(clockString(b))")
    }
    func markStart() {
        guard let score else { return }
        markerA = max(0,min(score.duration-0.15, transport.read().position))
        markerB = nil
        loop = false
        updateCycle()
        ui.show("已设起点 A，按 ] 设置终点")
    }
    func markEnd() { setLoop(markerA ?? 0, transport.read().position) }
    func clearLoop() {
        markerA = nil; markerB = nil; loop = false
        updateCycle()
        ui.show("已清除循环区间")
    }
    func updateCycle() {
        transport.setLoop(cycle)
        let control = ui.bar.repeatButton
        control.active = loop
        control.glyph = markerA == nil ? "repeat" : ""
        control.caption = markerA == nil ? "" : (markerB == nil ? "A" : "A–B")
        ui.bar.seek.loop = loop
        ui.bar.seek.a = markerA; ui.bar.seek.b = markerB
        ui.bar.seek.needsDisplay = true
    }

    func keyInput(_ pitch:Int,_ velocity:Int) {
        guard !loading, score != nil else { return }
        transport.key(pitch,velocity:velocity,part:selected)
        drawNow()
    }
    func changePractice() {
        guard let score else { return }
        if !waiting && PracticeGroup.make(score:score,mix:mix).isEmpty {
            ui.show("请先启用一个旋律声部")
            return
        }
        waiting.toggle()
        ui.bar.practice.active = waiting
        transport.setPractice(waiting)
        ui.settings.configure(look,wait:waiting)
        if waiting { ui.show("跟弹已开启  ·  点击琴键或用 MIDI 键盘弹奏",seconds:2.4) }
        else { ui.show("跟弹已关闭") }
        drawNow()
    }
    func toggleMixer() {
        if !ui.songs.isHidden { closeSongs(play:false) }
        ui.focus = false
        ui.sidebar = ui.sidebar == .mixer ? nil : .mixer
        ui.layoutSubtreeIfNeeded()
        updateMixer()
    }
    func focus() {
        closeChooser()
        if !ui.songs.isHidden { closeSongs(play:false) }
        ui.focus.toggle()
        if ui.focus { ui.show("专注模式  ·  按 Esc 退出") }
        window.makeFirstResponder(ui.roll)
    }
    func setHorizon(_ value: Double) {
        look.horizon = min(12,max(1.5,value))
        updateLook()
    }
    func persistLook() {
        if let encoded = try? JSONEncoder().encode(look) { defaults.set(encoded,forKey:"visualSettings") }
    }
    func updateLook() {
        let colorChange = ui.roll.look.skin != look.skin
        ui.apply(look)
        if ui.sidebar == .settings { ui.settings.configure(look,wait:waiting) }
        if colorChange { updateMixUI() }
        saveWork?.cancel()
        let next = DispatchWorkItem { [weak self] in self?.persistLook() }
        saveWork = next
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18,execute:next)
        drawNow()
    }

    @objc func refresh() { drawNow() }
    func drawNow() {
        let s = transport.read()
        let d = ui.bar
        ui.roll.state = s
        ui.roll.needsDisplay = true
        d.seek.position = s.position
        d.play.glyph = s.playing ? "pause.fill" : "play.fill"
        if s.waiting != lastWait {
            lastWait = s.waiting
            if !lastWait.isEmpty {
                let keys = lastWait.sorted().map { noteName($0) }.joined(separator:"   ")
                ui.show("请弹奏    \(keys)",seconds:0)
            } else if ui.toast.text.hasPrefix("请弹奏") { ui.show("") }
        }
        displayLink?.isPaused = !s.playing || !s.waiting.isEmpty
        if let score, abs(s.position-lastHeaderUpdate) > 0.1 || !s.playing {
            let bpm = Int((score.tempo.bpm(at:s.position)*speed).rounded())
            d.speed.subtitle = "\(bpm) BPM"
            d.speed.setAccessibilityLabel("速度 \(d.speed.caption)，\(bpm) BPM")
            d.play.setAccessibilityLabel(s.playing ? "暂停（空格）" : "播放（空格）")
            lastHeaderUpdate = s.position
        }
    }
}
