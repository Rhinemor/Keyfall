import AppKit

extension KeyfallApp {
    func bindSongs() {
        let songs = ui.songs
        songs.open.onClick = ui.bar.open.onClick
        songs.resume.onClick = { [weak self] in self?.toggleSongs() }
        songs.onFile = { [weak self] url in
            guard let self else { return }
            if self.url == url { closeSongs(play:false) }
            else { load(url) }
        }
        songs.onMixer = { [weak self] in
            guard let self else { return }
            closeSongs(play:false)
            if ui.sidebar != .mixer { toggleMixer() }
        }
        songs.onMode = { [weak self] mode,hands in self?.startMode(mode,hands:hands) }
        songs.onSeek = { [weak self] time in
            guard let self else { return }
            closeSongs(play:false)
            seek(time)
        }
    }

    func updateSongs() {
        guard let score,let url,!ui.songs.isHidden else { return }
        let selection = mix.hands(in:score)
        let mode:PlayMode = waiting ? .guided : (speed == 0.65 ? .slow : (speed == 1 && (selection != .both || practiceMode == .full) ? .full : .automatic))
        ui.songs.configure(score,file:url,demos:[defaultSong,ensemble],mode:mode,hands:selection,
                           source:ui.bar.sourceLabel+"    ·    "+ui.bar.sounds.caption,position:transport.read().position,look:look)
    }

    func toggleSongs() {
        guard score != nil, !loading else { return }
        if ui.songs.isHidden {
            closeChooser()
            ui.sidebar = nil
            resumeFromSongs = transport.read().playing
            transport.pause()
            drawNow()
            ui.focus = false
            ui.songs.isHidden = false
            ui.show("")
            updateSongs()
            window.makeFirstResponder(nil)
        } else { closeSongs(play:resumeFromSongs) }
    }
    func closeSongs(play:Bool) {
        ui.songs.isHidden = true
        resumeFromSongs = false
        ui.needsLayout = true
        window.makeFirstResponder(ui.roll)
        if play && !loading { transport.play() }
        drawNow()
    }

    func startMode(_ mode:PlayMode,hands:Hands) {
        guard !loading,let score else { return }
        practiceMode = mode
        mix.select(hands,in:score)
        waiting = mode == .guided
        ui.bar.practice.active = waiting
        transport.setPractice(waiting)
        changeMix()
        setSpeed(mode == .slow ? 0.65 : 1)
        if mode == .automatic { clearLoop(); ui.show("") }
        seek(cycle?.lowerBound ?? 0)
        closeSongs(play:true)
    }
}
