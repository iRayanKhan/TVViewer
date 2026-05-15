import Foundation

struct PressPayload: Codable {
    let button: RemoteButton
}

struct SequencePayload: Codable {
    let buttons: [RemoteButton]
    let delayMS: Int?
}

struct CaptureSelectionPayload: Codable {
    let id: String
}

struct RemoteBackendPayload: Codable {
    let mode: RemoteMode?
    let externalExecutable: String?
    let externalArgumentsTemplate: String?
}

struct ATVDevice: Codable, Identifiable {
    let name: String
    let address: String
    let identifier: String
    let paired: Bool

    var id: String { identifier }
}
