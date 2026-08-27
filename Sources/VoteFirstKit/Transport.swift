import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol Transport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// The SDK's own session and cache, never the shared one, and every read revalidates so a board redrawn after a vote is current.
public final class URLSessionTransport: Transport {
    private let session: URLSession

    public init(memoryCapacity: Int = 4 * 1024 * 1024, diskCapacity: Int = 20 * 1024 * 1024) {
        let configuration = URLSessionConfiguration.default
        #if canImport(FoundationNetworking)
        let cache = URLCache(memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, diskPath: nil)
        #else
        let cache = URLCache(memoryCapacity: memoryCapacity, diskCapacity: diskCapacity,
                             directory: VoteFirstStorage.cacheDirectory())
        // A write made with no network has to fail now so it can go into the outbox.
        configuration.waitsForConnectivity = false
        #endif
        configuration.urlCache = cache
        configuration.requestCachePolicy = .reloadRevalidatingCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.httpAdditionalHeaders = ["Accept": "application/json"]
        session = URLSession(configuration: configuration)
    }

    public init(session: URLSession) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await load(request)
        guard let http = response as? HTTPURLResponse else {
            throw VoteFirstError.invalidResponse
        }
        return (data, http)
    }

    #if canImport(FoundationNetworking)
    /// Foundation on Linux has no async data method, so the callback form is bridged with a cancellation handler.
    private func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let box = TaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let data, let response {
                        continuation.resume(returning: (data, response))
                    } else {
                        continuation.resume(throwing: VoteFirstError.invalidResponse)
                    }
                }
                box.adopt(task)
                task.resume()
            }
        } onCancel: {
            box.cancel()
        }
    }
    #else
    private func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
    #endif
}

#if canImport(FoundationNetworking)
private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?
    private var cancelled = false

    func adopt(_ task: URLSessionTask) {
        lock.lock()
        defer { lock.unlock() }
        if cancelled { task.cancel() } else { self.task = task }
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        task?.cancel()
    }
}
#endif
