import Foundation
import AVFoundation

@main
struct VoiceTests {
    static func main() throws {
        let portable = CommandLine.arguments.contains("--gm")
        let resources = ProcessInfo.processInfo.environment["KEYFALL_RESOURCES"] ?? "Resources"
        let folder = URL(fileURLWithPath:resources,isDirectory:true).appendingPathComponent("Banks")
        let library = LogicLibrary(root: portable ? folder : LogicLibrary.standardURL, bankFolder: folder)
        let names = Set(CommandLine.arguments.dropFirst().filter { $0 != "--gm" })
        var failed = [String](), tested = 0
        guard portable || !library.voices.isEmpty else { throw KeyfallError("Missing Logic Pro library.") }
        for voice in (portable ? Voice.general : library.voices) where names.isEmpty || names.contains(voice.name) {
            tested += 1
            autoreleasepool {
                do {
                    let rack = try SamplerRack(routes: [.init(voice: voice, channel: 0)], library: library, offline: true)
                    let engine = rack.engine
                    try rack.start()
                    let block = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 1024)!
                    var stats = [String]()
                    let notes = voice.family == .drums ? [36,38,42,49] :
                                voice.family == .bass ? [28,40,52] :
                                voice.family == .piano ? [21,36,48,60,69,72,84,96,108] : [48,60,72]
                    var zeros = 0
                    for pitch in notes {
                        rack.begin(pitch, velocity: 92, route: 0)
                        var peak: Float = 0, rms: Double = 0
                        for _ in 0..<18 {
                            let status = try engine.renderOffline(1024, to: block)
                            guard status == .success else { throw KeyfallError("Rendering failed") }
                            let ch = block.floatChannelData![0]
                            for i in 0..<Int(block.frameLength) {
                                peak = max(peak, abs(ch[i]))
                                rms += Double(ch[i] * ch[i])
                            }
                            usleep(4000) // Allow the system sampler to fill its streaming buffers.
                        }
                        rack.end(pitch, route: 0)
                        rack.silence()
                        // Let the MIDI All Sound Off ramp finish. Check that the
                        // next note cannot pass this test on a previous tail.
                        for _ in 0..<3 {
                            guard try engine.renderOffline(1024, to: block) == .success else {
                                throw KeyfallError("Failed to render note release")
                            }
                        }
                        for c in 0..<Int(block.format.channelCount) {
                            let channel = block.floatChannelData![c]
                            guard (0..<Int(block.frameLength)).allSatisfy({ abs(channel[$0]) < 0.000001 }) else {
                                throw KeyfallError("Audio still sounding after silence at note \(pitch)")
                            }
                        }
                        if peak < 0.00001 || !peak.isFinite { zeros += 1 }
                        stats.append(String(format: "%d=%.4f", pitch, sqrt(rms / 18432)))
                    }
                    engine.stop()
                    print(zeros == 0 ? "OK" : "FAIL", voice.name, stats.joined(separator: " "))
                    if zeros > 0 { failed.append(voice.name) }
                } catch {
                    print("FAIL", voice.name, error.localizedDescription)
                    failed.append(voice.name)
                }
                fflush(stdout)
            }
        }
        print("Tested \(tested) instruments, \(failed.count) failed", failed)
        if !failed.isEmpty || tested == 0 { exit(1) }
    }
}
