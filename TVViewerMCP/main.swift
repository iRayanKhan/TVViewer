import Foundation

let base = ProcessInfo.processInfo.environment["TVVIEWER_URL"] ?? "http://127.0.0.1:8976"
await MCPServer(baseURL: base).run()

final class MCPServer {
    private let baseURL: String
    private let urlSession = URLSession(configuration: .ephemeral)

    init(baseURL: String) {
        self.baseURL = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    func run() async {
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            await handle(line: line)
        }
    }

    private func handle(line: String) async {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        let method = object["method"] as? String
        let id = object["id"]

        if id == nil, method?.hasPrefix("notifications/") == true {
            return
        }

        switch method {
        case "initialize":
            send(result: [
                "protocolVersion": "2024-11-05",
                "capabilities": ["tools": [:]],
                "serverInfo": [
                    "name": "tvviewer-mcp",
                    "version": "0.1.0"
                ]
            ], id: id)

        case "tools/list":
            send(result: ["tools": tools()], id: id)

        case "tools/call":
            await callTool(params: object["params"] as? [String: Any] ?? [:], id: id)

        case "ping":
            send(result: [:], id: id)

        default:
            if id != nil {
                send(errorCode: -32601, message: "Unknown method: \(method ?? "nil")", id: id)
            }
        }
    }

    private func callTool(params: [String: Any], id: Any?) async {
        guard let name = params["name"] as? String else {
            send(errorCode: -32602, message: "Missing tool name", id: id)
            return
        }

        let arguments = params["arguments"] as? [String: Any] ?? [:]

        do {
            switch name {
            case "tvviewer_status":
                let response = try await request(path: "/status")
                sendTextResult(prettyBody(response.data), id: id)

            case "tvviewer_press":
                guard let button = arguments["button"] as? String else {
                    send(errorCode: -32602, message: "Missing button", id: id)
                    return
                }
                let response = try await request(
                    path: "/remote/press",
                    method: "POST",
                    json: ["button": button]
                )
                sendTextResult(prettyBody(response.data), id: id)

            case "tvviewer_sequence":
                guard let buttons = arguments["buttons"] as? [String] else {
                    send(errorCode: -32602, message: "Missing buttons", id: id)
                    return
                }
                let delay = arguments["delay_ms"] as? Int ?? arguments["delayMS"] as? Int ?? 350
                let response = try await request(
                    path: "/remote/sequence",
                    method: "POST",
                    json: ["buttons": buttons, "delayMS": delay]
                )
                sendTextResult(prettyBody(response.data), id: id)

            case "tvviewer_screenshot":
                let response = try await request(path: "/screenshot")
                guard response.statusCode == 200 else {
                    sendTextResult(prettyBody(response.data), id: id)
                    return
                }
                send(result: [
                    "content": [[
                        "type": "image",
                        "data": response.data.base64EncodedString(),
                        "mimeType": "image/png"
                    ]]
                ], id: id)

            case "tvviewer_capture_devices":
                let response = try await request(path: "/capture/devices")
                sendTextResult(prettyBody(response.data), id: id)

            case "tvviewer_select_capture":
                guard let captureID = arguments["id"] as? String else {
                    send(errorCode: -32602, message: "Missing capture device id", id: id)
                    return
                }
                let response = try await request(
                    path: "/capture/select",
                    method: "POST",
                    json: ["id": captureID]
                )
                sendTextResult(prettyBody(response.data), id: id)

            case "tvviewer_capture_stop":
                let response = try await request(path: "/capture/stop", method: "POST")
                sendTextResult(prettyBody(response.data), id: id)

            case "tvviewer_capture_start":
                let response = try await request(path: "/capture/start", method: "POST")
                sendTextResult(prettyBody(response.data), id: id)

            default:
                send(errorCode: -32601, message: "Unknown tool: \(name)", id: id)
            }
        } catch {
            send(errorCode: -32603, message: error.localizedDescription, id: id)
        }
    }

    private func tools() -> [[String: Any]] {
        let buttonEnum = ["up", "down", "left", "right", "select", "menu", "home", "playpause"]

        return [
            [
                "name": "tvviewer_status",
                "description": "Return TVViewer capture, remote, and control server status.",
                "inputSchema": ["type": "object", "properties": [:]]
            ],
            [
                "name": "tvviewer_press",
                "description": "Press one Apple TV remote button through the selected TVViewer backend.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "button": [
                            "type": "string",
                            "enum": buttonEnum
                        ]
                    ],
                    "required": ["button"]
                ]
            ],
            [
                "name": "tvviewer_sequence",
                "description": "Press multiple Apple TV remote buttons in order.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "buttons": [
                            "type": "array",
                            "items": [
                                "type": "string",
                                "enum": buttonEnum
                            ]
                        ],
                        "delay_ms": [
                            "type": "integer",
                            "minimum": 0,
                            "default": 350
                        ]
                    ],
                    "required": ["buttons"]
                ]
            ],
            [
                "name": "tvviewer_screenshot",
                "description": "Return the latest visible Apple TV frame as a PNG image.",
                "inputSchema": ["type": "object", "properties": [:]]
            ],
            [
                "name": "tvviewer_capture_devices",
                "description": "List AVFoundation video capture sources visible to TVViewer.",
                "inputSchema": ["type": "object", "properties": [:]]
            ],
            [
                "name": "tvviewer_select_capture",
                "description": "Select a capture device by id.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string"]
                    ],
                    "required": ["id"]
                ]
            ],
            [
                "name": "tvviewer_capture_stop",
                "description": "Stop capturing and release the device so Xcode / devicectl can connect.",
                "inputSchema": ["type": "object", "properties": [:]]
            ],
            [
                "name": "tvviewer_capture_start",
                "description": "Resume capturing from the selected device.",
                "inputSchema": ["type": "object", "properties": [:]]
            ]
        ]
    }

    private func request(path: String, method: String = "GET", json: [String: Any]? = nil) async throws -> (statusCode: Int, data: Data) {
        guard let url = URL(string: "\(baseURL)\(path)") else {
            throw MCPError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        if let json {
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await urlSession.data(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (statusCode, data)
    }

    private func prettyBody(_ data: Data) -> String {
        if let object = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let string = String(data: pretty, encoding: .utf8) {
            return string
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func sendTextResult(_ text: String, id: Any?) {
        send(result: [
            "content": [[
                "type": "text",
                "text": text
            ]]
        ], id: id)
    }

    private func send(result: [String: Any], id: Any?) {
        write([
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "result": result
        ])
    }

    private func send(errorCode: Int, message: String, id: Any?) {
        write([
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "error": [
                "code": errorCode,
                "message": message
            ]
        ])
    }

    private func write(_ object: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else {
            return
        }
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
}

enum MCPError: LocalizedError {
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .invalidURL: "Invalid TVVIEWER_URL"
        }
    }
}
