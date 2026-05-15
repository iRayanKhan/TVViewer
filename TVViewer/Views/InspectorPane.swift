import SwiftUI
import UniformTypeIdentifiers

struct InspectorPane: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            remoteSection
                .padding(16)

            Spacer(minLength: 0)

            debugArea
        }
    }

    // MARK: - Remote

    private var remoteSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Remote")
                .font(.headline)

            TouchpadView()
                .frame(maxWidth: .infinity)

            VStack(spacing: 4) {
                RemoteIconButton(button: .up)
                HStack(spacing: 4) {
                    RemoteIconButton(button: .left)
                    RemoteIconButton(button: .select, prominent: true)
                    RemoteIconButton(button: .right)
                }
                RemoteIconButton(button: .down)
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 8) {
                RemoteIconButton(button: .menu)
                RemoteIconButton(button: .tv)
                RemoteIconButton(button: .home)
                RemoteIconButton(button: .playPause)
            }

            HStack(spacing: 8) {
                RemoteIconButton(button: .wake)
                RemoteIconButton(button: .sleep)

                Button {
                    Task {
                        _ = await viewModel.press(.home)
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        _ = await viewModel.press(.home)
                    }
                } label: {
                    Image(systemName: "square.on.square")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 50, height: 40)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(Color.gray.opacity(0.35))
                .help("App Switcher (double-press Home)")
                .accessibilityLabel("App Switcher")
            }

            appearanceSection
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()

            Toggle("Show Frame", isOn: Binding(
                get: { viewModel.currentAppearance.showFrame },
                set: { newValue in viewModel.updateAppearance { $0.showFrame = newValue } }
            ))
            .font(.caption)

            VStack(alignment: .leading, spacing: 6) {
                Text("Background")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 4), count: 8), spacing: 4) {
                    ForEach(PresetColor.allCases) { preset in
                        let isSelected = viewModel.currentAppearance.backgroundColorName == preset.rawValue
                            && viewModel.currentAppearance.backgroundImagePath.isEmpty
                        Circle()
                            .fill(preset.color)
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle().strokeBorder(.white.opacity(isSelected ? 0.9 : 0), lineWidth: 2)
                            )
                            .overlay(
                                Circle().strokeBorder(Color(white: 0.4), lineWidth: 0.5)
                            )
                            .onTapGesture {
                                viewModel.updateAppearance {
                                    $0.backgroundColorName = preset.rawValue
                                    $0.backgroundImagePath = ""
                                }
                            }
                            .help(preset.label)
                    }
                }

                HStack(spacing: 8) {
                    Button("Image\u{2026}") {
                        pickBackgroundImage()
                    }
                    .controlSize(.small)

                    if viewModel.currentAppearance.hasCustomImage {
                        Button("Clear") {
                            viewModel.updateAppearance { $0.backgroundImagePath = "" }
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private func pickBackgroundImage() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            viewModel.updateAppearance { $0.backgroundImagePath = url.path }
        }
    }

    // MARK: - Debug Area

    private var debugArea: some View {
        VStack(spacing: 0) {
            debugToggleBar

            if viewModel.showDebugArea {
                Divider()
                debugContent
            }
        }
        .background(.bar)
    }

    private var debugToggleBar: some View {
        HStack {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    viewModel.showDebugArea.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.showDebugArea ? "chevron.down" : "chevron.up")
                        .font(.system(size: 9, weight: .bold))
                    Text(viewModel.showDebugArea ? "Hide" : "Details")
                        .font(.caption2)
                }
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            Spacer()

            connectionBadge
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var connectionBadge: some View {
        let selectedDevice = viewModel.captureManager.devices.first {
            $0.id == viewModel.captureManager.selectedDeviceID
        }
        if let device = selectedDevice, device.kind == .appleTV {
            switch viewModel.atvBridge.state {
            case .ready:
                Label("Connected", systemImage: "wifi")
                    .font(.caption2)
                    .foregroundStyle(.green)
            case .scanning, .connecting:
                Label("Connecting", systemImage: "wifi")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .needsPairing, .awaitingPin:
                Label("Pairing", systemImage: "lock")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            case .error:
                Label("Error", systemImage: "exclamationmark.triangle")
                    .font(.caption2)
                    .foregroundStyle(.red)
            default:
                EmptyView()
            }
        }
    }

    private var debugContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            connectionSection
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

            Divider()

            serverSection
                .padding(.horizontal, 12)
                .padding(.vertical, 6)

            Divider()

            logSection
        }
        .frame(maxHeight: 260)
    }

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            let selectedDevice = viewModel.captureManager.devices.first {
                $0.id == viewModel.captureManager.selectedDeviceID
            }
            if let device = selectedDevice, device.kind == .appleTV {
                AppleTVStatusView(bridge: viewModel.atvBridge)
            } else if let device = selectedDevice {
                Label(device.name, systemImage: device.kind.symbolName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Label("No device selected", systemImage: "questionmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle()
                    .fill(viewModel.isServerRunning ? .green : .red)
                    .frame(width: 6, height: 6)
                Text(viewModel.controlURL)
                    .font(.caption2)
                    .monospaced()
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var logSection: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(viewModel.logs) { entry in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.message)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(entry.isError ? .red : .primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(entry.timestamp)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }
}
