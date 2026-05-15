import SwiftUI

struct LaunchSimulatorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("tvOS Simulators")
                    .font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Picker("", selection: $selectedTab) {
                Text("Simulators").tag(0)
                Text("Create New").tag(1)
                Text("Runtimes").tag(2)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 8)

            Divider()

            switch selectedTab {
            case 0:
                SimulatorListTab()
            case 1:
                CreateSimulatorTab()
            default:
                RuntimesTab()
            }
        }
        .frame(width: 520, height: 480)
    }
}

// MARK: - Simulator List

private struct SimulatorListTab: View {
    @State private var simulators: [TVSimulatorInfo] = []
    @State private var searchText = ""
    @State private var isLoading = true
    @State private var launchingUDID: String?

    private var filtered: [TVSimulatorInfo] {
        if searchText.isEmpty { return simulators }
        return simulators.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
            || $0.tvOSVersion.localizedCaseInsensitiveContains(searchText)
            || $0.resolution.contains(searchText)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search simulators...", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal)
            .padding(.vertical, 8)

            if isLoading {
                Spacer()
                ProgressView("Loading simulators...")
                Spacer()
            } else if filtered.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "tv.slash")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No tvOS simulators found")
                        .foregroundStyle(.secondary)
                    Text("Use the \"Create New\" tab to add one, or \"Runtimes\" to download a tvOS runtime.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                Spacer()
            } else {
                List(filtered) { sim in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(sim.name)
                                    .fontWeight(.medium)
                                if sim.isBooted {
                                    Text("Running")
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(.green.opacity(0.2))
                                        .foregroundStyle(.green)
                                        .clipShape(Capsule())
                                }
                            }
                            HStack(spacing: 12) {
                                Label(sim.tvOSVersion, systemImage: "tv")
                                Label(sim.resolution, systemImage: "rectangle.on.rectangle")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if sim.isBooted {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Button {
                                launchSimulator(sim)
                            } label: {
                                if launchingUDID == sim.udid {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Text("Boot")
                                }
                            }
                            .controlSize(.small)
                            .disabled(launchingUDID != nil)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .task {
            await loadSimulators()
        }
    }

    private func loadSimulators() async {
        let sims = await Task.detached {
            SimulatorManager.availableTVSimulators()
        }.value
        simulators = sims
        isLoading = false
    }

    private func launchSimulator(_ sim: TVSimulatorInfo) {
        launchingUDID = sim.udid
        Task.detached {
            SimulatorManager.bootSimulator(udid: sim.udid)
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await MainActor.run {
                launchingUDID = nil
                Task { await loadSimulators() }
            }
        }
    }
}

// MARK: - Create Simulator

private struct CreateSimulatorTab: View {
    @State private var deviceTypes: [TVDeviceType] = []
    @State private var runtimes: [TVRuntime] = []
    @State private var selectedDeviceType: String = ""
    @State private var selectedRuntime: String = ""
    @State private var simulatorName: String = ""
    @State private var isLoading = true
    @State private var isCreating = false
    @State private var resultMessage: String?
    @State private var resultIsError = false

    var body: some View {
        VStack(spacing: 0) {
            if isLoading {
                Spacer()
                ProgressView("Loading device types...")
                Spacer()
            } else {
                Form {
                    Section("Device Type") {
                        Picker("Model", selection: $selectedDeviceType) {
                            Text("Select a model...").tag("")
                            ForEach(deviceTypes) { dt in
                                HStack {
                                    Text(dt.name)
                                    Text("(\(dt.resolution))")
                                        .foregroundStyle(.secondary)
                                }
                                .tag(dt.identifier)
                            }
                        }
                    }

                    Section("Runtime") {
                        if runtimes.isEmpty {
                            Text("No tvOS runtimes installed. Use the Runtimes tab to download one.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("tvOS Version", selection: $selectedRuntime) {
                                Text("Select a version...").tag("")
                                ForEach(runtimes) { rt in
                                    Text("\(rt.name) (\(rt.buildVersion))")
                                        .tag(rt.id)
                                }
                            }
                        }
                    }

                    Section("Name") {
                        TextField("Simulator name (optional)", text: $simulatorName)
                            .textFieldStyle(.roundedBorder)
                        Text("Leave blank to use the default name.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let msg = resultMessage {
                        Section {
                            Label(msg, systemImage: resultIsError ? "exclamationmark.triangle" : "checkmark.circle")
                                .foregroundStyle(resultIsError ? .red : .green)
                                .font(.caption)
                        }
                    }
                }
                .formStyle(.grouped)

                HStack {
                    Spacer()
                    Button("Create Simulator") {
                        createSimulator()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedDeviceType.isEmpty || selectedRuntime.isEmpty || isCreating)
                }
                .padding()
            }
        }
        .task {
            await loadData()
        }
    }

    private func loadData() async {
        let (types, rts) = await Task.detached {
            (SimulatorManager.tvDeviceTypes(), SimulatorManager.tvRuntimes())
        }.value
        deviceTypes = types
        runtimes = rts
        if let first = types.first { selectedDeviceType = first.identifier }
        if let first = rts.first { selectedRuntime = first.id }
        isLoading = false
    }

    private func createSimulator() {
        isCreating = true
        resultMessage = nil
        let name = simulatorName.isEmpty
            ? (deviceTypes.first { $0.identifier == selectedDeviceType }?.name ?? "Apple TV")
            : simulatorName
        let deviceType = selectedDeviceType
        let runtime = selectedRuntime
        Task.detached {
            let (success, message) = SimulatorManager.createSimulator(
                name: name, deviceType: deviceType, runtime: runtime
            )
            await MainActor.run {
                isCreating = false
                resultIsError = !success
                resultMessage = success ? "Created \"\(name)\" successfully" : message
            }
        }
    }
}

// MARK: - Runtimes

private struct RuntimesTab: View {
    @State private var installedRuntimes: [TVRuntime] = []
    @State private var downloadableRuntimes: [DownloadableRuntime] = []
    @State private var isLoading = true
    @State private var installingID: String?
    @State private var statusMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            if isLoading {
                Spacer()
                ProgressView("Loading runtimes...")
                Spacer()
            } else {
                List {
                    Section("Installed") {
                        if installedRuntimes.isEmpty {
                            Text("No tvOS runtimes installed")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                        } else {
                            ForEach(installedRuntimes) { rt in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rt.name)
                                            .fontWeight(.medium)
                                        Text("Build \(rt.buildVersion)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                            }
                        }
                    }

                    Section {
                        ForEach(downloadableNotInstalled) { rt in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rt.displayName)
                                        .fontWeight(.medium)
                                    HStack(spacing: 8) {
                                        if !rt.buildVersion.isEmpty {
                                            Text("Build \(rt.buildVersion)")
                                        }
                                        if !rt.sizeDescription.isEmpty {
                                            Text(rt.sizeDescription)
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    installRuntime(rt)
                                } label: {
                                    if installingID == rt.id {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Image(systemName: "arrow.down.circle")
                                    }
                                }
                                .buttonStyle(.borderless)
                                .disabled(installingID != nil)
                                .help("Download and install")
                            }
                        }

                        if downloadableNotInstalled.isEmpty {
                            Text("No additional tvOS runtimes available")
                                .foregroundStyle(.secondary)
                                .font(.caption)
                        }
                    } header: {
                        Text("Available to Download")
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            if let msg = statusMessage {
                                Text(msg)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("You can also download runtimes in Xcode → Settings → Platforms.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .task {
            await loadRuntimes()
        }
    }

    private var downloadableNotInstalled: [DownloadableRuntime] {
        let installedVersions = Set(installedRuntimes.map { $0.version })
        return downloadableRuntimes.filter { !$0.isInstalled && !installedVersions.contains($0.version) }
    }

    private func loadRuntimes() async {
        let (installed, downloadable) = await Task.detached {
            (SimulatorManager.tvRuntimes(), SimulatorManager.downloadableRuntimes())
        }.value
        installedRuntimes = installed
        downloadableRuntimes = downloadable
        isLoading = false
    }

    private func installRuntime(_ runtime: DownloadableRuntime) {
        installingID = runtime.id
        statusMessage = "Starting download of \(runtime.displayName)... This may take a while."
        let id = runtime.id
        Task.detached {
            let proc = SimulatorManager.installRuntime(identifier: id)
            proc.waitUntilExit()
            let success = proc.terminationStatus == 0
            await MainActor.run {
                installingID = nil
                if success {
                    statusMessage = "\(runtime.displayName) installed successfully!"
                    Task { await loadRuntimes() }
                } else {
                    statusMessage = "Failed to install \(runtime.displayName). Try downloading from Xcode → Settings → Platforms."
                }
            }
        }
    }
}
