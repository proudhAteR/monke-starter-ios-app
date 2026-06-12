import Foundation
import JWTDecode
import KeychainAccess

/// Coordinates access-token caching, refresh-token persistence, and token refreshes for the app.
///
/// `TokenHandler` is the central place for auth token lifecycle work:
/// - Keeps the current access token in memory for fast reads.
/// - Stores the refresh token in Keychain so it can survive app launches.
/// - Validates access-token expiry by decoding the JWT.
/// - Runs only one refresh request at a time, even when multiple callers ask for a token concurrently.
/// - Exposes a forced refresh path for retrying requests that were rejected with `401 Unauthorized`.
///
/// Configure the handler once during app startup or after constructing your API client:
///
/// ```swift
/// await TokenHandler.shared.configure {
///     try await APIClient.shared.post(
///         "/auth/refresh",
///         requiresAuthentication: false
///     )
/// }
/// ```
///
/// The refresh callback should use an unauthenticated request path. Calling an authenticated endpoint from
/// inside the refresh callback can make the request interceptor ask `TokenHandler` for a token while the
/// handler is already refreshing.
///
/// Then call ``get()`` before authenticated requests. If the cached access token is still valid, it is
/// returned immediately. If it is expired or missing, the handler calls the configured refresh callback.
/// Interceptors should call ``refresh()`` after a server-side `401` so the handler does not reuse a cached
/// token that still looks valid locally but has been rejected by the backend.
actor TokenHandler {

    /// Keychain key used to store the long-lived refresh token.
    private let refreshKey = "refresh_token"

    /// Keychain namespace for this app's token storage.
    private let keychain: Keychain


    /// Short-lived bearer token kept in memory only.
    ///
    /// Access tokens are not persisted because they are expected to expire quickly and can be recreated
    /// from the refresh token when needed.
    private var accessToken: String?

    /// In-flight refresh operation shared by all concurrent ``get()`` calls.
    ///
    /// Holding the task prevents a burst of authenticated requests from triggering duplicate refresh calls
    /// when the access token expires.
    private var refreshTask: Task<TokenResponse?, Never>?


    /// Shared token handler instance for the app.
    ///
    /// Use this singleton anywhere an authenticated request needs a valid access token.
    public static let shared = TokenHandler()

    /// App-provided async operation that requests a new token response.
    ///
    /// The handler verifies that a refresh token exists before invoking this callback. The callback owns
    /// the backend request details and returns the decoded response.
    private var refreshCallback: (@Sendable () async throws -> TokenResponse)?


    /// Creates a token handler with an app-specific Keychain service name.
    ///
    /// The initializer is private so all token access goes through ``shared`` and stays coordinated by one
    /// actor instance.
    private init() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.app"
        self.keychain = Keychain(service: "\(bundleID).tokenhandler")
    }


    /// Registers the refresh operation used when the cached access token is missing or expired.
    ///
    /// Call this before using ``get()`` in code paths that may need automatic refresh. A common place is
    /// after creating the app's authentication service or API client. The callback must return the decoded
    /// token response from your backend and should avoid authenticated `APIClient` calls.
    ///
    /// - Parameter refreshCallback: Async closure that requests fresh tokens from your backend.
    func configure(refreshCallback: @escaping @Sendable () async throws -> TokenResponse) {
        self.refreshCallback = refreshCallback
    }


    /// Saves the latest access token and optionally persists a refresh token.
    ///
    /// Use this after login, signup, or manual refresh. The access token is kept in memory for the current
    /// app session. When provided, the refresh token is stored in Keychain.
    ///
    /// - Parameters:
    ///   - access: New access token returned by the auth backend.
    ///   - refresh: Optional refresh token to persist for future access-token refreshes.
    func save(access: String, refresh: String? = nil) {
        accessToken = access

        if let refresh = refresh {
            do {
                try keychain.set(refresh, key: refreshKey)
            } catch {
                print("Failed to save refresh token: \(error)")
            }
        }
    }

    /// Saves tokens from a decoded backend token response.
    ///
    /// This is a convenience overload for call sites that already work with ``TokenResponse``.
    ///
    /// - Parameter response: Response containing the new access token and optional refresh token.
    func save(response: TokenResponse) {
        save(access: response.accessToken, refresh: response.refreshToken)
    }

    /// Removes all locally stored token state.
    ///
    /// Call this on logout, account deletion, refresh failure, or any auth state reset. The method clears
    /// the Keychain refresh token, drops the in-memory access token, and cancels any in-flight refresh task.
    func clear() {
        accessToken = nil
        refreshTask?.cancel()
        refreshTask = nil

        do {
            try keychain.remove(refreshKey)
        } catch {
            print("Failed to clear tokens: \(error)")
        }
    }


    /// Returns a valid access token when one is available.
    ///
    /// The handler first checks the in-memory access token. If it exists and has more than the expiry
    /// buffer remaining, the token is returned immediately. Otherwise, the handler attempts to refresh it
    /// using the configured refresh callback.
    ///
    /// - Returns: A valid access token, or `nil` when the user is not refreshable or refresh failed.
    func get() async -> String? {
        if let token = accessToken, validate(token) {
            return token
        }

        return await performRefresh()
    }

    /// Forces a token refresh, even when the cached access token has not expired locally.
    ///
    /// Use this after the backend returns `401 Unauthorized`. Local JWT expiry checks can only prove that a
    /// token is time-valid; they cannot detect server-side revocation, rotation, or account state changes.
    ///
    /// Concurrent forced refreshes share the same in-flight refresh task.
    ///
    /// - Returns: A new access token, or `nil` if refresh cannot be performed.
    func refresh() async -> String? {
        await performRefresh()
    }


    /// Loads the persisted refresh token from Keychain.
    ///
    /// - Returns: The stored refresh token, or `nil` if none exists or Keychain access fails.
    private func getRefreshToken() -> String? {
        return try? keychain.get(refreshKey)
    }

    /// Checks whether an access token is a decodable, non-expired JWT.
    ///
    /// The validation includes a small buffer so the app avoids starting a request with a token that is
    /// about to expire in transit.
    ///
    /// - Parameter token: Access token candidate to validate.
    /// - Returns: `true` when the token can be decoded and expires more than 30 seconds from now.
    private func validate(_ token: String) -> Bool {
        do {
            let jwt = try decode(jwt: token)
            let bufferTime: TimeInterval = 30
            return jwt.expiresAt?.timeIntervalSinceNow ?? 0 > bufferTime
        } catch {
            print("Token validation failed: \(error)")
            return false
        }
    }

    /// Refreshes the access token, sharing one refresh request across concurrent callers.
    ///
    /// If another refresh is already running, this method awaits that existing task. Otherwise it verifies
    /// that a refresh token exists, calls the configured refresh callback, saves the returned tokens, and
    /// returns the new access token.
    ///
    /// - Returns: A new access token, or `nil` if refresh cannot be performed.
    private func performRefresh() async -> String? {
        if let existingTask = refreshTask {
            guard let response = await existingTask.value else { return nil }
            return response.accessToken
        }

        guard getRefreshToken() != nil else {
            clear()
            return nil
        }

        guard let refreshCallback else {
            print("Refresh callback not configured")
            return nil
        }

        let task = Task<TokenResponse?, Never> {
            do {
                return try await refreshCallback()
            } catch {
                print("Refresh failed: \(error)")
                return nil
            }
        }

        refreshTask = task

        let response = await task.value
        refreshTask = nil

        guard !task.isCancelled else {
            return nil
        }

        guard let response else {
            clear()
            return nil
        }

        save(response: response)
        return response.accessToken
    }
}
