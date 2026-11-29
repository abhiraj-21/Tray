@preconcurrency import AVFoundation
import Vision

/// Result of one short camera burst.
struct BurstResult {
    var framesWithFace: Int
    var totalFrames: Int
    var medianCenterY: Double      // 0 (bottom) ... 1 (top) in the camera frame
    var medianFaceWidth: Double    // fraction of frame width
    var blinks: Int
    var seconds: Double

    var blinksPerMinute: Double { seconds > 0 ? Double(blinks) / seconds * 60 : 0 }
    var faceFound: Bool { framesWithFace >= max(3, totalFrames / 4) }
}

/// Runs a brief, low-frame-rate capture and analyses faces with Vision.
///
/// The camera is only on during the burst (a few seconds), then fully released.
final class BurstSampler: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "tray.wellness.video", qos: .utility)
    private let framesPerSecond = 8.0
    private let warmup = 1.0

    // Touched only on `queue`.
    private var startTime = Date()
    private var lastFrameTime = Date.distantPast
    private var centers: [Double] = []
    private var widths: [Double] = []
    private var openness: [Double] = []
    private var totalFrames = 0
    private var completion: ((BurstResult?) -> Void)?
    private var running = false

    func run(duration: TimeInterval, completion: @escaping (BurstResult?) -> Void) {
        queue.async { [self] in
            guard !running else { return }
            running = true
            self.completion = completion
            centers = []; widths = []; openness = []; totalFrames = 0
            lastFrameTime = .distantPast

            session.beginConfiguration()
            session.sessionPreset = .vga640x480
            session.inputs.forEach { session.removeInput($0) }
            session.outputs.forEach { session.removeOutput($0) }

            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                ?? AVCaptureDevice.default(for: .video)
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)

            guard let device,
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input), session.canAddOutput(output) else {
                session.commitConfiguration()
                finish(result: nil)
                return
            }
            session.addInput(input)
            session.addOutput(output)
            session.commitConfiguration()

            startTime = Date()
            session.startRunning()
            queue.asyncAfter(deadline: .now() + duration + warmup) { [self] in
                finish(result: summarize(duration: duration))
            }
        }
    }

    // MARK: Frame handling (on `queue`)

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date()
        guard running,
              now.timeIntervalSince(startTime) > warmup,
              now.timeIntervalSince(lastFrameTime) >= 1.0 / framesPerSecond,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrameTime = now
        totalFrames += 1

        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up, options: [:])
        guard (try? handler.perform([request])) != nil,
              let face = (request.results ?? []).max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return }

        centers.append(Double(face.boundingBox.midY))
        widths.append(Double(face.boundingBox.width))

        if let landmarks = face.landmarks,
           let left = landmarks.leftEye, let right = landmarks.rightEye {
            let values = [left, right].map(Self.eyeOpenness).filter { $0 > 0 }
            if !values.isEmpty { openness.append(values.reduce(0, +) / Double(values.count)) }
        }
    }

    /// Height / width of the eye contour: large when open, small when closed.
    private static func eyeOpenness(_ region: VNFaceLandmarkRegion2D) -> Double {
        let points = region.normalizedPoints
        guard points.count >= 4 else { return 0 }
        let xs = points.map { Double($0.x) }, ys = points.map { Double($0.y) }
        let width = (xs.max() ?? 0) - (xs.min() ?? 0)
        let height = (ys.max() ?? 0) - (ys.min() ?? 0)
        return width > 0 ? height / width : 0
    }

    private func summarize(duration: TimeInterval) -> BurstResult {
        BurstResult(framesWithFace: centers.count,
                    totalFrames: totalFrames,
                    medianCenterY: Self.median(centers),
                    medianFaceWidth: Self.median(widths),
                    blinks: Self.countBlinks(openness),
                    seconds: duration)
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    /// A blink is a dip below 60% of the typical (75th percentile) openness.
    private static func countBlinks(_ values: [Double]) -> Int {
        guard values.count >= 6 else { return 0 }
        let sorted = values.sorted()
        let baseline = sorted[Int(Double(sorted.count - 1) * 0.75)]
        let threshold = baseline * 0.6
        var blinks = 0
        var closed = false
        for value in values {
            if value < threshold {
                if !closed { blinks += 1; closed = true }
            } else {
                closed = false
            }
        }
        return blinks
    }

    private func finish(result: BurstResult?) {
        guard running else { return }
        running = false
        session.stopRunning()
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        session.commitConfiguration()
        let callback = completion
        completion = nil
        callback?(result)
    }
}
