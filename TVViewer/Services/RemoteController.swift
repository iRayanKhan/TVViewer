import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

actor RemoteController {
    func press(
        _ button: RemoteButton,
        configuration: RemoteConfiguration,
        bridge: AppleTVBridge? = nil
    ) async -> ActionResult {
        switch configuration.mode {
        case .disabled:
            return .failure("Remote backend is disabled")
        case .appleTV:
            guard let bridge else {
                return .failure("Apple TV bridge is not available")
            }
            let isReady = await MainActor.run { bridge.state == .ready }
            guard isReady else {
                return .failure("Apple TV not connected")
            }
            await MainActor.run { bridge.press(button) }
            return .success("Sent \(button.title)")
        case .simulator:
            return await MainActor.run {
                SimulatorRemote.press(button)
            }
        case .externalCommand:
            return runExternal(button: button, configuration: configuration)
        }
    }

    func sequence(
        _ buttons: [RemoteButton],
        delayMS: Int,
        configuration: RemoteConfiguration,
        bridge: AppleTVBridge? = nil
    ) async -> ActionResult {
        var messages: [String] = []
        for (index, button) in buttons.enumerated() {
            let result = await press(button, configuration: configuration, bridge: bridge)
            messages.append(result.message)
            if !result.ok {
                return .failure(messages.joined(separator: "\n"), stdout: result.stdout, stderr: result.stderr)
            }
            if index < buttons.count - 1 {
                try? await Task.sleep(nanoseconds: UInt64(max(0, delayMS)) * 1_000_000)
            }
        }
        return .success(messages.joined(separator: "\n"))
    }

    private func runExternal(button: RemoteButton, configuration: RemoteConfiguration) -> ActionResult {
        let executable = configuration.externalExecutable.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !executable.isEmpty else {
            return .failure("External command executable is empty")
        }

        let rendered = configuration.externalArgumentsTemplate
            .replacingOccurrences(of: "{button}", with: button.rawValue)
        let arguments: [String]
        do {
            arguments = try CommandLineSplitter.split(rendered)
        } catch {
            return .failure("Could not parse external arguments: \(error.localizedDescription)")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return .failure(error.localizedDescription)
        }

        let stdoutText = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
        let stderrText = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)

        if process.terminationStatus == 0 {
            return .success("Sent \(button.title)", stdout: stdoutText, stderr: stderrText)
        } else {
            return .failure(
                "External command exited with \(process.terminationStatus)",
                stdout: stdoutText,
                stderr: stderrText
            )
        }
    }
}

// MARK: - Command Line Splitter

enum CommandLineSplitter {
    enum SplitError: LocalizedError {
        case unterminatedQuote(Character)

        var errorDescription: String? {
            switch self {
            case .unterminatedQuote(let quote): "Unterminated \(quote) quote"
            }
        }
    }

    static func split(_ input: String) throws -> [String] {
        var arguments: [String] = []
        var current = ""
        var quote: Character?
        var escaping = false

        for character in input {
            if escaping {
                current.append(character)
                escaping = false
                continue
            }

            if character == "\\" {
                escaping = true
                continue
            }

            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else {
                    current.append(character)
                }
                continue
            }

            if character == "'" || character == "\"" {
                quote = character
            } else if character.isWhitespace {
                if !current.isEmpty {
                    arguments.append(current)
                    current.removeAll()
                }
            } else {
                current.append(character)
            }
        }

        if let quote {
            throw SplitError.unterminatedQuote(quote)
        }
        if escaping {
            current.append("\\")
        }
        if !current.isEmpty {
            arguments.append(current)
        }
        return arguments
    }
}

// MARK: - Simulator Remote

enum SimulatorRemote {
    private static let kKeyLeft: CGKeyCode = 0x7B
    private static let kKeyRight: CGKeyCode = 0x7C
    private static let kKeyDown: CGKeyCode = 0x7D
    private static let kKeyUp: CGKeyCode = 0x7E
    private static let kKeyReturn: CGKeyCode = 0x24
    private static let kKeyEscape: CGKeyCode = 0x35
    private static let kKeySpace: CGKeyCode = 0x31
    private static let kKeyH: CGKeyCode = 0x04

    static func press(_ button: RemoteButton) -> ActionResult {
        guard accessibilityTrusted() else {
            return .failure("Grant TVViewer Accessibility access in System Settings, then retry")
        }
        guard let simulator = runningSimulator() else {
            return .failure("Simulator is not running")
        }

        let key: CGKeyCode
        let modifiers: CGEventFlags
        switch button {
        case .up:
            key = kKeyUp
            modifiers = []
        case .down:
            key = kKeyDown
            modifiers = []
        case .left:
            key = kKeyLeft
            modifiers = []
        case .right:
            key = kKeyRight
            modifiers = []
        case .select:
            key = kKeyReturn
            modifiers = []
        case .menu:
            key = kKeyEscape
            modifiers = []
        case .playPause:
            key = kKeySpace
            modifiers = []
        case .tv, .home:
            key = kKeyH
            modifiers = [.maskCommand, .maskShift]
        case .wake, .sleep:
            return .success("Not applicable for simulator")
        }

        guard sendKey(key, modifiers: modifiers, to: simulator) else {
            return .failure("Could not synthesize keyboard event")
        }
        return .success("Sent \(button.title)")
    }

    private static func accessibilityTrusted() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as NSString
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    private static func runningSimulator() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications
            .first { $0.bundleIdentifier == "com.apple.iphonesimulator" }
    }

    private static func sendKey(
        _ keyCode: CGKeyCode,
        modifiers: CGEventFlags,
        to simulator: NSRunningApplication
    ) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else {
            return false
        }

        down.flags = modifiers
        up.flags = modifiers
        down.postToPid(simulator.processIdentifier)
        Thread.sleep(forTimeInterval: 0.03)
        up.postToPid(simulator.processIdentifier)

        return true
    }
}
