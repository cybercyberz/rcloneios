import SwiftUI

struct FolderPickerView: View {
    let remote: Remote
    let title: String
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var currentPath = ""
    @State private var items: [FileItem] = []
    @State private var isLoading = false
    @State private var error: String?

    private let rcloneService = RcloneService.shared

    var pathComponents: [String] {
        if currentPath.isEmpty {
            return []
        }
        return currentPath.components(separatedBy: "/").filter { !$0.isEmpty }
    }

    var folders: [FileItem] {
        items.filter { $0.isDir }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Current location header
                currentLocationHeader

                if isLoading {
                    ProgressView("Loading...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if folders.isEmpty {
                    emptyState
                } else {
                    folderList
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Select") {
                        onSelect(currentPath)
                        dismiss()
                    }
                }
            }
            .task {
                await loadFolders()
            }
            .alert("Error", isPresented: .init(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "Unknown error")
            }
        }
    }

    private var currentLocationHeader: some View {
        VStack(spacing: 8) {
            // Breadcrumb navigation
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    Button {
                        navigateToRoot()
                    } label: {
                        Image(systemName: "house.fill")
                            .foregroundColor(.accentColor)
                    }

                    if !pathComponents.isEmpty {
                        ForEach(Array(pathComponents.enumerated()), id: \.offset) { index, component in
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundColor(.secondary)

                            Button {
                                navigateToPathComponent(at: index)
                            } label: {
                                Text(component)
                                    .lineLimit(1)
                                    .foregroundColor(index == pathComponents.count - 1 ? .primary : .accentColor)
                            }
                        }
                    }
                }
                .font(.subheadline)
                .padding(.horizontal)
            }

            // Current folder display
            HStack {
                Image(systemName: "folder.fill")
                    .foregroundColor(.accentColor)
                Text(currentPath.isEmpty ? remote.name : pathComponents.last ?? remote.name)
                    .fontWeight(.medium)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color(.systemGray6))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "folder")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text("No subfolders")
                .foregroundColor(.secondary)
            Text("Select this folder or go back")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var folderList: some View {
        List {
            // Back button if not at root
            if !pathComponents.isEmpty {
                Button {
                    navigateBack()
                } label: {
                    HStack {
                        Image(systemName: "arrow.left")
                            .foregroundColor(.accentColor)
                        Text("Back")
                            .foregroundColor(.accentColor)
                    }
                }
            }

            ForEach(folders) { folder in
                Button {
                    navigateToFolder(folder)
                } label: {
                    HStack {
                        Image(systemName: "folder.fill")
                            .foregroundColor(.accentColor)
                        Text(folder.name)
                            .foregroundColor(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    // MARK: - Navigation

    private func loadFolders() async {
        isLoading = true
        do {
            items = try await rcloneService.listFiles(remote: remote.name, path: currentPath)
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    private func navigateToFolder(_ folder: FileItem) {
        currentPath = folder.path
        Task {
            await loadFolders()
        }
    }

    private func navigateBack() {
        guard !pathComponents.isEmpty else { return }
        let newPath = pathComponents.dropLast().joined(separator: "/")
        currentPath = newPath
        Task {
            await loadFolders()
        }
    }

    private func navigateToRoot() {
        currentPath = ""
        Task {
            await loadFolders()
        }
    }

    private func navigateToPathComponent(at index: Int) {
        let components = pathComponents.prefix(index + 1)
        currentPath = components.joined(separator: "/")
        Task {
            await loadFolders()
        }
    }
}

#Preview {
    FolderPickerView(
        remote: Remote(name: "test", type: .drive),
        title: "Move to..."
    ) { path in
        print("Selected: \(path)")
    }
}
