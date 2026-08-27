import Foundation
import XCTest
@testable import VoteFirstKit

/// Bodies captured from a running stack, so a wire change this package does not understand fails here rather than in a customer's app.
enum Fixture {
    static func data(_ name: String) throws -> Data {
        // A failure rather than a skip. Skipping meant a resource bundle that
        // stopped being copied took every wire conformance test with it, quietly,
        // and swift test still exited 0 with the whole gate gone.
        guard let url = Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "json") else {
            XCTFail("fixture \(name).json is missing, so nothing here is checking the wire format")
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }

    static func decode<T: Decodable>(_ type: T.Type, from name: String) throws -> T {
        let envelope = try Wire.decoder.decode(Envelope<T>.self, from: data(name))
        return try XCTUnwrap(envelope.data, "\(name).json carried no data")
    }

    static func decodeList<T: Decodable>(_ type: T.Type, from name: String) throws -> (items: [T], meta: PageMeta) {
        let envelope = try Wire.decoder.decode(Envelope<[T]>.self, from: data(name))
        return (try XCTUnwrap(envelope.data), try XCTUnwrap(envelope.meta))
    }

    static func failure(from name: String) throws -> WireError {
        let envelope = try Wire.decoder.decode(Envelope<Empty>.self, from: data(name))
        return try XCTUnwrap(envelope.error, "\(name).json carried no error")
    }

    struct Empty: Decodable {}
}
