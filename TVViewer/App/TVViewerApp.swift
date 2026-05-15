import AppKit
import SwiftUI

@main
struct TVViewerApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(viewModel)
                .task { viewModel.start() }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About TVViewer") { showAbout() }
            }

            CommandGroup(after: .newItem) {
                Divider()
                Button("Copy Screenshot") {
                    viewModel.copyScreenshotToPasteboard()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            }

            CommandGroup(before: .toolbar) {
                Button(viewModel.showInspector ? "Hide Inspector" : "Show Inspector") {
                    viewModel.showInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Button("Refresh Devices") {
                    viewModel.refreshCaptureDevices()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()
            }

            CommandMenu("Remote") {
                Button("Up") { Task { await viewModel.press(.up) } }
                    .keyboardShortcut(.upArrow, modifiers: [.command])
                Button("Down") { Task { await viewModel.press(.down) } }
                    .keyboardShortcut(.downArrow, modifiers: [.command])
                Button("Left") { Task { await viewModel.press(.left) } }
                    .keyboardShortcut(.leftArrow, modifiers: [.command])
                Button("Right") { Task { await viewModel.press(.right) } }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
                Button("Select") { Task { await viewModel.press(.select) } }
                    .keyboardShortcut(.return, modifiers: [.command])

                Divider()

                Button("Back") { Task { await viewModel.press(.menu) } }
                    .keyboardShortcut(.escape, modifiers: [.command])
                Button("TV") { Task { await viewModel.press(.tv) } }
                    .keyboardShortcut("t", modifiers: [.command])
                Button("Home") { Task { await viewModel.press(.home) } }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Play/Pause") { Task { await viewModel.press(.playPause) } }
                    .keyboardShortcut(" ", modifiers: [.command])

                Divider()

                Button("Wake") { Task { await viewModel.press(.wake) } }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
                Button("Sleep") { Task { await viewModel.press(.sleep) } }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
            }

            CommandMenu("MCP") {
                Button("Server: \(viewModel.isServerRunning ? "Running" : "Stopped")") { }
                    .disabled(true)

                Button(viewModel.controlURL) { }
                    .disabled(true)

                Divider()

                Menu("Available Tools") {
                    Button("tvviewer_status") { }.disabled(true)
                    Button("tvviewer_press") { }.disabled(true)
                    Button("tvviewer_sequence") { }.disabled(true)
                    Button("tvviewer_screenshot") { }.disabled(true)
                    Button("tvviewer_capture_devices") { }.disabled(true)
                    Button("tvviewer_select_capture") { }.disabled(true)
                }

                Divider()

                Button("Copy Control URL") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(viewModel.controlURL, forType: .string)
                }

                Button("Copy MCP Configuration") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(viewModel.mcpConfigSnippet, forType: .string)
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(viewModel)
        }
    }

    private func showAbout() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = 2

        let credits = NSMutableAttributedString()
        credits.append(NSAttributedString(
            string: "Apple TV viewer and remote control for macOS\n\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: style,
            ]
        ))
        credits.append(NSAttributedString(
            string:
                "AVFoundation capture \u{2022} PyATV remote control\nSimulator integration \u{2022} MCP server \u{2022} HTTP API\n\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10),
                .foregroundColor: NSColor.tertiaryLabelColor,
                .paragraphStyle: style,
            ]
        ))
        credits.append(NSAttributedString(
            string: "\u{00A9} 2024 TVViewer",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10),
                .foregroundColor: NSColor.quaternaryLabelColor,
                .paragraphStyle: style,
            ]
        ))

        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .applicationName: "TVViewer",
            .credits: credits,
        ])
    }
}
