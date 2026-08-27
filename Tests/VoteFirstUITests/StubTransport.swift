import Foundation
@testable import VoteFirstKit
@testable import VoteFirstUI

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A transport that answers from a script and remembers what it was asked, so the client needs no server.
final class StubTransport: Transport, @unchecked Sendable {
    enum Step {
        case reply(status: Int, body: String, headers: [String: String] = [:])
        case failure(Error)

        static func ok(_ body: String) -> Step { .reply(status: 200, body: body) }
        static func created(_ body: String) -> Step { .reply(status: 201, body: body) }
        static func offline() -> Step { .failure(URLError(.notConnectedToInternet)) }
    }

    private let lock = NSLock()
    private var script: [Step]
    private var loop: Step?
    private var seen: [URLRequest] = []

    init(_ script: [Step]) {
        self.script = script
    }

    /// Answers the same way for as long as it is asked.
    init(always step: Step) {
        self.script = []
        self.loop = step
    }

    /// Works through the script, then answers the same way for as long as it is asked.
    init(_ script: [Step], then step: Step) {
        self.script = script
        self.loop = step
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }

    var remaining: Int {
        lock.lock()
        defer { lock.unlock() }
        return script.count
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.lock()
        seen.append(request)
        let step = script.isEmpty ? loop : script.removeFirst()
        lock.unlock()

        guard let step else {
            throw VoteFirstError.network("the stub transport ran out of script")
        }

        switch step {
        case let .failure(error):
            throw error
        case let .reply(status, body, headers):
            let response = HTTPURLResponse(
                url: request.url!, statusCode: status,
                httpVersion: "HTTP/1.1", headerFields: headers
            )!
            return (Data(body.utf8), response)
        }
    }
}

extension URLRequest {
    var jsonBody: [String: Any] {
        guard let httpBody,
              let object = try? JSONSerialization.jsonObject(with: httpBody) as? [String: Any]
        else { return [:] }
        return object
    }

    var idempotencyKey: String? { value(forHTTPHeaderField: "Idempotency-Key") }
}

enum Body {
    static let identity = """
    {"data":{"voter_id":"anon_1","kind":"anonymous","anon_token":"tok_1",
    "display_name":"BraveOtter_1","banned":false,"voted_feature_ids":[]},"meta":null,"error":null}
    """

    /// A returning voter, and the same voter twice; every identity fixture here used to answer an empty list.
    static let returningIdentity = """
    {"data":{"voter_id":"anon_1","kind":"anonymous","anon_token":"tok_1",
    "display_name":"BraveOtter_1","banned":false,"voted_feature_ids":[7]},"meta":null,"error":null}
    """

    static let duplicateVotesIdentity = """
    {"data":{"voter_id":"anon_1","kind":"anonymous","anon_token":"tok_1",
    "display_name":"BraveOtter_1","banned":false,"voted_feature_ids":[7,7]},"meta":null,"error":null}
    """


    static let board = ##"""
    {"data":{"project":{"name":"n","slug":"demo-product","description":null,"logo_url":null,"banner_url":null,"currency_symbol":null,"show_branding":false,"voter_count":1},"boards":[],"tags":[],"display":{"show_votes":true,"show_views":true,"show_comments":true,"show_progress":true,"show_denied":true,"show_archived":false,"allow_voting":true,"allow_comments":true,"allow_suggestions":true,"score_is_weighted":false,"default_mode":"dark"},"theme":{"dark":{"background":"#000000","text":"#FFFFFF","text_secondary":"#CCCCCC","accent":"#0000FF","card_background":"#111111","border":"#222222"},"light":{"background":"#FFFFFF","text":"#000000","text_secondary":"#333333","accent":"#0000FF","card_background":"#FFFFFF","border":"#EEEEEE"},"font":null,"radius":null},"capabilities":{"can_vote":true,"can_comment":true,"can_suggest":true,"can_like":true}},"meta":null,"error":null}
    """##

    /// A roadmap with the five stages a VoteFlow board is arranged in out of the box.
    static let stagedBoard = board.replacingOccurrences(
        of: ##""boards":[]"##,
        with: ##""boards":[{"id":0,"slug":"roadmap","name":"Roadmap","kind":"roadmap","columns":[{"id":1,"name":"Suggestions","color":null,"position":0,"status":"open","is_votable":true},{"id":3,"name":"In Review","color":null,"position":1,"status":"planned","is_votable":true},{"id":4,"name":"In Progress","color":null,"position":2,"status":"in_progress","is_votable":true},{"id":5,"name":"Completed","color":null,"position":3,"status":"done","is_votable":false},{"id":2,"name":"Denied","color":null,"position":4,"status":"denied","is_votable":false}]}]"##
    )

    static let vote = """
    {"data":{"feature_id":7,"has_voted":true,"vote_count":4,"score":4},"meta":null,"error":null}
    """

    static func error(_ code: String, _ message: String = "no", field: String? = nil) -> String {
        let fieldJSON = field.map { "\"\($0)\"" } ?? "null"
        return """
        {"data":null,"meta":null,"error":{"code":"\(code)","message":"\(message)","field":\(fieldJSON)}}
        """
    }
}
