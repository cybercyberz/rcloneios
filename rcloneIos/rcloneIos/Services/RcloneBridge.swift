import Foundation

/// Result of an RPC call to rclone server
struct RcloneRPCResult {
    let output: String
    let status: Int

    var isSuccess: Bool {
        status == 200
    }

    var error: RcloneError? {
        guard !isSuccess else { return nil }
        return RcloneError.rpcError(status: status, message: output)
    }
}

/// Errors from rclone operations
enum RcloneError: LocalizedError {
    case notInitialized
    case rpcError(status: Int, message: String)
    case invalidResponse
    case decodingError(Error)
    case encodingError(Error)
    case networkError(Error)
    case serverUnreachable

    var errorDescription: String? {
        switch self {
        case .notInitialized:
            return "Rclone is not initialized"
        case .rpcError(let status, let message):
            return "RPC Error (\(status)): \(message)"
        case .invalidResponse:
            return "Invalid response from rclone"
        case .decodingError(let error):
            return "Failed to decode response: \(error.localizedDescription)"
        case .encodingError(let error):
            return "Failed to encode request: \(error.localizedDescription)"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .serverUnreachable:
            return "Rclone server is not reachable"
        }
    }
}

/// Configuration for rclone server connection
struct RcloneServerConfig {
    var host: String
    var port: Int
    var useHTTPS: Bool

    var baseURL: String {
        let scheme = useHTTPS ? "https" : "http"
        return "\(scheme)://\(host):\(port)"
    }

    static var `default`: RcloneServerConfig {
        // Default to localhost for simulator, use your Mac's IP for device
        RcloneServerConfig(host: "localhost", port: 5572, useHTTPS: false)
    }
}

/// Bridge to rclone server via HTTP API
/// Connects to rclone running in Docker with `rclone rcd`
@MainActor
class RcloneBridge {
    static let shared = RcloneBridge()

    private var isInitialized = false
    private let session: URLSession

    /// Server configuration - can be changed at runtime
    var serverConfig: RcloneServerConfig {
        didSet {
            isInitialized = false
        }
    }

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        self.session = URLSession(configuration: config)
        self.serverConfig = .default
    }

    /// Initialize and verify connection to rclone server
    func initialize() async -> Bool {
        // Test connection with version check
        let result = await rpc(method: "core/version", input: "{}")
        if result.isSuccess {
            isInitialized = true
            print("[RcloneBridge] Connected to rclone server at \(serverConfig.baseURL)")
            return true
        } else {
            isInitialized = false
            print("[RcloneBridge] Failed to connect: \(result.output)")
            return false
        }
    }

    /// Finalize and cleanup
    func finalize() {
        isInitialized = false
        print("[RcloneBridge] Disconnected from rclone server")
    }

    /// Execute an RPC call to rclone server
    nonisolated func rpc(method: String, input: String) async -> RcloneRPCResult {
        let (serverConfig, session) = await (self.serverConfig, self.session)
        let urlString = "\(serverConfig.baseURL)/\(method)"

        guard let url = URL(string: urlString) else {
            return RcloneRPCResult(output: "Invalid URL: \(urlString)", status: 500)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        // Always send a JSON body - rclone requires it
        let body = input.isEmpty ? "{}" : input
        request.httpBody = body.data(using: .utf8)

        do {
            let (data, response) = try await session.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                return RcloneRPCResult(output: "Invalid response type", status: 500)
            }

            let output = String(data: data, encoding: .utf8) ?? ""
            return RcloneRPCResult(output: output, status: httpResponse.statusCode)

        } catch let error as URLError {
            switch error.code {
            case .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet:
                return RcloneRPCResult(output: "Server unreachable: \(error.localizedDescription)", status: 503)
            case .timedOut:
                return RcloneRPCResult(output: "Request timed out", status: 504)
            default:
                return RcloneRPCResult(output: "Network error: \(error.localizedDescription)", status: 500)
            }
        } catch {
            return RcloneRPCResult(output: "Request failed: \(error.localizedDescription)", status: 500)
        }
    }

    /// Check if connected to rclone server
    var initialized: Bool {
        isInitialized
    }

    /// Test server connection
    func testConnection() async -> (success: Bool, version: String?) {
        let result = await rpc(method: "core/version", input: "{}")
        if result.isSuccess {
            if let data = result.output.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let version = json["version"] as? String {
                return (true, version)
            }
            return (true, nil)
        }
        return (false, nil)
    }
}

// MARK: - JSON Helpers

extension RcloneBridge {
    /// Encode a Codable object to JSON string
    static func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        let data = try encoder.encode(value)
        guard let string = String(data: data, encoding: .utf8) else {
            throw RcloneError.encodingError(NSError(domain: "RcloneBridge", code: -1))
        }
        return string
    }

    /// Decode JSON string to a Codable object
    static func decode<T: Decodable>(_ type: T.Type, from string: String) throws -> T {
        guard let data = string.data(using: .utf8) else {
            throw RcloneError.invalidResponse
        }
        let decoder = JSONDecoder()
        return try decoder.decode(type, from: data)
    }
}
