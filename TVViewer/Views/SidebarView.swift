import SwiftUI

struct SidebarView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @ObservedObject var captureManager: CaptureViewModel

    private var selectedDevice: CaptureDeviceInfo? {
        captureManager.devices.first { $0.id == captureManager.selectedDeviceID }
    }

    @State private var showLaunchSimulator = false

    var body: some View {
        List(selection: $captureManager.selectedDeviceID) {
            ForEach(captureManager.devices) { device in
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(device.name)
                            .lineLimit(1)
                        Text(device.sidebarSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: device.kind.symbolName)
                }
                .tag(device.id)
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Devices")
        .toolbar {
            ToolbarItem {
                Button {
                    showLaunchSimulator = true
                } label: {
                    Image(systemName: "play.rectangle")
                }
                .help("Launch tvOS Simulator")
            }
            ToolbarItem {
                Button {
                    viewModel.refreshCaptureDevices()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh devices")
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                DeviceInfoView(captureManager: captureManager)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
        .sheet(isPresented: $showLaunchSimulator) {
            LaunchSimulatorView()
        }
    }
}
