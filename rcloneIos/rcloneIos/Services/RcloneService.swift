import Foundation
import Combine

/// High-level service for rclone operations
/// Wraps RcloneBridge with typed Swift APIs
@MainActor
class RcloneService: ObservableObject {
    static let shared = RcloneService()

    @Published var remotes: [Remote] = []
    @Published var isLoading = false
    @Published var error: RcloneError?

    private let bridge = RcloneBridge.shared

    /// Docker container's data folder path (used for downloads)
    /// Container path: /data  ->  Host path: configured below
    let dockerContainerDataPath = "/data"
    /// Path to the docker/data folder - update this to match your setup
    let dockerHostDataPath: String = {
        // Try to find the docker/data folder relative to the app
        let homeDir = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(homeDir)/rcloneIos/docker/data"
    }()

    private init() {}

    @Published var isConnected = false
    @Published var serverVersion: String?

    // MARK: - Lifecycle

    /// Initialize connection to rclone server
    func initialize() async {
        isLoading = true
        defer { isLoading = false }

        let connected = await bridge.initialize() as Bool
        isConnected = connected

        if connected {
            if let version = try? await getVersion() {
                serverVersion = version
                print("[RcloneService] Connected to rclone \(version)")
            }
            await refreshRemotes()
        } else {
            error = .serverUnreachable
        }
    }

    /// Configure server connection
    func configureServer(host: String, port: Int, useHTTPS: Bool = false) {
        bridge.serverConfig = RcloneServerConfig(host: host, port: port, useHTTPS: useHTTPS)
        isConnected = false
        serverVersion = nil
    }

    func finalize() {
        bridge.finalize()
        isConnected = false
    }

    /// Test server connection
    func testConnection() async -> Bool {
        let (success, version) = await bridge.testConnection()
        isConnected = success
        serverVersion = version
        return success
    }

    // MARK: - Remote Management

    /// List all configured remotes
    func listRemotes() async throws -> [String] {
        let result = await bridge.rpc(method: "config/listremotes", input: "{}")

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        let response = try RcloneBridge.decode(RemoteListResponse.self, from: result.output)
        return response.remotes
    }

    /// Refresh remotes list
    func refreshRemotes() async {
        isLoading = true
        defer { isLoading = false }

        do {
            let remoteNames = try await listRemotes()
            var loadedRemotes: [Remote] = []

            for name in remoteNames {
                if let remote = try? await getRemoteConfig(name: name) {
                    loadedRemotes.append(remote)
                }
            }

            self.remotes = loadedRemotes
            self.error = nil
        } catch let err as RcloneError {
            self.error = err
        } catch {
            self.error = .rpcError(status: -1, message: error.localizedDescription)
        }
    }

    /// Get configuration for a specific remote
    func getRemoteConfig(name: String) async throws -> Remote {
        let input = """
        {"name": "\(name)"}
        """
        let result = await bridge.rpc(method: "config/get", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        // Parse config to determine type
        let config = try RcloneBridge.decode([String: String].self, from: result.output)
        let typeString = config["type"] ?? "unknown"
        let remoteType = RemoteType(rawValue: typeString) ?? .local

        return Remote(name: name, type: remoteType, config: config)
    }

    /// Create a new remote
    func createRemote(name: String, type: RemoteType, parameters: [String: String]) async throws {
        var params = parameters
        params["type"] = type.rawValue

        let input: [String: Any] = [
            "name": name,
            "type": type.rawValue,
            "parameters": params
        ]

        let inputJson = try JSONSerialization.data(withJSONObject: input)
        let inputString = String(data: inputJson, encoding: .utf8) ?? "{}"

        let result = await bridge.rpc(method: "config/create", input: inputString)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        await refreshRemotes()
    }

    /// Delete a remote
    func deleteRemote(name: String) async throws {
        let input = """
        {"name": "\(name)"}
        """
        let result = await bridge.rpc(method: "config/delete", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        await refreshRemotes()
    }

    // MARK: - File Operations

    /// List files in a remote path
    func listFiles(remote: String, path: String) async throws -> [FileItem] {
        let input = """
        {"fs": "\(remote):", "remote": "\(path)"}
        """

        let result = await bridge.rpc(method: "operations/list", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        let response = try RcloneBridge.decode(FileListResponse.self, from: result.output)
        return response.list.map { $0.toFileItem() }
    }

    /// Create a new folder
    func createFolder(remote: String, path: String) async throws {
        let input = """
        {"fs": "\(remote):", "remote": "\(path)"}
        """

        let result = await bridge.rpc(method: "operations/mkdir", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }
    }

    /// Delete a file
    func deleteFile(remote: String, path: String) async throws {
        let remotePath = "\(remote):\(path)"
        let input = """
        {"fs": "\(remote):", "remote": "\(path)"}
        """

        let result = await bridge.rpc(method: "operations/deletefile", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }
    }

    /// Delete a folder and all contents
    func deleteFolder(remote: String, path: String) async throws {
        let input = """
        {"fs": "\(remote):", "remote": "\(path)"}
        """

        let result = await bridge.rpc(method: "operations/purge", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }
    }

    /// Rename/move a file or folder
    func moveFile(srcRemote: String, srcPath: String, dstRemote: String, dstPath: String) async throws {
        let input = """
        {
            "srcFs": "\(srcRemote):",
            "srcRemote": "\(srcPath)",
            "dstFs": "\(dstRemote):",
            "dstRemote": "\(dstPath)"
        }
        """

        let result = await bridge.rpc(method: "operations/movefile", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }
    }

    /// Copy a file
    func copyFile(srcRemote: String, srcPath: String, dstRemote: String, dstPath: String) async throws {
        let input = """
        {
            "srcFs": "\(srcRemote):",
            "srcRemote": "\(srcPath)",
            "dstFs": "\(dstRemote):",
            "dstRemote": "\(dstPath)"
        }
        """

        let result = await bridge.rpc(method: "operations/copyfile", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }
    }

    /// Move a folder (uses sync/move which copies then deletes source)
    func moveFolder(srcRemote: String, srcPath: String, dstRemote: String, dstPath: String) async throws {
        let input = """
        {
            "srcFs": "\(srcRemote):\(srcPath)",
            "dstFs": "\(dstRemote):\(dstPath)",
            "deleteEmptySrcDirs": true
        }
        """

        let result = await bridge.rpc(method: "sync/move", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }
    }

    /// Copy a folder (uses sync/copy)
    func copyFolder(srcRemote: String, srcPath: String, dstRemote: String, dstPath: String) async throws {
        let input = """
        {
            "srcFs": "\(srcRemote):\(srcPath)",
            "dstFs": "\(dstRemote):\(dstPath)"
        }
        """

        let result = await bridge.rpc(method: "sync/copy", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }
    }

    // MARK: - Transfer Operations

    /// Download a file to Docker's data folder (then copy to final destination)
    /// Returns (jobId, tempFilePath on host)
    func downloadFile(remote: String, remotePath: String, fileName: String) async throws -> (jobId: Int, tempPath: String) {
        // Download to Docker's /data folder (container path)
        // File will be accessible at dockerHostDataPath on the Mac
        let input: [String: Any] = [
            "srcFs": "\(remote):",
            "srcRemote": remotePath,
            "dstFs": dockerContainerDataPath,
            "dstRemote": fileName,
            "_async": true
        ]

        let inputJson = try JSONSerialization.data(withJSONObject: input)
        let inputString = String(data: inputJson, encoding: .utf8) ?? "{}"

        let result = await bridge.rpc(method: "operations/copyfile", input: inputString)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        // Parse job ID from response
        struct AsyncResponse: Codable {
            let jobid: Int
        }
        let response = try RcloneBridge.decode(AsyncResponse.self, from: result.output)

        // Return job ID and the path where file will be on host
        let tempPath = "\(dockerHostDataPath)/\(fileName)"
        return (response.jobid, tempPath)
    }

    /// Upload a file to remote storage
    /// The file must first be copied to dockerHostDataPath, then we tell rclone to upload from dockerContainerDataPath
    /// Returns (jobId, tempPath) where tempPath is the file location in Docker's data folder
    func uploadFile(fileName: String, remote: String, remotePath: String) async throws -> Int {
        // File should already be in Docker's data folder
        // Upload from container's /data path
        let input: [String: Any] = [
            "srcFs": dockerContainerDataPath,
            "srcRemote": fileName,
            "dstFs": "\(remote):",
            "dstRemote": remotePath,
            "_async": true
        ]

        let inputJson = try JSONSerialization.data(withJSONObject: input)
        let inputString = String(data: inputJson, encoding: .utf8) ?? "{}"

        let result = await bridge.rpc(method: "operations/copyfile", input: inputString)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        struct AsyncResponse: Codable {
            let jobid: Int
        }
        let response = try RcloneBridge.decode(AsyncResponse.self, from: result.output)
        return response.jobid
    }

    /// Get job status
    func getJobStatus(jobId: Int) async throws -> JobStatusResponse {
        let input = """
        {"jobid": \(jobId)}
        """

        let result = await bridge.rpc(method: "job/status", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        return try RcloneBridge.decode(JobStatusResponse.self, from: result.output)
    }

    /// Stop a job
    func stopJob(jobId: Int) async throws {
        let input = """
        {"jobid": \(jobId)}
        """

        let result = await bridge.rpc(method: "job/stop", input: input)

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }
    }

    // MARK: - Info

    /// Get rclone version info
    func getVersion() async throws -> String {
        let result = await bridge.rpc(method: "core/version", input: "{}")

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        struct VersionResponse: Codable {
            let version: String
        }
        let response = try RcloneBridge.decode(VersionResponse.self, from: result.output)
        return response.version
    }

    /// Get transfer statistics including active transfers
    func getCoreStats() async throws -> CoreStatsResponse {
        let result = await bridge.rpc(method: "core/stats", input: "{}")

        guard result.isSuccess else {
            throw result.error ?? RcloneError.invalidResponse
        }

        return try RcloneBridge.decode(CoreStatsResponse.self, from: result.output)
    }
}
