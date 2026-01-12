import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var rcloneService: RcloneService
    @AppStorage("bandwidthLimit") private var bandwidthLimit = 0.0
    @AppStorage("cacheSize") private var cacheSize = 256.0
    @AppStorage("showHiddenFiles") private var showHiddenFiles = false
    @AppStorage("confirmDelete") private var confirmDelete = true

    @State private var rcloneVersion = "Loading..."
    @State private var showAbout = false

    var body: some View {
        NavigationStack {
            List {
                Section("Server Connection") {
                    HStack {
                        Label("Status", systemImage: rcloneService.isConnected ? "checkmark.circle.fill" : "xmark.circle.fill")
                        Spacer()
                        Text(rcloneService.isConnected ? "Connected" : "Disconnected")
                            .foregroundColor(rcloneService.isConnected ? .green : .red)
                    }

                    if rcloneService.isConnected {
                        HStack {
                            Text("Server")
                            Spacer()
                            Text(RcloneBridge.shared.serverConfig.baseURL)
                                .foregroundColor(.secondary)
                                .font(.caption)
                        }

                        Button(role: .destructive) {
                            rcloneService.finalize()
                        } label: {
                            Label("Disconnect", systemImage: "wifi.slash")
                        }
                    }
                }

                Section("Transfer") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Bandwidth Limit")
                            Spacer()
                            Text(bandwidthLimit == 0 ? "Unlimited" : "\(Int(bandwidthLimit)) MB/s")
                                .foregroundColor(.secondary)
                        }

                        Slider(value: $bandwidthLimit, in: 0...100, step: 5)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Cache Size")
                            Spacer()
                            Text("\(Int(cacheSize)) MB")
                                .foregroundColor(.secondary)
                        }

                        Slider(value: $cacheSize, in: 64...1024, step: 64)
                    }
                }

                Section("Display") {
                    Toggle("Show Hidden Files", isOn: $showHiddenFiles)
                    Toggle("Confirm Before Delete", isOn: $confirmDelete)
                }

                Section("Storage") {
                    Button {
                        clearCache()
                    } label: {
                        HStack {
                            Text("Clear Cache")
                            Spacer()
                            Text(calculateCacheSize())
                                .foregroundColor(.secondary)
                        }
                    }

                    Button {
                        clearDownloads()
                    } label: {
                        HStack {
                            Text("Clear Downloads")
                            Spacer()
                            Text(calculateDownloadsSize())
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section("About") {
                    HStack {
                        Text("App Version")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("Rclone Version")
                        Spacer()
                        Text(rcloneVersion)
                            .foregroundColor(.secondary)
                    }

                    Link(destination: URL(string: "https://rclone.org")!) {
                        HStack {
                            Text("Rclone Website")
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .foregroundColor(.secondary)
                        }
                    }

                    Link(destination: URL(string: "https://github.com/rclone/rclone")!) {
                        HStack {
                            Text("GitHub Repository")
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section {
                    Button(role: .destructive) {
                        resetSettings()
                    } label: {
                        Text("Reset All Settings")
                    }
                }
            }
            .navigationTitle("Settings")
            .task {
                await loadRcloneVersion()
            }
        }
    }

    private func loadRcloneVersion() async {
        do {
            rcloneVersion = try await RcloneService.shared.getVersion()
        } catch {
            rcloneVersion = "Unknown"
        }
    }

    private func calculateCacheSize() -> String {
        let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return calculateDirectorySize(at: cacheURL)
    }

    private func calculateDownloadsSize() -> String {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let downloadsURL = documentsURL.appendingPathComponent("Downloads")
        return calculateDirectorySize(at: downloadsURL)
    }

    private func calculateDirectorySize(at url: URL) -> String {
        let fileManager = FileManager.default
        var totalSize: Int64 = 0

        if let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let fileURL as URL in enumerator {
                if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    totalSize += Int64(size)
                }
            }
        }

        return ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
    }

    private func clearCache() {
        let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: cacheURL)
        try? FileManager.default.createDirectory(at: cacheURL, withIntermediateDirectories: true)
    }

    private func clearDownloads() {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let downloadsURL = documentsURL.appendingPathComponent("Downloads")
        try? FileManager.default.removeItem(at: downloadsURL)
        try? FileManager.default.createDirectory(at: downloadsURL, withIntermediateDirectories: true)
    }

    private func resetSettings() {
        bandwidthLimit = 0
        cacheSize = 256
        showHiddenFiles = false
        confirmDelete = true
    }
}

#Preview {
    SettingsView()
        .environmentObject(RcloneService.shared)
}
