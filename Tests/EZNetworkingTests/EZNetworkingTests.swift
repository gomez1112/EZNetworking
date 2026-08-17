import Foundation
import Testing
@testable import EZNetworking

// Mock HTTPDownloader for testing
struct MockHTTPDownloader: HTTPDownloader {
    var data: Data? = nil
    var error: Error? = nil

    func httpData(from request: URLRequest) async throws -> Data {
        if let error = error {
            throw error
        }
        return data ?? Data()
    }
}

actor CountingHTTPDownloader: HTTPDownloader {
    private var callCount = 0
    private let data: Data

    init(data: Data) {
        self.data = data
    }

    func httpData(from request: URLRequest) async throws -> Data {
        callCount += 1
        return data
    }

    func count() -> Int {
        callCount
    }
}

actor InspectingHTTPDownloader: HTTPResponseDownloader {
    private var lastRequest: URLRequest?
    private let payload: HTTPResponsePayload

    init(payload: HTTPResponsePayload) {
        self.payload = payload
    }

    func httpResponse(from request: URLRequest) async throws -> HTTPResponsePayload {
        lastRequest = request
        return payload
    }

    func capturedRequest() -> URLRequest? {
        lastRequest
    }
}

final class URLProtocolStub: URLProtocol {
    private static let idHeader = "X-URLProtocolStub-ID"

    private final class Storage: @unchecked Sendable {
        struct Entry {
            let response: URLResponse?
            let data: Data?
            let error: Error?
        }

        let lock = NSLock()
        var entries: [String: Entry] = [:]
    }

    private static let storage = Storage()

    static func setResponse(_ response: URLResponse?, data: Data?, error: Error?, for id: String) {
        storage.lock.lock()
        storage.entries[id] = Storage.Entry(response: response, data: data, error: error)
        storage.lock.unlock()
    }

    static func removeEntry(for id: String) {
        storage.lock.lock()
        storage.entries.removeValue(forKey: id)
        storage.lock.unlock()
    }

    private static func entry(for request: URLRequest) -> Storage.Entry {
        let id = request.value(forHTTPHeaderField: idHeader) ?? ""
        storage.lock.lock()
        let entry = storage.entries[id] ?? Storage.Entry(response: nil, data: nil, error: nil)
        storage.lock.unlock()
        return entry
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let entry = URLProtocolStub.entry(for: request)
        if let error = entry.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }

        if let response = entry.response {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }

        if let data = entry.data {
            client?.urlProtocol(self, didLoad: data)
        }

        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("GenericAPIRequest Tests")
struct GenericAPIRequestTests {
    @Test("Initialize GenericAPIRequest with basic parameters")
    func testBasicInitialization() throws {
        let headers = ["Content-Type": "application/json"]
        let baseURL = "https://api.example.com/"
        let path = "users"
        let request = try GenericAPIRequest<String>(baseURL: baseURL, path: path, headers: headers)
        
        #expect(request.url.deletingLastPathComponent().absoluteString == baseURL)
        #expect(request.method == .get)
        #expect(request.headers == headers)
        #expect(request.bodyData == nil)
    }
    @Test("Initialize GenericAPIRequest with all parameters")
    func testFullInitialization() throws {
        let queryItems = [URLQueryItem(name: "page", value: "1")]
        let headers = ["Authorization": "Bearer token"]
        let body = ["name": "John Doe"]
        
        let request = try GenericAPIRequest<String>(
            baseURL: "https://api.example.com",
            path: "/users",
            queryItems: queryItems,
            method: .post,
            headers: headers,
            body: body
        )
        #expect(request.url.absoluteString == "https://api.example.com/users")
        #expect(request.queryItems?.count == 1)
        #expect(request.method == .post)
        #expect(request.headers?["Authorization"] == "Bearer token")
        #expect(request.bodyData != nil)
    }
    @Test("Add query item to GenericAPIRequest")
    func testAddQueryItem() throws {
        var request = try GenericAPIRequest<String>(baseURL: "https://api.example.com", path: "/users")
        request.addQueryItem(URLQueryItem(name: "page", value: "1"))
        
        #expect(request.queryItems?.count == 1)
        #expect(request.queryItems?[0].name == "page")
        #expect(request.queryItems?[0].value == "1")
    }

    @Test("Create comma-separated query items")
    func testCommaSeparatedQueryItems() throws {
        let queryItems: [URLQueryItem]? = .commaSeparated(name: "ids", values: ["1", "2", "3"])

        #expect(queryItems == [URLQueryItem(name: "ids", value: "1,2,3")])
    }

    @Test("Comma-separated query items are nil for empty filters")
    func testEmptyCommaSeparatedQueryItems() throws {
        let queryItems: [URLQueryItem]? = .commaSeparated(name: "ids", values: [])

        #expect(queryItems == nil)
    }
}

@Suite("Client Tests")
struct ClientTests {
    @Test("Fetch data successfully")
    func testFetchDataSuccess() async throws {
        var mockDownloader = MockHTTPDownloader()
        mockDownloader.data = """
        {
            "name": "John Doe",
            "age": 30
        }
        """.data(using: .utf8)
        
        let client = Client(downloader: mockDownloader)
        let request = try GenericAPIRequest<TestUser>(baseURL: "https://api.example.com", path: "/user")
        
        let user = try await client.fetchData(from: request)
        
        #expect(user.name == "John Doe")
        #expect(user.age == 30)
    }

    @Test("Fetch convenience builds and decodes a request")
    func testFetchConvenience() async throws {
        var mockDownloader = MockHTTPDownloader()
        mockDownloader.data = """
        {
            "name": "Jane Doe",
            "age": 28
        }
        """.data(using: .utf8)

        let client = try Client(baseURL: "https://api.example.com", downloader: mockDownloader)
        let user: TestUser = try await client.fetch(path: "/user")

        #expect(user.name == "Jane Doe")
        #expect(user.age == 28)
    }

    @Test("URL base initializer does not throw")
    func testURLBaseInitializer() async throws {
        var mockDownloader = MockHTTPDownloader()
        mockDownloader.data = """
        {
            "name": "Jane Doe",
            "age": 28
        }
        """.data(using: .utf8)

        let baseURL = try #require(URL(string: "https://api.example.com"))
        let client = Client(baseURL: baseURL, downloader: mockDownloader)
        let user: TestUser = try await client.fetch(path: "/user")

        #expect(user.name == "Jane Doe")
        #expect(user.age == 28)
    }

    @Test("Raw data convenience returns response bytes")
    func testRawDataConvenience() async throws {
        let payload = HTTPResponsePayload(
            data: "image-bytes".data(using: .utf8) ?? Data(),
            response: HTTPURLResponse(
                url: URL(string: "https://api.example.com/images/icon")!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )
        )
        let downloader = InspectingHTTPDownloader(payload: payload)
        let client = try Client(baseURL: "https://api.example.com", downloader: downloader)

        let data = try await client.data(path: "/images/icon", headers: nil)
        let capturedRequest = await downloader.capturedRequest()

        #expect(String(data: data, encoding: .utf8) == "image-bytes")
        #expect(capturedRequest?.url?.absoluteString == "https://api.example.com/images/icon")
    }

    @Test("Body convenience encodes outbound payloads")
    func testBodyConvenience() async throws {
        let payload = HTTPResponsePayload(data: Data(), response: nil)
        let downloader = InspectingHTTPDownloader(payload: payload)
        let client = try Client(baseURL: "https://api.example.com", downloader: downloader)

        _ = try await client.data(
            path: "/loggedhabit",
            body: ["habitName": "Run"]
        )
        let capturedRequest = await downloader.capturedRequest()

        #expect(capturedRequest?.httpMethod == "POST")
        #expect(capturedRequest?.httpBody != nil)
    }
    
    @Test("Fetch data with decoding error")
    func testFetchDataDecodingError() async throws {
        var mockDownloader = MockHTTPDownloader()
        mockDownloader.data = """
        {
            "invalid": "data"
        }
        """.data(using: .utf8)

        let client = Client(downloader: mockDownloader)
        let request = try GenericAPIRequest<TestUser>(baseURL: "https://api.example.com", path: "/user")

        do {
            _ = try await client.fetchData(from: request)
            Issue.record("Expected decodingError to be thrown")
        } catch let error as APIError {
            if case .decodingError = error {
                // Test passed
            } else {
                Issue.record("Expected decodingError, but got \(error)")
            }
        }
    }

    @Test("Cache returns cached responses and clears on request")
    func testCacheBehavior() async throws {
        let payload = """
        {
            "name": "John Doe",
            "age": 30
        }
        """.data(using: .utf8) ?? Data()

        let downloader = CountingHTTPDownloader(data: payload)
        let client = Client(downloader: downloader, cachePolicy: .memory(ttl: 60))
        let request = try GenericAPIRequest<TestUser>(baseURL: "https://api.example.com", path: "/user")

        _ = try await client.fetchData(from: request)
        _ = try await client.fetchData(from: request)
        let firstCount = await downloader.count()
        #expect(firstCount == 1)

        await client.clearCache()
        _ = try await client.fetchData(from: request)
        let secondCount = await downloader.count()
        #expect(secondCount == 2)
    }

    @Test("Volatile headers do not fragment cache keys")
    func testVolatileHeadersDoNotFragmentCache() async throws {
        let payload = """
        {
            "name": "John Doe",
            "age": 30
        }
        """.data(using: .utf8) ?? Data()

        let downloader = CountingHTTPDownloader(data: payload)
        let client = Client(downloader: downloader, cachePolicy: .memory(ttl: 60))
        let firstRequest = try GenericAPIRequest<TestUser>(
            baseURL: "https://api.example.com",
            path: "/user",
            headers: ["X-Request-ID": "first"]
        )
        let secondRequest = try GenericAPIRequest<TestUser>(
            baseURL: "https://api.example.com",
            path: "/user",
            headers: ["X-Request-ID": "second"]
        )

        _ = try await client.fetchData(from: firstRequest)
        _ = try await client.fetchData(from: secondRequest)

        let count = await downloader.count()
        #expect(count == 1)
    }

    @Test("Authenticated requests bypass cache by default")
    func testAuthenticatedRequestsBypassCacheByDefault() async throws {
        let payload = """
        {
            "name": "John Doe",
            "age": 30
        }
        """.data(using: .utf8) ?? Data()

        let downloader = CountingHTTPDownloader(data: payload)
        let client = Client(downloader: downloader, cachePolicy: .memory(ttl: 60))
        let request = try GenericAPIRequest<TestUser>(
            baseURL: "https://api.example.com",
            path: "/user",
            headers: ["Authorization": "Bearer secret-token"]
        )

        _ = try await client.fetchData(from: request)
        _ = try await client.fetchData(from: request)

        let count = await downloader.count()
        #expect(count == 2)
    }

    @Test("Configured stable headers participate in cache identity")
    func testConfiguredStableHeadersParticipateInCacheIdentity() async throws {
        let payload = """
        {
            "name": "John Doe",
            "age": 30
        }
        """.data(using: .utf8) ?? Data()

        let downloader = CountingHTTPDownloader(data: payload)
        let client = Client(
            downloader: downloader,
            cachePolicy: .memory(ttl: 60),
            cacheKeyConfiguration: CacheKeyConfiguration(includedHeaderFields: ["ACCEPT-LANGUAGE"])
        )
        let englishRequest = try GenericAPIRequest<TestUser>(
            baseURL: "https://api.example.com",
            path: "/user",
            headers: ["Accept-Language": "en-US"]
        )
        let frenchRequest = try GenericAPIRequest<TestUser>(
            baseURL: "https://api.example.com",
            path: "/user",
            headers: ["Accept-Language": "fr-FR"]
        )

        _ = try await client.fetchData(from: englishRequest)
        _ = try await client.fetchData(from: frenchRequest)
        _ = try await client.fetchData(from: englishRequest)

        let count = await downloader.count()
        #expect(count == 2)
    }

    @Test("Request middleware can adapt outbound requests")
    func testRequestMiddleware() async throws {
        let response = HTTPURLResponse(
            url: URL(string: "https://api.example.com/user")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )
        let payload = HTTPResponsePayload(
            data: """
            {
                "name": "John Doe",
                "age": 30
            }
            """.data(using: .utf8) ?? Data(),
            response: response
        )
        let downloader = InspectingHTTPDownloader(payload: payload)
        let client = Client(
            downloader: downloader,
            middlewares: [AuthorizationMiddleware(token: "secret-token")]
        )
        let request = try GenericAPIRequest<TestUser>(baseURL: "https://api.example.com", path: "/user")

        _ = try await client.fetchData(from: request)
        let capturedRequest = await downloader.capturedRequest()

        #expect(capturedRequest?.value(forHTTPHeaderField: "Authorization") == "Bearer secret-token")
    }

    @Test("Response middleware can preprocess payloads before decoding")
    func testResponseMiddleware() async throws {
        let response = HTTPURLResponse(
            url: URL(string: "https://api.example.com/user")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["X-Envelope": "wrapped"]
        )
        let payload = HTTPResponsePayload(
            data: """
            {
                "payload": {
                    "name": "Jane Doe",
                    "age": 28
                }
            }
            """.data(using: .utf8) ?? Data(),
            response: response
        )
        let downloader = InspectingHTTPDownloader(payload: payload)
        let client = Client(
            downloader: downloader,
            middlewares: [EnvelopeMiddleware()]
        )
        let request = try GenericAPIRequest<TestUser>(baseURL: "https://api.example.com", path: "/user")

        let user = try await client.fetchData(from: request)

        #expect(user.name == "Jane Doe")
        #expect(user.age == 28)
    }
}

actor FailingCountingDownloader: HTTPDownloader {
    private var calls = 0
    let error: Error

    init(error: Error) { self.error = error }

    func httpData(from request: URLRequest) async throws -> Data {
        calls += 1
        throw error
    }

    func count() -> Int { calls }
}

@Suite("Cancellation and Retry Tests")
struct CancellationAndRetryTests {
    @Test("Cancellation propagates without retry")
    func cancellationDoesNotRetry() async throws {
        let downloader = FailingCountingDownloader(error: CancellationError())
        let client = Client(downloader: downloader)
        let request = try GenericAPIRequest<TestUser>(baseURL: "https://example.com", path: "user")
        do {
            _ = try await client.fetchData(from: request, retryPolicy: RetryPolicy(maximumAttempts: 3, initialDelay: 0))
            Issue.record("Expected cancellation")
        } catch is CancellationError {}
        #expect(await downloader.count() == 1)
    }

    @Test("Transient errors stop at maximum attempts")
    func transientErrorMaximumAttempts() async throws {
        let downloader = FailingCountingDownloader(error: APIError.networkError(URLError(.timedOut)))
        let client = Client(downloader: downloader)
        let request = try GenericAPIRequest<TestUser>(baseURL: "https://example.com", path: "user")
        await #expect(throws: APIError.self) {
            try await client.fetchData(from: request, retryPolicy: RetryPolicy(maximumAttempts: 3, initialDelay: 0))
        }
        #expect(await downloader.count() == 3)
    }

    @Test("Permanent network errors are attempted once")
    func permanentErrorAttemptsOnce() async throws {
        let downloader = FailingCountingDownloader(error: APIError.networkError(URLError(.badURL)))
        let client = Client(downloader: downloader)
        let request = try GenericAPIRequest<TestUser>(baseURL: "https://example.com", path: "user")
        await #expect(throws: APIError.self) {
            try await client.fetchData(from: request, retryPolicy: RetryPolicy(maximumAttempts: 3, initialDelay: 0))
        }
        #expect(await downloader.count() == 1)
    }

    @Test("Fractional jitter remains bounded")
    func jitterBounds() {
        let policy = RetryPolicy(initialDelay: 10, maximumDelay: 10, jitter: .fractional(0.2))
        for _ in 0..<1_000 {
            #expect((8...12).contains(policy.delay(afterAttempt: 1)))
        }
    }
}

@Suite("APIError Tests")
struct APIErrorTests {
    @Test("Error descriptions are user friendly")
    func testErrorDescriptions() {
        #expect(APIError.invalidURL.errorDescription == "The URL provided was invalid.")

        let httpError = APIError.httpStatusCodeFailed(statusCode: 404, description: "not found")
        #expect(httpError.errorDescription == "HTTP request failed with status code 404: not found.")

        let decoding = APIError.decodingError(underlyingError: NSError(domain: "Test", code: 1))
        #expect(decoding.errorDescription?.contains("Failed to decode the response") == true)

        #expect(APIError.networkError(URLError(.timedOut)).errorDescription ?.contains("There was a network error") == true)
        #expect(APIError.unknownError.errorDescription == "An unknown error has occurred.")
    }
}

@Suite("RetryPolicy Tests")
struct RetryPolicyTests {
    @Test("Default retry predicate matches expected errors")
    func testDefaultRetryPredicate() {
        #expect(RetryPolicy.defaultRetryPredicate(APIError.networkError(URLError(.timedOut))) == true)
        #expect(RetryPolicy.defaultRetryPredicate(APIError.httpStatusCodeFailed(statusCode: 500, description: "server")) == true)
        #expect(RetryPolicy.defaultRetryPredicate(APIError.httpStatusCodeFailed(statusCode: 404, description: "client")) == false)
        #expect(RetryPolicy.defaultRetryPredicate(APIError.invalidBaseURL("invalid")) == false)
        #expect(RetryPolicy.defaultRetryPredicate(APIError.encodingError(underlyingError: NSError(domain: "Test", code: 1))) == false)
        #expect(RetryPolicy.defaultRetryPredicate(APIError.decodingError(underlyingError: NSError(domain: "Test", code: 2))) == false)
    }

    @Test("Delay grows with attempts and respects caps")
    func testDelayProgression() {
        let policy = RetryPolicy(maximumAttempts: 3, initialDelay: 1, maximumDelay: 2, multiplier: 2, jitter: .none)
        let first = policy.delay(afterAttempt: 1)
        let second = policy.delay(afterAttempt: 2)
        let third = policy.delay(afterAttempt: 3)
        #expect(first == 1)
        #expect(second == 2)
        #expect(third == 2)
    }
}

@Suite("URLSession Extension Tests")
struct URLSessionExtensionTests {
    @Test("Preserves existing query items when appending request query items")
    func testURLRequestPreservesExistingQueryItems() throws {
        let request = try GenericAPIRequest<TestUser>(
            baseURL: "https://example.com/search?lang=en",
            path: "",
            queryItems: [URLQueryItem(name: "page", value: "1")]
        )

        let queryItems = request.urlRequest
            .flatMap { URLComponents(url: $0.url ?? URL(string: "https://example.com")!, resolvingAgainstBaseURL: false) }?
            .queryItems
        #expect(queryItems?.contains(URLQueryItem(name: "lang", value: "en")) == true)
        #expect(queryItems?.contains(URLQueryItem(name: "page", value: "1")) == true)
    }

    @Test("Returns data for 200 responses")
    func testHTTPDataSuccess() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: configuration)

        let url = URL(string: "https://example.com")!
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        let stubID = UUID().uuidString
        URLProtocolStub.setResponse(response, data: "ok".data(using: .utf8), error: nil, for: stubID)

        var request = URLRequest(url: url)
        request.setValue(stubID, forHTTPHeaderField: "X-URLProtocolStub-ID")
        let data = try await session.httpData(from: request)
        #expect(String(data: data, encoding: .utf8) == "ok")

        URLProtocolStub.removeEntry(for: stubID)
    }

    @Test("Throws for non-HTTP responses")
    func testHTTPDataNonHTTPResponse() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: configuration)

        let url = URL(string: "https://example.com")!
        let response = URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
        let stubID = UUID().uuidString
        URLProtocolStub.setResponse(response, data: Data(), error: nil, for: stubID)

        var request = URLRequest(url: url)
        request.setValue(stubID, forHTTPHeaderField: "X-URLProtocolStub-ID")
        do {
            _ = try await session.httpData(from: request)
            Issue.record("Expected APIError.networkError to be thrown")
        } catch let error as APIError {
            if case .networkError = error {} else {
                Issue.record("Expected networkError, but got \(error)")
            }
        }

        URLProtocolStub.removeEntry(for: stubID)
    }

    @Test("Maps transport errors to networkError")
    func testHTTPDataTransportFailure() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: configuration)

        let url = URL(string: "https://example.com")!
        let stubID = UUID().uuidString
        URLProtocolStub.setResponse(nil, data: nil, error: URLError(.notConnectedToInternet), for: stubID)

        var request = URLRequest(url: url)
        request.setValue(stubID, forHTTPHeaderField: "X-URLProtocolStub-ID")
        do {
            _ = try await session.httpData(from: request)
            Issue.record("Expected APIError.networkError to be thrown")
        } catch let error as APIError {
            if case .networkError = error {} else {
                Issue.record("Expected networkError, but got \(error)")
            }
        }

        URLProtocolStub.removeEntry(for: stubID)
    }

    @Test("Throws for non-2xx responses")
    func testHTTPDataStatusCodeFailure() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let session = URLSession(configuration: configuration)

        let url = URL(string: "https://example.com")!
        let response = HTTPURLResponse(url: url, statusCode: 500, httpVersion: nil, headerFields: nil)
        let stubID = UUID().uuidString
        URLProtocolStub.setResponse(response, data: Data(), error: nil, for: stubID)

        var request = URLRequest(url: url)
        request.setValue(stubID, forHTTPHeaderField: "X-URLProtocolStub-ID")
        do {
            _ = try await session.httpData(from: request)
            Issue.record("Expected httpStatusCodeFailed to be thrown")
        } catch let error as APIError {
            if case .httpStatusCodeFailed(let statusCode, _) = error {
                #expect(statusCode == 500)
            } else {
                Issue.record("Expected httpStatusCodeFailed, but got \(error)")
            }
        }

        URLProtocolStub.removeEntry(for: stubID)
    }
}

// Helper structs for testing
struct TestUser: Codable {
    let name: String
    let age: Int
}

private struct AuthorizationMiddleware: NetworkMiddleware {
    let token: String

    func prepare(_ request: URLRequest) async throws -> URLRequest {
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}

private struct EnvelopeMiddleware: NetworkMiddleware {
    struct Envelope: Codable {
        let payload: TestUser
    }

    func process(_ context: NetworkResponseContext) async throws -> NetworkResponseContext {
        guard
            let httpResponse = context.response as? HTTPURLResponse,
            httpResponse.value(forHTTPHeaderField: "X-Envelope") == "wrapped"
        else {
            return context
        }

        let envelope = try JSONDecoder().decode(Envelope.self, from: context.data)
        let payloadData = try JSONEncoder().encode(envelope.payload)
        return context.replacing(data: payloadData)
    }
}
