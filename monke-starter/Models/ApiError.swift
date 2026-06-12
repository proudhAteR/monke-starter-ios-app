import Foundation

/// Error type returned by the networking layer.
///
/// `APIError` gives feature code a small, predictable set of failures to handle instead of exposing raw
/// `URLSession`, Alamofire, or decoding errors at every call site. The error keeps useful low-level details
/// attached, such as the original decoding error, the transport error, the HTTP status code, and the raw
/// server response body.
///
/// Typical usage:
///
/// ```swift
/// do {
///     let profile: Profile = try await APIClient.shared.get("/profile")
/// } catch APIError.unauthorized {
///     // Route the user back to authentication.
/// } catch let error as APIError {
///     // Show error.errorDescription or inspect error.statusCode.
/// }
/// ```
enum APIError: LocalizedError {
    /// The client could not build a valid URL from the configured base URL and request path.
    case invalidURL

    /// The request succeeded, but the response body could not be decoded into the expected model.
    case decodingFailed(Error)

    /// The backend returned an HTTP error response.
    ///
    /// The associated `Int` is the status code and the optional `Data` is the raw response body.
    case server(Int, Data?)

    /// The request failed before a usable backend response was available.
    case network(Error)

    /// The backend rejected the request because the user is not authenticated or the token is no longer valid.
    case unauthorized

    /// A fallback for failures that cannot be classified.
    case unknown

    /// Human-readable description suitable for logs and simple user-facing error messages.
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .decodingFailed(let error):
            return "Failed to decode response: \(error.localizedDescription)"
        case .server(let code, _):
            return "Server error (\(code))"
        case .network(let error):
            return error.localizedDescription
        case .unauthorized:
            return "Unauthorized"
        case .unknown:
            return "An unknown error occurred"
        }
    }

    /// HTTP status code associated with the error, when one exists.
    ///
    /// `unauthorized` maps to `401`. Server errors expose the status code returned by the backend. Network,
    /// decoding, URL construction, and unknown failures return `nil`.
    var statusCode: Int? {
        switch self {
        case .unauthorized:
            return 401
        case .server(let code, _):
            return code
        case .invalidURL, .decodingFailed, .network, .unknown:
            return nil
        }
    }

    /// Raw response body returned by the backend, when available.
    ///
    /// Use this when a backend returns structured error payloads that the feature layer wants to decode.
    var responseData: Data? {
        switch self {
        case .server(_, let data):
            return data
        case .invalidURL, .decodingFailed, .network, .unauthorized, .unknown:
            return nil
        }
    }

    /// Whether this error represents an authentication failure.
    var isUnauthorized: Bool {
        if case .unauthorized = self {
            return true
        }

        return false
    }

    /// Whether retrying later may reasonably succeed without changing the request.
    ///
    /// Transport failures and `5xx` server errors are treated as retryable. Client-side errors, decoding
    /// failures, invalid URLs, and unauthorized responses usually require a code, request, or auth-state fix.
    var isRetryable: Bool {
        switch self {
        case .network:
            return true
        case .server(let code, _):
            return (500...599).contains(code)
        case .invalidURL, .decodingFailed, .unauthorized, .unknown:
            return false
        }
    }
}
