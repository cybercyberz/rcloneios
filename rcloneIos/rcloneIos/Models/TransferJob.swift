import Foundation

enum TransferType: String, Codable {
    case download
    case upload
    case copy
    case move

    var iconName: String {
        switch self {
        case .download: return "arrow.down.circle"
        case .upload: return "arrow.up.circle"
        case .copy: return "doc.on.doc"
        case .move: return "folder.badge.minus"
        }
    }
}

enum TransferStatus: String, Codable {
    case pending
    case inProgress
    case completed
    case failed
    case cancelled

    var iconName: String {
        switch self {
        case .pending: return "clock"
        case .inProgress: return "arrow.triangle.2.circlepath"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .cancelled: return "minus.circle.fill"
        }
    }
}

struct TransferJob: Identifiable, Codable {
    let id: UUID
    let type: TransferType
    let sourcePath: String
    let destinationPath: String
    let fileName: String
    let fileSize: Int64
    var bytesTransferred: Int64
    var speed: Double?  // Bytes per second
    var eta: Int?       // Estimated seconds remaining
    var status: TransferStatus
    var error: String?
    let createdAt: Date
    var completedAt: Date?
    var jobId: Int?
    var tempPath: String?  // For downloads: intermediate path in Docker data folder

    init(
        id: UUID = UUID(),
        type: TransferType,
        sourcePath: String,
        destinationPath: String,
        fileName: String,
        fileSize: Int64,
        bytesTransferred: Int64 = 0,
        speed: Double? = nil,
        eta: Int? = nil,
        status: TransferStatus = .pending,
        error: String? = nil,
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        jobId: Int? = nil,
        tempPath: String? = nil
    ) {
        self.id = id
        self.type = type
        self.sourcePath = sourcePath
        self.destinationPath = destinationPath
        self.fileName = fileName
        self.fileSize = fileSize
        self.bytesTransferred = bytesTransferred
        self.speed = speed
        self.eta = eta
        self.status = status
        self.error = error
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.jobId = jobId
        self.tempPath = tempPath
    }

    var progress: Double {
        guard fileSize > 0 else { return 0 }
        return Double(bytesTransferred) / Double(fileSize)
    }

    var progressText: String {
        let transferred = ByteCountFormatter.string(fromByteCount: bytesTransferred, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
        return "\(transferred) / \(total)"
    }

    var isActive: Bool {
        status == .pending || status == .inProgress
    }

    var speedText: String {
        guard let speed = speed, speed > 0 else { return "" }
        return ByteCountFormatter.string(fromByteCount: Int64(speed), countStyle: .file) + "/s"
    }

    var etaText: String {
        guard let eta = eta, eta > 0 else { return "" }
        let minutes = eta / 60
        let seconds = eta % 60
        if minutes > 0 {
            return "\(minutes)m \(seconds)s"
        } else {
            return "\(seconds)s"
        }
    }
}

// Response from rclone job/status
struct JobStatusResponse: Codable {
    let duration: Double?
    let endTime: String?
    let error: String?
    let finished: Bool
    let group: String?
    let id: Int
    let output: JobOutput?
    let startTime: String?
    let success: Bool
}

struct JobOutput: Codable {
    let bytes: Int64?
    let checks: Int?
    let deletedDirs: Int?
    let deletes: Int?
    let elapsedTime: Double?
    let errors: Int?
    let eta: Int?
    let fatalError: Bool?
    let renames: Int?
    let retryError: Bool?
    let serverSideCopies: Int?
    let serverSideCopyBytes: Int?
    let serverSideMoveBytes: Int?
    let serverSideMoves: Int?
    let speed: Double?
    let totalBytes: Int64?
    let totalChecks: Int?
    let totalTransfers: Int?
    let transferTime: Double?
    let transfers: Int?
}

// Response from rclone core/stats - includes active transfers
struct CoreStatsResponse: Codable {
    let bytes: Int64?
    let speed: Double?
    let transfers: Int?
    let totalBytes: Int64?
    let totalTransfers: Int?
    let transferring: [TransferringItem]?
    let errors: Int?
    let eta: Int?
}

// Individual transfer progress from core/stats
struct TransferringItem: Codable {
    let name: String
    let size: Int64
    let bytes: Int64
    let percentage: Int
    let speed: Double?
    let speedAvg: Double?
    let eta: Int?
    let group: String?  // "job/XX" format - matches jobId
    let srcFs: String?
    let dstFs: String?
}
