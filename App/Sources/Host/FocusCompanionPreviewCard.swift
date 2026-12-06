import AppKit
import AVFoundation
import SwiftUI

@MainActor
struct FocusCompanionPreviewCard: View {
    @ObservedObject var companion: FocusCompanion

    var body: some View {
        if companion.isEnabled {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Label("伴学观察", systemImage: "camera.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 0)
                    Button {
                        companion.stop()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .background(.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("停止伴学观察")
                    .accessibilityLabel("停止伴学观察")
                }

                ZStack {
                    Color.black.opacity(0.88)
                    if let session = companion.previewSession {
                        FocusCompanionCameraPreview(session: session)
                            .accessibilityLabel("相机实时画面")
                    } else {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    }
                }
                .frame(height: 118)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                Text(companion.status)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, minHeight: 33, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("观察结果：\(companion.status)")
            }
            .padding(10)
            .frame(width: 220)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 5)
        }
    }
}

private struct FocusCompanionCameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.wantsLayer = true
        view.previewLayer?.videoGravity = .resizeAspectFill
        return view
    }

    func updateNSView(_ view: PreviewView, context: Context) {
        if let layer = view.previewLayer, layer.session !== session {
            layer.session = session
        }
    }

    static func dismantleNSView(_ view: PreviewView, coordinator: ()) {
        view.previewLayer?.session = nil
    }

    final class PreviewView: NSView {
        var previewLayer: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }

        override func makeBackingLayer() -> CALayer {
            AVCaptureVideoPreviewLayer()
        }
    }
}
