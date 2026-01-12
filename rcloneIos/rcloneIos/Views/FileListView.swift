import SwiftUI
import UniformTypeIdentifiers

struct FileListView: View {
    @StateObject private var viewModel: FilesViewModel
    private let transfersViewModel = TransfersViewModel.shared
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var fileToDelete: FileItem?
    @State private var showDeleteConfirmation = false
    @State private var fileToRename: FileItem?
    @State private var showRenameAlert = false
    @State private var newFileName = ""
    @State private var showFilePicker = false
    @State private var showSortMenu = false
    @State private var showMoveSheet = false
    @State private var showCopySheet = false
    @State private var showDeleteSelectedConfirmation = false

    init(remote: Remote, path: String = "") {
        _viewModel = StateObject(wrappedValue: FilesViewModel(remote: remote, path: path))
    }

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.files.isEmpty {
                ProgressView("Loading...")
            } else if viewModel.filteredFiles.isEmpty && viewModel.searchText.isEmpty {
                emptyState
            } else {
                filesContent
            }
        }
        .navigationTitle(viewModel.currentPath.isEmpty ? viewModel.remote.name : viewModel.pathComponents.last ?? viewModel.remote.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(!viewModel.pathComponents.isEmpty)
        .searchable(text: $viewModel.searchText, prompt: "Search files")
        .toolbar {
            // Custom back button for subfolder navigation
            if !viewModel.pathComponents.isEmpty {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        viewModel.navigateBack()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("Back")
                        }
                    }
                }
            }
            toolbarContent
        }
        .refreshable {
            await viewModel.refresh()
        }
        .alert("New Folder", isPresented: $showNewFolderAlert) {
            TextField("Folder name", text: $newFolderName)
            Button("Cancel", role: .cancel) {
                newFolderName = ""
            }
            Button("Create") {
                Task {
                    await viewModel.createFolder(name: newFolderName)
                    newFolderName = ""
                }
            }
        }
        .alert("Delete?", isPresented: $showDeleteConfirmation, presenting: fileToDelete) { file in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task {
                    await viewModel.deleteFile(file)
                }
            }
        } message: { file in
            Text("Are you sure you want to delete '\(file.name)'?")
        }
        .alert("Rename", isPresented: $showRenameAlert, presenting: fileToRename) { file in
            TextField("New name", text: $newFileName)
            Button("Cancel", role: .cancel) {
                newFileName = ""
            }
            Button("Rename") {
                Task {
                    await viewModel.renameFile(file, newName: newFileName)
                    newFileName = ""
                }
            }
        } message: { file in
            Text("Enter new name for '\(file.name)'")
        }
        .alert("Error", isPresented: .init(
            get: { viewModel.error != nil },
            set: { if !$0 { viewModel.error = nil } }
        )) {
            Button("OK") { viewModel.error = nil }
        } message: {
            Text(viewModel.error ?? "Unknown error")
        }
        .sheet(isPresented: $showFilePicker) {
            DocumentPicker { urls in
                for url in urls {
                    Task {
                        await transfersViewModel.addUpload(
                            localFile: url,
                            remote: viewModel.remote,
                            remotePath: viewModel.currentPath
                        )
                    }
                }
            }
        }
        .sheet(isPresented: $showMoveSheet) {
            FolderPickerView(remote: viewModel.remote, title: "Move to...") { destPath in
                Task {
                    await viewModel.moveSelectedFiles(to: destPath)
                }
            }
        }
        .sheet(isPresented: $showCopySheet) {
            FolderPickerView(remote: viewModel.remote, title: "Copy to...") { destPath in
                Task {
                    await viewModel.copySelectedFiles(to: destPath)
                }
            }
        }
        .alert("Delete \(viewModel.selectedCount) items?", isPresented: $showDeleteSelectedConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task {
                    await viewModel.deleteSelectedFiles()
                }
            }
        } message: {
            Text("This action cannot be undone.")
        }
        .task {
            await viewModel.loadFiles()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "folder")
                .font(.system(size: 60))
                .foregroundColor(.secondary)

            Text("Folder is Empty")
                .font(.title2)
                .fontWeight(.semibold)

            HStack(spacing: 16) {
                Button {
                    showNewFolderAlert = true
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.bordered)

                Button {
                    showFilePicker = true
                } label: {
                    Label("Upload", systemImage: "arrow.up")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }

    @ViewBuilder
    private var filesContent: some View {
        switch viewModel.viewMode {
        case .list:
            filesList
        case .smallIcons:
            filesGrid(size: .small)
        case .largeIcons:
            filesGrid(size: .large)
        }
    }

    private func filesGrid(size: GridItemSize) -> some View {
        ScrollView {
            // Breadcrumb navigation
            if !viewModel.pathComponents.isEmpty {
                breadcrumbView
                    .padding(.horizontal)
                    .padding(.top, 8)
            }

            LazyVGrid(columns: size.columns, spacing: size == .large ? 16 : 12) {
                ForEach(viewModel.filteredFiles) { file in
                    FileGridItemView(
                        file: file,
                        remote: viewModel.remote,
                        size: size,
                        isSelected: viewModel.selectedFiles.contains(file.id),
                        isSelectionMode: viewModel.isSelectionMode,
                        onTap: {
                            handleFileTap(file)
                        },
                        onDoubleTap: {
                            if file.isDir {
                                viewModel.navigateToFolder(file)
                            }
                        }
                    )
                    .contextMenu {
                        fileContextMenu(file)
                    }
                }
            }
            .padding()
        }
    }

    private func handleFileTap(_ file: FileItem) {
        if viewModel.isSelectionMode {
            viewModel.toggleSelection(file)
        } else if file.isDir {
            viewModel.navigateToFolder(file)
        }
        // For files in grid view, tap does nothing (need to use context menu or switch to list)
    }

    private var filesList: some View {
        List {
            // Breadcrumb navigation
            if !viewModel.pathComponents.isEmpty {
                Section {
                    breadcrumbView
                }
            }

            // Files
            Section {
                ForEach(viewModel.filteredFiles) { file in
                    fileRow(file)
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var breadcrumbView: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                Button {
                    viewModel.navigateToRoot()
                } label: {
                    Image(systemName: "house")
                        .foregroundColor(.accentColor)
                }

                ForEach(Array(viewModel.pathComponents.enumerated()), id: \.offset) { index, component in
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    Button {
                        viewModel.navigateToPathComponent(at: index)
                    } label: {
                        Text(component)
                            .lineLimit(1)
                            .foregroundColor(index == viewModel.pathComponents.count - 1 ? .primary : .accentColor)
                    }
                }
            }
            .font(.caption)
        }
    }

    private func fileRow(_ file: FileItem) -> some View {
        Group {
            if viewModel.isSelectionMode {
                // In selection mode, tapping toggles selection
                Button {
                    viewModel.toggleSelection(file)
                } label: {
                    FileRowContent(file: file, isSelectionMode: true, isSelected: viewModel.selectedFiles.contains(file.id))
                }
                .buttonStyle(.plain)
            } else if file.isDir {
                Button {
                    viewModel.navigateToFolder(file)
                } label: {
                    FileRowContent(file: file, isSelectionMode: false, isSelected: false)
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink {
                    FileDetailView(file: file, remote: viewModel.remote)
                } label: {
                    FileRowContent(file: file, isSelectionMode: false, isSelected: false)
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                fileToDelete = file
                showDeleteConfirmation = true
            } label: {
                Label("Delete", systemImage: "trash")
            }

            Button {
                fileToRename = file
                newFileName = file.name
                showRenameAlert = true
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            .tint(.orange)
        }
        .contextMenu {
            fileContextMenu(file)
        }
    }

    @ViewBuilder
    private func fileContextMenu(_ file: FileItem) -> some View {
        if file.isDir {
            Button {
                viewModel.navigateToFolder(file)
            } label: {
                Label("Open", systemImage: "folder")
            }
        } else {
            Button {
                Task {
                    let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    let localPath = documentsPath.appendingPathComponent(file.name)
                    await transfersViewModel.addDownload(remote: viewModel.remote, file: file, localDestination: localPath)
                }
            } label: {
                Label("Download", systemImage: "arrow.down.circle")
            }
        }

        Divider()

        Button {
            fileToRename = file
            newFileName = file.name
            showRenameAlert = true
        } label: {
            Label("Rename", systemImage: "pencil")
        }

        Button(role: .destructive) {
            fileToDelete = file
            showDeleteConfirmation = true
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // Selection mode toggle
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                viewModel.isSelectionMode.toggle()
                if !viewModel.isSelectionMode {
                    viewModel.deselectAll()
                }
            } label: {
                Image(systemName: viewModel.isSelectionMode ? "xmark.circle.fill" : "checkmark.circle")
            }
        }

        // Selection mode action buttons
        if viewModel.isSelectionMode && viewModel.selectedCount > 0 {
            // Download button
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task {
                        await transfersViewModel.addBatchDownload(
                            files: viewModel.selectedFileItems,
                            remote: viewModel.remote
                        )
                        viewModel.deselectAll()
                        viewModel.isSelectionMode = false
                    }
                } label: {
                    Image(systemName: "arrow.down.circle")
                }
            }

            // Move button
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showMoveSheet = true
                } label: {
                    Image(systemName: "folder")
                }
            }

            // Copy button
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showCopySheet = true
                } label: {
                    Image(systemName: "doc.on.doc")
                }
            }

            // Delete button
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showDeleteSelectedConfirmation = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }
            }
        }

        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Button {
                    showNewFolderAlert = true
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }

                Button {
                    showFilePicker = true
                } label: {
                    Label("Upload File", systemImage: "arrow.up.doc")
                }

                Divider()

                // Selection options
                if viewModel.isSelectionMode {
                    Button {
                        viewModel.selectAll()
                    } label: {
                        Label("Select All", systemImage: "checkmark.circle.fill")
                    }

                    Button {
                        viewModel.deselectAll()
                    } label: {
                        Label("Deselect All", systemImage: "circle")
                    }

                    Divider()
                }

                // View mode picker
                Menu("View") {
                    ForEach(ViewMode.allCases, id: \.self) { mode in
                        Button {
                            viewModel.viewMode = mode
                        } label: {
                            HStack {
                                Label(mode.rawValue, systemImage: mode.icon)
                                if viewModel.viewMode == mode {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }

                Menu("Sort by") {
                    ForEach(SortOption.allCases, id: \.self) { option in
                        Button {
                            viewModel.sortOption = option
                        } label: {
                            HStack {
                                Text(option.rawValue)
                                if viewModel.sortOption == option {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }

                    Divider()

                    Button {
                        viewModel.toggleSortOrder()
                    } label: {
                        Label(
                            viewModel.sortOrder == .ascending ? "Descending" : "Ascending",
                            systemImage: viewModel.sortOrder == .ascending ? "arrow.down" : "arrow.up"
                        )
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }
}

struct FileRowContent: View {
    let file: FileItem
    let isSelectionMode: Bool
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            if isSelectionMode {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(isSelected ? .accentColor : .secondary)
            }

            Image(systemName: file.iconName)
                .font(.title2)
                .foregroundColor(file.isDir ? .accentColor : .secondary)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 4) {
                Text(file.name)
                    .lineLimit(1)
                    .foregroundColor(.primary)

                HStack {
                    Text(file.formattedSize)
                    Text("•")
                    Text(file.formattedDate)
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }

            Spacer()

            if file.isDir {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}

struct DocumentPicker: UIViewControllerRepresentable {
    let onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void

        init(onPick: @escaping ([URL]) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }
    }
}

#Preview {
    NavigationStack {
        FileListView(remote: Remote(name: "test", type: .drive))
    }
}
