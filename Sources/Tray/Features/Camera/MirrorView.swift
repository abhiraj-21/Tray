import SwiftUI

struct MirrorView: View {
    @ObservedObject var camera: CameraMirror

    var body: some View {
        HStack(spacing: 24) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.07))
                if camera.isActive {
                    CameraPreview(session: camera.session)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .transition(.opacity)
                } else {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 44))
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .frame(width: 210, height: 160)
            .overlay(alignment: .topTrailing) {
                if camera.isActive {
                    Text("\(camera.secondsLeft)")
                        .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                        .padding(8)
                        .background(Circle().fill(.black.opacity(0.6)))
                        .padding(8)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Quick check")
                    .font(.system(size: 16, weight: .bold))
                Text("Turns the camera on for \(CameraMirror.duration) seconds, then switches it fully off again.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)

                if camera.denied {
                    Label("Camera access is off. Enable it in System Settings → Privacy & Security → Camera.",
                          systemImage: "lock.shield")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }

                HStack {
                    Button(camera.isActive ? "Turn Off" : "Check Now") {
                        camera.isActive ? camera.stop() : camera.start()
                    }
                    .buttonStyle(PillButtonStyle(tint: .cyan, filled: true))
                }
            }
            .frame(maxWidth: 260, alignment: .leading)
        }
        .animation(.easeInOut(duration: 0.2), value: camera.isActive)
    }
}
