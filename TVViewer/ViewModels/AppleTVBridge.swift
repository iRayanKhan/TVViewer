import Foundation

@MainActor
final class AppleTVBridge: ObservableObject {
    enum State: Equatable {
        case idle
        case scanning
        case connecting
        case ready
        case needsPairing
        case awaitingPin
        case paired
        case error(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var connectedDevice: String?
    @Published private(set) var lastCommandError: String?

    private var process: Process?
    private var stdinPipe: Pipe?
    private var readTask: Task<Void, Never>?
    private var processGeneration = 0

    private let pythonPath = "/usr/bin/python3"

    private var scriptPath: String {
        let execURL = URL(fileURLWithPath: ProcessInfo.processInfo.arguments[0])
        let candidates = [
            execURL.deletingLastPathComponent()
                .appendingPathComponent("../Resources/atv_bridge.py").standardized.path,
            execURL.deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Scripts/atv_bridge.py").standardized.path,
        ]
        for path in candidates {
            if FileManager.default.fileExists(atPath: path) {
                return path
            }
        }
        return candidates[0]
    }

    func scan() async -> [ATVDevice] {
        let output = await runOnce(["scan"])
        guard let data = output.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["status"] as? String == "ok",
              let devArr = json["devices"],
              let devData = try? JSONSerialization.data(withJSONObject: devArr),
              let devices = try? JSONDecoder().decode([ATVDevice].self, from: devData)
        else { return [] }
        return devices
    }

    func connect(name: String) {
        disconnect()
        state = .connecting
        connectedDevice = name
        startProcess(mode: "control", target: name)
    }

    func startPairing(name: String) {
        disconnect()
        state = .scanning
        connectedDevice = name
        startProcess(mode: "pair", target: name)
    }

    func submitPin(_ pin: String) {
        guard state == .awaitingPin else { return }
        writeLine(pin)
    }

    func press(_ button: RemoteButton) {
        guard state == .ready else { return }
        let cmd: String = switch button {
        case .up: "up"
        case .down: "down"
        case .left: "left"
        case .right: "right"
        case .select: "select"
        case .menu: "menu"
        case .tv: "top_menu"
        case .home: "home"
        case .playPause: "playpause"
        case .wake: "wake"
        case .sleep: "sleep"
        }
        writeLine(cmd)
    }

    func disconnect() {
        processGeneration += 1
        readTask?.cancel()
        readTask = nil
        if let p = process, p.isRunning {
            writeLine("quit")
            let captured = p
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
                if captured.isRunning { captured.terminate() }
            }
        }
        process = nil
        stdinPipe = nil
        connectedDevice = nil
        state = .idle
    }

    // MARK: - Process Management

    private func startProcess(mode: String, target: String) {
        processGeneration += 1
        let gen = processGeneration
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: pythonPath)
        proc.arguments = [scriptPath, mode, target]

        var env = ProcessInfo.processInfo.environment
        if let path = env["PATH"] {
            let pyBin = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Python/3.9/bin").path
            env["PATH"] = pyBin + ":" + path
        }
        proc.environment = env

        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        proc.standardInput = stdin
        proc.standardOutput = stdout
        proc.standardError = stderr

        stdinPipe = stdin
        process = proc

        do {
            try proc.run()
        } catch {
            state = .error(error.localizedDescription)
            return
        }

        readTask = Task.detached { [weak self] in
            let handle = stdout.fileHandleForReading
            var buffer = Data()
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)

                while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                    let lineData = buffer[buffer.startIndex..<newline]
                    buffer.removeSubrange(buffer.startIndex...newline)
                    if let line = String(data: lineData, encoding: .utf8) {
                        let s = self
                        await MainActor.run {
                            guard s?.processGeneration == gen else { return }
                            s?.handleLine(line)
                        }
                    }
                }
            }
        }

        proc.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.processGeneration == gen else { return }
                if self.state == .paired, let name = self.connectedDevice {
                    self.process = nil
                    self.stdinPipe = nil
                    self.readTask = nil
                    self.state = .connecting
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard self.processGeneration == gen else { return }
                    self.startProcess(mode: "control", target: name)
                    return
                }
                if self.state == .ready, let name = self.connectedDevice {
                    self.process = nil
                    self.stdinPipe = nil
                    self.readTask = nil
                    self.state = .connecting
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard self.processGeneration == gen else { return }
                    self.startProcess(mode: "control", target: name)
                    return
                }
                if self.state == .connecting {
                    self.state = .error("Bridge process exited unexpectedly")
                }
            }
        }
    }

    private func handleLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = json["status"] as? String
        else { return }

        let message = json["message"] as? String ?? ""

        switch status {
        case "ready":
            state = .ready
        case "not_paired":
            state = .needsPairing
        case "pin_required":
            state = .awaitingPin
        case "paired":
            state = .paired
        case "error":
            state = .error(message)
        case "command_error":
            lastCommandError = message
        case "ok":
            lastCommandError = nil
        default:
            break
        }
    }

    private func writeLine(_ text: String) {
        guard let pipe = stdinPipe else { return }
        if let data = (text + "\n").data(using: .utf8) {
            pipe.fileHandleForWriting.write(data)
        }
    }

    private func runOnce(_ args: [String]) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async { [pythonPath, scriptPath] in
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: pythonPath)
                proc.arguments = [scriptPath] + args

                var env = ProcessInfo.processInfo.environment
                if let path = env["PATH"] {
                    let pyBin = FileManager.default.homeDirectoryForCurrentUser
                        .appendingPathComponent("Library/Python/3.9/bin").path
                    env["PATH"] = pyBin + ":" + path
                }
                proc.environment = env

                let stdout = Pipe()
                proc.standardOutput = stdout
                proc.standardError = Pipe()

                do {
                    try proc.run()
                    proc.waitUntilExit()
                } catch {
                    continuation.resume(returning: "")
                    return
                }

                let output = String(
                    data: stdout.fileHandleForReading.readDataToEndOfFile(),
                    encoding: .utf8
                ) ?? ""
                continuation.resume(returning: output)
            }
        }
    }
}
