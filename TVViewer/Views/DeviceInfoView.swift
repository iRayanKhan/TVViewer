import SwiftUI

struct DeviceInfoView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @ObservedObject var captureManager: CaptureViewModel
    @State private var searchText = ""
    @State private var simulatorInfoCache: [String: TVSimulatorInfo] = [:]

    private var selectedDevice: CaptureDeviceInfo? {
        captureManager.devices.first { $0.id == captureManager.selectedDeviceID }
    }

    private var filteredDevices: [CaptureDeviceInfo] {
        if searchText.isEmpty { return captureManager.devices }
        return captureManager.devices.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
            || $0.modelID.localizedCaseInsensitiveContains(searchText)
            || $0.kind.label.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let device = selectedDevice {
                deviceInfoSection(device)
            }

            Divider()

            searchSection
        }
        .task(id: captureManager.selectedDeviceID) {
            await refreshSimulatorInfo()
        }
    }

    private func deviceInfoSection(_ device: CaptureDeviceInfo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(device.name)
                    .fontWeight(.medium)
            } icon: {
                Image(systemName: device.kind.symbolName)
            }
            .font(.caption)

            if device.kind == .appleTV {
                HStack(spacing: 12) {
                    Label(CaptureDeviceInfo.friendlyAppleTVModel(device.modelID), systemImage: "appletv")
                    if viewModel.atvBridge.state == .ready {
                        Label("Connected", systemImage: "wifi")
                            .foregroundStyle(.green)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            } else if device.kind == .simulator {
                let simInfo = simulatorInfoCache[device.id]
                HStack(spacing: 12) {
                    if let info = simInfo {
                        Label(info.tvOSVersion, systemImage: "tv")
                        Label(info.resolution, systemImage: "rectangle.on.rectangle")
                    } else {
                        Label("tvOS Simulator", systemImage: "tv")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.tertiary)
                    .font(.caption2)
                TextField("Search devices...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.caption)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .font(.caption2)
                }
            }
            .padding(5)
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 5))

            if !searchText.isEmpty {
                if filteredDevices.isEmpty {
                    Text("No matching devices")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredDevices) { device in
                        Button {
                            captureManager.selectedDeviceID = device.id
                            searchText = ""
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(device.name)
                                    Text(device.kind.label)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: device.kind.symbolName)
                            }
                            .font(.caption2)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func refreshSimulatorInfo() async {
        let sims = await Task.detached {
            SimulatorManager.availableTVSimulators()
        }.value
        var cache: [String: TVSimulatorInfo] = [:]
        for sim in sims {
            cache["simulator:\(sim.udid)"] = sim
        }
        simulatorInfoCache = cache
    }

}
