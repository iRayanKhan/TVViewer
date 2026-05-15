import Foundation

struct TVSimulatorInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let deviceTypeIdentifier: String
    let runtimeIdentifier: String
    let state: String
    let udid: String

    var tvOSVersion: String {
        let parts = runtimeIdentifier
            .replacingOccurrences(of: "com.apple.CoreSimulator.SimRuntime.tvOS-", with: "")
            .replacingOccurrences(of: "-", with: ".")
        return "tvOS \(parts)"
    }

    var resolution: String {
        if deviceTypeIdentifier.contains("4K") && !deviceTypeIdentifier.contains("1080p") {
            return "3840 x 2160"
        } else {
            return "1920 x 1080"
        }
    }

    var modelName: String {
        name
    }

    var isBooted: Bool {
        state == "Booted"
    }
}

struct TVRuntime: Identifiable, Hashable {
    let id: String
    let name: String
    let version: String
    let buildVersion: String
    let isAvailable: Bool
    let isInstalled: Bool
}

struct TVDeviceType: Identifiable, Hashable {
    let id: String
    let identifier: String
    let name: String

    var resolution: String {
        if identifier.contains("4K") && !identifier.contains("1080p") {
            return "3840 x 2160"
        } else {
            return "1920 x 1080"
        }
    }
}

struct DownloadableRuntime: Identifiable, Hashable {
    let id: String
    let platform: String
    let version: String
    let buildVersion: String
    let sizeBytes: Int64
    let isInstalled: Bool
    let state: String

    var displayName: String {
        "tvOS \(version)"
    }

    var sizeDescription: String {
        if sizeBytes <= 0 { return "" }
        let gb = Double(sizeBytes) / 1_073_741_824
        if gb >= 1 {
            return String(format: "%.1f GB", gb)
        }
        let mb = Double(sizeBytes) / 1_048_576
        return String(format: "%.0f MB", mb)
    }
}

final class SimulatorManager {

    private static func runSimctl(_ arguments: [String]) -> Data {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl"] + arguments
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()

        do {
            try proc.run()
        } catch {
            return Data()
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return data
    }

    static func availableTVSimulators() -> [TVSimulatorInfo] {
        let data = runSimctl(["list", "devices", "available", "-j"])
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let runtimes = json["devices"] as? [String: [[String: Any]]]
        else { return [] }

        var result: [TVSimulatorInfo] = []
        for (runtime, deviceList) in runtimes {
            guard runtime.localizedCaseInsensitiveContains("tvOS") else { continue }
            for device in deviceList {
                guard let name = device["name"] as? String,
                      let udid = device["udid"] as? String,
                      let state = device["state"] as? String,
                      let deviceType = device["deviceTypeIdentifier"] as? String
                else { continue }
                result.append(TVSimulatorInfo(
                    id: udid,
                    name: name,
                    deviceTypeIdentifier: deviceType,
                    runtimeIdentifier: runtime,
                    state: state,
                    udid: udid
                ))
            }
        }
        result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return result
    }

    static func tvRuntimes() -> [TVRuntime] {
        let data = runSimctl(["list", "runtimes", "-j"])
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let runtimes = json["runtimes"] as? [[String: Any]]
        else { return [] }

        var result: [TVRuntime] = []
        for rt in runtimes {
            guard let name = rt["name"] as? String,
                  name.contains("tvOS"),
                  let identifier = rt["identifier"] as? String,
                  let version = rt["version"] as? String,
                  let isAvailable = rt["isAvailable"] as? Bool
            else { continue }
            let buildVersion = rt["buildversion"] as? String
                ?? rt["buildVersion"] as? String
                ?? ""
            result.append(TVRuntime(
                id: identifier,
                name: name,
                version: version,
                buildVersion: buildVersion,
                isAvailable: isAvailable,
                isInstalled: isAvailable
            ))
        }
        result.sort { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
        return result
    }

    static func tvDeviceTypes() -> [TVDeviceType] {
        let data = runSimctl(["list", "devicetypes", "-j"])
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let deviceTypes = json["devicetypes"] as? [[String: Any]]
        else { return [] }

        var result: [TVDeviceType] = []
        for dt in deviceTypes {
            guard let name = dt["name"] as? String,
                  let identifier = dt["identifier"] as? String,
                  name.contains("Apple TV")
            else { continue }
            result.append(TVDeviceType(
                id: identifier,
                identifier: identifier,
                name: name
            ))
        }
        return result
    }

    static func createSimulator(name: String, deviceType: String, runtime: String) -> (Bool, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl", "create", name, deviceType, runtime]
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
        } catch {
            return (false, error.localizedDescription)
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        if proc.terminationStatus == 0 {
            let udid = String(data: outData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (true, udid)
        } else {
            let err = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown error"
            return (false, err)
        }
    }

    static func deleteSimulator(udid: String) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl", "delete", udid]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
        return proc.terminationStatus == 0
    }

    static func bootSimulator(udid: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl", "boot", udid]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()

        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-a", "Simulator"]
        open.standardOutput = Pipe()
        open.standardError = Pipe()
        try? open.run()
    }

    // simctl runtime list -j returns {UUID: {runtime_info}, ...} — a dict, not an array
    static func downloadableRuntimes() -> [DownloadableRuntime] {
        let data = runSimctl(["runtime", "list", "-j"])
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [] }

        // Might be {"runtimes": [...]} or {UUID: {...}, UUID: {...}}
        let entries: [[String: Any]]
        if let arr = dict["runtimes"] as? [[String: Any]] {
            entries = arr
        } else {
            entries = dict.values.compactMap { $0 as? [String: Any] }
        }

        var result: [DownloadableRuntime] = []
        for rt in entries {
            let platformID = rt["platformIdentifier"] as? String ?? ""
            let runtimeID = rt["runtimeIdentifier"] as? String ?? ""
            let identifier = rt["identifier"] as? String ?? UUID().uuidString

            guard platformID.localizedCaseInsensitiveContains("appletv")
                    || runtimeID.localizedCaseInsensitiveContains("tvOS")
            else { continue }

            let version = rt["version"] as? String ?? "Unknown"
            let build = rt["build"] as? String
                ?? rt["buildversion"] as? String
                ?? rt["buildVersion"] as? String
                ?? ""
            let sizeBytes = rt["sizeBytes"] as? Int64 ?? 0
            let state = rt["state"] as? String ?? ""

            let isInstalled = state.localizedCaseInsensitiveContains("ready")

            result.append(DownloadableRuntime(
                id: identifier,
                platform: "tvOS",
                version: version,
                buildVersion: build,
                sizeBytes: sizeBytes,
                isInstalled: isInstalled,
                state: state
            ))
        }
        result.sort { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
        return result
    }

    static func installRuntime(identifier: String) -> Process {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl", "runtime", "add", identifier]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        return proc
    }
}
