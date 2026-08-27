import Foundation
import XCTest
@testable import VoteFirstKit

/// A wrong privacy manifest blocks the customer's release rather than ours, and the submission error goes to them.
final class PrivacyManifestTests: XCTestCase {
    private func manifest(at url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            "\(url.lastPathComponent) is not a property list"
        )
    }

    private var sourceURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/VoteFirstKit/PrivacyInfo.xcprivacy")
    }

    func testNothingIsTracked() throws {
        let manifest = try manifest(at: sourceURL)
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyTrackingDomains"] as? [String])?.count, 0)
    }

    func testNoRequiredReasonAPIIsDeclared() throws {
        let types = try XCTUnwrap(try manifest(at: sourceURL)["NSPrivacyAccessedAPITypes"] as? [Any])
        XCTAssertTrue(types.isEmpty, "the identifier is in the keychain and the lists are files")
    }

    func testWhatIsCollectedIsNamedHonestly() throws {
        let collected = try XCTUnwrap(
            try manifest(at: sourceURL)["NSPrivacyCollectedDataTypes"] as? [[String: Any]]
        )
        let byType = Dictionary(uniqueKeysWithValues: collected.map {
            ($0["NSPrivacyCollectedDataType"] as? String ?? "", $0)
        })

        XCTAssertEqual(Set(byType.keys), [
            "NSPrivacyCollectedDataTypeUserID",
            "NSPrivacyCollectedDataTypeOtherUserContent"
        ])

        for (name, entry) in byType {
            XCTAssertEqual(entry["NSPrivacyCollectedDataTypeTracking"] as? Bool, false, name)
            XCTAssertEqual(entry["NSPrivacyCollectedDataTypeLinked"] as? Bool, true,
                           "\(name): colloquial anonymous is not Apple's not linked")
            XCTAssertEqual(entry["NSPrivacyCollectedDataTypePurposes"] as? [String],
                           ["NSPrivacyCollectedDataTypePurposeAppFunctionality"], name)
        }
    }

    #if canImport(Darwin)
    /// Declared as a copied resource rather than a processed one, so it keeps its exact name at the bundle's top.
    func testItReachesTheBundleUnderItsOwnName() throws {
        let neighbours = Bundle(for: PrivacyManifestTests.self).bundleURL.deletingLastPathComponent()
        let entries = try FileManager.default.contentsOfDirectory(
            at: neighbours, includingPropertiesForKeys: nil
        )

        let bundled = entries
            .filter { $0.pathExtension == "bundle" && $0.lastPathComponent.contains("VoteFirstKit") }
            .map { $0.appendingPathComponent("PrivacyInfo.xcprivacy") }
            .first { FileManager.default.fileExists(atPath: $0.path) }

        let url = try XCTUnwrap(bundled, "no VoteFirstKit bundle carries PrivacyInfo.xcprivacy")
        XCTAssertEqual(try manifest(at: url)["NSPrivacyTracking"] as? Bool, false)
    }
    #endif
}
