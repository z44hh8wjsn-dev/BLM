import SwiftUI
import AVFoundation

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: CameraPreviewView, context: Context) {
        uiView.previewLayer.session = session
    }
}

final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

struct CameraView: View {
    @StateObject private var camera = CameraVisionService()
    @State private var speakFindings = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            AdaptiveScrollView(maxContentWidth: 1180) {
                VStack(alignment: .leading, spacing: 16) {
                    PageHeader(eyebrow: "Live vision", title: "Camera",
                               subtitle: "Point your iPad at an object. BLM identifies visible things and reads text on-device.")
                    if landscape {
                        HStack(alignment: .top, spacing: 18) {
                            cameraPreview.frame(maxWidth: .infinity)
                            scenePanel.frame(maxWidth: 390)
                        }
                    } else {
                        cameraPreview
                        scenePanel
                    }
                    HStack {
                        Label("Processed on this iPad", systemImage: "lock.shield")
                        Spacer()
                        Toggle("Speak changes", isOn: $speakFindings)
                            .labelsHidden()
                            .onChange(of: speakFindings) { _, value in camera.setSpeakingEnabled(value) }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(14)
                    .liquidGlass(cornerRadius: 18)
                }
                .padding(.bottom, 18)
            }
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: speakFindings) { _, value in camera.setSpeakingEnabled(value) }
    }

    private var cameraPreview: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color.white.opacity(0.06))
            if camera.permissionDenied {
                VStack(spacing: 12) {
                    Image(systemName: "camera.fill").font(.system(size: 30))
                    Text("Camera access is off")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Allow camera access in Settings to use Live Vision.")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                    Button("Try again") { camera.start() }
                        .adaptiveGlassButtonStyle()
                }
                .padding(28)
            } else {
                CameraPreview(session: camera.session)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                HStack {
                    HStack(spacing: 7) {
                        Circle().fill(camera.isRunning ? .green : .white.opacity(0.4)).frame(width: 7, height: 7)
                        Text(camera.isRunning ? "LIVE" : "STARTING")
                            .font(.system(size: 10, weight: .bold)).tracking(1.2)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                    Button { camera.analyzeNow() } label: {
                        Image(systemName: "viewfinder").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white).frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Analyze current view")
                }
                .padding(12)
            }
        }
        .frame(height: 340)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
            .strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
    }

    private var scenePanel: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("WHAT I SEE")
                        .font(.system(size: 10, weight: .bold)).tracking(1.5)
                        .foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    if camera.isAnalyzing { ProgressView().controlSize(.small).tint(.white) }
                }
                Text(camera.sceneTitle)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .contentTransition(.opacity)
                Text(camera.sceneDetails)
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
                if let updated = camera.lastUpdated {
                    Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.35))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: camera.sceneTitle)
    }
}
