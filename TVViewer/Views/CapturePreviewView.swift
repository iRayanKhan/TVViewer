import AVFoundation
import SwiftUI

struct CapturePreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.configure(session: session)
        return view
    }

    func updateNSView(_ nsView: PreviewView, context: Context) {
        nsView.configure(session: session)
    }
}

final class PreviewView: NSView {
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override var wantsUpdateLayer: Bool { true }

    func configure(session: AVCaptureSession) {
        if previewLayer?.session === session {
            return
        }

        previewLayer?.removeFromSuperlayer()
        wantsLayer = true

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = NSColor.black.cgColor
        self.layer?.addSublayer(layer)
        previewLayer = layer
        needsLayout = true
    }

    override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }
}
