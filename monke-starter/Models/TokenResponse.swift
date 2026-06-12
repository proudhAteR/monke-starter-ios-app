import Foundation

/// A decoded authentication response containing the tokens returned by your backend.
///
/// Use `TokenResponse` as the shared shape for login, signup, and token-refresh endpoints that return
/// credentials to the app. The model is intentionally small so different starter-template apps can keep
/// their networking layer flexible while still giving ``TokenHandler`` a predictable object to store.
///
/// The default `Codable` behavior expects JSON keys that match the Swift property names:
///
/// ```json
/// {
///   "accessToken": "eyJ...",
///   "refreshToken": "refresh-token-value",
///   "expiresIn": 3600
/// }
/// ```
///
/// If your API returns snake_case keys such as `access_token`, configure your `JSONDecoder` with
/// `.convertFromSnakeCase` or add custom coding keys in this model.
public struct TokenResponse: Codable, Sendable {
    /// Short-lived token used to authorize API requests.
    ///
    /// This is usually sent as a bearer token in the `Authorization` header. ``TokenHandler`` keeps this
    /// value in memory and validates its JWT expiration before returning it to callers.
    public let accessToken: String

    /// Long-lived token used to request a new access token.
    ///
    /// This value is optional because some endpoints may not return a refresh token every time. For example,
    /// a backend may return it only on login, or only when refresh-token rotation occurs. When present,
    /// ``TokenHandler`` persists it in Keychain.
    public let refreshToken: String?

    /// Number of seconds the access token is expected to remain valid.
    ///
    /// This field is optional because JWT-based APIs often encode the expiration directly inside the access
    /// token. The current token handler validates the JWT expiration itself, but `expiresIn` is useful for
    /// UI state, diagnostics, or API clients that need the server-provided lifetime.
    public let expiresIn: Int?

    /// Creates a token response value.
    ///
    /// This initializer is public so apps using the starter can create responses in tests, previews, mock
    /// API clients, or custom authentication flows without relying on JSON decoding.
    ///
    /// - Parameters:
    ///   - accessToken: Short-lived token used for authenticated API requests.
    ///   - refreshToken: Optional long-lived token used to refresh the access token.
    ///   - expiresIn: Optional server-provided lifetime for the access token, measured in seconds.
    public init(accessToken: String, refreshToken: String? = nil, expiresIn: Int? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresIn = expiresIn
    }
}
