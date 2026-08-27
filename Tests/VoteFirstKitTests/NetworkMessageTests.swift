import Foundation
import XCTest
@testable import VoteFirstKit

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What a person reads when the network is the problem, rather than a domain and number on screen.
final class NetworkMessageTests: XCTestCase {
    private func message(_ code: URLError.Code) -> String {
        VoteFirstError.network(URLError(code)).errorDescription ?? ""
    }

    func testEveryOrdinaryFailureIsASentence() {
        let cases: [URLError.Code] = [
            .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
            .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
            .secureConnectionFailed
        ]

        for code in cases {
            let text = message(code)
            XCTAssertFalse(text.contains("NSURLErrorDomain"), "\(code): \(text)")
            XCTAssertFalse(text.contains("-\(abs(code.rawValue))"), "\(code): \(text)")
            XCTAssertTrue(text.hasSuffix("."), "\(code): \(text)")
            XCTAssertGreaterThan(text.count, 12, "\(code): \(text)")
        }
    }

    func testNoConnectionSaysSo() {
        XCTAssertEqual(message(.notConnectedToInternet), "There is no connection right now.")
        XCTAssertEqual(message(.timedOut), "The server took too long to answer.")
        XCTAssertEqual(message(.cannotConnectToHost), "Could not reach the server.")
    }

    func testSomethingThatIsNotAURLErrorIsPassedThrough() {
        struct Odd: LocalizedError {
            var errorDescription: String? { "something else went wrong" }
        }
        XCTAssertEqual(VoteFirstError.network(Odd()).errorDescription, "something else went wrong")
    }
}
