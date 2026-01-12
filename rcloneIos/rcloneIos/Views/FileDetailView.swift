import SwiftUI
import QuickLook

struct FileDetailView: View {
    let file: FileItem
    let remote: Remote
    private let transfersViewModel = TransfersViewModel.shared

    @State private var isDownloading = false
    @State private var localFileURL: URL?  // Tracks downloaded file location
    @State private var previewURL: URL?     // Only set when preview is requested
    @State private var showFlyingAnimation = false
    @State private var downloadButtonFrame: CGRect = .zero
    @State private var error: String?

    var body: some View {
        List {
            Section {
                HStack {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: file.iconName)
                            .font(.system(size: 60))
                            .foregroundColor(.accentColor)

                        Text(file.name)
                            .font(.headline)
                            .multilineTextAlignment(.center)
                    }
                    Spacer()
                }
                .padding(.vertical)
            }

            Section("Details") {
                DetailRow(title: "Size", value: file.formattedSize)
                DetailRow(title: "Modified", value: file.formattedDate)
                DetailRow(title: "Type", value: file.mimeType)
                DetailRow(title: "Path", value: file.path)
            }

            Section {
                Button {
                    Task {
                        await downloadFile()
                    }
                } label: {
                    HStack {
                        Image(systemName: "arrow.down.circle")
                        Text("Download")
                        Spacer()
                        if isDownloading {
                            ProgressView()
                        }
                    }
                }
                .disabled(isDownloading)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: DownloadButtonFrameKey.self,
                            value: geo.frame(in: .global)
                        )
                    }
                )
                .onPreferenceChange(DownloadButtonFrameKey.self) { frame in
                    downloadButtonFrame = frame
                }

                if file.isPreviewable {
                    Button {
                        Task {
                            await downloadAndPreview()
                        }
                    } label: {
                        HStack {
                            Image(systemName: "eye")
                            Text("Preview")
                            Spacer()
                            if isDownloading {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isDownloading)
                }

                Button {
                    shareFile()
                } label: {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("Share")
                    }
                }
                .disabled(localFileURL == nil)
            }

            if let error = error {
                Section {
                    Text(error)
                        .foregroundColor(.red)
                }
            }
        }
        .navigationTitle("File Details")
        .navigationBarTitleDisplayMode(.inline)
        .quickLookPreview($previewURL)
        .overlay {
            if showFlyingAnimation {
                FlyingFileAnimation(
                    iconName: file.iconName,
                    startFrame: downloadButtonFrame
                )
            }
        }
    }

    private func downloadFile() async {
        isDownloading = true
        error = nil

        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let localPath = documentsPath.appendingPathComponent("Downloads").appendingPathComponent(file.name)

        // Create Downloads directory if needed
        try? FileManager.default.createDirectory(
            at: documentsPath.appendingPathComponent("Downloads"),
            withIntermediateDirectories: true
        )

        await transfersViewModel.addDownload(remote: remote, file: file, localDestination: localPath)
        localFileURL = localPath
        isDownloading = false

        // Trigger flying animation
        showFlyingAnimation = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            showFlyingAnimation = false
        }
    }

    private func downloadAndPreview() async {
        await downloadFile()
        if localFileURL != nil {
            previewURL = localFileURL
        }
    }

    private func shareFile() {
        guard let url = localFileURL else { return }

        let activityVC = UIActivityViewController(activityItems: [url], applicationActivities: nil)

        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = windowScene.windows.first,
           let rootVC = window.rootViewController {
            rootVC.present(activityVC, animated: true)
        }
    }
}

struct DetailRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Download Button Frame Preference Key

struct DownloadButtonFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

// MARK: - Flying File Animation

struct FlyingFileAnimation: View {
    let iconName: String
    let startFrame: CGRect

    @State private var animationProgress: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            let screenHeight = geometry.size.height
            let screenWidth = geometry.size.width

            // Start position (download button)
            let startX = startFrame.midX
            let startY = startFrame.midY

            // End position (bottom center, toward tab bar)
            let endX = screenWidth / 2
            let endY = screenHeight - 50

            // Interpolated position
            let currentX = startX + (endX - startX) * animationProgress
            let currentY = startY + (endY - startY) * animationProgress

            // Scale from 1.0 to 0.3
            let scale = 1.0 - (0.7 * animationProgress)

            // Opacity from 1.0 to 0.0
            let opacity = 1.0 - animationProgress

            Image(systemName: iconName)
                .font(.system(size: 40))
                .foregroundColor(.accentColor)
                .scaleEffect(scale)
                .opacity(opacity)
                .position(x: currentX, y: currentY)
                .shadow(color: .accentColor.opacity(0.5), radius: 10)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 0.7)) {
                animationProgress = 1.0
            }
        }
    }
}

#Preview {
    NavigationStack {
        FileDetailView(
            file: FileItem(
                path: "test/file.pdf",
                name: "file.pdf",
                size: 1024000,
                mimeType: "application/pdf",
                modTime: Date(),
                isDir: false
            ),
            remote: Remote(name: "test", type: .drive)
        )
    }
}
