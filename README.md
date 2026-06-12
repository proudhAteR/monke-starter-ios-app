# 🐒 Monke Starter

Monke Starter is an iOS app starter template with the core plumbing already in place: configuration, API networking, JWT token storage and refresh, structured API errors, and a reusable SwiftUI toast system.

The goal is to give a new app a clean starting point without hiding the important pieces. Each system is small, documented in code, and meant to be easy to replace when a real backend or design system needs different behavior.

## Requirements

- Xcode 26.5+
- iOS 26.5+
- Swift 5.0+
- Swift Package Manager dependencies resolved by Xcode

## Dependencies

| Package | Used For |
|---|---|
| Alamofire | HTTP sessions, request validation, request interception, retry handling |
| JWTDecode.swift | Access-token JWT decoding and expiry validation |
| KeychainAccess | Secure refresh-token storage in the iOS Keychain |

## Quick Start

1. Open `monke-starter.xcodeproj` in Xcode.
2. Let Xcode resolve Swift Package Manager dependencies.
3. Update `Config.prodURL` and `Config.devURL` in `monke-starter/Config.swift`.
4. Wire your login endpoint so it saves a `TokenResponse` into `TokenHandler`.
5. Configure the refresh callback with an unauthenticated API call.
6. Build and run. The starter `ContentView` shows a spinning atom and triggers a toast through `Toaster.shared`.

## Project Structure

```text
monke-starter/
├── Config.swift                         # App-level configuration values
├── ContentView.swift                    # Starter root view and preview
├── monke_starterApp.swift               # App entry point, injects Toaster.shared
├── Clients/
│   ├── APIClient.swift                  # Alamofire JSON client
│   └── AuthInterceptor.swift            # Bearer token injection and 401 retry
├── Models/
│   ├── ApiError.swift                   # Stable networking error model
│   ├── TokenResponse.swift              # Auth token response model
│   └── Toast/
│       ├── ToastDuration.swift          # Toast dismissal policy
│       ├── ToastKey.swift               # Keyed toast slots
│       └── ToastState.swift             # Toast semantic state and styling data
├── Services/
│   ├── TokenHandler.swift               # JWT + Keychain token actor
│   └── Toast/
│       └── Toaster.swift                # Observable singleton toast coordinator
└── Views/
    └── Toast/
        ├── ToastStack.swift             # Toast overlay and .toastStack() modifier
        └── ToastView.swift              # Single toast card renderer
```

## Configuration

`Config` is the central place for app-level constants. Right now it exposes the API base URL for development and production builds:

```swift
enum Config {
    static let prodURL = "https://api.example.com"
    static let devURL = "http://localhost:8080"

    #if DEBUG
    static let url = devURL
    #else
    static let url = prodURL
    #endif
}
```

`APIClient` uses `Config.url` as its default base URL:

```swift
private var baseURL: URL = URL(string: Config.url)!
```

For a real app, replace `prodURL` with your deployed backend URL and `devURL` with your local backend, staging server, or development tunnel. `DEBUG` builds use `devURL`; release builds use `prodURL`.

Do not put sensitive data in `Config`. Values in source code are visible to anyone with repository access and can often be extracted from app builds. Use a secure backend, secrets manager, or build-time configuration strategy for API keys, private tokens, client secrets, and signing material.

You can also override the base URL at runtime:

```swift
APIClient.shared.configure(baseURL: URL(string: "https://api.myapp.com/v1")!)
```

## API Client

`APIClient` is a singleton JSON client built on Alamofire. It owns two sessions:

- `authenticatedSession`: uses `AuthInterceptor`, attaches bearer tokens, and retries one `401` after refresh.
- `unauthenticatedSession`: bypasses auth for login, signup, and token-refresh endpoints.

Requests are authenticated by default:

```swift
struct Profile: Decodable {
    let id: String
    let email: String
}

let profile: Profile = try await APIClient.shared.get("/profile")
```

Use `requiresAuthentication: false` for endpoints that must not run through the interceptor:

```swift
let tokenResponse: TokenResponse = try await APIClient.shared.post(
    "/auth/login",
    parameters: [
        "email": email,
        "password": password
    ],
    requiresAuthentication: false
)
```

Available request helpers:

```swift
try await APIClient.shared.get("/path")
try await APIClient.shared.post("/path", parameters: body)
try await APIClient.shared.put("/path", parameters: body)
try await APIClient.shared.patch("/path", parameters: body)
try await APIClient.shared.delete("/path")
```

All helpers decode the response body into the generic `Decodable` type you assign:

```swift
let result: MyResponse = try await APIClient.shared.post("/items", parameters: payload)
```

## Auth Flow

The intended auth flow is:

1. Login or signup with `requiresAuthentication: false`.
2. Decode the backend response into `TokenResponse`.
3. Save the response with `TokenHandler.shared.save(response:)`.
4. Configure token refresh once, using an unauthenticated refresh request.
5. Use normal `APIClient` calls for protected endpoints.

Example login:

```swift
let response: TokenResponse = try await APIClient.shared.post(
    "/auth/login",
    parameters: [
        "email": email,
        "password": password
    ],
    requiresAuthentication: false
)

await TokenHandler.shared.save(response: response)
```

Example refresh setup:

```swift
await TokenHandler.shared.configure {
    try await APIClient.shared.post(
        "/auth/refresh",
        requiresAuthentication: false
    )
}
```

The refresh callback must use `requiresAuthentication: false`. If refresh uses the authenticated session, `AuthInterceptor` can ask `TokenHandler` for a token while `TokenHandler` is already refreshing.

Example protected request after setup:

```swift
let profile: Profile = try await APIClient.shared.get("/profile")
```

## Token Handler

`TokenHandler` is an actor that coordinates auth token state:

- Keeps the access token in memory only.
- Stores the refresh token in Keychain.
- Validates access-token expiry by decoding the JWT with a 30-second buffer.
- Deduplicates concurrent refresh calls with one shared `refreshTask`.
- Exposes `refresh()` for server-side `401` retries that must bypass local JWT validity.

Use `get()` when you need a valid access token:

```swift
guard let token = await TokenHandler.shared.get() else {
    return
}
```

Use `refresh()` after a backend `401`:

```swift
let newToken = await TokenHandler.shared.refresh()
```

Clear auth state on logout:

```swift
await TokenHandler.shared.clear()
```

`clear()` removes the Keychain refresh token, drops the in-memory access token, and cancels any in-flight refresh task.

## Auth Interceptor

`AuthInterceptor` is installed on the authenticated `APIClient` session.

Request adaptation:

1. Calls `TokenHandler.shared.get()`.
2. If a token exists, sets `Authorization: Bearer <token>`.
3. If no token exists, allows the request through without a header so the backend can return the correct error.

Retry behavior:

1. Only handles `401 Unauthorized`.
2. Retries a request once.
3. Calls `TokenHandler.shared.refresh()` so a server-rejected token is not reused just because the JWT has not expired locally.
4. Clears token state if a retried request is still unauthorized.

## Token Response

`TokenResponse` is the expected shape for login, signup, and refresh endpoints:

```swift
public struct TokenResponse: Codable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresIn: Int?
}
```

Default JSON keys:

```json
{
  "accessToken": "eyJ...",
  "refreshToken": "refresh-token-value",
  "expiresIn": 3600
}
```

If your API returns snake_case keys such as `access_token`, configure your decoder with `.convertFromSnakeCase` or add coding keys to `TokenResponse`.

## API Errors

`APIError` is the error type returned by the networking layer.

| Case | Meaning |
|---|---|
| `invalidURL` | The request URL could not be built. |
| `decodingFailed(Error)` | The response succeeded but could not decode into the expected model. |
| `server(Int, Data?)` | The backend returned a `400...599` response other than `401`. |
| `network(Error)` | Transport failed before a useful backend response was available. |
| `unauthorized` | The backend returned `401`. |
| `unknown` | Fallback for unclassified failures. |

Helpful properties:

```swift
error.statusCode
error.responseData
error.isUnauthorized
error.isRetryable
```

Example handling:

```swift
do {
    let profile: Profile = try await APIClient.shared.get("/profile")
} catch APIError.unauthorized {
    await TokenHandler.shared.clear()
} catch let error as APIError where error.isRetryable {
    // Show retry UI.
} catch {
    // Show generic failure UI.
}
```

## Toast System

The toast system is built with SwiftUI and Observation.

Main pieces:

- `Toaster`: `@Observable` singleton that stores toast state.
- `ToastState`: semantic state such as `.success`, `.error`, `.loading`, `.info`, `.warning`, and `.custom`.
- `ToastDuration`: `.automatic`, `.seconds(TimeInterval)`, or `.persistent`.
- `ToastKey`: typed slot used to isolate toasts by screen, tab, or feature.
- `ToastStack`: overlay view and `.toastStack()` modifier.
- `ToastView`: stateless card renderer.

The app root already injects the toaster and installs the stack:

```swift
WindowGroup {
    ContentView()
        .toastStack()
        .environment(Toaster.shared)
}
```

Show a toast from a view:

```swift
@Environment(Toaster.self) private var toaster: Toaster?

toaster?.show(.success("Profile saved"))
```

Common examples:

```swift
toaster?.show(.loading("Uploading"), duration: .persistent)
toaster?.show(.error("Upload failed"), duration: .seconds(5))
toaster?.show(.info("You are back online"))
toaster?.show(.warning("Connection is unstable"))
toaster?.show(
    .custom(
        message: "Custom action completed",
        systemImage: "sparkles",
        tint: .blue
    )
)
```

Clear toasts:

```swift
toaster?.clear()
toaster?.clear(.screen("profile"))
toaster?.clearAll()
```

Use keyed stacks when a screen needs its own toast lane:

```swift
ProfileView()
    .toastStack(.screen("profile"), placement: .top)
```

## Toast Defaults

| Setting | Default |
|---|---|
| Minimum width | `260` |
| Maximum width | `560` |
| Horizontal margin | `16` |
| Edge margin | `12` |
| Content padding | `14` |
| Corner radius | `14` |
| Background | `.regularMaterial` |
| Auto-dismiss | `3` seconds for non-loading automatic toasts |
| Loading behavior | Persists when duration is `.automatic` |
| Transition | Slide from placement edge + opacity |

Customize visual defaults in `ToastViewConfiguration`.

## App Entry And Demo Screen

`monke_starterApp` wires the toast overlay:

```swift
ContentView()
    .toastStack()
    .environment(Toaster.shared)
```

`ContentView` is intentionally small. It spins an SF Symbol and shows a starter toast:

```swift
toaster?.show(.success("Hello, Monke!"))
```

Replace `ContentView` with your real app shell once routing and authentication screens are added.

## Onboarding Checklist

Use this list when starting a new app from the template:

1. Rename the project and app target.
2. Update the bundle identifier in Signing & Capabilities.
3. Update `Config.prodURL` and `Config.devURL`.
4. Confirm your backend token JSON matches `TokenResponse`.
5. Add coding keys or decoder configuration if your backend uses snake_case.
6. Build login/signup calls with `requiresAuthentication: false`.
7. Save login/signup tokens with `await TokenHandler.shared.save(response:)`.
8. Configure refresh with `await TokenHandler.shared.configure`.
9. Keep refresh calls unauthenticated.
10. Use `APIClient.shared` for protected requests.
11. Replace `ContentView` with your app shell.
12. Keep `.toastStack().environment(Toaster.shared)` at the root.

## Renaming Notes

When renaming the project:

1. Rename the Xcode project and target.
2. Update the bundle identifier.
3. Search for `monke-starter` and `monke_starter`.
4. Keep `TokenHandler` using `Bundle.main.bundleIdentifier`; that automatically scopes Keychain storage to the renamed app.

## Validation

The project uses Xcode's file-system-synchronized root group, so Swift files under `monke-starter/` are picked up by the app target.

Before shipping a starter update, run:

```sh
xcodebuild -project monke-starter.xcodeproj -scheme monke-starter -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```
