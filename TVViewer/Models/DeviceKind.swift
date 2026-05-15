import Foundation

enum DeviceKind: String, Codable, Hashable {
    case appleTV
    case simulator
    case iOS

    var label: String {
        switch self {
        case .appleTV: "Apple TV"
        case .simulator: "Simulator"
        case .iOS: "iOS Device"
        }
    }

    var symbolName: String {
        switch self {
        case .appleTV: "appletv"
        case .simulator: "tv.badge.wifi"
        case .iOS: "iphone"
        }
    }
}

struct CaptureDeviceInfo: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let modelID: String
    let kind: DeviceKind

    var sidebarSubtitle: String {
        switch kind {
        case .simulator:
            return modelID.isEmpty ? "Simulator" : "Simulator · \(modelID)"
        case .appleTV:
            let friendly = Self.friendlyAppleTVModel(modelID)
            return friendly == modelID && !modelID.hasPrefix("AppleTV") ? "Apple TV" : friendly
        case .iOS:
            return modelID.isEmpty ? "iOS Device" : modelID
        }
    }

    static func friendlyAppleTVModel(_ modelID: String) -> String {
        let map: [String: String] = [
            "AppleTV5,3": "Apple TV HD",
            "AppleTV6,2": "Apple TV 4K (1st gen)",
            "AppleTV11,1": "Apple TV 4K (2nd gen)",
            "AppleTV14,1": "Apple TV 4K (3rd gen)",
        ]
        return map[modelID] ?? modelID
    }
}
