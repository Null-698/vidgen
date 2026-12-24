import SwiftUI
import AVKit
import UIKit
import CryptoKit

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

struct Weight {
    let label: String
    let source: String
    let bytes: Int64
    var filename: String? = nil
    var digest: String? = nil
    var remote: URL { URL(string: "https://huggingface.co/" + source)! }
    var local: URL { URL.applicationSupportDirectory.appending(path: filename ?? remote.lastPathComponent) }
    var installed: Bool {
        let info = try? FileManager.default.attributesOfItem(atPath: local.path)
        return (info?[.size] as? NSNumber)?.int64Value == bytes
    }

    func install(_ tmp: URL, _ response: URLResponse?) throws {
        let fm = FileManager.default
        var dir = local.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try dir.setResourceValues(flags)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              (try fm.attributesOfItem(atPath: tmp.path)[.size] as? NSNumber)?.int64Value == bytes else {
            throw Problem("Incomplete or changed download for " + label + ". Check your connection and retry.")
        }
        if let expected = digest ?? (label == lipsWeight.label ? "8e804de2ae264fdfad607339846dabcc728d84191e2fc3433b156c40c83f906c" : nil) {
            let data = try Data(contentsOf: tmp, options: .mappedIfSafe)
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard hash == expected else {
                throw Problem("Model file verification failed. Retry download.")
            }
        }
        if fm.fileExists(atPath: local.path) { try fm.removeItem(at: local) }
        try fm.moveItem(at: tmp, to: local)
    }
}

let weights = [
    Weight(label: "Wan 2.1 · 1.3B", source: "Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/diffusion_models/wan2.1_t2v_1.3B_fp16.safetensors", bytes: 2838303560),
    Weight(label: "UMT5 · Q3", source: "city96/umt5-xxl-encoder-gguf/resolve/main/umt5-xxl-encoder-Q3_K_M.gguf", bytes: 3055097696),
    Weight(label: "Video decoder", source: "Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/vae/wan_2.1_vae.safetensors", bytes: 253815318)
]

enum Movie {
    static func render(_ text: String, frames: Int, steps: Int, plan: SoundPlan, words: [Float]) async throws -> (URL, [Int], String?) {
        var message = [CChar](repeating: 0, count: 1024)
        guard let pixels = generate(weights[0].local.path, weights[1].local.path, weights[2].local.path,
                                    text, Int32(frames), Int32(steps), Int32.random(in: 1...Int32.max), &message)
        else { throw Problem(String(cString: message)) }
        defer { free(pixels) }
        let file = URL.documentsDirectory.appending(path: "Vidgen-" + UUID().uuidString + ".mp4")
        let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 192
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 192
        ])
        guard writer.canAdd(input) else { throw Problem("H.264 encoding unavailable.") }
        writer.add(input)
        defer {
            if writer.status != .completed {
                if writer.status == .writing { writer.cancelWriting() }
                try? FileManager.default.removeItem(at: file)
            }
        }
        guard writer.startWriting() else { throw writer.error ?? Problem("Cannot start MP4.") }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw Problem("No video buffer pool.") }
        let sync = plan.lipSync && !words.isEmpty ? try LipSync(words, start: plan.startSample(frames)) : nil
        let factor = sync == nil ? 1 : 3
        for tick in 0..<(frames * factor) {
            let frame = tick / factor
            let limit = Date().addingTimeInterval(20)
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, Date() < limit else { throw writer.error ?? Problem("Encoder stalled.") }
                try await Task.sleep(for: .milliseconds(10))
            }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let b = buffer, CVPixelBufferLockBaseAddress(b, []) == kCVReturnSuccess else { throw Problem("Low memory while encoding.") }
            let base = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<192 {
                let row = base + y * CVPixelBufferGetBytesPerRow(b)
                for x in 0..<320 {
                    let i = ((frame * 192 + y) * 320 + x) * 3
                    row[4*x] = pixels[i+2]
                    row[4*x+1] = pixels[i+1]
                    row[4*x+2] = pixels[i]
                    row[4*x+3] = 255
                }
            }
            CVPixelBufferUnlockBaseAddress(b, [])
            try sync?.apply(b, frame: tick)
            guard adaptor.append(b, withPresentationTime: CMTime(value: Int64(tick), timescale: Int32(8 * factor)))
                else { throw writer.error ?? Problem("Failed to append a frame.") }
        }
        writer.endSession(atSourceTime: CMTime(value: Int64(frames), timescale: 8))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Problem("Export failed.") }
        var changes = [Int](repeating: 0, count: frames)
        let strideBytes = 320 * 192 * 3
        for t in 1..<frames {
            for offset in stride(from: 0, to: strideBytes, by: 21) {
                let i = t * strideBytes + offset
                changes[t] += abs(Int(pixels[i]) - Int(pixels[i - strideBytes]))
            }
        }
        return (file, changes, sync?.note)
    }
}

@main
struct Vidgen: App {
    @UIApplicationDelegateAdaptor(TransferDelegate.self) var delegate
    var body: some Scene { WindowGroup { Studio().preferredColorScheme(.dark) } }
}

struct Studio: View {
    @State private var prompt = "A red sailboat glides across a still alpine lake at sunrise. Slow camera pan, warm light on the ripples."
    @State private var frames = 9
    @State private var steps = 12
    @ObservedObject private var downloads = Downloads.shared
    private var needsLips: Bool { sound.lipSync && sound.hasSpeech }
    private var required: [Weight] {
        weights + (needsLips ? [lipsWeight] : []) + (sound.hasSpeech ? pocketWeights : [])
    }
    private var ready: Bool {
        downloads.ready && (!needsLips || downloads.lipsReady) && (!sound.hasSpeech || downloads.voiceReady)
    }
    private var actionLabel: String {
        if ready { return "Generate video" }
        let bytes = required.filter { !$0.installed }.reduce(Int64(0)) { $0 + $1.bytes }
        return "Download · " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    @State private var previewBusy = false
    @State private var sound = SoundPlan()
    @State private var activity: String?
    @State private var failure: String?
    @State private var player: AVPlayer?
    @State private var movie: URL?
    private let mint = Color(red: 0.55, green: 0.98, blue: 0.81)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        Label("WAN 2.1   /   1.3B", systemImage: "film.stack")
                        Spacer()
                        Text("ON DEVICE")
                    }.font(.caption.bold().monospaced()).foregroundStyle(mint)
                    ZStack {
                        if let player {
                            VideoPlayer(player: player)
                        } else {
                            LinearGradient(colors: [.indigo.opacity(0.7), .teal.opacity(0.25), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: "play.rectangle.on.rectangle").font(.system(size: 46, weight: .thin))
                        }
                    }.aspectRatio(5.0/3.0, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 20))
                    if let movie {
                        ShareLink(item: movie) { Label("Share MP4", systemImage: "square.and.arrow.up") }
                    }
                    Text("Describe a shot").font(.headline)
                    TextField("Subject, movement, lighting…", text: $prompt, axis: .vertical)
                        .lineLimit(3...7).padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    HStack {
                        Text("Frames")
                        Picker("Frames", selection: $frames) {
                            ForEach([9,17,25], id: \.self) { Text(String($0)).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    Stepper("Sampling steps · " + String(steps), value: $steps, in: 8...32, step: 4)
                    Text(needsLips ? "320 × 192   /   24 fps lips   /   MP4" : "320 × 192   /   8 fps   /   MP4").font(.caption.monospaced()).foregroundStyle(.secondary)
                    SoundControls(plan: $sound, frames: frames, prompt: prompt, busy: $previewBusy)
                    if let note = downloads.message { Text(note).foregroundStyle(.orange) }
                    if downloads.running {
                        ProgressView(value: downloads.fraction)
                        Text("Downloading on Wi-Fi · " + downloads.fraction.formatted(.percent))
                    } else if let activity {
                        HStack { ProgressView(); Text(activity) }
                    } else {
                        Button(action: start) {
                            Label(actionLabel, systemImage: ready ? "sparkles" : "arrow.down.circle")
                                .bold().frame(maxWidth: .infinity).padding(.vertical, 9)
                        }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                         .disabled(previewBusy || ready && prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let failure { Text(failure).foregroundStyle(.orange) }
                    Text(ready ? "Keep Vidgen open while rendering. Start with 9 frames. Larger clips may exceed iOS memory limits. Videos save to Files → On My iPhone → Vidgen." : "Downloads continue over Wi-Fi with the screen locked. Avoid force-quitting. Completed files are reused.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(20).disabled(activity != nil)
            }.scrollDismissesKeyboard(.interactively).navigationTitle("Vidgen")
        }.tint(mint).onAppear { downloads.connect() }
    }

    private func start() {
        failure = nil
        player?.pause()
        player = nil
        movie = nil
        guard ready else { downloads.connect(files: required); return }
        activity = "Rendering on device…"
        Task { @MainActor in
            UIApplication.shared.isIdleTimerDisabled = true
            defer {
                activity = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            do {
                let plan = sound
                if plan.hasSpeech { activity = "Preparing dialogue…" }
                let words = try await plan.prepare(frames, prompt)
                activity = needsLips ? "Rendering and syncing lips…" : "Rendering on device…"
                let (silent, peaks, note) = try await Movie.render(prompt, frames: frames, steps: steps, plan: plan, words: words)
                failure = note
                movie = silent
                activity = "Mixing sound…"
                let output = try await plan.mix(silent, prompt, peaks, words: words)
                movie = output
                player = AVPlayer(url: output)
                player?.play()
            } catch {
                failure = error.localizedDescription
                if let movie { player = AVPlayer(url: movie) }
            }
        }
    }
}
