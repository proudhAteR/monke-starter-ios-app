import Foundation

/// Centralized app configuration values.
///
/// `Config` keeps environment-level constants in one place so services and clients do not hard-code
/// deployment details throughout the app. The current starter only exposes the API base URL, but this
/// namespace can also hold future values such as feature flags, timeout defaults, or
/// backend-specific paths.
///
/// Do not store sensitive values such as API keys, client secrets, private tokens, or signing material
/// here. Values in source code are visible to anyone with access to the repository and can often be
/// extracted from app builds.
///
/// ``APIClient`` reads ``url`` when it creates its default base URL:
///
/// ```swift
/// private var baseURL: URL = URL(string: Config.url)!
/// ```
///
/// Apps built from this starter should update ``prodURL`` and ``devURL`` for their backend environments.
/// ``url`` automatically selects the development URL for `DEBUG` builds and the production URL for release
/// builds.
enum Config {
    /// Production API base URL.
    ///
    /// Release builds use this value by default. Replace it with the root URL for your deployed backend.
    private static let prodURL = "https://api.example.com"

    /// Development API base URL.
    ///
    /// Debug builds use this value by default. Keep this pointed at your local backend, staging server, or
    /// development tunnel.
    private static let devURL = "http://localhost:8080"

    /// Active API base URL for the current build configuration.
    ///
    /// `DEBUG` builds use ``devURL`` so local development does not accidentally hit production. Release
    /// builds use ``prodURL``.
    #if DEBUG
    static let url = devURL
    #else
    static let url = prodURL
    #endif
}
