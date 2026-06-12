import Alamofire
import Foundation

/// Shared HTTP client for JSON API requests.
///
/// `APIClient` centralizes request construction, response decoding, error mapping, and authentication
/// routing. Requests are authenticated by default, which means they run through ``AuthInterceptor`` and
/// receive a bearer token from ``TokenHandler`` when one is available.
///
/// Configure the base URL once during app startup:
///
/// ```swift
/// APIClient.shared.configure(baseURL: URL(string: "https://api.example.com")!)
/// ```
///
/// Use the verb helpers for normal authenticated endpoints:
///
/// ```swift
/// let profile: Profile = try await APIClient.shared.get("/profile")
/// ```
///
/// Use `requiresAuthentication: false` for login, signup, and token-refresh endpoints. This is important
/// for refresh calls because authenticated requests use ``AuthInterceptor``, and the interceptor may ask
/// ``TokenHandler`` for a token while the handler is already refreshing.
///
/// ```swift
/// let response: TokenResponse = try await APIClient.shared.post(
///     "/auth/refresh",
///     requiresAuthentication: false
/// )
/// ```
final class APIClient {
    /// Shared app-wide API client.
    static let shared = APIClient()

    /// Request interceptor used only by the authenticated session.
    private let interceptor = AuthInterceptor()

    /// Session that adapts requests with bearer tokens and retries once after refreshable `401` responses.
    private let authenticatedSession: Session

    /// Session used for endpoints that must bypass authentication, such as login and token refresh.
    private let unauthenticatedSession: Session

    /// JSON decoder used for successful response bodies.
    private let decoder: JSONDecoder

    /// Root URL used to resolve relative request paths.
    private var baseURL: URL = URL(string: Config.url)!

    /// Creates the shared client with separate authenticated and unauthenticated sessions.
    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60

        self.authenticatedSession = Session(configuration: configuration, interceptor: interceptor)
        self.unauthenticatedSession = Session(configuration: configuration)
        self.decoder = JSONDecoder()
    }

    /// Updates the root URL used for future relative requests.
    ///
    /// Call this once during app setup before feature code starts making requests. Absolute request URLs are
    /// still supported and are not resolved against this base URL.
    ///
    /// - Parameter baseURL: Base API URL, such as `https://api.example.com` or `https://api.example.com/v1`.
    func configure(baseURL: URL) {
        self.baseURL = baseURL
    }

    /// Sends a `GET` request and decodes the response body.
    ///
    /// - Parameters:
    ///   - path: Relative API path or absolute URL string.
    ///   - parameters: Query parameters encoded into the URL.
    ///   - headers: Additional HTTP headers.
    ///   - requiresAuthentication: Whether the request should use the authenticated session.
    /// - Returns: Decoded response model.
    @discardableResult
    func get<Response: Decodable>(
        _ path: String,
        parameters: Parameters? = nil,
        headers: HTTPHeaders? = nil,
        requiresAuthentication: Bool = true
    ) async throws -> Response {
        try await request(
            path,
            method: .get,
            parameters: parameters,
            headers: headers,
            requiresAuthentication: requiresAuthentication
        )
    }

    /// Sends a `POST` request and decodes the response body.
    ///
    /// - Parameters:
    ///   - path: Relative API path or absolute URL string.
    ///   - parameters: Request parameters.
    ///   - encoding: Parameter encoding strategy. Defaults to JSON.
    ///   - headers: Additional HTTP headers.
    ///   - requiresAuthentication: Whether the request should use the authenticated session.
    /// - Returns: Decoded response model.
    @discardableResult
    func post<Response: Decodable>(
        _ path: String,
        parameters: Parameters? = nil,
        encoding: ParameterEncoding = JSONEncoding.default,
        headers: HTTPHeaders? = nil,
        requiresAuthentication: Bool = true
    ) async throws -> Response {
        try await request(
            path,
            method: .post,
            parameters: parameters,
            encoding: encoding,
            headers: headers,
            requiresAuthentication: requiresAuthentication
        )
    }

    /// Sends a `PUT` request and decodes the response body.
    ///
    /// - Parameters:
    ///   - path: Relative API path or absolute URL string.
    ///   - parameters: Request parameters.
    ///   - encoding: Parameter encoding strategy. Defaults to JSON.
    ///   - headers: Additional HTTP headers.
    ///   - requiresAuthentication: Whether the request should use the authenticated session.
    /// - Returns: Decoded response model.
    @discardableResult
    func put<Response: Decodable>(
        _ path: String,
        parameters: Parameters? = nil,
        encoding: ParameterEncoding = JSONEncoding.default,
        headers: HTTPHeaders? = nil,
        requiresAuthentication: Bool = true
    ) async throws -> Response {
        try await request(
            path,
            method: .put,
            parameters: parameters,
            encoding: encoding,
            headers: headers,
            requiresAuthentication: requiresAuthentication
        )
    }

    /// Sends a `PATCH` request and decodes the response body.
    ///
    /// - Parameters:
    ///   - path: Relative API path or absolute URL string.
    ///   - parameters: Request parameters.
    ///   - encoding: Parameter encoding strategy. Defaults to JSON.
    ///   - headers: Additional HTTP headers.
    ///   - requiresAuthentication: Whether the request should use the authenticated session.
    /// - Returns: Decoded response model.
    @discardableResult
    func patch<Response: Decodable>(
        _ path: String,
        parameters: Parameters? = nil,
        encoding: ParameterEncoding = JSONEncoding.default,
        headers: HTTPHeaders? = nil,
        requiresAuthentication: Bool = true
    ) async throws -> Response {
        try await request(
            path,
            method: .patch,
            parameters: parameters,
            encoding: encoding,
            headers: headers,
            requiresAuthentication: requiresAuthentication
        )
    }

    /// Sends a `DELETE` request and decodes the response body.
    ///
    /// - Parameters:
    ///   - path: Relative API path or absolute URL string.
    ///   - parameters: Query parameters encoded into the URL.
    ///   - headers: Additional HTTP headers.
    ///   - requiresAuthentication: Whether the request should use the authenticated session.
    /// - Returns: Decoded response model.
    @discardableResult
    func delete<Response: Decodable>(
        _ path: String,
        parameters: Parameters? = nil,
        headers: HTTPHeaders? = nil,
        requiresAuthentication: Bool = true
    ) async throws -> Response {
        try await request(
            path,
            method: .delete,
            parameters: parameters,
            headers: headers,
            requiresAuthentication: requiresAuthentication
        )
    }

    /// Sends a request through the selected session and decodes the successful response.
    ///
    /// - Parameters:
    ///   - path: Relative API path or absolute URL string.
    ///   - method: HTTP method to send.
    ///   - parameters: Request parameters.
    ///   - encoding: Parameter encoding strategy.
    ///   - headers: Additional HTTP headers.
    ///   - requiresAuthentication: Whether the request should use the authenticated session.
    /// - Returns: Decoded response model.
    @discardableResult
    private func request<Response: Decodable>(
        _ path: String,
        method: HTTPMethod,
        parameters: Parameters? = nil,
        encoding: ParameterEncoding = URLEncoding.default,
        headers: HTTPHeaders? = nil,
        requiresAuthentication: Bool
    ) async throws -> Response {
        let url = try makeURL(for: path)
        let session = requiresAuthentication ? authenticatedSession : unauthenticatedSession

        let dataRequest = session.request(
            url,
            method: method,
            parameters: parameters,
            encoding: encoding,
            headers: headers
        )
        .validate()

        let response = await dataRequest.serializingData().response

        switch response.result {
        case .success(let data):
            do {
                return try decoder.decode(Response.self, from: data)
            } catch {
                throw APIError.decodingFailed(error)
            }
        case .failure(let error):
            throw mapFailure(error, statusCode: response.response?.statusCode, data: response.data)
        }
    }

    /// Builds a URL from an absolute URL string or a path relative to ``baseURL``.
    ///
    /// Relative paths are resolved against a directory-style base URL so configuring
    /// `https://api.example.com/v1` and requesting `"users"` resolves to
    /// `https://api.example.com/v1/users`.
    ///
    /// - Parameter path: Relative API path or absolute URL string.
    /// - Returns: Absolute request URL.
    private func makeURL(for path: String) throws -> URL {
        let normalizedBaseURL = baseURL.absoluteString.hasSuffix("/")
            ? baseURL
            : baseURL.appendingPathComponent("")

        guard let url = URL(string: path, relativeTo: normalizedBaseURL)?.absoluteURL else {
            throw APIError.invalidURL
        }

        return url
    }

    /// Converts an Alamofire request failure into the app's API error type.
    ///
    /// - Parameters:
    ///   - error: Alamofire error returned by the request.
    ///   - statusCode: HTTP status code, when a response was received.
    ///   - data: Raw response body, useful for backend error payloads.
    /// - Returns: API error suitable for feature-level handling.
    private func mapFailure(_ error: AFError, statusCode: Int?, data: Data?) -> APIError {
        guard let statusCode else {
            if let underlyingError = error.underlyingError {
                return .network(underlyingError)
            }

            return .network(error)
        }

        switch statusCode {
        case 401:
            return .unauthorized
        case 400...599:
            return .server(statusCode, data)
        default:
            return .network(error)
        }
    }
}
