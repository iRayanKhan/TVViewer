import Foundation

struct AppStatus: Codable {
    let app: String
    let version: String
    let controlURL: String
    let captureDevices: [CaptureDeviceInfo]
    let selectedCaptureDeviceID: String?
    let selectedCaptureDeviceName: String?
    let captureRunning: Bool
    let remote: RemoteConfiguration
    let lastMessage: String?
}
