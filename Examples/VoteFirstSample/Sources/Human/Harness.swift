import AppKit
import SwiftUI
import VoteFirst

var failures: [String] = []
var shots = 0
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."

func check(_ name: String, _ condition: Bool, _ detail: String = "") {
    if condition {
        print("  ok   \(name)\(detail.isEmpty ? "" : "  \(detail)")")
    } else {
        failures.append("\(name) \(detail)")
        print("  FAIL \(name)  \(detail)")
    }
}

func note(_ text: String) {
    print("  note \(text)")
}

@MainActor
func settle(_ seconds: TimeInterval) {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }
}

/// A live window holding a real view, which can be looked at and typed into.
@MainActor
final class Stage {
    let hosting: NSHostingView<AnyView>
    private let window: NSWindow

    init(_ view: some View, size: CGSize, appearance: NSAppearance.Name = .darkAqua,
         type: DynamicTypeSize = .large) {
        NSApplication.shared.appearance = NSAppearance(named: appearance)
        hosting = NSHostingView(rootView: AnyView(
            view.environment(\.dynamicTypeSize, type).frame(width: size.width, height: size.height)
        ))
        hosting.frame = CGRect(origin: .zero, size: size)
        window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless],
                          backing: .buffered, defer: false)
        window.contentView = hosting
        window.orderFrontRegardless()
    }

    func shoot(_ name: String) {
        shots += 1
        let size = hosting.bounds.size
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return }

        context.cgContext.translateBy(x: 0, y: size.height)
        context.cgContext.scaleBy(x: 1, y: -1)
        hosting.layer?.render(in: context.cgContext)

        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        let url = URL(fileURLWithPath: output).appendingPathComponent("\(name).png")
        try? png.write(to: url)
        print("  shot \(name).png")
    }

    /// SwiftUI's text controls are AppKit views underneath, so a person's typing can be put into them for real.
    func type(_ text: String, intoFieldAt index: Int = 0) -> Bool {
        let fields = views(of: NSTextField.self)
        guard index < fields.count else { return false }
        let field = fields[index]
        field.stringValue = text
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
        settle(0.3)
        return true
    }

    func typeIntoEditor(_ text: String) -> Bool {
        guard let editor = views(of: NSTextView.self).first else { return false }
        editor.string = text
        NotificationCenter.default.post(name: NSText.didChangeNotification, object: editor)
        settle(0.3)
        return true
    }

    func views<T: NSView>(of type: T.Type) -> [T] {
        var found: [T] = []
        func walk(_ view: NSView) {
            if let match = view as? T { found.append(match) }
            view.subviews.forEach(walk)
        }
        walk(hosting)
        return found
    }

    func close() {
        window.orderOut(nil)
    }
}

/// Runs async work while keeping the main run loop turning, because the views under test only lay out then.
@MainActor
func blockingOn<Client, Result>(_ client: Client, _ work: @escaping (Client) async -> Result) -> Result? {
    var answer: Result?
    var done = false
    Task {
        answer = await work(client)
        done = true
    }
    let deadline = Date().addingTimeInterval(20)
    while !done, Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }
    return answer
}

@MainActor
func blocking<Result>(_ work: @escaping (VoteFirstClient) async -> Result) -> Result? {
    guard let client = VoteFirst.client else { return nil }
    return blockingOn(client, work)
}

/// A transport that can be switched off, so the run can go offline without unplugging.
final class SwitchableTransport: Transport, @unchecked Sendable {
    private let real = URLSessionTransport()
    private let lock = NSLock()
    private var offline = false

    func goOffline() { lock.lock(); offline = true; lock.unlock() }
    func comeBack() { lock.lock(); offline = false; lock.unlock() }

    private func down() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return offline
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if down() { throw URLError(.notConnectedToInternet) }
        return try await real.send(request)
    }
}

/// Queues a suggestion, sends it, puts the entry back the way a killed process would leave it, and drains again.
@MainActor
func replayTwice(project: String, key: String, host: URL) -> Int {
    let switchable = SwitchableTransport()
    let store = InMemoryTokenStore()
    guard let client = try? VoteFirstClient(project: project, key: key, host: host,
                                            transport: switchable, tokenStore: store) else { return -1 }
    _ = blockingOn(client) { try? await $0.ensureIdentity() }

    let heading = "Human run, killed mid write \(UUID().uuidString.prefix(6))"
    switchable.goOffline()
    _ = blockingOn(client) { try? await $0.suggest(heading: heading, description: "one copy only") }
    switchable.comeBack()

    guard let entry = blockingOn(client, { await $0.pendingWrites() })?.first else { return -1 }
    _ = blockingOn(client) { await $0.flushOutbox() }

    if let url = VoteFirstStorage.directory(project: project)?.appendingPathComponent("outbox.json"),
       let data = try? JSONEncoder().encode([entry]) {
        try? data.write(to: url, options: .atomic)
    }
    guard let second = try? VoteFirstClient(project: project, key: key, host: host,
                                            tokenStore: store) else { return -1 }
    _ = blockingOn(second) { await $0.flushOutbox() }

    return countSuggestions(named: heading, project: project, key: key, host: host)
}

@MainActor
func countSuggestions(named heading: String, project: String, key: String, host: URL) -> Int {
    var request = URLRequest(url: host
        .appendingPathComponent("api/v3/projects/\(project)/features")
        .appending(query: "per_page=100&sort=new&status=open"))
    request.setValue(key, forHTTPHeaderField: "X-API-Key")

    var count = -1
    var done = false
    Task {
        // A held suggestion is invisible on the board, so this asks the database behind the stack.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/local/bin/docker")
        process.arguments = ["compose", "-f",
                             FileManager.default.currentDirectoryPath + "/../../../test/docker-compose.yml",
                             "exec", "-T", "db", "psql", "-qtAX", "-U", "postgres",
                             "-d", "voteflow_webservice",
                             "-c", "select count(*) from features where heading = '\(heading)';"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        count = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1
        done = true
    }
    let deadline = Date().addingTimeInterval(30)
    while !done, Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    return count
}

private extension URL {
    func appending(query: String) -> URL {
        URL(string: absoluteString + "?" + query) ?? self
    }
}
