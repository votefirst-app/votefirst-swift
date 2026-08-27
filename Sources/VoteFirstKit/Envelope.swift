import Foundation

public struct PageMeta: Codable, Sendable, Equatable {
    public let page: Int
    public let perPage: Int
    public let total: Int
    public let totalPages: Int
    public let hasMore: Bool

    enum CodingKeys: String, CodingKey {
        case page, total
        case perPage = "per_page"
        case totalPages = "total_pages"
        case hasMore = "has_more"
    }
}

public struct Page<Element: Sendable & Equatable>: Sendable, Equatable {
    public let items: [Element]
    public let meta: PageMeta

    public var hasMore: Bool { meta.hasMore }
    public var nextPage: Int? { meta.hasMore ? meta.page + 1 : nil }
}

struct WireError: Decodable {
    let code: String
    let message: String
    let field: String?
}

struct Envelope<Payload: Decodable>: Decodable {
    let data: Payload?
    let meta: PageMeta?
    let error: WireError?
}

enum Wire {
    /// One timestamp format reaches this API, RFC 3339 in UTC, and the decoder is built per use because it is not Sendable.
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = rfc3339(text) { return date }
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "expected an RFC 3339 timestamp, got \(text)"
                )
            )
        }
        return decoder
    }

    /// Two formatters, built once and shared behind a lock.
    ///
    /// They were captured once in a `static let` closure, which is not `Sendable`;
    /// building them per call fixed that and moved the allocation from once per
    /// process to once per date field. A twenty item page carries forty to sixty
    /// of those. Measured over two thousand parses: shared 70ms, fresh per call
    /// 191ms, and 497ms when the fractional formatter is built too.
    ///
    /// ISO8601DateFormatter is not documented as thread safe, so the lock is what
    /// makes sharing them correct rather than merely fast.
    private static let formatters = FormatterBox()

    static func rfc3339(_ text: String) -> Date? {
        formatters.date(from: text)
    }

    static var encoder: JSONEncoder { JSONEncoder() }
}

extension Wire {
    /// The request bodies this API takes are flat objects of strings and integers, so a two case enum is enough.
    enum JSON: Encodable {
        case string(String)
        case int(Int)

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case let .string(value): try container.encode(value)
            case let .int(value): try container.encode(value)
            }
        }
    }

    /// A payload the caller does not need: replaying a queued write only has to learn whether the server accepted it.
    struct Anything: Decodable {
        init(from decoder: Decoder) throws {}
    }
}

/// Holds the two date formatters the wire needs and serialises access to them.
private final class FormatterBox: @unchecked Sendable {
    private let lock = NSLock()
    private let plain: ISO8601DateFormatter
    private let fractional: ISO8601DateFormatter

    init() {
        plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func date(from text: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return plain.date(from: text) ?? fractional.date(from: text)
    }
}
