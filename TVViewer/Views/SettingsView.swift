import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gear") }
            AppearanceSettingsTab()
                .tabItem { Label("Appearance", systemImage: "paintbrush") }
            RemoteSettingsTab()
                .tabItem { Label("Remote", systemImage: "appletvremote.gen4") }
            MCPSettingsTab()
                .tabItem { Label("MCP", systemImage: "server.rack") }
            KeyboardShortcutsTab()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .frame(width: 520, height: 400)
    }
}

// MARK: - General

struct GeneralSettingsTab: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        Form {
            Section("Control Server") {
                LabeledContent("URL") {
                    Text(viewModel.controlURL)
                        .monospaced()
                        .textSelection(.enabled)
                }
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(viewModel.isServerRunning ? .green : .red)
                            .frame(width: 8, height: 8)
                        Text(viewModel.isServerRunning ? "Running" : "Stopped")
                    }
                }
            }

            Section("Application") {
                LabeledContent("Version") {
                    let version = Bundle.main.object(
                        forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
                    let build = Bundle.main.object(
                        forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
                    Text("\(version) (\(build))")
                }
                LabeledContent("Remote Backend") {
                    Text(viewModel.remoteMode.title)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Appearance

struct AppearanceSettingsTab: View {
    @EnvironmentObject private var viewModel: AppViewModel

    private var deviceName: String {
        viewModel.captureManager.devices.first {
            $0.id == viewModel.captureManager.selectedDeviceID
        }?.name ?? "No device"
    }

    var body: some View {
        Form {
            Section("Display — \(deviceName)") {
                Toggle("Show TV Frame", isOn: Binding(
                    get: { viewModel.currentAppearance.showFrame },
                    set: { newValue in viewModel.updateAppearance { $0.showFrame = newValue } }
                ))

                LabeledContent("Background Color") {
                    HStack(spacing: 3) {
                        ForEach(PresetColor.allCases) { preset in
                            let isSelected = viewModel.currentAppearance.backgroundColorName == preset.rawValue
                                && viewModel.currentAppearance.backgroundImagePath.isEmpty
                            Circle()
                                .fill(preset.color)
                                .frame(width: 18, height: 18)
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
                }

                LabeledContent("Background Image") {
                    HStack(spacing: 8) {
                        if viewModel.currentAppearance.hasCustomImage {
                            Text(URL(fileURLWithPath: viewModel.currentAppearance.backgroundImagePath).lastPathComponent)
                                .font(.caption)
                                .lineLimit(1)
                                .foregroundStyle(.secondary)
                            Button("Clear") {
                                viewModel.updateAppearance { $0.backgroundImagePath = "" }
                            }
                            .controlSize(.small)
                        }
                        Button("Choose\u{2026}") {
                            let panel = NSOpenPanel()
                            panel.allowsMultipleSelection = false
                            panel.canChooseDirectories = false
                            panel.allowedContentTypes = [.image]
                            if panel.runModal() == .OK, let url = panel.url {
                                viewModel.updateAppearance { $0.backgroundImagePath = url.path }
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section {
                Text("Appearance settings are saved per device. Select a different device in the sidebar to configure its appearance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Remote

struct RemoteSettingsTab: View {
    @EnvironmentObject private var viewModel: AppViewModel

    var body: some View {
        Form {
            Section("External Command Backend") {
                LabeledContent("Executable") {
                    HStack {
                        TextField("Path to executable", text: $viewModel.externalExecutable)
                            .textFieldStyle(.roundedBorder)
                        Button("Browse\u{2026}") {
                            browseForExecutable()
                        }
                    }
                }
                LabeledContent("Arguments") {
                    TextField("{button}", text: $viewModel.externalArgumentsTemplate)
                        .textFieldStyle(.roundedBorder)
                }
                Text(
                    "Use {button} as a placeholder for the button name. Available buttons: up, down, left, right, select, menu, tv, home, playpause, wake, sleep."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func browseForExecutable() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            viewModel.externalExecutable = url.path
        }
    }
}

// MARK: - MCP

struct MCPSettingsTab: View {
    @AppStorage("mcp.executablePath") private var mcpPath: String = ""
    @State private var copied = false

    private var configSnippet: String {
        let path = mcpPath.isEmpty ? "/path/to/TVViewerMCP" : mcpPath
        return """
            {
              "mcpServers": {
                "tvviewer": {
                  "command": "\(path)"
                }
              }
            }
            """
    }

    var body: some View {
        Form {
            Section("MCP Server Executable") {
                LabeledContent("Path") {
                    HStack {
                        TextField("Path to TVViewerMCP", text: $mcpPath)
                            .textFieldStyle(.roundedBorder)
                        Button("Browse\u{2026}") {
                            let panel = NSOpenPanel()
                            panel.allowsMultipleSelection = false
                            panel.canChooseDirectories = false
                            if panel.runModal() == .OK, let url = panel.url {
                                mcpPath = url.path
                            }
                        }
                    }
                }
            }

            Section("Configuration Snippet") {
                Text("Add to your Claude Desktop or Claude Code settings:")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(configSnippet)
                    .font(.system(.caption, design: .monospaced))
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .textSelection(.enabled)

                Button(copied ? "Copied!" : "Copy Configuration") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(configSnippet, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                }
            }

            Section("Available Tools") {
                toolRow("tvviewer_status", "Get app and server status")
                toolRow("tvviewer_press", "Press a remote button")
                toolRow("tvviewer_sequence", "Press multiple buttons in order")
                toolRow("tvviewer_screenshot", "Capture current frame as PNG")
                toolRow("tvviewer_capture_devices", "List capture devices")
                toolRow("tvviewer_select_capture", "Select a capture device")
            }
        }
        .formStyle(.grouped)
    }

    private func toolRow(_ name: String, _ description: String) -> some View {
        LabeledContent {
            Text(description)
                .font(.caption)
                .foregroundStyle(.secondary)
        } label: {
            Text(name)
                .font(.system(.caption, design: .monospaced))
        }
    }
}

// MARK: - Keyboard Shortcuts

struct KeyboardShortcutsTab: View {
    var body: some View {
        Form {
            Section("Remote Navigation") {
                shortcutRow("Up", "\u{2318}\u{2191}")
                shortcutRow("Down", "\u{2318}\u{2193}")
                shortcutRow("Left", "\u{2318}\u{2190}")
                shortcutRow("Right", "\u{2318}\u{2192}")
                shortcutRow("Select", "\u{2318}\u{21A9}")
            }
            Section("Remote Controls") {
                shortcutRow("Back", "\u{2318}\u{238B}")
                shortcutRow("TV", "\u{2318}T")
                shortcutRow("Home", "\u{2318}\u{21E7}H")
                shortcutRow("Play/Pause", "\u{2318}Space")
                shortcutRow("Wake", "\u{2318}\u{21E7}W")
                shortcutRow("Sleep", "\u{2318}\u{21E7}S")
            }
            Section("Application") {
                shortcutRow("Copy Screenshot", "\u{2318}\u{21E7}C")
                shortcutRow("Refresh Devices", "\u{2318}\u{21E7}R")
                shortcutRow("Toggle Inspector", "\u{2318}\u{2325}I")
                shortcutRow("Settings", "\u{2318},")
            }
        }
        .formStyle(.grouped)
    }

    private func shortcutRow(_ action: String, _ keys: String) -> some View {
        LabeledContent(action) {
            Text(keys)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}
