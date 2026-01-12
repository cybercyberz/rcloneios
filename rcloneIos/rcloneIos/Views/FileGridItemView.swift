import SwiftUI

enum GridItemSize {
    case small   // ~80pt - 4 per row
    case large   // ~150pt - 2 per row

    var dimension: CGFloat {
        switch self {
        case .small: return 80
        case .large: return 150
        }
    }

    var columns: [GridItem] {
        switch self {
        case .small:
            return [GridItem(.adaptive(minimum: 80, maximum: 100), spacing: 12)]
        case .large:
            return [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 16)]
        }
    }

    var fontSize: Font {
        switch self {
        case .small: return .caption2
        case .large: return .caption
        }
    }

    var iconSize: CGFloat {
        switch self {
        case .small: return 28
        case .large: return 48
        }
    }
}

struct FileGridItemView: View {
    let file: FileItem
    let remote: Remote
    let size: GridItemSize
    let isSelected: Bool
    let isSelectionMode: Bool
    let onTap: () -> Void
    let onDoubleTap: () -> Void

    @State private var thumbnail: UIImage?
    @State private var isLoading = false

    private let thumbnailService = ThumbnailService.shared

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                // Thumbnail/Icon container
                ZStack {
                    // Background
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(.systemGray6))

                    // Thumbnail or icon
                    if let thumbnail = thumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: size.dimension, height: size.dimension)
                            .clipped()
                    } else if isLoading {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        // Fallback to SF Symbol icon
                        Image(systemName: file.iconName)
                            .font(.system(size: size.iconSize))
                            .foregroundColor(file.isDir ? .accentColor : .secondary)
                    }

                    // Video play indicator
                    if file.isVideo && thumbnail != nil {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: size == .large ? 32 : 20))
                            .foregroundColor(.white)
                            .shadow(radius: 2)
                    }

                    // Folder chevron
                    if file.isDir {
                        VStack {
                            Spacer()
                            HStack {
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .padding(4)
                            }
                        }
                    }

                    // Selection indicator
                    if isSelectionMode {
                        VStack {
                            HStack {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundColor(isSelected ? .accentColor : .white)
                                    .shadow(radius: 1)
                                    .padding(6)
                                Spacer()
                            }
                            Spacer()
                        }
                    }
                }
                .frame(width: size.dimension, height: size.dimension)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 3)
                )

                // File name
                Text(file.name)
                    .font(size.fontSize)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.primary)
                    .frame(width: size.dimension)

                // File size (only for large icons and files)
                if size == .large && !file.isDir {
                    Text(file.formattedSize)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .task {
            await loadThumbnail()
        }
    }

    private func loadThumbnail() async {
        guard file.isImage || file.isVideo else { return }
        guard thumbnail == nil else { return }

        isLoading = true
        thumbnail = await thumbnailService.getThumbnail(for: file, remote: remote, size: size.dimension)
        isLoading = false
    }
}

// MARK: - Grid Container View

struct FileGridView: View {
    let files: [FileItem]
    let remote: Remote
    let size: GridItemSize
    let selectedFiles: Set<UUID>
    let isSelectionMode: Bool
    let onTap: (FileItem) -> Void
    let onDoubleTap: (FileItem) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: size.columns, spacing: size == .large ? 16 : 12) {
                ForEach(files) { file in
                    FileGridItemView(
                        file: file,
                        remote: remote,
                        size: size,
                        isSelected: selectedFiles.contains(file.id),
                        isSelectionMode: isSelectionMode,
                        onTap: { onTap(file) },
                        onDoubleTap: { onDoubleTap(file) }
                    )
                }
            }
            .padding()
        }
    }
}

#Preview {
    let sampleFile = FileItem(
        path: "test/photo.jpg",
        name: "photo.jpg",
        size: 1024000,
        mimeType: "image/jpeg",
        modTime: Date(),
        isDir: false
    )

    VStack {
        FileGridItemView(
            file: sampleFile,
            remote: Remote(name: "test", type: .drive),
            size: .large,
            isSelected: false,
            isSelectionMode: false,
            onTap: {},
            onDoubleTap: {}
        )

        FileGridItemView(
            file: sampleFile,
            remote: Remote(name: "test", type: .drive),
            size: .small,
            isSelected: true,
            isSelectionMode: true,
            onTap: {},
            onDoubleTap: {}
        )
    }
    .padding()
}
