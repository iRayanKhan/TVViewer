import SwiftUI

struct ViewerPane: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @ObservedObject var captureManager: CaptureViewModel

    private var isLive: Bool {
        captureManager.isRunning || viewModel.isSimulatorCapturing
    }

    private var statusText: String {
        if viewModel.isSimulatorCapturing,
           let device = captureManager.devices.first(where: {
               $0.id == captureManager.selectedDeviceID
           })
        {
            return "Viewing \(device.name)"
        }
        return captureManager.statusMessage
    }

    private var appearance: DeviceAppearance {
        viewModel.currentAppearance
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        let button: RemoteButton? = switch press.key {
        case .upArrow: .up
        case .downArrow: .down
        case .leftArrow: .left
        case .rightArrow: .right
        case .return: .select
        case .escape: .menu
        case .space: .playPause
        default: nil
        }
        guard let button else { return .ignored }
        Task { await viewModel.press(button) }
        return .handled
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusText)
                        .font(.headline)
                        .lineLimit(1)
                    Text(isLive ? "Live" : "Idle")
                        .font(.caption)
                        .foregroundStyle(isLive ? .green : .secondary)
                }

                Spacer()

                Button {
                    viewModel.copyScreenshotToPasteboard()
                } label: {
                    Label("Capture", systemImage: "camera")
                }
                .help("Copy current frame")
            }

            ZStack {
                backgroundLayer

                ZStack {
                    if let simCapture = viewModel.simulatorCapture {
                        SimulatorPreviewView(displayLayer: simCapture.displayLayer)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        CapturePreviewView(session: captureManager.session)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if !isLive {
                        VStack(spacing: 8) {
                            Image(systemName: "appletv")
                                .font(.system(size: 42))
                                .foregroundStyle(.secondary)
                            Text(captureManager.statusMessage)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(appearance.showFrame ? 12 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: appearance.showFrame ? 12 : 8))
            .overlay {
                if appearance.showFrame {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color(white: 0.35), Color(white: 0.15)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 3
                        )
                }
            }
            .shadow(color: appearance.showFrame ? .black.opacity(0.5) : .clear, radius: 8, y: 4)
        }
        .padding(16)
        .focusable()
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow, .return, .escape, .space], action: handleKey)
    }

    @ViewBuilder
    private var backgroundLayer: some View {
        if appearance.hasCustomImage, let nsImage = NSImage(contentsOfFile: appearance.backgroundImagePath) {
            Image(nsImage: nsImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            appearance.backgroundColor
        }
    }
}
