import Foundation
import Combine

@MainActor
class TransfersViewModel: ObservableObject {
    /// Shared singleton instance - use this everywhere
    static let shared = TransfersViewModel()

    @Published var transfers: [TransferJob] = []
    @Published var isLoading = false
    @Published var error: String?

    private let rcloneService = RcloneService.shared
    private var cancellables = Set<AnyCancellable>()
    private var monitorTask: Task<Void, Never>?

    var activeTransfers: [TransferJob] {
        transfers.filter { $0.isActive }
    }

    var completedTransfers: [TransferJob] {
        transfers.filter { !$0.isActive }
    }

    var hasActiveTransfers: Bool {
        !activeTransfers.isEmpty
    }

    private init() {
        startMonitoring()
    }

    deinit {
        monitorTask?.cancel()
    }

    func startMonitoring() {
        monitorTask = Task {
            while !Task.isCancelled {
                await updateActiveTransfers()
                try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
            }
        }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    private func updateActiveTransfers() async {
        var needsUpdate = false

        // Get current transfer progress from core/stats
        // This provides real-time progress data in the transferring array
        var activeTransferProgress: [Int: TransferringItem] = [:]
        do {
            let stats = try await rcloneService.getCoreStats()
            if let transferring = stats.transferring {
                for item in transferring {
                    // Extract job ID from group (format: "job/XX")
                    if let group = item.group,
                       group.hasPrefix("job/"),
                       let jobId = Int(group.dropFirst(4)) {
                        activeTransferProgress[jobId] = item
                    }
                }
            }
        } catch {
            print("[TransfersViewModel] Failed to get core/stats: \(error)")
        }

        for index in transfers.indices {
            guard transfers[index].isActive, let jobId = transfers[index].jobId else { continue }

            // Check for progress from core/stats (active transfers)
            if let progress = activeTransferProgress[jobId] {
                transfers[index].status = .inProgress
                var updated = false

                if transfers[index].bytesTransferred != progress.bytes {
                    transfers[index].bytesTransferred = progress.bytes
                    updated = true
                }

                // Update speed (prefer speedAvg for smoother display)
                let newSpeed = progress.speedAvg ?? progress.speed
                if transfers[index].speed != newSpeed {
                    transfers[index].speed = newSpeed
                    updated = true
                }

                // Update ETA
                if transfers[index].eta != progress.eta {
                    transfers[index].eta = progress.eta
                    updated = true
                }

                if updated {
                    needsUpdate = true
                }
                continue
            }

            // If not in core/stats, check job/status for completion
            do {
                let status = try await rcloneService.getJobStatus(jobId: jobId)

                if status.finished {
                    if status.success {
                        // For downloads, copy from temp path to final destination
                        if transfers[index].type == .download,
                           let tempPath = transfers[index].tempPath {
                            await copyDownloadedFile(at: index, from: tempPath)
                        } else if transfers[index].type == .upload,
                                  let tempPath = transfers[index].tempPath {
                            // For uploads, clean up the temp file in Docker data folder
                            cleanupTempFile(at: tempPath)
                            transfers[index].status = .completed
                            transfers[index].bytesTransferred = transfers[index].fileSize
                        } else {
                            transfers[index].status = .completed
                            transfers[index].bytesTransferred = transfers[index].fileSize
                        }
                    } else {
                        transfers[index].status = .failed
                        if let error = status.error {
                            transfers[index].error = error
                        }
                        // Clean up temp file on failure too
                        if let tempPath = transfers[index].tempPath {
                            cleanupTempFile(at: tempPath)
                        }
                    }
                    transfers[index].completedAt = Date()
                    needsUpdate = true
                }
            } catch {
                // Job might have completed or been removed
                continue
            }
        }

        // Force SwiftUI to recognize changes by reassigning the array
        if needsUpdate {
            let temp = transfers
            transfers = temp
        }
    }

    /// Copy downloaded file from Docker data folder to final destination
    private func copyDownloadedFile(at index: Int, from tempPath: String) async {
        let destinationPath = transfers[index].destinationPath

        do {
            let tempURL = URL(fileURLWithPath: tempPath)
            let destURL = URL(fileURLWithPath: destinationPath)

            // Create destination directory if needed
            try FileManager.default.createDirectory(
                at: destURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            // Remove existing file at destination if any
            if FileManager.default.fileExists(atPath: destinationPath) {
                try FileManager.default.removeItem(at: destURL)
            }

            // Copy file to final destination
            try FileManager.default.copyItem(at: tempURL, to: destURL)

            // Clean up temp file
            try? FileManager.default.removeItem(at: tempURL)

            transfers[index].status = .completed
            transfers[index].bytesTransferred = transfers[index].fileSize
            print("[TransfersViewModel] Downloaded file copied to: \(destinationPath)")
        } catch {
            transfers[index].status = .failed
            transfers[index].error = "Failed to save file: \(error.localizedDescription)"
            print("[TransfersViewModel] Failed to copy file: \(error)")
        }
    }

    /// Clean up temporary file in Docker data folder
    private func cleanupTempFile(at path: String) {
        do {
            try FileManager.default.removeItem(atPath: path)
            print("[TransfersViewModel] Cleaned up temp file: \(path)")
        } catch {
            print("[TransfersViewModel] Failed to clean up temp file: \(error)")
        }
    }

    func addDownload(remote: Remote, file: FileItem, localDestination: URL) async {
        let job = TransferJob(
            type: .download,
            sourcePath: remote.path(for: file.path),
            destinationPath: localDestination.path,
            fileName: file.name,
            fileSize: file.size,
            status: .pending
        )

        transfers.insert(job, at: 0)

        do {
            // Download to Docker data folder, then copy to final destination when done
            let (jobId, tempPath) = try await rcloneService.downloadFile(
                remote: remote.name,
                remotePath: file.path,
                fileName: file.name
            )

            if let index = transfers.firstIndex(where: { $0.id == job.id }) {
                transfers[index].jobId = jobId
                transfers[index].tempPath = tempPath
                transfers[index].status = .inProgress
            }
        } catch {
            if let index = transfers.firstIndex(where: { $0.id == job.id }) {
                transfers[index].status = .failed
                transfers[index].error = error.localizedDescription
            }
        }
    }

    func addUpload(localFile: URL, remote: Remote, remotePath: String) async {
        let fileSize: Int64
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: localFile.path)
            fileSize = attributes[.size] as? Int64 ?? 0
        } catch {
            fileSize = 0
        }

        let fileName = localFile.lastPathComponent
        let destPath = remotePath.isEmpty ? fileName : "\(remotePath)/\(fileName)"

        let job = TransferJob(
            type: .upload,
            sourcePath: localFile.path,
            destinationPath: remote.path(for: destPath),
            fileName: fileName,
            fileSize: fileSize,
            status: .pending
        )

        transfers.insert(job, at: 0)

        do {
            // Step 1: Copy file to Docker's shared data folder
            let tempPath = "\(rcloneService.dockerHostDataPath)/\(fileName)"
            let tempURL = URL(fileURLWithPath: tempPath)

            // Remove existing file if any
            if FileManager.default.fileExists(atPath: tempPath) {
                try FileManager.default.removeItem(at: tempURL)
            }

            // Copy file to Docker data folder
            try FileManager.default.copyItem(at: localFile, to: tempURL)
            print("[TransfersViewModel] Copied file to Docker data folder: \(tempPath)")

            // Step 2: Tell rclone to upload from Docker's /data folder
            let jobId = try await rcloneService.uploadFile(
                fileName: fileName,
                remote: remote.name,
                remotePath: destPath
            )

            if let index = transfers.firstIndex(where: { $0.id == job.id }) {
                transfers[index].jobId = jobId
                transfers[index].tempPath = tempPath  // Track for cleanup
                transfers[index].status = .inProgress
            }
        } catch {
            if let index = transfers.firstIndex(where: { $0.id == job.id }) {
                transfers[index].status = .failed
                transfers[index].error = error.localizedDescription
            }
        }
    }

    func addBatchDownload(files: [FileItem], remote: Remote) async {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let downloadsPath = documentsPath.appendingPathComponent("Downloads")

        // Create Downloads directory if needed
        try? FileManager.default.createDirectory(at: downloadsPath, withIntermediateDirectories: true)

        for file in files {
            let destination = downloadsPath.appendingPathComponent(file.name)
            await addDownload(remote: remote, file: file, localDestination: destination)
        }
    }

    func cancelTransfer(_ transfer: TransferJob) async {
        guard let jobId = transfer.jobId else { return }

        do {
            try await rcloneService.stopJob(jobId: jobId)
            if let index = transfers.firstIndex(where: { $0.id == transfer.id }) {
                transfers[index].status = .cancelled
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func retryTransfer(_ transfer: TransferJob) async {
        // Remove the failed transfer
        transfers.removeAll { $0.id == transfer.id }

        // Re-add based on type
        switch transfer.type {
        case .download:
            // Parse remote name and path from sourcePath (format: "remoteName:path/to/file")
            guard let (remoteName, remotePath) = parseRemotePath(transfer.sourcePath) else {
                self.error = "Invalid source path for retry"
                return
            }

            let newJob = TransferJob(
                type: .download,
                sourcePath: transfer.sourcePath,
                destinationPath: transfer.destinationPath,
                fileName: transfer.fileName,
                fileSize: transfer.fileSize,
                status: .pending
            )
            transfers.insert(newJob, at: 0)

            do {
                let (jobId, tempPath) = try await rcloneService.downloadFile(
                    remote: remoteName,
                    remotePath: remotePath,
                    fileName: transfer.fileName
                )

                if let index = transfers.firstIndex(where: { $0.id == newJob.id }) {
                    transfers[index].jobId = jobId
                    transfers[index].tempPath = tempPath
                    transfers[index].status = .inProgress
                }
            } catch {
                if let index = transfers.firstIndex(where: { $0.id == newJob.id }) {
                    transfers[index].status = .failed
                    transfers[index].error = error.localizedDescription
                }
            }

        case .upload:
            // Parse remote name and path from destinationPath (format: "remoteName:path/to/file")
            guard let (remoteName, remotePath) = parseRemotePath(transfer.destinationPath) else {
                self.error = "Invalid destination path for retry"
                return
            }

            // Verify local file still exists
            guard FileManager.default.fileExists(atPath: transfer.sourcePath) else {
                self.error = "Source file no longer exists"
                return
            }

            let newJob = TransferJob(
                type: .upload,
                sourcePath: transfer.sourcePath,
                destinationPath: transfer.destinationPath,
                fileName: transfer.fileName,
                fileSize: transfer.fileSize,
                status: .pending
            )
            transfers.insert(newJob, at: 0)

            do {
                // Copy file to Docker's shared data folder
                let tempPath = "\(rcloneService.dockerHostDataPath)/\(transfer.fileName)"
                let tempURL = URL(fileURLWithPath: tempPath)
                let sourceURL = URL(fileURLWithPath: transfer.sourcePath)

                if FileManager.default.fileExists(atPath: tempPath) {
                    try FileManager.default.removeItem(at: tempURL)
                }
                try FileManager.default.copyItem(at: sourceURL, to: tempURL)

                let jobId = try await rcloneService.uploadFile(
                    fileName: transfer.fileName,
                    remote: remoteName,
                    remotePath: remotePath
                )

                if let index = transfers.firstIndex(where: { $0.id == newJob.id }) {
                    transfers[index].jobId = jobId
                    transfers[index].tempPath = tempPath
                    transfers[index].status = .inProgress
                }
            } catch {
                if let index = transfers.firstIndex(where: { $0.id == newJob.id }) {
                    transfers[index].status = .failed
                    transfers[index].error = error.localizedDescription
                }
            }

        case .copy, .move:
            // Parse source and destination remotes
            guard let (srcRemote, srcPath) = parseRemotePath(transfer.sourcePath),
                  let (dstRemote, dstPath) = parseRemotePath(transfer.destinationPath) else {
                self.error = "Invalid paths for retry"
                return
            }

            let newJob = TransferJob(
                type: transfer.type,
                sourcePath: transfer.sourcePath,
                destinationPath: transfer.destinationPath,
                fileName: transfer.fileName,
                fileSize: transfer.fileSize,
                status: .pending
            )
            transfers.insert(newJob, at: 0)

            do {
                if transfer.type == .copy {
                    try await rcloneService.copyFile(
                        srcRemote: srcRemote,
                        srcPath: srcPath,
                        dstRemote: dstRemote,
                        dstPath: dstPath
                    )
                } else {
                    try await rcloneService.moveFile(
                        srcRemote: srcRemote,
                        srcPath: srcPath,
                        dstRemote: dstRemote,
                        dstPath: dstPath
                    )
                }

                if let index = transfers.firstIndex(where: { $0.id == newJob.id }) {
                    transfers[index].status = .completed
                    transfers[index].completedAt = Date()
                }
            } catch {
                if let index = transfers.firstIndex(where: { $0.id == newJob.id }) {
                    transfers[index].status = .failed
                    transfers[index].error = error.localizedDescription
                }
            }
        }
    }

    /// Parse a remote path in format "remoteName:path/to/file" into components
    private func parseRemotePath(_ path: String) -> (remoteName: String, remotePath: String)? {
        guard let colonIndex = path.firstIndex(of: ":") else { return nil }
        let remoteName = String(path[..<colonIndex])
        let remotePath = String(path[path.index(after: colonIndex)...])
        return (remoteName, remotePath)
    }

    func clearCompleted() {
        transfers.removeAll { !$0.isActive }
    }

    func clearAll() {
        // Cancel active transfers first
        for transfer in activeTransfers {
            Task {
                await cancelTransfer(transfer)
            }
        }
        transfers.removeAll()
    }
}
