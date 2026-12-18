import Foundation
import AVFoundation

struct PlayState {
    var position = 0.0
    var playing = false
    var pressed = Set<Int>()
    var waiting = Set<Int>()
}

struct PracticeGroup {
    let time: Double
    var keys: Set<Int>

    static func make(score: Score, mix: Mix) -> [PracticeGroup] {
        let solo = mix.solos
        var result = [PracticeGroup]()
        for n in score.notes where !score.parts[n.part].drums && mix.includes(n, in: score, soloActive: solo) {
            if let last = result.last, n.start - last.time < 0.035 {
                result[result.count - 1].keys.insert(n.pitch)
            } else {
                result.append(PracticeGroup(time: n.start, keys: [n.pitch]))
            }
        }
        return result
    }
}

final class Transport {
    private let queue = DispatchQueue(label: "app.keyfall.clock", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var player: Performance?
    private var rack: SamplerRack?
    private var state = PlayState()
    private var anchor = 0.0
    private var rate = 1.0
    private var cycle: ClosedRange<Double>?
    private var duration = 0.0
    private var volume: Float = 0.8
    private var practice = false
    private var groups = [PracticeGroup]()
    private var nextGroup = 0
    private var liveParts = [Int:Int]()
    private var idleToken = 0
    private var wakeLock: NSObjectProtocol?
    var onError: ((String) -> Void)?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func read() -> PlayState { queue.sync { state } }

    func install(_ plan: Timeline, rack: SamplerRack, mix: Mix, at time: Double, autoplay: Bool, loop: ClosedRange<Double>?, wait: Bool) {
        queue.sync {
            retireRack()
            self.rack = rack
            self.rack?.setVolume(volume)
            self.player = Performance(plan, sink: rack, mix: mix)
            duration = plan.score.duration
            cycle = loop
            state = PlayState(position: min(max(0, time), duration))
            practice = wait
            rebuildGroups()
            if autoplay { beginPlayback() }
        }
    }

    // Called only on the playback queue. Discarding an engine cancels every
    // voice. No MIDI commands need to be enqueued just before graph teardown.
    private func retireRack() {
        stopClock()
        idleToken += 1
        rack?.engine.stop()
        player = nil
        rack = nil
        liveParts.removeAll()
    }

    func recoverOutput(_ engine: AVAudioEngine) {
        queue.sync {
            // A configuration notification can arrive after a song/patch swap.
            guard rack?.engine === engine, state.playing, !engine.isRunning else { return }
            pausePlayback()
            beginPlayback()
        }
    }

    private func startAudio() -> Bool {
        guard let rack else { return false }
        do { try rack.start(); return true }
        catch {
            let message = "音频设备不可用。\n\(error.localizedDescription)"
            DispatchQueue.main.async { [weak self] in self?.onError?(message) }
            return false
        }
    }

    private func startClock() {
        guard state.playing, state.waiting.isEmpty else { return }
        if let timer {
            timer.schedule(deadline:.now(),repeating:.milliseconds(2),leeway:.microseconds(400))
            return
        }
        wakeLock = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "正在播放 MIDI")
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: .milliseconds(2), leeway: .microseconds(400))
        source.setEventHandler { [weak self] in self?.pulse() }
        timer = source
        source.resume()
    }

    private func stopClock() {
        timer?.cancel()
        timer = nil
        if let wakeLock { ProcessInfo.processInfo.endActivity(wakeLock) }
        wakeLock = nil
    }

    private func stopWhenIdle() {
        idleToken += 1
        let token = idleToken
        queue.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.idleToken == token, !self.state.playing, self.liveParts.isEmpty else { return }
            self.rack?.engine.pause()
        }
    }

    private func beginPlayback() {
        guard let player, !state.playing else { return }
        if state.position >= duration - 0.001 { state.position = 0 }
        if let cycle, !cycle.contains(state.position) || state.position >= cycle.upperBound {
            state.position = cycle.lowerBound
        }
        guard startAudio() else { return }
        idleToken += 1
        state.playing = true
        state.pressed = []
        liveParts.removeAll()
        player.jump(to: state.position, soundHeld: true)
        resetWait()
        anchor = now - state.position / rate
        pulse()
        if state.playing { startClock() }
    }

    private func pausePlayback() {
        stopClock()
        state.playing = false
        state.waiting = []
        state.pressed = []
        liveParts.removeAll()
        player?.clear()
        stopWhenIdle()
    }

    private func rebuildGroups() {
        if let player, practice {
            groups = PracticeGroup.make(score: player.timeline.score, mix: player.mix)
        } else { groups = [] }
        resetWait()
    }

    private func resetWait() {
        state.waiting = []
        nextGroup = groups.firstPosition { $0.time >= state.position - 0.00001 }
    }

    private func waitForKeys(until t:Double, before end:Double) -> Bool {
        guard nextGroup < groups.count, groups[nextGroup].time <= t, groups[nextGroup].time < end else { return false }
        let group = groups[nextGroup]
        state.position = group.time
        state.waiting = group.keys
        nextGroup += 1
        player?.advance(to:group.time.nextDown)
        // The next input or transport edit restarts the clock. There is no
        // need to wake the process 500 times per second while practicing.
        timer?.schedule(deadline:.distantFuture)
        return true
    }

    private func pulse() {
        guard state.playing, state.waiting.isEmpty, let player else { return }
        var t = max(state.position, (now - anchor) * rate)
        let end = cycle?.upperBound ?? duration
        if waitForKeys(until:t,before:end) { return }
        if t >= end {
            if let cycle {
                let overshoot = (t - end).truncatingRemainder(dividingBy:cycle.upperBound-cycle.lowerBound)
                t = cycle.lowerBound + (practice ? 0 : overshoot)
                state.position = t
                state.pressed = []
                liveParts.removeAll()
                player.jump(to: t, soundHeld: true)
                resetWait()
                anchor = now - t / rate
                if waitForKeys(until:t,before:end) { return }
            } else {
                player.advance(to: duration)
                state.position = duration
                pausePlayback()
                return
            }
        }
        // Do not dump a backlog of notes on the device after a sleep or stall.
        if t - state.position > 0.25 { player.jump(to: t, soundHeld: true) }
        player.advance(to: t)
        state.position = t
    }

    func play() { queue.sync { beginPlayback() } }
    func pause() { queue.sync { pausePlayback() } }
    func toggle() { queue.sync { if state.playing { pausePlayback() } else { beginPlayback() } } }
    func seek(_ t: Double) {
        queue.sync {
            state.position = min(duration, max(0, t))
            if let cycle, state.playing, !cycle.contains(state.position) { state.position = cycle.lowerBound }
            resetWait()
            state.pressed = []
            liveParts.removeAll()
            if state.playing {
                player?.jump(to: state.position, soundHeld: true)
                anchor = now - state.position / rate
                pulse()
                startClock()
            } else { player?.clear() }
        }
    }
    func setSpeed(_ value: Double) {
        queue.sync {
            rate = max(0.25, min(2, value))
            anchor = now - state.position / rate
        }
    }
    func setVolume(_ value: Float) {
        queue.sync {
            volume = max(0, min(1, value))
            rack?.setVolume(volume)
        }
    }
    func setLoop(_ value: ClosedRange<Double>?) {
        queue.sync {
            if let value, value.upperBound - value.lowerBound >= 0.15,
               value.lowerBound >= 0, value.upperBound <= duration {
                cycle = value
            } else { cycle = nil }
        }
    }
    func setMix(_ value: Mix) {
        queue.sync {
            player?.setMix(value)
            rebuildGroups()
            state.pressed = []
            liveParts.removeAll()
            player?.jump(to: state.position, soundHeld: state.playing)
            anchor = now - state.position / rate
            if state.playing { pulse(); startClock() }
        }
    }
    func setPractice(_ enabled: Bool) {
        queue.sync {
            practice = enabled
            rebuildGroups()
            anchor = now - state.position / rate
            if state.playing { pulse(); startClock() }
        }
    }
    func key(_ pitch: Int, velocity: Int, part: Int) {
        queue.sync {
            guard let player else { return }
            if velocity <= 0 {
                state.pressed.remove(pitch)
                if let source = liveParts.removeValue(forKey: pitch) {
                    player.audition(pitch: pitch, velocity: 0, part: source)
                }
                if !state.playing && liveParts.isEmpty { stopWhenIdle() }
            } else {
                guard startAudio() else { return }
                state.pressed.insert(pitch)
                if state.playing && state.waiting.contains(pitch) {
                    state.waiting.remove(pitch)
                    if state.waiting.isEmpty {
                        anchor = now - state.position / rate
                        pulse()
                        startClock()
                    }
                } else {
                    if let old = liveParts[pitch], old != part { player.audition(pitch: pitch, velocity: 0, part: old) }
                    liveParts[pitch] = part
                    player.audition(pitch: pitch, velocity: velocity, part: part)
                }
            }
        }
    }
    func clearKeys() {
        queue.sync {
            for (note, part) in liveParts { player?.audition(pitch: note, velocity: 0, part: part) }
            liveParts.removeAll()
            state.pressed = []
            if !state.playing { stopWhenIdle() }
        }
    }
    func shutdown() {
        queue.sync {
            retireRack()
            state = PlayState()
            groups = []
        }
    }
}
