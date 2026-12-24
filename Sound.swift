import AVFoundation
import SwiftUI

struct SoundPlan {
    var ambience = "Auto"
    var effect = "Auto"
    var autoTiming = true
    var cue = 0.5
    var line = ""
    var delivery = Delivery()
    var speechStart = 0.0
    var lipSync = false
    var hasSpeech: Bool { !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    func startSample(_ frames: Int) -> Int {
        Int((Double(frames - 1) * speechStart).rounded()) * 3000
    }
    func take(_ frames: Int, _ prompt: String) async throws -> Take {
        try await Pocket.shared.render(line.trimmingCharacters(in: .whitespacesAndNewlines),
                                       delivery.resolved(prompt), available: frames * 3000 - startSample(frames))
    }
    func prepare(_ frames: Int, _ prompt: String) async throws -> [Float] {
        if !hasSpeech { return [] }
        let audio = try await take(frames, prompt)
        guard audio.samples.count + startSample(frames) <= frames * 3000 else {
            throw Problem("Dialogue exceeds the available time. Choose more frames, an earlier start or fewer words.")
        }
        return audio.samples
    }

    func resolve(_ choice: String, _ prompt: String, _ rules: [(String,String)]) -> String {
        if choice != "Auto" { return choice }
        let words = prompt.lowercased().split { !$0.isLetter }
        for (name, list) in rules {
            let keys = list.split(separator: " ")
            if words.contains(where: { word in keys.contains(where: { word.hasPrefix($0) }) }) { return name }
        }
        return "Off"
    }
    func samples(_ url: URL) throws -> [Float] {
            let file = try AVAudioFile(forReading: url)
            guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { throw Problem("Cannot allocate audio.") }
            try file.read(into: buf)
            guard let p = buf.floatChannelData, buf.frameLength > 0, file.processingFormat.sampleRate == 24000 else { throw Problem("Invalid sound format.") }
            return Array(UnsafeBufferPointer(start: p[0], count: Int(buf.frameLength)))
        }
    func mix(_ video: URL, _ prompt: String, _ changes: [Int], words: [Float]) async throws -> URL {
        let bed = resolve(ambience, prompt, [("Fireplace","fire fireplace campfire hearth"),("Rain","rain storm drizzle"),("Waves","ocean sea water lake boat sailboat beach river surf wave"),("Forest","forest bird wood jungle tree"),("City","car city traffic street road"),("Wind","wind mountain desert sky")])
        let fx = resolve(effect, prompt, [("Door","door"),("Step","walk run footstep step jog"),("Splash","splash dive"),("Impact","hit crash punch slam impact"),("Whoosh","fly swoop whoosh zoom")])
        let spoken = !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if bed == "Off" && fx == "Off" && !spoken { return video }
        let total = changes.count * 3000
        var mix = [Float](repeating: 0, count: total)
        func clip(_ name: String) throws -> [Float] {
            try samples(Bundle.main.bundleURL.appending(path: "Sounds/" + name + ".wav"))
        }
        func add(_ track: [Float], at start: Int, gain: Float) {
            let scale = gain / max(0.001, track.map { abs($0) }.max() ?? 1)
            for i in 0..<min(track.count, total-start) {
                let fade = min(1, Float(min(i, min(track.count-i, total-start-i))) / 120)
                mix[start+i] += track[i] * scale * fade
            }
        }
        if bed != "Off" { add(try clip(bed), at: 0, gain: spoken ? 0.13 : 0.32) }
        if fx != "Off" {
            let sound = try clip(fx)
            let peak = changes.indices.max { changes[$0] < changes[$1] } ?? 0
            let position = autoTiming ? peak * 3000 : Int(Double(total-3000) * cue)
            let threshold = (sound.map { abs($0) }.max() ?? 0) * 0.12
            let onset = sound.firstIndex { abs($0) >= threshold } ?? 0
            let hit = Array(sound.dropFirst(max(0,onset-120)))
            add(hit, at: position, gain: 0.43)
            if fx == "Step" && autoTiming {
                for i in stride(from: position % 12000, to: total, by: 12000) where i != position {
                    add(hit, at: i, gain: 0.32)
                }
            }
        }
        if spoken { add(words, at: startSample(changes.count), gain: 0.76) }
        let peak = max(1, mix.map { abs($0) }.max() ?? 1)
        let wav = URL.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: wav) }
        do {
            let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total))!
            buffer.frameLength = buffer.frameCapacity
            for i in mix.indices { buffer.floatChannelData![0][i] = mix[i] / peak }
            let audio = try AVAudioFile(forWriting: wav, settings: format.settings)
            try audio.write(from: buffer)
        }
        let comp = AVMutableComposition()
        for (kind,url) in [(AVMediaType.video,video),(.audio,wav)] {
            let asset = AVURLAsset(url: url)
            guard let source = try await asset.loadTracks(withMediaType: kind).first,
                  let dest = comp.addMutableTrack(withMediaType: kind, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw Problem("Missing media track.") }
            let range = CMTimeRange(start: .zero, duration: CMTime(value: Int64(total), timescale: 24000))
            try dest.insertTimeRange(range, of: source, at: .zero)
        }
        guard let export = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality)
        else { throw Problem("Audio export unavailable.") }
        let output = video.deletingLastPathComponent().appending(path: "Vidgen-" + UUID().uuidString + ".mp4")
        export.outputURL = output
        export.outputFileType = .mp4
        await export.export()
        guard export.status == .completed else {
            try? FileManager.default.removeItem(at: output)
            throw export.error ?? Problem("Audio export failed.")
        }
        try? FileManager.default.removeItem(at: video)
        return output
    }
}

struct SoundControls: View {
    @Binding var plan: SoundPlan
    let frames: Int
    @State private var preview: AVAudioPlayer?
    let prompt: String
    @Binding var busy: Bool
    @ObservedObject private var downloads = Downloads.shared
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Scene audio", systemImage: "waveform").font(.headline)
            HStack {
                menu("Ambience", $plan.ambience, ["Auto","Off","Rain","Forest","City","Waves","Wind","Fireplace"])
                Spacer()
                menu("Effect", $plan.effect, ["Auto","Off","Step","Door","Impact","Splash","Whoosh"])
            }
            if plan.effect != "Off" {
                Toggle("Sync to strongest motion", isOn: $plan.autoTiming)
                if !plan.autoTiming { timing("Effect", $plan.cue) }
            }
            Text("Auto uses prompt keywords. Unmatched layers stay silent.").font(.caption).foregroundStyle(.secondary)
            Divider()
            TextField("English dialogue · optional", text: $plan.line).textFieldStyle(.roundedBorder)
            VoiceControls(settings: $plan.delivery, prompt: prompt)
            if !downloads.voiceReady {
                Button("Download Pocket TTS · 534 MB") { downloads.connect(files: pocketWeights) }
                    .disabled(downloads.running)
            } else {
                Button(busy ? "Preparing…" : "Preview voice") {
                    var sample = plan
                    if !sample.hasSpeech { sample.line = "Ready when you are." }
                    busy = true
                    note = ""
                    let available = Double(frames * 3000 - sample.startSample(frames)) / 24000
                    Task { @MainActor in
                        defer { busy = false }
                        do {
                            let take = try await sample.take(frames, prompt)
                            let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
                            defer { try? FileManager.default.removeItem(at: url) }
                            try take.write(url)
                            let player = try AVAudioPlayer(data: Data(contentsOf: url))
                            preview = player
                            player.play()
                            let status = take.duration > available ? " · Too long" : (take.adjusted ? " · Fitted" : "")
                            note = String(format: "%.2f s of %.2f s · %.2f×", take.duration, available, take.rate) + status
                        } catch { note = error.localizedDescription }
                    }
                }.disabled(busy)
            }
            if !note.isEmpty { Text(note).font(.caption) }
            if plan.hasSpeech {
                timing("Speech", $plan.speechStart)
                Toggle("Lip sync", isOn: $plan.lipSync)
                if plan.lipSync {
                    Text("Use one front-facing speaker in close-up. Wav2Lip GAN · 145 MB once · personal, noncommercial use only.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }.disabled(busy).padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
    func menu(_ title: String, _ value: Binding<String>, _ options: [String]) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption)
            Picker(title, selection: value) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
        }
    }
    func timing(_ label: String, _ value: Binding<Double>) -> some View {
        VStack {
            Text(label + String(format: " · %.2f s", value.wrappedValue * Double(frames-1)/8))
            Slider(value: value, in: 0...1, step: 1/Double(frames-1))
        }
    }
}
