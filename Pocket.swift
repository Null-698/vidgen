import AVFoundation

struct Take {
    let samples: [Float]
    let rate: Double
    let adjusted: Bool
    var duration: Double { Double(samples.count)/24000 }
    func write(_ file: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        try AVAudioFile(forWriting: file, settings: format.settings).write(from: buffer)
    }
}

// One synthesis at a time. Reuse the preview waveform for both lip motion and export.
actor Pocket {
    static let shared = Pocket()
    private var cached: (String, Casting, Int, Take)?
    func render(_ line: String, _ cast: Casting, available: Int) throws -> Take {
        if let c = cached, c.0 == line, c.1 == cast, c.2 == available { return c.3 }
        guard line.count <= 200 else { throw Problem("Use a short English line for this clip.") }
        guard pocketWeights.allSatisfy({ $0.installed }) else { throw Problem("Download Pocket TTS first.") }
        let dir = URL.applicationSupportDirectory
        let ref = try AVAudioFile(forReading: dir.appending(path: cast.file))
        let fmt = ref.processingFormat
        let n = min(ref.length, Int64(fmt.sampleRate * 10))
        guard n > 0, let buffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)) else {
            throw Problem("Cannot load the selected Pocket reference.")
        }
        try ref.read(into: buffer)
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        guard let refData = buffer.floatChannelData, buffer.frameLength > 0,
              speakLine(dir.path, line, refData[0], Int32(buffer.frameLength), Int32(fmt.sampleRate),
                        Int32(cast.temperature), url.path) != 0 else {
            throw Problem("Pocket TTS could not render this line. Try a shorter English sentence.")
        }
        let raw = try SoundPlan().samples(url)
        let threshold = max(0.0002, (raw.map { abs($0) }.max() ?? 0) * 0.006)
        guard let first = raw.firstIndex(where: { abs($0) > threshold }),
              let last = raw.lastIndex(where: { abs($0) > threshold }) else {
            throw Problem("Pocket TTS returned silence.")
        }
        let trimmed = Array(raw[max(0,first-480)..<min(raw.count,last+961)])
        let rate = fittedRate(cast.rate, samples: trimmed.count, available: available, enabled: cast.fit)
        let samples = try retime(trimmed, rate: rate, pitch: cast.cents)
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        guard peak > 0.0001, peak.isFinite else { throw Problem("The adjusted dialogue is silent.") }
        let take = Take(samples: samples.map { $0 * (0.76 / peak) }, rate: rate, adjusted: rate > cast.rate + 0.001)
        cached = (line,cast,available,take)
        return take
    }

    private func retime(_ samples: [Float], rate: Double, pitch: Int) throws -> [Float] {
        if rate == 1 && pitch == 0 { return samples }
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let unit = AVAudioUnitTimePitch()
        let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
        engine.attach(player)
        engine.attach(unit)
        engine.connect(player, to: unit, format: format)
        engine.connect(unit, to: engine.mainMixerNode, format: format)
        unit.rate = Float(rate)
        unit.pitch = Float(pitch)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
        let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        input.frameLength = input.frameCapacity
        samples.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        player.scheduleBuffer(input)
        try engine.start()
        defer { player.stop(); engine.stop() }
        player.play()
        let block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        let length = Int((Double(samples.count)/rate).rounded())
        let latency = Int((unit.auAudioUnit.latency * 24000).rounded())
        var result: [Float] = []
        var retries = 0
        while result.count < length + latency {
            let status = try engine.renderOffline(1024, to: block)
            if status == .success && block.frameLength > 0 {
                result.append(contentsOf: UnsafeBufferPointer(start: block.floatChannelData![0], count: Int(block.frameLength)))
            } else {
                retries += 1
                if retries > 8 || status == .error { throw Problem("Unable to adjust speech timing.") }
            }
        }
        return Array(result[latency..<(latency+length)])
    }
}
