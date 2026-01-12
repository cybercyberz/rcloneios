import Foundation
import AuthenticationServices
import UIKit

/// OAuth configuration for cloud providers
struct OAuthConfig {
    let clientId: String
    let clientSecret: String?
    let authorizationURL: String
    let tokenURL: String
    let redirectURI: String
    let scopes: [String]

    /// Get the authorization URL with parameters
    func buildAuthorizationURL() -> URL? {
        var components = URLComponents(string: authorizationURL)
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent")
        ]
        return components?.url
    }
}

/// OAuth token response
struct OAuthToken: Codable {
    let accessToken: String
    let refreshToken: String?
    let expiresIn: Int?
    let tokenType: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case tokenType = "token_type"
        case scope
    }
}

/// OAuth error types
enum OAuthError: LocalizedError {
    case invalidConfiguration
    case authorizationFailed(String)
    case tokenExchangeFailed(String)
    case cancelled
    case noAuthorizationCode
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "Invalid OAuth configuration"
        case .authorizationFailed(let message):
            return "Authorization failed: \(message)"
        case .tokenExchangeFailed(let message):
            return "Token exchange failed: \(message)"
        case .cancelled:
            return "Authentication was cancelled"
        case .noAuthorizationCode:
            return "No authorization code received"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        }
    }
}

/// Predefined OAuth configurations for supported providers
/// Note: You need to replace these with your own OAuth app credentials
enum OAuthProvider {
    case googleDrive
    case dropbox
    case onedrive

    var config: OAuthConfig {
        switch self {
        case .googleDrive:
            return OAuthConfig(
                clientId: OAuthCredentials.googleClientId,
                clientSecret: OAuthCredentials.googleClientSecret,
                authorizationURL: "https://accounts.google.com/o/oauth2/v2/auth",
                tokenURL: "https://oauth2.googleapis.com/token",
                redirectURI: "com.rcloneios.app:/oauth2callback",
                scopes: ["https://www.googleapis.com/auth/drive"]
            )
        case .dropbox:
            return OAuthConfig(
                clientId: OAuthCredentials.dropboxClientId,
                clientSecret: OAuthCredentials.dropboxClientSecret,
                authorizationURL: "https://www.dropbox.com/oauth2/authorize",
                tokenURL: "https://api.dropboxapi.com/oauth2/token",
                redirectURI: "com.rcloneios.app:/oauth2callback",
                scopes: []
            )
        case .onedrive:
            return OAuthConfig(
                clientId: OAuthCredentials.onedriveClientId,
                clientSecret: OAuthCredentials.onedriveClientSecret,
                authorizationURL: "https://login.microsoftonline.com/common/oauth2/v2.0/authorize",
                tokenURL: "https://login.microsoftonline.com/common/oauth2/v2.0/token",
                redirectURI: "com.rcloneios.app:/oauth2callback",
                scopes: ["Files.Read", "Files.ReadWrite", "Files.Read.All", "Files.ReadWrite.All", "offline_access"]
            )
        }
    }

    init?(remoteType: RemoteType) {
        switch remoteType {
        case .drive: self = .googleDrive
        case .dropbox: self = .dropbox
        case .onedrive: self = .onedrive
        default: return nil
        }
    }
}

/// OAuth credentials - Replace with your own app credentials
/// To get credentials:
/// - Google: https://console.cloud.google.com/apis/credentials
/// - Dropbox: https://www.dropbox.com/developers/apps
/// - Microsoft: https://portal.azure.com/#blade/Microsoft_AAD_RegisteredApps
struct OAuthCredentials {
    // Google Drive - Replace with your credentials
    static let googleClientId = "YOUR_GOOGLE_CLIENT_ID"
    static let googleClientSecret = "YOUR_GOOGLE_CLIENT_SECRET"

    // Dropbox - Replace with your credentials
    static let dropboxClientId = "YOUR_DROPBOX_APP_KEY"
    static let dropboxClientSecret = "YOUR_DROPBOX_APP_SECRET"

    // OneDrive - Replace with your credentials
    static let onedriveClientId = "YOUR_ONEDRIVE_CLIENT_ID"
    static let onedriveClientSecret = "YOUR_ONEDRIVE_CLIENT_SECRET"

    /// Check if credentials are configured
    static func isConfigured(for provider: OAuthProvider) -> Bool {
        switch provider {
        case .googleDrive:
            return !googleClientId.hasPrefix("YOUR_")
        case .dropbox:
            return !dropboxClientId.hasPrefix("YOUR_")
        case .onedrive:
            return !onedriveClientId.hasPrefix("YOUR_")
        }
    }
}

/// Service to handle OAuth authentication flows
@MainActor
class OAuthService: NSObject, ObservableObject {
    static let shared = OAuthService()

    @Published var isAuthenticating = false
    @Published var error: OAuthError?

    private var authSession: ASWebAuthenticationSession?
    private var continuation: CheckedContinuation<OAuthToken, Error>?

    private override init() {
        super.init()
    }

    /// Authenticate with the given provider
    func authenticate(provider: OAuthProvider) async throws -> OAuthToken {
        guard OAuthCredentials.isConfigured(for: provider) else {
            throw OAuthError.invalidConfiguration
        }

        isAuthenticating = true
        error = nil

        defer {
            isAuthenticating = false
        }

        // Get authorization code
        let code = try await getAuthorizationCode(config: provider.config)

        // Exchange code for token
        let token = try await exchangeCodeForToken(code: code, config: provider.config)

        return token
    }

    /// Start the authorization flow and get the authorization code
    private func getAuthorizationCode(config: OAuthConfig) async throws -> String {
        guard let authURL = config.buildAuthorizationURL() else {
            throw OAuthError.invalidConfiguration
        }

        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: "com.rcloneios.app"
            ) { callbackURL, error in
                if let error = error {
                    if (error as NSError).code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                        continuation.resume(throwing: OAuthError.cancelled)
                    } else {
                        continuation.resume(throwing: OAuthError.authorizationFailed(error.localizedDescription))
                    }
                    return
                }

                guard let callbackURL = callbackURL,
                      let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
                      let code = components.queryItems?.first(where: { $0.name == "code" })?.value else {
                    continuation.resume(throwing: OAuthError.noAuthorizationCode)
                    return
                }

                continuation.resume(returning: code)
            }

            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false

            self.authSession = session

            if !session.start() {
                continuation.resume(throwing: OAuthError.authorizationFailed("Failed to start authentication session"))
            }
        }
    }

    /// Exchange authorization code for access token
    private func exchangeCodeForToken(code: String, config: OAuthConfig) async throws -> OAuthToken {
        guard let tokenURL = URL(string: config.tokenURL) else {
            throw OAuthError.invalidConfiguration
        }

        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var params = [
            "client_id": config.clientId,
            "code": code,
            "redirect_uri": config.redirectURI,
            "grant_type": "authorization_code"
        ]

        if let clientSecret = config.clientSecret {
            params["client_secret"] = clientSecret
        }

        let bodyString = params.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
            .joined(separator: "&")
        request.httpBody = bodyString.data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw OAuthError.tokenExchangeFailed("Invalid response")
            }

            if httpResponse.statusCode != 200 {
                let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown error"
                throw OAuthError.tokenExchangeFailed("Status \(httpResponse.statusCode): \(errorMessage)")
            }

            let token = try JSONDecoder().decode(OAuthToken.self, from: data)
            return token
        } catch let error as OAuthError {
            throw error
        } catch {
            throw OAuthError.networkError(error)
        }
    }
}

// MARK: - ASWebAuthenticationPresentationContextProviding
extension OAuthService: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.windows.first else {
            return ASPresentationAnchor()
        }
        return window
    }
}
