import Foundation

enum RemoteType: String, Codable, CaseIterable, Identifiable {
    case drive = "drive"
    case dropbox = "dropbox"
    case onedrive = "onedrive"
    case pixeldrain = "pixeldrain"
    case local = "local"
    case sftp = "sftp"
    case s3 = "s3"
    case webdav = "webdav"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .drive: return "Google Drive"
        case .dropbox: return "Dropbox"
        case .onedrive: return "OneDrive"
        case .pixeldrain: return "Pixeldrain"
        case .local: return "Local Storage"
        case .sftp: return "SFTP"
        case .s3: return "Amazon S3"
        case .webdav: return "WebDAV"
        }
    }

    var iconName: String {
        switch self {
        case .drive: return "externaldrive.badge.icloud"
        case .dropbox: return "shippingbox"
        case .onedrive: return "cloud"
        case .pixeldrain: return "arrow.up.to.line.circle"
        case .local: return "folder"
        case .sftp: return "server.rack"
        case .s3: return "externaldrive.connected.to.line.below"
        case .webdav: return "globe"
        }
    }

    var requiresOAuth: Bool {
        switch self {
        case .drive, .dropbox, .onedrive:
            return true
        default:
            return false
        }
    }
}

struct Remote: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var type: RemoteType
    var config: [String: String]

    init(id: UUID = UUID(), name: String, type: RemoteType, config: [String: String] = [:]) {
        self.id = id
        self.name = name
        self.type = type
        self.config = config
    }

    var rclonePath: String {
        "\(name):"
    }

    func path(for subpath: String) -> String {
        if subpath.isEmpty {
            return rclonePath
        }
        return "\(name):\(subpath)"
    }
}

struct RemoteListResponse: Codable {
    let remotes: [String]
}

struct RemoteConfigResponse: Codable {
    let type: String
    let name: String
    let opt: [String: String]?
}
