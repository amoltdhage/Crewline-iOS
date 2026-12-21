import Foundation
import OSLog

// MARK: - API Errors (RFC 7807 Problem+JSON, Architecture §1.9)

public struct ProblemDetail: Codable, Equatable, Sendable {
    public let title: String
    public let status: Int
    public let detail: String?
}

public enum APIError: LocalizedError, Equatable, Sendable {
    case invalidResponse
    case decoding(String)
    case unauthorized
    case forbidden
    case notFound
    case conflict(String)
    case timeout
    case offline
    case server(ProblemDetail)
    case unknown(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid server response."
        case .decoding(let msg): return "Failed to decode server payload: \(msg)"
        case .unauthorized: return "Session expired. Please sign in again."
        case .forbidden: return "You do not have permission for this action."
        case .notFound: return "Requested resource was not found."
        case .conflict(let msg): return "Sync conflict: \(msg)"
        case .timeout: return "Network request timed out."
        case .offline: return "Device is offline."
        case .server(let detail): return detail.detail ?? detail.title
        case .unknown(let code): return "Server returned status \(code)."
        }
    }

    public var isRetryable: Bool {
        switch self {
        case .timeout, .offline, .server:
            return true
        case .invalidResponse, .decoding, .unauthorized, .forbidden, .notFound, .conflict, .unknown:
            return false
        }
    }
}

public struct SyncBatchResponse: Codable, Equatable, Sendable {
    public let success: Bool
    public let acceptedCount: Int
    public let serverTimestamp: Date

    public init(success: Bool, acceptedCount: Int, serverTimestamp: Date = Date()) {
        self.success = success
        self.acceptedCount = acceptedCount
        self.serverTimestamp = serverTimestamp
    }
}

public struct DeltaSyncPage: Codable, Equatable, Sendable {
    public let items: [WorkOrder]
    public let nextCursor: String?

    public init(items: [WorkOrder], nextCursor: String?) {
        self.items = items
        self.nextCursor = nextCursor
    }
}

public struct AttachmentUploadResponse: Codable, Equatable, Sendable {
    public let attachmentID: String
    public let remoteURL: String

    public init(attachmentID: String, remoteURL: String) {
        self.attachmentID = attachmentID
        self.remoteURL = remoteURL
    }
}

// MARK: - APIService Wrapper around URLSession (Architecture §1.9)

public protocol APIServiceProtocol: Sendable {
    func pushEventBatch(workOrderID: String, operations: [SyncOperation], accessToken: String?) async throws -> SyncBatchResponse
    func uploadAttachment(workOrderID: String, attachmentID: String, payloadJSON: String, accessToken: String?) async throws -> AttachmentUploadResponse
    func fetchDeltaWorkOrders(since cursor: String?, accessToken: String?) async throws -> DeltaSyncPage
}

public final class APIService: APIServiceProtocol, @unchecked Sendable {
    private static let logger = Logger(subsystem: "io.crewline.app", category: "Network")

    public let session: URLSession
    public let baseURL: String
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    public struct Request: Sendable {
        public let method: String
        public let path: String
        public let queryItems: [URLQueryItem]?
        public let body: Data?
        public let headers: [String: String]

        public init(
            method: String = "GET",
            path: String,
            queryItems: [URLQueryItem]? = nil,
            body: Data? = nil,
            headers: [String: String] = [:]
        ) {
            self.method = method
            self.path = path
            self.queryItems = queryItems
            self.body = body
            self.headers = headers
        }

        public func urlRequest(baseURL: String) -> URLRequest {
            var components = URLComponents(string: "\(baseURL)\(path)")!
            components.queryItems = queryItems
            var req = URLRequest(url: components.url!)
            req.httpMethod = method
            req.timeoutInterval = 20
            req.allHTTPHeaderFields = headers
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
            return req
        }
    }

    public init(session: URLSession? = nil, baseURL: String = "https://api.crewline.io") {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.urlCache = URLCache(memoryCapacity: 100 * 1024 * 1024, diskCapacity: 500 * 1024 * 1024)
            config.protocolClasses = [DemoBackendURLProtocol.self]
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 60
            self.session = URLSession(configuration: config)
        }
        self.baseURL = baseURL

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
    }

    public func fetch<T: Decodable>(_ request: Request, decodeTo type: T.Type, maxRetries: Int = 2) async throws -> T {
        var attempt = 0
        while true {
            do {
                return try await performOnce(request, decodeTo: type)
            } catch let error as APIError where error.isRetryable && attempt < maxRetries {
                attempt += 1
                let backoffSeconds = pow(2.0, Double(attempt - 1)) // 1s, 2s, 4s
                try await Task.sleep(nanoseconds: UInt64(backoffSeconds * 1_000_000_000))
            }
        }
    }

    private func performOnce<T: Decodable>(_ request: Request, decodeTo type: T.Type) async throws -> T {
        let urlReq = request.urlRequest(baseURL: baseURL)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlReq)
        } catch let urlError as URLError {
            if urlError.code == .timedOut { throw APIError.timeout }
            if urlError.code == .notConnectedToInternet || urlError.code == .networkConnectionLost {
                throw APIError.offline
            }
            throw APIError.invalidResponse
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        switch http.statusCode {
        case 200...299:
            break
        case 401:
            throw APIError.unauthorized
        case 403:
            throw APIError.forbidden
        case 404:
            throw APIError.notFound
        case 409:
            let msg = String(data: data, encoding: .utf8) ?? "Version or sequence conflict"
            throw APIError.conflict(msg)
        case 500...599:
            if let problem = try? decoder.decode(ProblemDetail.self, from: data) {
                throw APIError.server(problem)
            }
            throw APIError.server(ProblemDetail(title: "Internal Server Error", status: http.statusCode, detail: nil))
        default:
            throw APIError.unknown(http.statusCode)
        }

        do {
            return try decoder.decode(type, from: data)
        } catch {
            Self.logger.error("Decoding failure for \(request.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw APIError.decoding(error.localizedDescription)
        }
    }

    public func pushEventBatch(workOrderID: String, operations: [SyncOperation], accessToken: String?) async throws -> SyncBatchResponse {
        let body = try encoder.encode(operations)
        var headers: [String: String] = [:]
        if let accessToken { headers["Authorization"] = "Bearer \(accessToken)" }
        let req = Request(method: "POST", path: "/v1/work-orders/\(workOrderID)/events", body: body, headers: headers)
        return try await fetch(req, decodeTo: SyncBatchResponse.self)
    }

    public func uploadAttachment(workOrderID: String, attachmentID: String, payloadJSON: String, accessToken: String?) async throws -> AttachmentUploadResponse {
        let body = Data(payloadJSON.utf8)
        var headers: [String: String] = ["X-Attachment-ID": attachmentID]
        if let accessToken { headers["Authorization"] = "Bearer \(accessToken)" }
        let req = Request(method: "POST", path: "/v1/work-orders/\(workOrderID)/attachments", body: body, headers: headers)
        return try await fetch(req, decodeTo: AttachmentUploadResponse.self)
    }

    public func fetchDeltaWorkOrders(since cursor: String?, accessToken: String?) async throws -> DeltaSyncPage {
        var headers: [String: String] = [:]
        if let accessToken { headers["Authorization"] = "Bearer \(accessToken)" }
        let query = cursor.map { [URLQueryItem(name: "since", value: $0)] }
        let req = Request(method: "GET", path: "/v1/work-orders", queryItems: query, headers: headers)
        return try await fetch(req, decodeTo: DeltaSyncPage.self)
    }
}

// MARK: - Stubbable URLProtocol for Tests & In-App Demo Backend

public final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) public static var requestHandler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) public static var recordedRequests: [URLRequest] = []

    public static func reset() {
        lock.lock()
        defer { lock.unlock() }
        requestHandler = nil
        recordedRequests = []
    }

    override public class func canInit(with request: URLRequest) -> Bool { true }
    override public class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override public func startLoading() {
        Self.lock.lock()
        Self.recordedRequests.append(request)
        let handler = Self.requestHandler
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override public func stopLoading() {}
}

/// Built-in deterministic demo backend protocol so Crewline's offline→online sync loop
/// works interactively in Simulator/Device without external network dependencies.
public final class DemoBackendURLProtocol: URLProtocol, @unchecked Sendable {
    override public class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "api.crewline.io"
    }

    override public class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override public func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data: Data

        if url.path.hasSuffix("/events") {
            let bodyCount: Int
            if let body = request.httpBody,
               let ops = try? JSONDecoder().decode([SyncOperation].self, from: body) {
                bodyCount = ops.count
            } else {
                bodyCount = 1
            }
            let payload = SyncBatchResponse(success: true, acceptedCount: bodyCount, serverTimestamp: Date())
            data = (try? encoder.encode(payload)) ?? Data()
        } else if url.path.hasSuffix("/attachments") {
            let attID = request.value(forHTTPHeaderField: "X-Attachment-ID") ?? ULIDGenerator.generate()
            let payload = AttachmentUploadResponse(attachmentID: attID, remoteURL: "https://cdn.crewline.io/attachments/\(attID)")
            data = (try? encoder.encode(payload)) ?? Data()
        } else {
            let page = DeltaSyncPage(items: [], nextCursor: ISO8601DateFormatter().string(from: Date()))
            data = (try? encoder.encode(page)) ?? Data()
        }

        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override public func stopLoading() {}
}
