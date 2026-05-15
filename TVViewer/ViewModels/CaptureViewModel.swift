import AppKit
import AVFoundation
import CoreImage
import CoreMediaIO
import Foundation

final class CaptureViewModel: NSObject, ObservableObject {
    @Published private(set) var devices: [CaptureDeviceInfo] = []
    @Published var selectedDeviceID: String? = UserDefaults.standard.string(forKey: "capture.selectedDeviceID") {
        didSet {
            guard selectedDeviceID != oldValue else { return }
            UserDefaults.standard.set(selectedDeviceID, forKey: "capture.selectedDeviceID")
            startSelectedDevice()
        }
    }
    @Published private(set) var isRunning = false
    @Published private(set) var statusMessage = "No capture device selected"

    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "tvviewer.capture.session")
    private let outputQueue = DispatchQueue(label: "tvviewer.capture.output")
    private let frameLock = NSLock()
    private let ciContext = CIContext()
    private let videoOutput = AVCaptureVideoDataOutput()
    private var latestPixelBuffer: CVPixelBuffer?

    private var connectObserver: NSObjectProtocol?
    private var disconnectObserver: NSObjectProtocol?
    private var simLaunchObserver: NSObjectProtocol?
    private var simTerminateObserver: NSObjectProtocol?
    private var simPollTimer: DispatchSourceTimer?

    override init() {
        super.init()
        enableScreenCaptureDevices()
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ]
        videoOutput.setSampleBufferDelegate(self, queue: outputQueue)

        connectObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureDeviceWasConnected, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshDevices() }

        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureDeviceWasDisconnected, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshDevices() }

        startSimulatorMonitoring()
    }

    deinit {
        if let o = connectObserver { NotificationCenter.default.removeObserver(o) }
        if let o = disconnectObserver { NotificationCenter.default.removeObserver(o) }
        if let o = simLaunchObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        if let o = simTerminateObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        simPollTimer?.cancel()
    }

    // MARK: - Public

    func refreshDevices() {
        let captureDevices = availableVideoDevices()
        var infos: [CaptureDeviceInfo] = []

        for device in captureDevices {
            if device.deviceType == .builtInWideAngleCamera { continue }
            if device.deviceType == .continuityCamera { continue }
            if device.modelID.localizedCaseInsensitiveContains("camera") { continue }

            let name = device.localizedName
            let isIOSDevice = name.localizedCaseInsensitiveContains("iPhone")
                || name.localizedCaseInsensitiveContains("iPad")
                || name.localizedCaseInsensitiveContains("iPod")

            infos.append(CaptureDeviceInfo(
                id: device.uniqueID,
                name: name,
                modelID: device.modelID,
                kind: isIOSDevice ? .iOS : .appleTV
            ))
        }

        infos.append(contentsOf: bootedTVSimulators())
        infos.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        DispatchQueue.main.async {
            self.devices = infos
            if self.selectedDeviceID == nil || !infos.contains(where: { $0.id == self.selectedDeviceID }) {
                self.selectedDeviceID = infos.first?.id
            }
            if infos.isEmpty {
                self.statusMessage = "No Apple TVs found"
            }
        }
    }

    func start() {
        refreshDevices()

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSelectedDevice()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.statusMessage = granted ? "Camera capture access granted" : "Camera capture access denied"
                }
                if granted {
                    self.startSelectedDevice()
                }
            }
        case .denied, .restricted:
            DispatchQueue.main.async {
                self.statusMessage = "Camera capture access is denied in System Settings"
                self.isRunning = false
            }
        @unknown default:
            DispatchQueue.main.async {
                self.statusMessage = "Unknown camera authorization state"
                self.isRunning = false
            }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
            for input in self.session.inputs { self.session.removeInput(input) }
            for output in self.session.outputs { self.session.removeOutput(output) }
            DispatchQueue.main.async {
                self.isRunning = false
                self.statusMessage = "Capture stopped"
            }
        }
    }

    func currentPNG() -> Data? {
        frameLock.lock()
        let pixelBuffer = latestPixelBuffer
        frameLock.unlock()

        guard let pixelBuffer else { return nil }

        let image = CIImage(cvPixelBuffer: pixelBuffer)
        return ciContext.pngRepresentation(
            of: image,
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
    }

    // MARK: - CMIO Setup

    private func enableScreenCaptureDevices() {
        let size = UInt32(MemoryLayout<UInt32>.size)
        var allow: UInt32 = 1

        var prop = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        CMIOObjectSetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, size, &allow
        )

        var wirelessProp = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowWirelessScreenCaptureDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        CMIOObjectSetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject), &wirelessProp, 0, nil, size, &allow
        )
    }

    // MARK: - Simulator Monitoring

    private func startSimulatorMonitoring() {
        let ws = NSWorkspace.shared.notificationCenter

        simLaunchObserver = ws.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == "com.apple.iphonesimulator"
            else { return }
            self?.refreshDevices()
            self?.startSimulatorPolling()
        }

        simTerminateObserver = ws.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == "com.apple.iphonesimulator"
            else { return }
            self?.stopSimulatorPolling()
            self?.refreshDevices()
        }

        if NSWorkspace.shared.runningApplications.contains(where: {
            $0.bundleIdentifier == "com.apple.iphonesimulator"
        }) {
            startSimulatorPolling()
        }
    }

    private func startSimulatorPolling() {
        guard simPollTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 10, repeating: 10)
        timer.setEventHandler { [weak self] in
            self?.refreshSimulators()
        }
        timer.resume()
        simPollTimer = timer
    }

    private func stopSimulatorPolling() {
        simPollTimer?.cancel()
        simPollTimer = nil
    }

    private func refreshSimulators() {
        let sims = bootedTVSimulators()
        DispatchQueue.main.async {
            let currentSims = self.devices.filter { $0.kind == .simulator }
            guard currentSims != sims else { return }
            var updated = self.devices.filter { $0.kind != .simulator }
            updated.append(contentsOf: sims)
            updated.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            self.devices = updated

            if let id = self.selectedDeviceID, !updated.contains(where: { $0.id == id }) {
                self.selectedDeviceID = updated.first?.id
            }
        }
    }

    private func bootedTVSimulators() -> [CaptureDeviceInfo] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl", "list", "devices", "booted", "-j"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()

        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return []
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let runtimes = json["devices"] as? [String: [[String: Any]]]
        else { return [] }

        var result: [CaptureDeviceInfo] = []
        for (runtime, deviceList) in runtimes {
            guard runtime.localizedCaseInsensitiveContains("tvOS") else { continue }
            let tvOSVersion = runtime
                .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.tvOS-", with: "tvOS ")
                .replacingOccurrences(of: "-", with: ".")
            for device in deviceList {
                guard let name = device["name"] as? String,
                      let udid = device["udid"] as? String,
                      let state = device["state"] as? String,
                      state == "Booted"
                else { continue }
                result.append(CaptureDeviceInfo(
                    id: "simulator:\(udid)",
                    name: name,
                    modelID: tvOSVersion,
                    kind: .simulator
                ))
            }
        }
        return result
    }

    // MARK: - Session Management

    private func startSelectedDevice() {
        let selectedID = selectedDeviceID

        if let device = devices.first(where: { $0.id == selectedID }), device.kind == .simulator {
            sessionQueue.async {
                if self.session.isRunning { self.session.stopRunning() }
                for input in self.session.inputs { self.session.removeInput(input) }
                DispatchQueue.main.async {
                    self.isRunning = false
                    self.statusMessage = "\(device.name) — remote control only"
                }
            }
            return
        }

        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }

            guard let device = self.findDevice(id: selectedID) else {
                DispatchQueue.main.async {
                    self.isRunning = false
                    self.statusMessage = "Selected capture source is unavailable"
                }
                return
            }

            do {
                let input = try AVCaptureDeviceInput(device: device)

                self.session.beginConfiguration()
                self.session.sessionPreset = .high
                for existing in self.session.inputs {
                    self.session.removeInput(existing)
                }
                for existing in self.session.outputs {
                    self.session.removeOutput(existing)
                }
                if self.session.canAddInput(input) {
                    self.session.addInput(input)
                }
                if self.session.canAddOutput(self.videoOutput) {
                    self.session.addOutput(self.videoOutput)
                }
                self.session.commitConfiguration()
                self.session.startRunning()

                DispatchQueue.main.async {
                    self.isRunning = true
                    self.statusMessage = "Viewing \(device.localizedName)"
                }
            } catch {
                DispatchQueue.main.async {
                    self.isRunning = false
                    self.statusMessage = error.localizedDescription
                }
            }
        }
    }

    private func findDevice(id: String?) -> AVCaptureDevice? {
        guard let id else { return nil }
        return availableVideoDevices().first { $0.uniqueID == id }
    }

    // MARK: - Device Discovery

    private func availableVideoDevices() -> [AVCaptureDevice] {
        let deviceTypes: [AVCaptureDevice.DeviceType] = [
            .builtInWideAngleCamera, .external, .continuityCamera,
        ]
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: .unspecified
        )
        var devices = discovery.devices
        let knownIDs = Set(devices.map { $0.uniqueID })

        for device in cmioVideoDevices() where !knownIDs.contains(device.uniqueID) {
            devices.append(device)
        }

        return devices
    }

    private func cmioVideoDevices() -> [AVCaptureDevice] {
        var prop = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )

        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, &dataSize
        ) == noErr, dataSize > 0 else { return [] }

        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var ids = [CMIODeviceID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil,
            dataSize, &used, &ids
        ) == noErr else { return [] }

        return ids.compactMap { deviceID in
            var uidProp = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceUID),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            var uid: Unmanaged<CFString>? = nil
            let uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var uidUsed: UInt32 = 0
            guard CMIOObjectGetPropertyData(
                deviceID, &uidProp, 0, nil, uidSize, &uidUsed, &uid
            ) == noErr, let uidStr = uid?.takeUnretainedValue() as String? else { return nil }

            guard let device = AVCaptureDevice(uniqueID: uidStr) else { return nil }
            guard device.hasMediaType(.video) || device.hasMediaType(.muxed) else { return nil }
            return device
        }
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension CaptureViewModel: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameLock.lock()
        latestPixelBuffer = pixelBuffer
        frameLock.unlock()
    }
}
