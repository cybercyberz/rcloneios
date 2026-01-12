import SwiftUI

struct RemoteListView: View {
    @StateObject private var viewModel = RemotesViewModel()
    @State private var showAddRemote = false
    @State private var remoteToDelete: Remote?
    @State private var showDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.remotes.isEmpty {
                    ProgressView("Loading remotes...")
                } else if viewModel.remotes.isEmpty {
                    emptyState
                } else {
                    remotesList
                }
            }
            .navigationTitle("Remotes")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showAddRemote = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .refreshable {
                await viewModel.refresh()
            }
            .sheet(isPresented: $showAddRemote) {
                AddRemoteView()
            }
            .alert("Delete Remote?", isPresented: $showDeleteConfirmation, presenting: remoteToDelete) { remote in
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    Task {
                        await viewModel.deleteRemote(remote)
                    }
                }
            } message: { remote in
                Text("Are you sure you want to delete '\(remote.name)'? This action cannot be undone.")
            }
            .alert("Error", isPresented: .init(
                get: { viewModel.error != nil },
                set: { if !$0 { viewModel.error = nil } }
            )) {
                Button("OK") { viewModel.error = nil }
            } message: {
                Text(viewModel.error ?? "Unknown error")
            }
            .task {
                await viewModel.loadRemotes()
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "cloud")
                .font(.system(size: 60))
                .foregroundColor(.secondary)

            Text("No Remotes Configured")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Add a cloud storage remote to get started")
                .foregroundColor(.secondary)

            Button {
                showAddRemote = true
            } label: {
                Label("Add Remote", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private var remotesList: some View {
        List {
            ForEach(viewModel.remotes) { remote in
                NavigationLink {
                    FileListView(remote: remote)
                } label: {
                    RemoteRow(remote: remote)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        remoteToDelete = remote
                        showDeleteConfirmation = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

struct RemoteRow: View {
    let remote: Remote

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: remote.type.iconName)
                .font(.title2)
                .foregroundColor(.accentColor)
                .frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.1))
                .cornerRadius(8)

            VStack(alignment: .leading, spacing: 4) {
                Text(remote.name)
                    .font(.headline)

                Text(remote.type.displayName)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    RemoteListView()
        .environmentObject(RcloneService.shared)
}
