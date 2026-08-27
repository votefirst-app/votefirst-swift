import AppKit
import SwiftUI
import VoteFirst

setvbuf(stdout, nil, _IONBF, 0)
NSApplication.shared.setActivationPolicy(.accessory)

let host = URL(string: ProcessInfo.processInfo.environment["VOTEFIRST_HOST"] ?? "http://localhost:18080")!
let key = ProcessInfo.processInfo.environment["VOTEFIRST_KEY"] ?? "vf_pk_31e91b2c1e89d7510461e004f4cb8fe9"
let project = ProcessInfo.processInfo.environment["VOTEFIRST_PROJECT"] ?? "demo-product"
let board = CGSize(width: 880, height: 900)

MainActor.assumeIsolated {
    print("Driving the real views against \(host.absoluteString)\n")

    VoteFirst.start(project: project, key: key, host: host)
    VoteFirst.config.supportEmail = "support@example.com"
    VoteFirst.config.termsURL = URL(string: "https://example.com/terms")

    print("Paste 2000 characters into a 254 character field")
    do {
        let stage = Stage(VoteFirst.SubmitView(), size: CGSize(width: 520, height: 700))
        settle(1.5)
        let typed = stage.type(String(repeating: "x", count: 2000))
        check("the heading field takes what was pasted", typed)
        _ = stage.typeIntoEditor(String(repeating: "y", count: 2400))
        settle(0.5)
        stage.shoot("h1-too-long")
        note("the counters go red and Send stays off; the shot is the evidence")
        stage.close()
    }

    print("\nA heading with nothing said about it")
    do {
        let stage = Stage(VoteFirst.SubmitView(), size: CGSize(width: 520, height: 700))
        settle(1.5)
        _ = stage.type("Human run \(UUID().uuidString.prefix(6))")
        settle(0.3)
        stage.shoot("h2a-no-description")
        note("the server requires a description, so Send stays off until there is one")
        stage.close()
    }

    print("\nA suggestion that is short enough")
    do {
        let stage = Stage(VoteFirst.SubmitView(), size: CGSize(width: 520, height: 700))
        settle(1.5)
        _ = stage.type("Human run \(UUID().uuidString.prefix(6))")
        _ = stage.typeIntoEditor("Typed into the real field by the human run.")
        settle(0.3)
        stage.shoot("h2b-ready-to-send")
        stage.close()
    }

    print("\nWhat the server does with 2000 characters in a 254 character field")
    do {
        let outcome: String? = blocking { client in
            do {
                _ = try await client.suggest(heading: String(repeating: "x", count: 2000),
                                             description: "")
                return "accepted"
            } catch let error as VoteFirstError {
                return "\(error.failure?.rawCode ?? "?") on \(error.failure?.field ?? "?")"
            } catch {
                return "\(error)"
            }
        }
        check("the server refuses it and names the field",
              (outcome ?? "").contains("validation_failed"), outcome ?? "nothing came back")
    }

    print("\nSubmitting with no network")
    do {
        let offline = SwitchableTransport()
        guard let client = try? VoteFirstClient(project: project, key: key, host: host,
                                                transport: offline,
                                                tokenStore: InMemoryTokenStore()) else { return }
        _ = blockingOn(client) { try? await $0.ensureIdentity() }
        offline.goOffline()

        let refusal = blockingOn(client) { client -> String in
            do {
                _ = try await client.suggest(heading: "Written on a train", description: "no signal")
                return "accepted"
            } catch let error as VoteFirstError {
                return error.errorDescription ?? "?"
            } catch {
                return "\(error)"
            }
        }
        check("the person is told in a sentence rather than a number",
              (refusal ?? "").contains("connection") && !(refusal ?? "").contains("NSURLError"),
              refusal ?? "")

        let queued = blockingOn(client) { await $0.pendingWrites() } ?? []
        check("their words are kept", queued.count == 1, "\(queued.count) waiting")

        offline.comeBack()
        let settledCount = blockingOn(client) { await $0.flushOutbox() } ?? 0
        check("and go out when the network does", settledCount == 1, "\(settledCount)")
    }

    print("\nKilled between sending and clearing the queue")
    do {
        let survived = replayTwice(project: project, key: key, host: host)
        check("the suggestion is filed once, not twice", survived == 1, "\(survived) copies")
    }

    print("\nDark, light, and the largest text a person can ask for")
    do {
        let dark = Stage(VoteFirst.FeedbackView().inline, size: board, appearance: .darkAqua)
        settle(4)
        dark.shoot("h3-dark")
        dark.close()

        let light = Stage(VoteFirst.FeedbackView().inline, size: board, appearance: .aqua)
        settle(3)
        light.shoot("h4-light")
        light.close()

        let huge = Stage(VoteFirst.FeedbackView().inline, size: board, type: .accessibility5)
        settle(3)
        huge.shoot("h5-largest-text")
        huge.close()

        let detail = Stage(VoteFirst.FeatureDetailView(id: 21519), size: board, type: .accessibility5)
        settle(3)
        detail.shoot("h6-detail-largest-text")
        detail.close()
    }

    print("\nA board with nothing behind it")
    do {
        let unreachable = Stage(
            VoteFirst.FeedbackView().inline, size: CGSize(width: 520, height: 420)
        )
        settle(1)
        unreachable.shoot("h7-board")
        unreachable.close()

        VoteFirst.start(project: project, key: key,
                            host: URL(string: "http://127.0.0.1:1")!)
        let dead = Stage(VoteFirst.FeedbackView().inline, size: CGSize(width: 520, height: 420))
        settle(4)
        dead.shoot("h8-no-server")
        check("a board that cannot reach a server says so", VoteFirst.diagnostics?.failure != nil,
              VoteFirst.diagnostics?.failure ?? "it said nothing")
        dead.close()
    }

    print("")
    if failures.isEmpty {
        print("\(shots) shots, nothing broke")
    } else {
        print("\(failures.count) things broke:")
        failures.forEach { print("  - \($0)") }
    }
}

exit(failures.isEmpty ? 0 : 1)
