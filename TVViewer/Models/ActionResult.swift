import Foundation

struct ActionResult: Codable {
    let ok: Bool
    let message: String
    let stdout: String?
    let stderr: String?

    static func success(_ message: String, stdout: String? = nil, stderr: String? = nil) -> ActionResult {
        ActionResult(ok: true, message: message, stdout: stdout, stderr: stderr)
    }

    static func failure(_ message: String, stdout: String? = nil, stderr: String? = nil) -> ActionResult {
        ActionResult(ok: false, message: message, stdout: stdout, stderr: stderr)
    }
}
