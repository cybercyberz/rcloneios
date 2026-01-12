import Foundation
import UniformTypeIdentifiers

struct FileItem: Identifiable, Codable, Hashable {
    let id: UUID
    let path: String
    let name: String
    let size: Int64
    let mimeType: String
    let modTime: Date
    let isDir: Bool

    init(
        id: UUID = UUID(),
        path: String,
        name: String,
        size: Int64,
        mimeType: String,
        modTime: Date,
        isDir: Bool
    ) {
        self.id = id
        self.path = path
        self.name = name
        self.size = size
        self.mimeType = mimeType
        self.modTime = modTime
        self.isDir = isDir
    }

    var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    var iconName: String {
        if isDir {
            return "folder.fill"
        }

        switch fileExtension {
        case "pdf":
            return "doc.fill"
        case "doc", "docx":
            return "doc.text.fill"
        case "xls", "xlsx":
            return "tablecells.fill"
        case "ppt", "pptx":
            return "slider.horizontal.below.rectangle"
        case "jpg", "jpeg", "png", "gif", "heic", "webp":
            return "photo.fill"
        case "mp4", "mov", "avi", "mkv", "webm":
            return "film.fill"
        case "mp3", "wav", "aac", "flac", "m4a":
            return "music.note"
        case "zip", "rar", "7z", "tar", "gz":
            return "doc.zipper"
        case "txt", "md":
            return "doc.text"
        case "swift", "js", "py", "java", "cpp", "c", "h", "json", "xml", "html", "css":
            return "chevron.left.forwardslash.chevron.right"
        default:
            return "doc.fill"
        }
    }

    var formattedSize: String {
        if isDir {
            return "--"
        }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: modTime)
    }

    var isImage: Bool {
        ["jpg", "jpeg", "png", "gif", "heic", "webp", "bmp", "tiff"].contains(fileExtension)
    }

    var isVideo: Bool {
        ["mp4", "mov", "avi", "mkv", "webm", "m4v", "flv"].contains(fileExtension)
    }

    var isAudio: Bool {
        ["mp3", "wav", "aac", "flac", "m4a", "ogg", "wma"].contains(fileExtension)
    }

    var isPreviewable: Bool {
        isImage || ["pdf", "txt", "md", "json", "xml", "html", "css", "js"].contains(fileExtension)
    }
}

// Response from rclone operations/list
struct FileListResponse: Codable {
    let list: [RcloneFileItem]
}

struct RcloneFileItem: Codable {
    let Path: String
    let Name: String
    let Size: Int64
    let MimeType: String?
    let ModTime: String
    let IsDir: Bool

    func toFileItem() -> FileItem {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: ModTime) ?? Date()

        return FileItem(
            path: Path,
            name: Name,
            size: Size,
            mimeType: MimeType ?? "application/octet-stream",
            modTime: date,
            isDir: IsDir
        )
    }
}
