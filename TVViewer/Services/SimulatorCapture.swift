import AVFoundation
import CoreImage
import ScreenCaptureKit
import SwiftUI

final class SimulatorCapture {
    let displayLayer = CALayer()
    private(set) var isRunning = false

    private var stream: SCStream?
    private let frameLock = NSLock()
    private var _latestPixelBuffer: CVPixelBuffer?
    private let outputHandler = StreamOutputHandler()
    private let ciContext = CIContext()

    init() {
        displayLayer.contentsGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        outputHandler.onFrame = { [weak self] in self?.handleFrame($0) }
    }

    func start(matchingWindowTitle title: String) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false, onScreenWindowsOnly: true
        )

        guard let window = content.windows.first(where: { w in
            w.owningApplication?.bundleIdentifier == "com.apple.iphonesimulator"
                && (w.title?.localizedCaseInsensitiveContains(title) == true)
                && w.frame.height > 100
        }) else {
            throw SimCaptureError.windowNotFound(title)
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = max(Int(window.frame.width * 2), 1)
        config.height = max(Int(window.frame.height * 2), 1)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 3
        config.showsCursor = false

        let s = SCStream(filter: filter, configuration: config, delegate: nil)
        try s.addStreamOutput(
            outputHandler, type: .screen,
            sampleHandlerQueue: .global(qos: .userInteractive)
        )
        try await s.startCapture()
        stream = s
        isRunning = true
    }

    func stop() {
        let s = stream
        stream = nil
        isRunning = false
        if let s { Task { try? await s.stopCapture() } }
    }

    func currentPNG() -> Data? {
        frameLock.lock()
        let pb = _latestPixelBuffer
        frameLock.unlock()
        guard let pb else { return nil }
        return ciContext.pngRepresentation(
            of: CIImage(cvPixelBuffer: pb),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
    }

    private func handleFrame(_ pixelBuffer: CVPixelBuffer) {
        frameLock.lock()
        _latestPixelBuffer = pixelBuffer
        frameLock.unlock()

        let ci = CIImage(cvPixelBuffer: pixelBuffer)
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ci, from: CGRect(x: 0, y: 0, width: w, height: h)) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.displayLayer.contents = cgImage
        }
    }
}

enum SimCaptureError: LocalizedError {
    case windowNotFound(String)
    var errorDescription: String? {
        switch self {
        case .windowNotFound(let name):
            "Simulator window '\(name)' not found"
        }
    }
}

private final class StreamOutputHandler: NSObject, SCStreamOutput {
    var onFrame: ((CVPixelBuffer) -> Void)?

    func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }
        onFrame?(pixelBuffer)
    }
}
