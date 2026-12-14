// Local HTTP API, bound to 127.0.0.1 only.
//   POST /push   {"title": "...", "text": "...", "progress": 0.4, "color": "RRGGBB", "seconds": 60}
//   GET  /status
import Foundation
import Network

struct Request {
    let method, path: String
    let headers: [String: String]
    let body: Data

    /// nil while the request is still incomplete.
    init?(_ data: Data) {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let start = lines[0].split(separator: " ")
        guard start.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1)
            if parts.count == 2 { headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces) }
        }
        let length = max(0, Int(headers["content-length"] ?? "0") ?? 0)
        let body = data[end.upperBound...]
        guard body.count >= length else { return nil }
        method = String(start[0])
        path = String(start[1])
        self.headers = headers
        self.body = Data(body.prefix(length))
    }

    // Web pages must not be able to drive the display: the Host check stops DNS rebinding,
    // and requiring a JSON content type forces a CORS preflight that we never answer.
    var isLocalHost: Bool { ["127.0.0.1:\(apiPort)", "localhost:\(apiPort)"].contains(headers["host"] ?? "") }
    var isJSON: Bool { headers["content-type"]?.lowercased().hasPrefix("application/json") == true }
}

/// Calls `handle` on the main queue.
func startServer(onFailure: @escaping (String) -> Void,
                 handle: @escaping (Request) -> (Int, [String: Any])) throws -> NWListener {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: apiPort)!)
    let listener = try NWListener(using: parameters)
    listener.stateUpdateHandler = { state in
        if case .failed(let error) = state { onFailure("\(error)") }
    }
    listener.newConnectionHandler = { connection in
        var buffer = Data()
        func answer(_ code: Int, _ json: [String: Any]) {
            let body = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
            let head = "HTTP/1.1 \(code) \(code == 200 ? "OK" : "Error")\r\nContent-Type: application/json\r\n"
                + "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
        }
        func read() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, done, error in
                buffer += data ?? Data()
                if buffer.count > 16_384 { return answer(413, ["error": "too large"]) }
                if let request = Request(buffer) {
                    let (code, json) = handle(request)
                    return answer(code, json)
                }
                if done || error != nil { return connection.cancel() }
                read()
            }
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { connection.cancel() } // no hanging clients
        read()
    }
    listener.start(queue: .main)
    return listener
}
