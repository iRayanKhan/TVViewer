import SwiftUI

struct SimulatorPreviewView: NSViewRepresentable {
    let displayLayer: CALayer

    func makeNSView(context: Context) -> SimDisplayView {
        SimDisplayView(displayLayer: displayLayer)
    }

    func updateNSView(_ nsView: SimDisplayView, context: Context) {}
}

final class SimDisplayView: NSView {
    private let hosted: CALayer

    init(displayLayer: CALayer) {
        self.hosted = displayLayer
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(hosted)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hosted.frame = bounds
        CATransaction.commit()
    }
}
