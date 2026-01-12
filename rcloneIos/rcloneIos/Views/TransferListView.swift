import SwiftUI
import QuickLook

struct TransferListView: View {
    @ObservedObject private var viewModel = TransfersViewModel.shared
    @State private var selectedTransfer: TransferJob?
    @State private var showActionSheet = false
    @State private var previewURL: URL?

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.transfers.isEmpty {
                    emptyState
                } else {
                    transfersList
                }
            }
            .navigationTitle("Transfers")
            .toolbar {
                if !viewModel.transfers.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button {
                                viewModel.clearCompleted()
                            } label: {
                                Label("Clear Completed", systemImage: "checkmark.circle")
                            }

                            Button(role: .destructive) {
                                viewModel.clearAll()
                            } label: {
                                Label("Clear All", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "arrow.up.arrow.down.circle")
                .font(.system(size: 60))
                .foregroundColor(.secondary)

            Text("No Transfers")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Downloads and uploads will appear here")
                .foregroundColor(.secondary)
        }
        .padding()
    }

    private var transfersList: some View {
        List {
            if !viewModel.activeTransfers.isEmpty {
                Section("Active") {
                    ForEach(viewModel.activeTransfers) { transfer in
                        TransferRow(transfer: transfer) {
                            Task {
                                await viewModel.cancelTransfer(transfer)
                            }
                        }
                    }
                }
            }

            if !viewModel.completedTransfers.isEmpty {
                Section("Completed") {
                    ForEach(viewModel.completedTransfers) { transfer in
                        TransferRow(transfer: transfer, onCancel: nil) {
                            Task {
                                await viewModel.retryTransfer(transfer)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if transfer.type == .download && transfer.status == .completed {
                                selectedTransfer = transfer
                                showActionSheet = true
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .confirmationDialog(
            "File Actions",
            isPresented: $showActionSheet,
            presenting: selectedTransfer
        ) { transfer in
            Button("Open File") {
                openFile(transfer)
            }

            Button("Share") {
                shareFile(transfer)
            }

            Button("Show in Files App") {
                showInFilesApp(transfer)
            }

            Button("Cancel", role: .cancel) {}
        } message: { transfer in
            Text(transfer.fileName)
        }
        .quickLookPreview($previewURL)
    }

    // MARK: - File Actions

    private func openFile(_ transfer: TransferJob) {
        let url = URL(fileURLWithPath: transfer.destinationPath)
        if FileManager.default.fileExists(atPath: transfer.destinationPath) {
            previewURL = url
        }
    }

    private func shareFile(_ transfer: TransferJob) {
        let url = URL(fileURLWithPath: transfer.destinationPath)
        guard FileManager.default.fileExists(atPath: transfer.destinationPath) else { return }

        let activityVC = UIActivityViewController(activityItems: [url], applicationActivities: nil)

        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = windowScene.windows.first,
           let rootVC = window.rootViewController {
            rootVC.present(activityVC, animated: true)
        }
    }

    private func showInFilesApp(_ transfer: TransferJob) {
        let url = URL(fileURLWithPath: transfer.destinationPath)
        let folderURL = url.deletingLastPathComponent()

        // Open the Files app to the containing folder
        if let sharedURL = URL(string: "shareddocuments://\(folderURL.path)") {
            UIApplication.shared.open(sharedURL)
        }
    }
}

struct TransferRow: View {
    let transfer: TransferJob
    let onCancel: (() -> Void)?
    let onRetry: (() -> Void)?

    init(transfer: TransferJob, onCancel: (() -> Void)?, onRetry: (() -> Void)? = nil) {
        self.transfer = transfer
        self.onCancel = onCancel
        self.onRetry = onRetry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: transfer.type.iconName)
                    .foregroundColor(statusColor)

                Text(transfer.fileName)
                    .lineLimit(1)

                Spacer()

                statusIcon
            }

            if transfer.status == .inProgress {
                ProgressView(value: transfer.progress)
                    .progressViewStyle(.linear)

                HStack {
                    Text(transfer.progressText)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Spacer()

                    if !transfer.speedText.isEmpty {
                        Text(transfer.speedText)
                            .font(.caption)
                            .foregroundColor(.accentColor)
                    }

                    if !transfer.etaText.isEmpty {
                        Text(transfer.etaText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Text("\(Int(transfer.progress * 100))%")
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundColor(.secondary)
                }
            }

            HStack {
                Text(transfer.type == .download ? "From: " : "To: ")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Text(transfer.type == .download ? transfer.sourcePath : transfer.destinationPath)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            if let error = transfer.error {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing) {
            if transfer.isActive, let onCancel = onCancel {
                Button(role: .destructive) {
                    onCancel()
                } label: {
                    Label("Cancel", systemImage: "xmark")
                }
            }
        }
        .swipeActions(edge: .leading) {
            if transfer.status == .failed, let onRetry = onRetry {
                Button {
                    onRetry()
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                }
                .tint(.blue)
            }
        }
    }

    private var statusColor: Color {
        switch transfer.status {
        case .pending:
            return .secondary
        case .inProgress:
            return .accentColor
        case .completed:
            return .green
        case .failed:
            return .red
        case .cancelled:
            return .orange
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch transfer.status {
        case .pending:
            Image(systemName: "clock")
                .foregroundColor(.secondary)
        case .inProgress:
            ProgressView()
                .scaleEffect(0.8)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundColor(.red)
        case .cancelled:
            Image(systemName: "minus.circle.fill")
                .foregroundColor(.orange)
        }
    }
}

#Preview {
    TransferListView()
}
