import Foundation
import UIKit
import AVFoundation

/// Service for generating and caching thumbnails for images and videos
@MainActor
class ThumbnailService: ObservableObject {
    static let shared = ThumbnailService()

    private let rcloneService = RcloneService.shared
    private var memoryCache: [String: UIImage] = [:]
    private let cacheDirectory: URL
    private let maxMemoryCacheSize = 50 // Maximum items in memory cache

    private init() {
        // Create cache directory
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cacheDirectory = caches.appendingPathComponent("Thumbnails")
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    /// Get thumbnail for a file, loading from cache or generating if needed
    func getThumbnail(for file: FileItem, remote: Remote, size: CGFloat) async -> UIImage? {
        // Only generate thumbnails for images and videos
        guard file.isImage || file.isVideo else { return nil }

        let cacheKey = self.cacheKey(remote: remote.name, path: file.path, size: size)

        // Check memory cache first
        if let cached = memoryCache[cacheKey] {
            return cached
        }

        // Check disk cache
        if let diskCached = loadFromDiskCache(key: cacheKey) {
            memoryCache[cacheKey] = diskCached
            trimMemoryCacheIfNeeded()
            return diskCached
        }

        // Generate thumbnail
        let thumbnail = await generateThumbnail(for: file, remote: remote, size: size)

        if let thumbnail = thumbnail {
            // Save to caches
            memoryCache[cacheKey] = thumbnail
            trimMemoryCacheIfNeeded()
            saveToDiskCache(image: thumbnail, key: cacheKey)
        }

        return thumbnail
    }

    /// Generate thumbnail by downloading file and processing
    private func generateThumbnail(for file: FileItem, remote: Remote, size: CGFloat) async -> UIImage? {
        do {
            // Download file to temp location
            let tempDir = FileManager.default.temporaryDirectory
            let tempFile = tempDir.appendingPathComponent(UUID().uuidString + "_" + file.name)

            // Download using rclone
            let data = try await downloadFileData(remote: remote.name, path: file.path)

            if file.isImage {
                return generateImageThumbnail(from: data, size: size)
            } else if file.isVideo {
                // For videos, we need to save to temp file first
                try data.write(to: tempFile)
                defer { try? FileManager.default.removeItem(at: tempFile) }
                return generateVideoThumbnail(from: tempFile, size: size)
            }
        } catch {
            print("[ThumbnailService] Failed to generate thumbnail: \(error)")
        }

        return nil
    }

    /// Download file data from rclone
    private func downloadFileData(remote: String, path: String) async throws -> Data {
        // Use rclone to read file content
        let input = """
        {"fs": "\(remote):", "remote": "\(path)"}
        """

        // For thumbnails, we'll download using operations/copyfile to a temp location
        let tempFileName = UUID().uuidString
        let tempPath = "\(rcloneService.dockerHostDataPath)/\(tempFileName)"

        let copyInput: [String: Any] = [
            "srcFs": "\(remote):",
            "srcRemote": path,
            "dstFs": rcloneService.dockerContainerDataPath,
            "dstRemote": tempFileName
        ]

        let inputJson = try JSONSerialization.data(withJSONObject: copyInput)
        let inputString = String(data: inputJson, encoding: .utf8) ?? "{}"

        // Synchronous copy (not async job)
        let result = await RcloneBridge.shared.rpc(method: "operations/copyfile", input: inputString)

        guard result.isSuccess else {
            throw NSError(domain: "ThumbnailService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to download file"])
        }

        // Read the downloaded file
        let data = try Data(contentsOf: URL(fileURLWithPath: tempPath))

        // Clean up temp file
        try? FileManager.default.removeItem(atPath: tempPath)

        return data
    }

    /// Generate thumbnail from image data
    func generateImageThumbnail(from data: Data, size: CGFloat) -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }

        let targetSize = CGSize(width: size * 2, height: size * 2) // 2x for retina

        let renderer = UIGraphicsImageRenderer(size: targetSize)
        return renderer.image { context in
            // Calculate aspect-fill rect
            let imageSize = image.size
            let widthRatio = targetSize.width / imageSize.width
            let heightRatio = targetSize.height / imageSize.height
            let scale = max(widthRatio, heightRatio)

            let scaledWidth = imageSize.width * scale
            let scaledHeight = imageSize.height * scale
            let x = (targetSize.width - scaledWidth) / 2
            let y = (targetSize.height - scaledHeight) / 2

            image.draw(in: CGRect(x: x, y: y, width: scaledWidth, height: scaledHeight))
        }
    }

    /// Generate thumbnail from video file (extract first frame)
    func generateVideoThumbnail(from url: URL, size: CGFloat) -> UIImage? {
        let asset = AVAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: size * 2, height: size * 2)

        let time = CMTime(seconds: 0.5, preferredTimescale: 600)

        do {
            let cgImage = try generator.copyCGImage(at: time, actualTime: nil)
            return UIImage(cgImage: cgImage)
        } catch {
            // Try at time 0
            do {
                let cgImage = try generator.copyCGImage(at: .zero, actualTime: nil)
                return UIImage(cgImage: cgImage)
            } catch {
                print("[ThumbnailService] Failed to extract video frame: \(error)")
                return nil
            }
        }
    }

    // MARK: - Caching

    private func cacheKey(remote: String, path: String, size: CGFloat) -> String {
        let sizeString = String(format: "%.0f", size)
        return "\(remote)_\(path)_\(sizeString)".replacingOccurrences(of: "/", with: "_")
    }

    private func diskCachePath(for key: String) -> URL {
        cacheDirectory.appendingPathComponent(key + ".jpg")
    }

    private func loadFromDiskCache(key: String) -> UIImage? {
        let path = diskCachePath(for: key)
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        return UIImage(contentsOfFile: path.path)
    }

    private func saveToDiskCache(image: UIImage, key: String) {
        let path = diskCachePath(for: key)
        if let data = image.jpegData(compressionQuality: 0.7) {
            try? data.write(to: path)
        }
    }

    private func trimMemoryCacheIfNeeded() {
        if memoryCache.count > maxMemoryCacheSize {
            // Remove oldest entries (simple approach - remove random half)
            let keysToRemove = Array(memoryCache.keys.prefix(memoryCache.count / 2))
            for key in keysToRemove {
                memoryCache.removeValue(forKey: key)
            }
        }
    }

    /// Clear all cached thumbnails
    func clearCache() {
        memoryCache.removeAll()
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }
}
