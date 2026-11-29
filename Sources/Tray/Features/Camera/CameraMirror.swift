@preconcurrency import AVFoundation
import AppKit
import SwiftUI

/// Front-camera mirror for a quick appearance check. The camera is fully released
/// after 5 seconds, or immediately when the tab or notch closes.
@MainActor
final class CameraMirror: ObservableObject {
    static let duration = 5

    @Published private(set) var isActive = false
    @Published private(set) var secondsLeft = CameraMirror.duration
    @Published private(set) var denied = false

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "tray.camera.session")
    private var countdown: Timer?

    func start() {
        guard !isActive else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            begin()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.denied = !granted
                        if granted { self?.begin() }
                    }
                }
            }
        default:
            denied = true
        }
    }

    private func begin() {
        denied = false
        isActive = true
        secondsLeft = Self.duration

        let session = self.session
        sessionQueue.async {
            session.beginConfiguration()
            session.sessionPreset = .medium
            session.inputs.forEach { session.removeInput($0) }
            let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                ?? AVCaptureDevice.default(for: .video)
            if let device, let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                session.addInput(input)
            }
            session.commitConfiguration()
            session.startRunning()
        }

        countdown?.invalidate()
        countdown = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.secondsLeft -= 1
                if self.secondsLeft <= 0 { self.stop() }
            }
        }
    }

    /// Stops capture and removes the input so the hardware (and its indicator light) turns off.
    func stop() {
        countdown?.invalidate()
        countdown = nil
        guard isActive || session.isRunning else { return }
        isActive = false
        let session = self.session
        sessionQueue.async {
            session.stopRunning()
            session.beginConfiguration()
            session.inputs.forEach { session.removeInput($0) }
            session.commitConfiguration()
        }
    }
}

/// Mirrored live preview of an `AVCaptureSession`.
struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))   // mirror like a real mirror
        view.layer = layer
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
