import SwiftUI

struct AppleTVStatusView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @ObservedObject var bridge: AppleTVBridge

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch bridge.state {
            case .idle:
                Label("Not connected", systemImage: "wifi.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .scanning, .connecting:
                Label("Connecting…", systemImage: "wifi")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .ready:
                Label(
                    "Connected to \(bridge.connectedDevice ?? "Apple TV")",
                    systemImage: "wifi"
                )
                .font(.caption)
                .foregroundStyle(.green)
            case .needsPairing:
                Label("Pairing required", systemImage: "lock")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button("Pair") {
                    viewModel.pairAppleTV()
                }
                .controlSize(.small)
            case .awaitingPin:
                Label("Enter PIN from TV", systemImage: "lock.open")
                    .font(.caption)
                    .foregroundStyle(.orange)
                HStack(spacing: 6) {
                    TextField("PIN", text: $viewModel.pairingPin)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                    Button("Submit") {
                        viewModel.submitPairingPin()
                    }
                    .controlSize(.small)
                    .disabled(viewModel.pairingPin.isEmpty)
                }
                Button("Re-pair") {
                    viewModel.pairAppleTV()
                }
                .controlSize(.small)
                .foregroundStyle(.secondary)
            case .paired:
                Label("Paired! Connecting…", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .onAppear { viewModel.onPairingComplete() }
            case .error(let msg):
                Label(msg, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Retry") {
                        viewModel.connectBridgeIfNeeded()
                    }
                    .controlSize(.small)
                    Button("Re-pair") {
                        viewModel.pairAppleTV()
                    }
                    .controlSize(.small)
                }
            }
        }
    }
}
