# EZNetworking

EZNetworking is a small Swift package for making HTTP requests with less `URLSession` boilerplate. It focuses on the common app workflow: build a request, validate the response, decode JSON, handle errors, and keep the code easy to test.

Use it when you want a lightweight networking layer instead of a large framework.

## Features

- `Client(baseURL:)` setup for API-backed apps.
- One-line JSON requests with `client.fetch(path:)`.
- Raw data requests with `client.data(path:)` for images, files, and empty responses.
- `Decodable` response models.
- `Encodable` request bodies with optional custom `JSONEncoder`.
- Typed `APIError` values for invalid URLs, HTTP failures, decoding, encoding, and network failures.
- Retry policies with exponential backoff and jitter.
- Optional in-memory response caching with TTL.
- Middleware for auth, signing, request adaptation, analytics, and response preprocessing.
- Testable networking through the `HTTPDownloader` protocol.
- Swift 6.2 concurrency support with caller-inherited isolation for async APIs.

## Requirements

- Swift 6.2+
- iOS 15+
- macOS 12+
- tvOS 15+
- watchOS 8+
- visionOS 1+

## Installation

Add the package in Xcode:

1. Select your project.
2. Open the Package Dependencies tab.
3. Select `+`.
4. Enter:

```text
https://github.com/gomez1112/EZNetworking.git
```

For Swift Package Manager, add it to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/gomez1112/EZNetworking.git", from: "1.5.1")
]
```

Then add `EZNetworking` to your target dependencies:

```swift
.target(
    name: "YourApp",
    dependencies: [
        "EZNetworking"
    ]
)
```

## Quick Start

Import the package:

```swift
import EZNetworking
```

Create a model that matches the JSON returned by your API:

```swift
struct User: Decodable {
    let id: Int
    let name: String
    let email: String
}
```

Create a client and fetch data:

```swift
let client = try Client(baseURL: "https://api.example.com")

let users: [User] = try await client.fetch(path: "users")
```

That request downloads `https://api.example.com/users`, validates the HTTP response, and decodes the JSON into `[User]`.

## Basic Usage

### Fetch JSON

```swift
let user: User = try await client.fetch(path: "users/123")
```

### Add Query Items

```swift
let users: [User] = try await client.fetch(
    path: "users",
    queryItems: [
        URLQueryItem(name: "page", value: "1"),
        URLQueryItem(name: "limit", value: "20")
    ]
)
```

For comma-separated filters:

```swift
let users: [User] = try await client.fetch(
    path: "users",
    queryItems: .commaSeparated(name: "ids", values: ["1", "2", "3"])
)
```

### Add Headers

```swift
let profile: User = try await client.fetch(
    path: "me",
    headers: [
        "Authorization": "Bearer \(token)"
    ]
)
```

### Send JSON

```swift
struct CreateUserRequest: Encodable {
    let name: String
    let email: String
}

struct CreateUserResponse: Decodable {
    let id: Int
    let name: String
    let email: String
}

let createdUser: CreateUserResponse = try await client.fetch(
    path: "users",
    body: CreateUserRequest(
        name: "Jane Doe",
        email: "jane@example.com"
    )
)
```

Requests with an `Encodable` body default to `POST`.

### Download Raw Data

Use `data` when you do not want JSON decoding:

```swift
let imageData = try await client.data(
    path: "images/avatar.png",
    headers: nil
)
```

Use it for uploads or mutations that return an empty response:

```swift
_ = try await client.data(
    path: "events",
    body: ["name": "app_opened"]
)
```

## Client Configuration

### Base URL

Use a string when the URL comes from configuration:

```swift
let client = try Client(baseURL: "https://api.example.com")
```

Use a `URL` when you already have a validated URL:

```swift
let baseURL = URL(string: "https://api.example.com")!
let client = Client(baseURL: baseURL)
```

### Custom Decoder

```swift
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
decoder.keyDecodingStrategy = .convertFromSnakeCase

let client = try Client(
    baseURL: "https://api.example.com",
    decoder: decoder
)
```

### Custom Encoder Per Request

```swift
let encoder = JSONEncoder()
encoder.dateEncodingStrategy = .iso8601

_ = try await client.data(
    path: "logs",
    body: LogEvent(timestamp: Date(), message: "Started"),
    bodyEncoder: encoder
)
```

### Timeout

```swift
let user: User = try await client.fetch(
    path: "users/123",
    timeoutInterval: 10
)
```

## Error Handling

EZNetworking throws `APIError` for expected networking failures:

```swift
do {
    let users: [User] = try await client.fetch(path: "users")
    print(users)
} catch APIError.invalidBaseURL(let url) {
    print("Invalid base URL: \(url)")
} catch APIError.invalidURL {
    print("Could not build the request URL.")
} catch APIError.httpStatusCodeFailed(let statusCode, let description) {
    print("HTTP \(statusCode): \(description)")
} catch APIError.decodingError(let underlyingError) {
    print("Decoding failed: \(underlyingError)")
} catch APIError.encodingError(let underlyingError) {
    print("Encoding failed: \(underlyingError)")
} catch APIError.networkError {
    print("Network request failed.")
} catch {
    print("Unexpected error: \(error)")
}
```

## A Small Service Layer

For app code, wrap `Client` in a service that knows your endpoints:

```swift
import EZNetworking
import Foundation

struct User: Decodable {
    let id: Int
    let name: String
}

struct NewUser: Encodable {
    let name: String
}

final class UserService {
    private let client: Client

    init(client: Client) {
        self.client = client
    }

    func users() async throws -> [User] {
        try await client.fetch(path: UserEndpoint.users.path)
    }

    func user(id: Int) async throws -> User {
        try await client.fetch(path: UserEndpoint.user(id).path)
    }

    func createUser(name: String) async throws -> User {
        try await client.fetch(
            path: UserEndpoint.users.path,
            body: NewUser(name: name)
        )
    }
}

enum UserEndpoint {
    case users
    case user(Int)

    var path: String {
        switch self {
        case .users:
            "users"
        case .user(let id):
            "users/\(id)"
        }
    }
}
```

Usage:

```swift
let client = try Client(baseURL: "https://api.example.com")
let service = UserService(client: client)

let users = try await service.users()
```

## Manual Request Objects

If you prefer explicit request values, create a `GenericAPIRequest`:

```swift
let request = try GenericAPIRequest<User>(
    baseURL: "https://api.example.com",
    path: "users/123",
    method: .get,
    headers: ["Accept": "application/json"]
)

let user = try await client.fetchData(from: request)
```

You can also define your own `APIRequest` type:

```swift
struct GetUserRequest: APIRequest {
    typealias Response = User

    let userID: Int

    var url: URL {
        URL(string: "https://api.example.com/users/\(userID)")!
    }

    var queryItems: [URLQueryItem]? {
        nil
    }
}

let user = try await client.fetchData(from: GetUserRequest(userID: 123))
```

## Retry

Use `RetryPolicy` for transient failures:

```swift
let retryPolicy = RetryPolicy(
    maximumAttempts: 4,
    initialDelay: 0.5,
    maximumDelay: 6,
    multiplier: 2,
    jitter: .fractional(0.2)
)

let request = try client.request(User.self, path: "users/123")
let user = try await client.fetchData(
    from: request,
    retryPolicy: retryPolicy
)
```

By default, retries are attempted for network errors, unknown errors, and HTTP 5xx responses. Invalid URLs, encoding failures, decoding failures, and HTTP 4xx responses are not retried.

Customize retry behavior:

```swift
let retryPolicy = RetryPolicy { error in
    if case APIError.httpStatusCodeFailed(let statusCode, _) = error {
        return statusCode == 429 || (500...599).contains(statusCode)
    }

    return false
}
```

## Caching

Enable in-memory response caching with a time-to-live:

```swift
let client = try Client(
    baseURL: "https://api.example.com",
    cachePolicy: .memory(ttl: 60)
)

let users: [User] = try await client.fetch(path: "users")
```

Clear the cache:

```swift
await client.clearCache()
```

Requests with authentication-related headers bypass the cache by default. Include stable headers when they should be part of the cache key:

```swift
let client = try Client(
    baseURL: "https://api.example.com",
    cachePolicy: .memory(ttl: 60),
    cacheKeyConfiguration: CacheKeyConfiguration(
        includedHeaderFields: ["Accept-Language"]
    )
)
```

If you intentionally want to cache authenticated requests, opt in:

```swift
let client = try Client(
    baseURL: "https://api.example.com",
    cachePolicy: .memory(ttl: 60),
    cacheKeyConfiguration: CacheKeyConfiguration(
        allowsCachingAuthenticatedRequests: true
    )
)
```

## Middleware

Middleware can modify outbound requests and preprocess inbound response data before decoding.

### Authorization Header

```swift
struct AuthorizationMiddleware: NetworkMiddleware {
    let token: String

    func prepare(_ request: URLRequest) async throws -> URLRequest {
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}
```

### Response Envelope

Use response middleware when an API wraps useful data inside an envelope:

```swift
struct UserEnvelopeMiddleware: NetworkMiddleware {
    func process(_ context: NetworkResponseContext) async throws -> NetworkResponseContext {
        let object = try JSONSerialization.jsonObject(with: context.data)
        guard
            let dictionary = object as? [String: Any],
            let payload = dictionary["payload"],
            JSONSerialization.isValidJSONObject(payload)
        else {
            return context
        }

        let payloadData = try JSONSerialization.data(withJSONObject: payload)
        return context.replacing(data: payloadData)
    }
}
```

Register middleware in order:

```swift
let client = try Client(
    baseURL: "https://api.example.com",
    middlewares: [
        AuthorizationMiddleware(token: token),
        UserEnvelopeMiddleware()
    ]
)
```

## Testing

Inject an `HTTPDownloader` to test without real network calls:

```swift
import EZNetworking
import Foundation
import Testing

struct MockDownloader: HTTPDownloader {
    let data: Data

    func httpData(from request: URLRequest) async throws -> Data {
        data
    }
}

@Test
func clientFetchesUser() async throws {
    let data = Data("""
    {
        "id": 123,
        "name": "Jane Doe",
        "email": "jane@example.com"
    }
    """.utf8)

    let client = try Client(
        baseURL: "https://api.example.com",
        downloader: MockDownloader(data: data)
    )

    let user: User = try await client.fetch(path: "users/123")

    #expect(user.id == 123)
    #expect(user.name == "Jane Doe")
}
```

Use `HTTPResponseDownloader` when a test needs to inspect status codes or response metadata.

## Swift Concurrency Notes

EZNetworking targets Swift 6.2 and enables `NonisolatedNonsendingByDefault` consistently for both the library and its tests. Public async client APIs therefore inherit the caller's actor isolation without redundant per-declaration annotations or forcing every decoded model through a separate nonisolated context.

For most app models, this is enough:

```swift
struct User: Decodable {
    let id: Int
    let name: String
}
```

For models that move across concurrency domains, prefer value types that can also be `Sendable`:

```swift
struct User: Decodable, Sendable {
    let id: Int
    let name: String
}
```

Avoid making your entire networking layer `@MainActor`. Keep UI updates on the main actor, but let networking and decoding stay in ordinary async code.

## Common Patterns

### SwiftUI View Model

```swift
@MainActor
final class UsersViewModel: ObservableObject {
    @Published private(set) var users: [User] = []
    @Published private(set) var errorMessage: String?

    private let service: UserService

    init(service: UserService) {
        self.service = service
    }

    func loadUsers() async {
        do {
            users = try await service.users()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
```

### Endpoint Enum

```swift
enum APIEndpoint {
    case search(String)
    case article(id: String)

    var path: String {
        switch self {
        case .search:
            "search"
        case .article(let id):
            "articles/\(id)"
        }
    }

    var queryItems: [URLQueryItem]? {
        switch self {
        case .search(let text):
            [URLQueryItem(name: "q", value: text)]
        case .article:
            nil
        }
    }
}
```

## Contributing

Contributions are welcome. Open an issue or submit a pull request with a focused description of the change.

![Static Badge](https://img.shields.io/badge/platform-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS%20%7C%20visionOS-purple?style=flat&logo=swift&logoColor=purple)
