import Alamofire
import Foundation

/// Adds bearer tokens to authenticated requests and refreshes tokens after authorization failures.
///
/// `AuthInterceptor` is installed on the authenticated ``APIClient`` session. For each outgoing request it
/// asks ``TokenHandler`` for a valid access token and writes it to the `Authorization` header. If a response
/// comes back with `401 Unauthorized`, the interceptor forces a token refresh and lets Alamofire retry the
/// request once with the new token.
///
/// Login, signup, and token-refresh endpoints should use an unauthenticated `APIClient` request by passing
/// `requiresAuthentication: false`. Those calls bypass this interceptor and avoid recursive refresh work.
final class AuthInterceptor: RequestInterceptor {
    /// Token service used to read and refresh bearer tokens.
    private let tokenHandler: TokenHandler

    /// Creates an interceptor backed by a token handler.
    ///
    /// - Parameter tokenHandler: Token handler used by the interceptor. Defaults to the shared app handler.
    init(tokenHandler: TokenHandler = .shared) {
        self.tokenHandler = tokenHandler
    }

    /// Adds an `Authorization` header to a request when a valid access token is available.
    ///
    /// If the token is missing or cannot be refreshed, the request is allowed to continue without an auth
    /// header. The backend response then becomes the source of truth, usually returning `401 Unauthorized`.
    ///
    /// - Parameters:
    ///   - urlRequest: Request created by Alamofire before it is sent.
    ///   - session: Session that owns the request.
    ///   - completion: Completion closure Alamofire calls with the adapted request or an error.
    func adapt(_ urlRequest: URLRequest, for session: Session, completion: @escaping (Result<URLRequest, Error>) -> Void) {
        Task {
            guard let token = await tokenHandler.get() else {
                completion(.success(urlRequest))
                return
            }

            var request = urlRequest
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            completion(.success(request))
        }
    }

    /// Decides whether a failed request should be retried after refreshing the access token.
    ///
    /// Only `401 Unauthorized` responses are eligible. The request is retried once so a rejected refreshed
    /// token does not create an infinite retry loop.
    ///
    /// - Parameters:
    ///   - request: Alamofire request that failed.
    ///   - session: Session that owns the request.
    ///   - error: Error that caused the request to fail.
    ///   - completion: Completion closure Alamofire calls with the retry decision.
    func retry(_ request: Request, for session: Session, dueTo error: Error, completion: @escaping (RetryResult) -> Void) {
        guard let response = request.response, response.statusCode == 401 else {
            completion(.doNotRetry)
            return
        }

        guard request.retryCount == 0 else {
            Task {
                await tokenHandler.clear()
                completion(.doNotRetryWithError(APIError.unauthorized))
            }
            return
        }

        Task {
            let refreshedToken = await tokenHandler.refresh()

            guard refreshedToken != nil else {
                completion(.doNotRetryWithError(APIError.unauthorized))
                return
            }

            completion(.retry)
        }
    }
}
