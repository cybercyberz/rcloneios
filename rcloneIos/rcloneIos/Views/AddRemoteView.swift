import SwiftUI

struct AddRemoteView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedType: RemoteType?
    @State private var step: AddRemoteStep = .selectType

    enum AddRemoteStep {
        case selectType
        case configure
    }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .selectType:
                    typeSelectionView
                case .configure:
                    if let type = selectedType {
                        RemoteConfigView(type: type) {
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(step == .selectType ? "Add Remote" : "Configure")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if step == .configure {
                        Button("Back") {
                            step = .selectType
                        }
                    } else {
                        Button("Cancel") {
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private var typeSelectionView: some View {
        List {
            Section("Cloud Storage") {
                remoteTypeButton(.drive)
                remoteTypeButton(.dropbox)
                remoteTypeButton(.onedrive)
                remoteTypeButton(.pixeldrain)
            }

            Section("Other") {
                remoteTypeButton(.sftp)
                remoteTypeButton(.s3)
                remoteTypeButton(.webdav)
            }
        }
        .listStyle(.insetGrouped)
    }

    private func remoteTypeButton(_ type: RemoteType) -> some View {
        Button {
            selectedType = type
            step = .configure
        } label: {
            HStack(spacing: 12) {
                Image(systemName: type.iconName)
                    .font(.title3)
                    .foregroundColor(.accentColor)
                    .frame(width: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(type.displayName)
                        .foregroundColor(.primary)

                    if type.requiresOAuth {
                        Text("Requires sign-in")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}

struct RemoteConfigView: View {
    let type: RemoteType
    let onComplete: () -> Void

    @State private var remoteName = ""
    @State private var isLoading = false
    @State private var error: String?

    // OAuth remotes
    @State private var showOAuthWebView = false

    // Pixeldrain
    @State private var pixeldrainApiKey = ""

    // SFTP
    @State private var sftpHost = ""
    @State private var sftpPort = "22"
    @State private var sftpUser = ""
    @State private var sftpPassword = ""

    // S3
    @State private var s3Provider = "AWS"
    @State private var s3AccessKey = ""
    @State private var s3SecretKey = ""
    @State private var s3Region = "us-east-1"
    @State private var s3Bucket = ""

    // WebDAV
    @State private var webdavUrl = ""
    @State private var webdavUser = ""
    @State private var webdavPassword = ""

    var body: some View {
        Form {
            Section("Remote Name") {
                TextField("Name", text: $remoteName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            configurationFields

            if let error = error {
                Section {
                    Text(error)
                        .foregroundColor(.red)
                }
            }

            Section {
                Button {
                    Task {
                        await createRemote()
                    }
                } label: {
                    HStack {
                        Spacer()
                        if isLoading {
                            ProgressView()
                        } else {
                            Text(type.requiresOAuth ? "Sign In & Create" : "Create Remote")
                        }
                        Spacer()
                    }
                }
                .disabled(remoteName.isEmpty || isLoading || !isConfigValid)
            }
        }
        .sheet(isPresented: $showOAuthWebView) {
            OAuthWebView(type: type, remoteName: remoteName) { success in
                showOAuthWebView = false
                if success {
                    onComplete()
                }
            }
        }
    }

    @ViewBuilder
    private var configurationFields: some View {
        switch type {
        case .drive, .dropbox, .onedrive:
            Section {
                Text("You'll be redirected to sign in with your \(type.displayName) account.")
                    .foregroundColor(.secondary)
                    .font(.caption)
            }

        case .pixeldrain:
            Section("Pixeldrain API Key") {
                SecureField("API Key", text: $pixeldrainApiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Link("Get API Key", destination: URL(string: "https://pixeldrain.com/user/api_keys")!)
                    .font(.caption)
            }

        case .sftp:
            Section("SFTP Server") {
                TextField("Host", text: $sftpHost)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)

                TextField("Port", text: $sftpPort)
                    .keyboardType(.numberPad)

                TextField("Username", text: $sftpUser)
                    .textInputAutocapitalization(.never)

                SecureField("Password", text: $sftpPassword)
            }

        case .s3:
            Section("S3 Configuration") {
                Picker("Provider", selection: $s3Provider) {
                    Text("AWS").tag("AWS")
                    Text("Wasabi").tag("Wasabi")
                    Text("DigitalOcean").tag("DigitalOcean Spaces")
                    Text("Other").tag("Other")
                }

                TextField("Access Key ID", text: $s3AccessKey)
                    .textInputAutocapitalization(.never)

                SecureField("Secret Access Key", text: $s3SecretKey)

                TextField("Region", text: $s3Region)
                    .textInputAutocapitalization(.never)

                TextField("Bucket", text: $s3Bucket)
                    .textInputAutocapitalization(.never)
            }

        case .webdav:
            Section("WebDAV Server") {
                TextField("URL", text: $webdavUrl)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)

                TextField("Username", text: $webdavUser)
                    .textInputAutocapitalization(.never)

                SecureField("Password", text: $webdavPassword)
            }

        case .local:
            Section {
                Text("Local storage remote will be created.")
                    .foregroundColor(.secondary)
            }
        }
    }

    private var isConfigValid: Bool {
        switch type {
        case .drive, .dropbox, .onedrive:
            return true
        case .pixeldrain:
            return !pixeldrainApiKey.isEmpty
        case .sftp:
            return !sftpHost.isEmpty && !sftpUser.isEmpty
        case .s3:
            return !s3AccessKey.isEmpty && !s3SecretKey.isEmpty
        case .webdav:
            return !webdavUrl.isEmpty
        case .local:
            return true
        }
    }

    private func createRemote() async {
        isLoading = true
        error = nil

        do {
            var parameters: [String: String] = [:]

            switch type {
            case .drive, .dropbox, .onedrive:
                // OAuth flow - show webview
                showOAuthWebView = true
                isLoading = false
                return

            case .pixeldrain:
                parameters["api_key"] = pixeldrainApiKey

            case .sftp:
                parameters["host"] = sftpHost
                parameters["port"] = sftpPort
                parameters["user"] = sftpUser
                parameters["pass"] = sftpPassword

            case .s3:
                parameters["provider"] = s3Provider
                parameters["access_key_id"] = s3AccessKey
                parameters["secret_access_key"] = s3SecretKey
                parameters["region"] = s3Region
                parameters["bucket"] = s3Bucket

            case .webdav:
                parameters["url"] = webdavUrl
                parameters["user"] = webdavUser
                parameters["pass"] = webdavPassword

            case .local:
                break
            }

            try await RcloneService.shared.createRemote(
                name: remoteName,
                type: type,
                parameters: parameters
            )

            onComplete()
        } catch {
            self.error = error.localizedDescription
        }

        isLoading = false
    }
}

struct OAuthWebView: View {
    let type: RemoteType
    let remoteName: String
    let onComplete: (Bool) -> Void

    @StateObject private var oauthService = OAuthService.shared
    @State private var error: String?
    @State private var isAuthenticating = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(systemName: type.iconName)
                    .font(.system(size: 60))
                    .foregroundColor(.accentColor)

                Text("Sign in to \(type.displayName)")
                    .font(.title2)
                    .fontWeight(.semibold)

                if !isCredentialsConfigured {
                    // Show configuration needed message
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title)
                            .foregroundColor(.orange)

                        Text("OAuth Not Configured")
                            .font(.headline)

                        Text("To use \(type.displayName), you need to configure OAuth credentials in OAuthService.swift")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)

                        Link("Learn how to get credentials", destination: credentialsHelpURL)
                            .font(.caption)
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .cornerRadius(12)
                    .padding(.horizontal)
                } else if isAuthenticating {
                    ProgressView("Authenticating...")
                } else {
                    Text("You'll be redirected to sign in with your \(type.displayName) account.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    Button {
                        startAuthentication()
                    } label: {
                        Label("Sign In with \(type.displayName)", systemImage: "arrow.right.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)
                }

                if let error = error {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                Spacer()

                Button("Cancel") {
                    onComplete(false)
                }
                .foregroundColor(.secondary)
            }
            .padding()
            .navigationTitle("Sign In")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var isCredentialsConfigured: Bool {
        guard let provider = OAuthProvider(remoteType: type) else { return false }
        return OAuthCredentials.isConfigured(for: provider)
    }

    private var credentialsHelpURL: URL {
        switch type {
        case .drive:
            return URL(string: "https://console.cloud.google.com/apis/credentials")!
        case .dropbox:
            return URL(string: "https://www.dropbox.com/developers/apps")!
        case .onedrive:
            return URL(string: "https://portal.azure.com/#blade/Microsoft_AAD_RegisteredApps")!
        default:
            return URL(string: "https://rclone.org/")!
        }
    }

    private func startAuthentication() {
        guard let provider = OAuthProvider(remoteType: type) else {
            error = "Unsupported provider"
            return
        }

        isAuthenticating = true
        error = nil

        Task {
            do {
                let token = try await oauthService.authenticate(provider: provider)

                // Create the remote with the obtained token
                try await createRemoteWithToken(token: token, provider: provider)

                await MainActor.run {
                    isAuthenticating = false
                    onComplete(true)
                }
            } catch let oauthError as OAuthError {
                await MainActor.run {
                    isAuthenticating = false
                    if case .cancelled = oauthError {
                        // User cancelled, don't show error
                    } else {
                        error = oauthError.localizedDescription
                    }
                }
            } catch {
                await MainActor.run {
                    isAuthenticating = false
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func createRemoteWithToken(token: OAuthToken, provider: OAuthProvider) async throws {
        // Build token JSON for rclone
        var tokenDict: [String: Any] = [
            "access_token": token.accessToken
        ]
        if let refreshToken = token.refreshToken {
            tokenDict["refresh_token"] = refreshToken
        }
        if let expiresIn = token.expiresIn {
            // Calculate expiry time
            let expiry = Date().addingTimeInterval(TimeInterval(expiresIn))
            let formatter = ISO8601DateFormatter()
            tokenDict["expiry"] = formatter.string(from: expiry)
        }
        if let tokenType = token.tokenType {
            tokenDict["token_type"] = tokenType
        }

        let tokenData = try JSONSerialization.data(withJSONObject: tokenDict)
        let tokenString = String(data: tokenData, encoding: .utf8) ?? "{}"

        var parameters: [String: String] = [
            "token": tokenString
        ]

        // Add provider-specific parameters
        switch provider {
        case .googleDrive:
            parameters["client_id"] = OAuthCredentials.googleClientId
            parameters["client_secret"] = OAuthCredentials.googleClientSecret
        case .dropbox:
            parameters["client_id"] = OAuthCredentials.dropboxClientId
            parameters["client_secret"] = OAuthCredentials.dropboxClientSecret
        case .onedrive:
            parameters["client_id"] = OAuthCredentials.onedriveClientId
            parameters["client_secret"] = OAuthCredentials.onedriveClientSecret
        }

        try await RcloneService.shared.createRemote(
            name: remoteName,
            type: type,
            parameters: parameters
        )
    }
}

#Preview {
    AddRemoteView()
}
