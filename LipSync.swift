import Vision
import CoreVideo

let lipsWeight = Weight(label: "Wav2Lip GAN", source: "facefusion/models-3.0.0/resolve/728b9659bd9691bf32cbf7f61af478d94b7ba81e/wav2lip_gan_96.onnx", bytes: 145175489)

final class LipSync {
    private let engine: OpaquePointer
    private let start: Int
    private let count: Int
    private var face: CGRect?
    private var mouth: CGPoint?
    private var previous: CGRect?
    private var applied = 0
    private var attempted = 0

    init(_ words: [Float], start: Int) throws {
        var error = [CChar](repeating: 0, count: 1024)
        guard let model = lipOpen(lipsWeight.local.path, words, Int32(words.count), &error) else {
            throw Problem("Cannot load Wav2Lip. " + String(cString: error))
        }
        engine = model
        self.start = start
        count = words.count
    }
    deinit { lipClose(engine) }

    var note: String? {
        if applied == 0 { return "Lip sync skipped. Use a close-up with one front-facing speaker." }
        if applied < attempted { return "Lip sync applied to \(applied) of \(attempted) speech frames. Some frames lacked a clear face." }
        return nil
    }

    // Vision reports normalized coordinates from the lower left.
    private func locate(_ buffer: CVPixelBuffer) {
        face = nil
        mouth = nil
        let request = VNDetectFaceLandmarksRequest()
        do {
            try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up, options: [:]).perform([request])
        } catch { return }
        guard let matches = request.results, matches.count == 1, let f = matches.first,
              abs(f.yaw?.doubleValue ?? 0) < 0.65, abs(f.roll?.doubleValue ?? 0) < 0.42,
              let lips = f.landmarks?.outerLips, lips.pointCount > 2 else { return }
        let b = f.boundingBox
        let rect = CGRect(x: b.minX*320, y: (1-b.maxY)*192, width: b.width*320, height: b.height*192)
        guard rect.width >= 44, rect.height >= 48 else { return }
        let points = lips.normalizedPoints
        var center = CGPoint.zero
        for p in points {
            center.x += rect.minX + p.x * rect.width
            center.y += rect.minY + (1-p.y) * rect.height
        }
        center.x /= CGFloat(points.count)
        center.y /= CGFloat(points.count)
        var crop = rect.insetBy(dx: -rect.width*0.035, dy: -rect.height*0.06)
        crop.origin.y = center.y - crop.height*0.735
        crop.origin.x = center.x - crop.width/2
        guard crop.minY > -10, crop.maxY < 203, crop.minX > -8, crop.maxX < 328 else { return }
        if let last = previous, last.intersection(crop).width > crop.width*0.85,
           abs(last.midY-crop.midY) < crop.height*0.1 {
            crop.origin.x += (last.minX - crop.minX)*0.2
            crop.origin.y += (last.minY - crop.minY)*0.2
        }
        previous = crop
        face = crop
        mouth = center
    }

    func apply(_ buffer: CVPixelBuffer, frame: Int) throws {
        let sample = frame*1000 - start
        guard sample >= 0, sample < count else { return }
        attempted += 1
        if frame % 3 == 0 || attempted == 1 { autoreleasepool { locate(buffer) } }
        guard let b = face, let m = mouth else { return }
        guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw Problem("Cannot access lip-sync frame.") }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        var error = [CChar](repeating: 0, count: 1024)
        let result = lipFrame(engine, CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self),
                              Int32(CVPixelBufferGetBytesPerRow(buffer)), Float(b.minX), Float(b.minY),
                              Float(b.width), Float(b.height), Float(m.x), Float(m.y), Int32(sample), &error)
        if result < 0 { throw Problem("Wav2Lip inference failed. " + String(cString: error)) }
        applied += Int(result)
    }
}
