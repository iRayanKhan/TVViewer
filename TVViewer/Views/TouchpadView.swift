import SwiftUI

struct TouchpadView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    private let width: CGFloat = 180
    private let height: CGFloat = 120
    private let cornerRadius: CGFloat = 16
    private let swipeThreshold: CGFloat = 25

    @State private var referenceTranslation: CGSize = .zero
    @State private var isDragging = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(Color(white: 0.12))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(Color(white: 0.28), lineWidth: 1.5)
            )
            .overlay(
                Text(isDragging ? "···" : "Trackpad")
                    .font(.caption2)
                    .foregroundStyle(Color(white: 0.35))
            )
            .frame(width: width, height: height)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                ScrollGestureView { button in
                    Task { await viewModel.press(button) }
                }
            )
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        isDragging = true
                        let dx = value.translation.width - referenceTranslation.width
                        let dy = value.translation.height - referenceTranslation.height

                        if abs(dx) >= swipeThreshold || abs(dy) >= swipeThreshold {
                            let button: RemoteButton
                            if abs(dx) > abs(dy) {
                                button = dx > 0 ? .right : .left
                            } else {
                                button = dy > 0 ? .down : .up
                            }
                            Task { await viewModel.press(button) }
                            referenceTranslation = value.translation
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                        referenceTranslation = .zero
                    }
            )
            .simultaneousGesture(
                TapGesture()
                    .onEnded {
                        Task { await viewModel.press(.select) }
                    }
            )
            .accessibilityLabel("Trackpad")
            .help("Swipe, scroll, or use Magic Mouse to navigate. Tap to select.")
    }
}

// MARK: - Scroll Gesture (Magic Mouse / Trackpad)

struct ScrollGestureView: NSViewRepresentable {
    let onDirection: (RemoteButton) -> Void

    func makeNSView(context: Context) -> ScrollCaptureView {
        let view = ScrollCaptureView()
        view.onDirection = onDirection
        return view
    }

    func updateNSView(_ nsView: ScrollCaptureView, context: Context) {
        nsView.onDirection = onDirection
    }
}

final class ScrollCaptureView: NSView {
    var onDirection: ((RemoteButton) -> Void)?

    private var accumulatedX: CGFloat = 0
    private var accumulatedY: CGFloat = 0
    private let scrollThreshold: CGFloat = 15
    private var resetTimer: Timer?

    override func scrollWheel(with event: NSEvent) {
        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY

        if event.hasPreciseScrollingDeltas {
            accumulatedX += dx
            accumulatedY += dy
        } else {
            accumulatedX += dx * 5
            accumulatedY += dy * 5
        }

        resetTimer?.invalidate()
        resetTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
            self?.accumulatedX = 0
            self?.accumulatedY = 0
        }

        if abs(accumulatedX) >= scrollThreshold || abs(accumulatedY) >= scrollThreshold {
            let button: RemoteButton
            if abs(accumulatedX) > abs(accumulatedY) {
                button = accumulatedX > 0 ? .right : .left
            } else {
                button = accumulatedY > 0 ? .down : .up
            }
            onDirection?(button)
            accumulatedX = 0
            accumulatedY = 0
        }
    }
}
