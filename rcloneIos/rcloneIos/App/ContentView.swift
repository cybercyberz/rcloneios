import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var rcloneService: RcloneService
    @State private var selectedTab = 0

    var body: some View {
        ZStack {
            if rcloneService.isConnected {
                TabView(selection: $selectedTab) {
                    RemoteListView()
                        .tabItem {
                            Label("Remotes", systemImage: "cloud")
                        }
                        .tag(0)

                    TransferListView()
                        .tabItem {
                            Label("Transfers", systemImage: "arrow.up.arrow.down")
                        }
                        .tag(1)

                    SettingsView()
                        .tabItem {
                            Label("Settings", systemImage: "gear")
                        }
                        .tag(2)
                }
            } else {
                ConnectionView()
            }
        }
    }
}

/// View shown when not connected to rclone server
struct ConnectionView: View {
    @EnvironmentObject private var rcloneService: RcloneService
    @State private var serverHost = "localhost"
    @State private var serverPort = "5572"
    @State private var isConnecting = false
    @State private var showError = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                // Logo/Icon
                Image(systemName: "cloud.fill")
                    .font(.system(size: 80))
                    .foregroundColor(.blue)
                    .padding(.top, 40)

                Text("Rclone Browser")
                    .font(.largeTitle)
                    .fontWeight(.bold)

                Text("Connect to your rclone server")
                    .foregroundColor(.secondary)

                // Connection form
                VStack(spacing: 16) {
                    HStack {
                        Text("Server")
                            .frame(width: 60, alignment: .leading)
                        TextField("Host", text: $serverHost)
                            .textFieldStyle(.roundedBorder)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }

                    HStack {
                        Text("Port")
                            .frame(width: 60, alignment: .leading)
                        TextField("Port", text: $serverPort)
                            .textFieldStyle(.roundedBorder)
                            .keyboardType(.numberPad)
                    }
                }
                .padding(.horizontal, 32)
                .padding(.top, 20)

                // Connect button
                Button(action: connect) {
                    HStack {
                        if isConnecting {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        } else {
                            Image(systemName: "link")
                        }
                        Text(isConnecting ? "Connecting..." : "Connect")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(10)
                }
                .disabled(isConnecting || serverHost.isEmpty || serverPort.isEmpty)
                .padding(.horizontal, 32)

                // Help text
                VStack(alignment: .leading, spacing: 8) {
                    Text("Setup Instructions:")
                        .font(.headline)
                    Text("1. Run rclone in Docker:")
                        .font(.subheadline)
                    Text("docker-compose up -d")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.leading)
                    Text("2. For device testing, use your Mac's IP")
                        .font(.subheadline)
                }
                .padding()
                .background(Color(.systemGray6))
                .cornerRadius(10)
                .padding(.horizontal, 32)

                Spacer()
            }
            .navigationTitle("")
            .navigationBarHidden(true)
            .alert("Connection Failed", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Could not connect to rclone server at \(serverHost):\(serverPort)")
            }
        }
    }

    private func connect() {
        guard let port = Int(serverPort) else { return }

        isConnecting = true
        rcloneService.configureServer(host: serverHost, port: port)

        Task {
            await rcloneService.initialize()
            isConnecting = false

            if !rcloneService.isConnected {
                showError = true
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(RcloneService.shared)
}
