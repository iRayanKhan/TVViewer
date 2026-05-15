import Foundation

enum RemoteMode: String, CaseIterable, Codable, Identifiable {
    case disabled
    case appleTV
    case simulator
    case externalCommand

    var id: String { rawValue }

    var title: String {
        switch self {
        case .disabled: "Disabled"
        case .appleTV: "Apple TV"
        case .simulator: "Simulator"
        case .externalCommand: "External"
        }
    }
}

struct RemoteConfiguration: Codable {
    var mode: RemoteMode
    var externalExecutable: String
    var externalArgumentsTemplate: String
}
