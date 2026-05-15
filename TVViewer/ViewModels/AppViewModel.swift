import AppKit
import Combine
import Foundation
@preconcurrency import Vision

@MainActor
final class AppViewModel: ObservableObject {
    @Published private(set) var remoteMode: RemoteMode = .appleTV
    @Published private(set) var logs: [LogEntry] = []
    @Published private(set) var serverMessage = "Control server stopped"
    @Published private(set) var simulatorCapture: SimulatorCapture?
    @Published private(set) var isSimulatorCapturing = false

    @Published var pairingPin = ""
    @Published var showInspector = true
    @Published private(set) var isServerRunning = false
    @Published var currentAppearance = DeviceAppearance()
    @Published var showDebugArea = false

    @Published var externalExecutable: String = UserDefaults.standard.string(
        forKey: "remote.externalExecutable") ?? ""
    {
        didSet { UserDefaults.standard.set(externalExecutable, forKey: "remote.externalExecutable") }
    }

    @Published var externalArgumentsTemplate: String = UserDefaults.standard.string(
        forKey: "remote.externalArgumentsTemplate") ?? "{button}"
    {
        didSet {
            UserDefaults.standard.set(
                externalArgumentsTemplate, forKey: "remote.externalArgumentsTemplate")
        }
    }

    let captureManager = CaptureViewModel()
    let atvBridge = AppleTVBridge()
    let controlPort: UInt16 = 8976

    private let remoteController = RemoteController()
    private var controlServer: ControlHTTPServer?
    private var cancellables = Set<AnyCancellable>()
    private var pinOCRTask: Task<Void, Never>?
    private var started = false

    var controlURL: String {
        "http://127.0.0.1:\(controlPort)"
    }

    var mcpConfigSnippet: String {
        let path = UserDefaults.standard.string(forKey: "mcp.executablePath") ?? ""
        let execPath = path.isEmpty ? "/path/to/TVViewerMCP" : path
        return """
            {
              "mcpServers": {
                "tvviewer": {
                  "command": "\(execPath)"
                }
              }
            }
            """
    }

    var remoteConfiguration: RemoteConfiguration {
        RemoteConfiguration(
            mode: remoteMode,
            externalExecutable: externalExecutable,
            externalArgumentsTemplate: externalArgumentsTemplate
        )
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        captureManager.$selectedDeviceID
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] id in
                self?.connectBridgeIfNeeded()
                self?.loadAppearance(for: id)
            }
            .store(in: &cancellables)

        captureManager.$devices
            .filter { !$0.isEmpty }
            .first()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.connectBridgeIfNeeded()
            }
            .store(in: &cancellables)

        atvBridge.$lastCommandError
            .compactMap { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] error in
                self?.appendLog(error, isError: true)
            }
            .store(in: &cancellables)

        atvBridge.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                if state == .awaitingPin {
                    self?.startPinOCRRetries()
                } else {
                    self?.cancelPinOCRRetries()
                }
            }
            .store(in: &cancellables)

        captureManager.start()
        startControlServer()
    }

    // MARK: - Device Management

    func refreshCaptureDevices() {
        captureManager.refreshDevices()
    }

    func connectBridgeIfNeeded() {
        guard let id = captureManager.selectedDeviceID,
              let device = captureManager.devices.first(where: { $0.id == id })
        else { return }

        switch device.kind {
        case .appleTV:
            remoteMode = .appleTV
            stopSimulatorCapture()
            if atvBridge.connectedDevice == device.name
                && (atvBridge.state == .ready || atvBridge.state == .connecting)
            {
                return
            }
            atvBridge.connect(name: device.name)
        case .simulator:
            remoteMode = .simulator
            atvBridge.disconnect()
            startSimulatorCapture(deviceName: device.name)
        case .iOS:
            remoteMode = .disabled
            stopSimulatorCapture()
            atvBridge.disconnect()
        }
    }

    // MARK: - Pairing

    func pairAppleTV() {
        guard let id = captureManager.selectedDeviceID,
              let device = captureManager.devices.first(where: { $0.id == id }),
              device.kind == .appleTV
        else { return }
        atvBridge.startPairing(name: device.name)
    }

    func submitPairingPin() {
        atvBridge.submitPin(pairingPin)
        pairingPin = ""
    }

    func onPairingComplete() {
        connectBridgeIfNeeded()
    }

    // MARK: - Remote Control

    func press(_ button: RemoteButton) async -> ActionResult {
        let result = await remoteController.press(
            button,
            configuration: remoteConfiguration,
            bridge: atvBridge
        )
        appendLog("\(button.title): \(result.message)", isError: !result.ok)
        return result
    }

    func sequence(_ buttons: [RemoteButton], delayMS: Int = 350) async -> ActionResult {
        let result = await remoteController.sequence(
            buttons,
            delayMS: delayMS,
            configuration: remoteConfiguration,
            bridge: atvBridge
        )
        appendLog("Sequence: \(result.message)", isError: !result.ok)
        return result
    }

    // MARK: - Screenshot

    func copyScreenshotToPasteboard() {
        let data: Data?
        if let simCapture = simulatorCapture {
            data = simCapture.currentPNG()
        } else {
            data = captureManager.currentPNG()
        }

        guard let data, let image = NSImage(data: data) else {
            appendLog("No video frame is available yet", isError: true)
            return
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        appendLog("Copied screenshot to pasteboard", isError: false)
    }

    func statusSnapshot() -> AppStatus {
        let selectedName = captureManager.devices.first(where: {
            $0.id == captureManager.selectedDeviceID
        })?.name
        return AppStatus(
            app: "TVViewer",
            version: "0.1.0",
            controlURL: controlURL,
            captureDevices: captureManager.devices,
            selectedCaptureDeviceID: captureManager.selectedDeviceID,
            selectedCaptureDeviceName: selectedName,
            captureRunning: captureManager.isRunning || isSimulatorCapturing,
            remote: remoteConfiguration,
            lastMessage: logs.first?.message
        )
    }

    // MARK: - Simulator Capture

    private func startSimulatorCapture(deviceName: String) {
        stopSimulatorCapture()
        let capture = SimulatorCapture()
        simulatorCapture = capture
        Task {
            do {
                try await capture.start(matchingWindowTitle: deviceName)
                isSimulatorCapturing = true
                appendLog("Capturing simulator: \(deviceName)", isError: false)
            } catch {
                appendLog("Simulator capture: \(error.localizedDescription)", isError: true)
                simulatorCapture = nil
            }
        }
    }

    private func stopSimulatorCapture() {
        simulatorCapture?.stop()
        simulatorCapture = nil
        isSimulatorCapturing = false
    }

    // MARK: - Auto-OCR PIN

    private func startPinOCRRetries() {
        cancelPinOCRRetries()
        pinOCRTask = Task { @MainActor [weak self] in
            for attempt in 1...10 {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                guard let self, self.atvBridge.state == .awaitingPin else { return }
                self.appendLog("OCR attempt \(attempt)/10…", isError: false)
                self.attemptAutoReadPin()
            }
        }
    }

    private func cancelPinOCRRetries() {
        pinOCRTask?.cancel()
        pinOCRTask = nil
    }

    private func attemptAutoReadPin() {
        guard atvBridge.state == .awaitingPin else { return }
        guard let pngData = captureManager.currentPNG(),
              let nsImage = NSImage(data: pngData),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return }

        let request = VNRecognizeTextRequest { [weak self] request, _ in
            guard let results = request.results as? [VNRecognizedTextObservation] else { return }

            for observation in results {
                guard let text = observation.topCandidates(1).first?.string else { continue }
                let digits = text.filter { $0.isNumber }
                if digits.count == 4 {
                    DispatchQueue.main.async {
                        guard let self, self.atvBridge.state == .awaitingPin else { return }
                        self.pairingPin = String(digits)
                        self.appendLog("Auto-detected PIN: \(digits)", isError: false)
                        self.submitPairingPin()
                    }
                    return
                }
            }

            var allDigits = ""
            let sorted = results.sorted { $0.boundingBox.origin.x < $1.boundingBox.origin.x }
            for observation in sorted {
                guard let text = observation.topCandidates(1).first?.string else { continue }
                allDigits += text.filter { $0.isNumber }
            }
            if allDigits.count == 4 {
                DispatchQueue.main.async {
                    guard let self, self.atvBridge.state == .awaitingPin else { return }
                    self.pairingPin = allDigits
                    self.appendLog("Auto-detected PIN: \(allDigits)", isError: false)
                    self.submitPairingPin()
                }
                return
            }

            DispatchQueue.main.async {
                self?.appendLog("Could not auto-detect PIN from screen", isError: false)
            }
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]

        DispatchQueue.global(qos: .userInitiated).async {
            try? VNImageRequestHandler(cgImage: cgImage).perform([request])
        }
    }

    // MARK: - Control Server

    private func startControlServer() {
        let server = ControlHTTPServer(port: controlPort) { [weak self] request in
            guard let self else {
                return .text("TVViewer is shutting down", statusCode: 500)
            }
            return await self.handleHTTP(request)
        }

        do {
            try server.start()
            controlServer = server
            isServerRunning = true
            serverMessage = "Control server listening on \(controlURL)"
            appendLog(serverMessage, isError: false)
        } catch {
            serverMessage = "Control server failed: \(error.localizedDescription)"
            appendLog(serverMessage, isError: true)
        }
    }

    private func handleHTTP(_ request: HTTPRequest) async -> HTTPResponse {
        switch (request.method, request.path) {
        case ("GET", "/"):
            return .jsonObject([
                "app": "TVViewer",
                "routes": [
                    "GET /status",
                    "GET /screenshot",
                    "GET /capture/devices",
                    "POST /capture/select",
                    "POST /capture/stop",
                    "POST /capture/start",
                    "POST /remote/press",
                    "POST /remote/sequence",
                    "POST /remote/backend",
                ],
            ])

        case ("GET", "/status"):
            return .json(statusSnapshot())

        case ("GET", "/capture/devices"):
            return .json(captureManager.devices)

        case ("POST", "/capture/select"):
            do {
                let payload = try JSONDecoder().decode(
                    CaptureSelectionPayload.self, from: request.body)
                guard captureManager.devices.contains(where: { $0.id == payload.id }) else {
                    return .text("Unknown capture device id", statusCode: 400)
                }
                captureManager.selectedDeviceID = payload.id
                return .json(statusSnapshot())
            } catch {
                return .text(error.localizedDescription, statusCode: 400)
            }

        case ("POST", "/capture/stop"):
            captureManager.stop()
            stopSimulatorCapture()
            appendLog("Capture stopped (device released)", isError: false)
            return .json(statusSnapshot())

        case ("POST", "/capture/start"):
            captureManager.start()
            appendLog("Capture restarted", isError: false)
            return .json(statusSnapshot())

        case ("GET", "/screenshot"):
            let png: Data?
            if let simCapture = simulatorCapture {
                png = simCapture.currentPNG()
            } else {
                png = captureManager.currentPNG()
            }
            guard let png else {
                return .text("No video frame is available yet", statusCode: 404)
            }
            return .png(png)

        case ("POST", "/remote/press"):
            do {
                let payload = try JSONDecoder().decode(PressPayload.self, from: request.body)
                let result = await press(payload.button)
                return .json(result, statusCode: result.ok ? 200 : 500)
            } catch {
                return .text(error.localizedDescription, statusCode: 400)
            }

        case ("POST", "/remote/sequence"):
            do {
                let payload = try JSONDecoder().decode(SequencePayload.self, from: request.body)
                let result = await sequence(payload.buttons, delayMS: payload.delayMS ?? 350)
                return .json(result, statusCode: result.ok ? 200 : 500)
            } catch {
                return .text(error.localizedDescription, statusCode: 400)
            }

        case ("POST", "/remote/backend"):
            do {
                let payload = try JSONDecoder().decode(
                    RemoteBackendPayload.self, from: request.body)
                if let mode = payload.mode {
                    remoteMode = mode
                    if mode == .appleTV {
                        connectBridgeIfNeeded()
                    } else {
                        atvBridge.disconnect()
                    }
                }
                if let externalExecutable = payload.externalExecutable {
                    self.externalExecutable = externalExecutable
                }
                if let externalArgumentsTemplate = payload.externalArgumentsTemplate {
                    self.externalArgumentsTemplate = externalArgumentsTemplate
                }
                appendLog("Updated remote backend", isError: false)
                return .json(statusSnapshot())
            } catch {
                return .text(error.localizedDescription, statusCode: 400)
            }

        default:
            return .text("Not found", statusCode: 404)
        }
    }

    // MARK: - Appearance

    func loadAppearance(for deviceID: String?) {
        guard let deviceID else {
            currentAppearance = DeviceAppearance()
            return
        }
        let key = "appearance.\(deviceID)"
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(DeviceAppearance.self, from: data)
        {
            currentAppearance = decoded
        } else {
            currentAppearance = DeviceAppearance()
        }
    }

    func saveAppearance() {
        guard let deviceID = captureManager.selectedDeviceID else { return }
        let key = "appearance.\(deviceID)"
        if let data = try? JSONEncoder().encode(currentAppearance) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func updateAppearance(_ transform: (inout DeviceAppearance) -> Void) {
        transform(&currentAppearance)
        saveAppearance()
    }

    // MARK: - Logging

    private func appendLog(_ message: String, isError: Bool) {
        logs.insert(LogEntry(message: message, isError: isError), at: 0)
        if logs.count > 80 {
            logs.removeLast(logs.count - 80)
        }
    }
}
