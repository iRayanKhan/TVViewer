import Foundation
import Network

struct HTTPRequest {
    let method: String
    let target: String
    let path: String
    let queryItems: [URLQueryItem]
    let headers: [String: String]
    let body: Data

    init?(data: Data) {
        guard let separator = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerData = data.subdata(in: 0..<separator.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let requestParts = requestLine.split(separator: " ", maxSplits: 2).map(String.init)
        guard requestParts.count >= 2 else { return nil }

        var parsedHeaders: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            parsedHeaders[name] = value
        }

        let contentLength = Int(parsedHeaders["content-length"] ?? "0") ?? 0
        let bodyStart = separator.upperBound
        guard data.count >= bodyStart + contentLength else { return nil }

        method = requestParts[0]
        target = requestParts[1]
        headers = parsedHeaders
        body = data.subdata(in: bodyStart..<(bodyStart + contentLength))

        let components = URLComponents(string: "http://localhost\(target)")
        path = components?.path ?? target
        queryItems = components?.queryItems ?? []
    }
}

struct HTTPResponse {
    let statusCode: Int
    let reason: String
    var headers: [String: String]
    let body: Data

    init(statusCode: Int, reason: String? = nil, headers: [String: String] = [:], body: Data = Data()) {
        self.statusCode = statusCode
        self.reason = reason ?? HTTPResponse.defaultReason(statusCode)
        self.headers = headers
        self.body = body
    }

    static func json<T: Encodable>(_ value: T, statusCode: Int = 200) -> HTTPResponse {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(value)
            return HTTPResponse(
                statusCode: statusCode,
                headers: ["Content-Type": "application/json; charset=utf-8"],
                body: data
            )
        } catch {
            return text("JSON encoding failed: \(error.localizedDescription)", statusCode: 500)
        }
    }

    static func jsonObject(_ object: Any, statusCode: Int = 200) -> HTTPResponse {
        do {
            let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
            return HTTPResponse(
                statusCode: statusCode,
                headers: ["Content-Type": "application/json; charset=utf-8"],
                body: data
            )
        } catch {
            return text("JSON encoding failed: \(error.localizedDescription)", statusCode: 500)
        }
    }

    static func text(_ text: String, statusCode: Int = 200) -> HTTPResponse {
        HTTPResponse(
            statusCode: statusCode,
            headers: ["Content-Type": "text/plain; charset=utf-8"],
            body: Data(text.utf8)
        )
    }

    static func png(_ data: Data) -> HTTPResponse {
        HTTPResponse(statusCode: 200, headers: ["Content-Type": "image/png"], body: data)
    }

    static func noContent() -> HTTPResponse {
        HTTPResponse(statusCode: 204)
    }

    func serialized() -> Data {
        var allHeaders = headers
        allHeaders["Content-Length"] = "\(body.count)"
        allHeaders["Connection"] = "close"
        allHeaders["Access-Control-Allow-Origin"] = "*"
        allHeaders["Access-Control-Allow-Methods"] = "GET, POST, OPTIONS"
        allHeaders["Access-Control-Allow-Headers"] = "Content-Type"

        var header = "HTTP/1.1 \(statusCode) \(reason)\r\n"
        for key in allHeaders.keys.sorted() {
            header += "\(key): \(allHeaders[key] ?? "")\r\n"
        }
        header += "\r\n"

        var data = Data(header.utf8)
        data.append(body)
        return data
    }

    private static func defaultReason(_ statusCode: Int) -> String {
        switch statusCode {
        case 200: "OK"
        case 204: "No Content"
        case 400: "Bad Request"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 500: "Internal Server Error"
        default: "OK"
        }
    }
}

final class ControlHTTPServer {
    let port: UInt16

    private let handler: (HTTPRequest) async -> HTTPResponse
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "tvviewer.control.http")

    init(port: UInt16, handler: @escaping (HTTPRequest) async -> HTTPResponse) {
        self.port = port
        self.handler = handler
    }

    func start() throws {
        if listener != nil {
            return
        }

        let parameters = NWParameters.tcp
        if let address = IPv4Address("127.0.0.1"), let endpointPort = NWEndpoint.Port(rawValue: port) {
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(address), port: endpointPort)
        }

        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1_048_576) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            if error != nil {
                connection.cancel()
                return
            }

            var nextBuffer = buffer
            if let data {
                nextBuffer.append(data)
            }

            if let request = HTTPRequest(data: nextBuffer) {
                Task {
                    let response: HTTPResponse
                    if request.method == "OPTIONS" {
                        response = .noContent()
                    } else {
                        response = await self.handler(request)
                    }
                    connection.send(content: response.serialized(), completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
            } else if isComplete {
                connection.cancel()
            } else {
                self.receive(on: connection, buffer: nextBuffer)
            }
        }
    }
}
