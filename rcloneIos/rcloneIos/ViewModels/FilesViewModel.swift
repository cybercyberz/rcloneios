import Foundation
import Combine

enum SortOption: String, CaseIterable {
    case name = "Name"
    case date = "Date"
    case size = "Size"
    case type = "Type"
}

enum SortOrder {
    case ascending
    case descending

    mutating func toggle() {
        self = self == .ascending ? .descending : .ascending
    }
}

enum ViewMode: String, CaseIterable {
    case list = "List"
    case smallIcons = "Small Icons"
    case largeIcons = "Large Icons"

    var icon: String {
        switch self {
        case .list: return "list.bullet"
        case .smallIcons: return "square.grid.3x3"
        case .largeIcons: return "square.grid.2x2"
        }
    }
}

@MainActor
class FilesViewModel: ObservableObject {
    @Published var files: [FileItem] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var searchText = ""
    @Published var sortOption: SortOption = .name
    @Published var sortOrder: SortOrder = .ascending
    @Published var selectedFiles: Set<UUID> = []
    @Published var isSelectionMode = false
    @Published var viewMode: ViewMode = .list

    let remote: Remote
    @Published var currentPath: String

    private let rcloneService = RcloneService.shared

    var pathComponents: [String] {
        if currentPath.isEmpty {
            return []
        }
        return currentPath.components(separatedBy: "/").filter { !$0.isEmpty }
    }

    var filteredFiles: [FileItem] {
        var result = files

        // Apply search filter
        if !searchText.isEmpty {
            result = result.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }

        // Apply sorting
        result = sortFiles(result)

        return result
    }

    var displayPath: String {
        if currentPath.isEmpty {
            return remote.name
        }
        return "\(remote.name)/\(currentPath)"
    }

    init(remote: Remote, path: String = "") {
        self.remote = remote
        self.currentPath = path
    }

    func loadFiles() async {
        isLoading = true
        error = nil

        do {
            files = try await rcloneService.listFiles(remote: remote.name, path: currentPath)
        } catch {
            self.error = error.localizedDescription
        }

        isLoading = false
    }

    func refresh() async {
        await loadFiles()
    }

    func navigateToFolder(_ folder: FileItem) {
        guard folder.isDir else { return }
        currentPath = folder.path
        Task {
            await loadFiles()
        }
    }

    func navigateBack() {
        guard !pathComponents.isEmpty else { return }
        let newPath = pathComponents.dropLast().joined(separator: "/")
        currentPath = newPath
        Task {
            await loadFiles()
        }
    }

    func navigateToRoot() {
        currentPath = ""
        Task {
            await loadFiles()
        }
    }

    func navigateToPathComponent(at index: Int) {
        let components = pathComponents.prefix(index + 1)
        currentPath = components.joined(separator: "/")
        Task {
            await loadFiles()
        }
    }

    // MARK: - File Operations

    func createFolder(name: String) async -> Bool {
        do {
            let path = currentPath.isEmpty ? name : "\(currentPath)/\(name)"
            try await rcloneService.createFolder(remote: remote.name, path: path)
            await loadFiles()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func deleteFile(_ file: FileItem) async -> Bool {
        do {
            if file.isDir {
                try await rcloneService.deleteFolder(remote: remote.name, path: file.path)
            } else {
                try await rcloneService.deleteFile(remote: remote.name, path: file.path)
            }
            await loadFiles()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func renameFile(_ file: FileItem, newName: String) async -> Bool {
        do {
            let parentPath = (file.path as NSString).deletingLastPathComponent
            let newPath = parentPath.isEmpty ? newName : "\(parentPath)/\(newName)"
            try await rcloneService.moveFile(
                srcRemote: remote.name,
                srcPath: file.path,
                dstRemote: remote.name,
                dstPath: newPath
            )
            await loadFiles()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func deleteSelectedFiles() async {
        for fileId in selectedFiles {
            if let file = files.first(where: { $0.id == fileId }) {
                _ = await deleteFile(file)
            }
        }
        selectedFiles.removeAll()
        isSelectionMode = false
    }

    func moveSelectedFiles(to destinationPath: String) async {
        for fileId in selectedFiles {
            if let file = files.first(where: { $0.id == fileId }) {
                let newPath = destinationPath.isEmpty ? file.name : "\(destinationPath)/\(file.name)"
                do {
                    if file.isDir {
                        // Use sync/move for folders
                        try await rcloneService.moveFolder(
                            srcRemote: remote.name,
                            srcPath: file.path,
                            dstRemote: remote.name,
                            dstPath: newPath
                        )
                    } else {
                        // Use operations/movefile for files
                        try await rcloneService.moveFile(
                            srcRemote: remote.name,
                            srcPath: file.path,
                            dstRemote: remote.name,
                            dstPath: newPath
                        )
                    }
                } catch {
                    self.error = "Failed to move \(file.name): \(error.localizedDescription)"
                }
            }
        }
        selectedFiles.removeAll()
        isSelectionMode = false
        await loadFiles()
    }

    func copySelectedFiles(to destinationPath: String) async {
        for fileId in selectedFiles {
            if let file = files.first(where: { $0.id == fileId }) {
                let newPath = destinationPath.isEmpty ? file.name : "\(destinationPath)/\(file.name)"
                do {
                    if file.isDir {
                        // Use sync/copy for folders
                        try await rcloneService.copyFolder(
                            srcRemote: remote.name,
                            srcPath: file.path,
                            dstRemote: remote.name,
                            dstPath: newPath
                        )
                    } else {
                        // Use operations/copyfile for files
                        try await rcloneService.copyFile(
                            srcRemote: remote.name,
                            srcPath: file.path,
                            dstRemote: remote.name,
                            dstPath: newPath
                        )
                    }
                } catch {
                    self.error = "Failed to copy \(file.name): \(error.localizedDescription)"
                }
            }
        }
        selectedFiles.removeAll()
        isSelectionMode = false
        await loadFiles()
    }

    // MARK: - Selection

    var selectedFileItems: [FileItem] {
        files.filter { selectedFiles.contains($0.id) && !$0.isDir }
    }

    var selectedFolderItems: [FileItem] {
        files.filter { selectedFiles.contains($0.id) && $0.isDir }
    }

    var selectedCount: Int {
        selectedFiles.count
    }

    func toggleSelection(_ file: FileItem) {
        if selectedFiles.contains(file.id) {
            selectedFiles.remove(file.id)
        } else {
            selectedFiles.insert(file.id)
        }
    }

    func selectAll() {
        selectedFiles = Set(files.map { $0.id })
    }

    func deselectAll() {
        selectedFiles.removeAll()
    }

    // MARK: - Sorting

    private func sortFiles(_ files: [FileItem]) -> [FileItem] {
        var sorted = files.sorted { file1, file2 in
            // Folders always come first
            if file1.isDir != file2.isDir {
                return file1.isDir
            }

            let comparison: Bool
            switch sortOption {
            case .name:
                comparison = file1.name.localizedCaseInsensitiveCompare(file2.name) == .orderedAscending
            case .date:
                comparison = file1.modTime < file2.modTime
            case .size:
                comparison = file1.size < file2.size
            case .type:
                comparison = file1.fileExtension.localizedCaseInsensitiveCompare(file2.fileExtension) == .orderedAscending
            }

            return sortOrder == .ascending ? comparison : !comparison
        }

        return sorted
    }

    func cycleSortOption() {
        let allCases = SortOption.allCases
        if let currentIndex = allCases.firstIndex(of: sortOption) {
            let nextIndex = (currentIndex + 1) % allCases.count
            sortOption = allCases[nextIndex]
        }
    }

    func toggleSortOrder() {
        sortOrder.toggle()
    }
}
