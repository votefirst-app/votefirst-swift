# Testing

Running your own integration without a network, running it against a real board, and what the
package's own tests already cover.

- [Two seams](#two-seams)
- [A transport that answers from a script](#a-transport-that-answers-from-a-script)
- [Testing your own screen](#testing-your-own-screen)
- [Running against a local stack](#running-against-a-local-stack)
- [The sample app](#the-sample-app)
- [What the package tests already cover](#what-the-package-tests-already-cover)
- [The stress run](#the-stress-run)
- [Before you ship](#before-you-ship)

## Two seams

`VoteFirstClient` takes its network and its storage as arguments, so a test can replace both.

```swift
let client = try VoteFirstClient(
    project: "demo-product",
    key: "vf_pk_test",
    host: URL(string: "https://example.invalid")!,
    transport: myTransport,
    tokenStore: InMemoryTokenStore()
)
```

Use the two value initialiser in a test. Naming the project skips the one request that would
otherwise go and find the slug, which is a request your script would have to answer.

`InMemoryTokenStore` keeps the voter token in memory, so a test does not write to the
keychain, does not inherit a token from the last run, and does not leave one behind.

The one thing that is not a seam is the outbox, which is always a file under the project name.
Give each test its own project name if you are exercising the queue, the way the package's own
tests do:

```swift
let client = try VoteFirstClient(project: "test-\(UUID().uuidString)", key: "vf_pk_test",
                                 transport: myTransport, tokenStore: InMemoryTokenStore())
```

## A transport that answers from a script

`Transport` is one method.

```swift
actor StubTransport: Transport {
    private var script: [(status: Int, body: String)]
    private(set) var requests: [URLRequest] = []

    init(_ script: [(status: Int, body: String)]) {
        self.script = script
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !script.isEmpty else { throw URLError(.notConnectedToInternet) }
        let step = script.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: step.status,
                                       httpVersion: "HTTP/1.1", headerFields: nil)!
        return (Data(step.body.utf8), response)
    }
}
```

An actor rather than a class with a lock, because `send` is `async` and the requests it
remembers are read from a test that is somewhere else. `await transport.requests` is then how
a test asserts what was sent.

Every write mints a voter first, so the first step in a script is nearly always the identity:

```swift
let identity = """
{"data":{"voter_id":"anon_1","kind":"anonymous","anon_token":"tok_1",
"display_name":"BraveOtter_1","banned":false,"voted_feature_ids":[]},"meta":null,"error":null}
"""

let vote = """
{"data":{"feature_id":7,"has_voted":true,"vote_count":4,"score":4},"meta":null,"error":null}
"""

let transport = StubTransport([(201, identity), (200, vote)])
```

Throwing a `URLError` is how a test goes offline. Answering an error envelope with the status
to match is how it exercises a refusal:

```swift
let refused = """
{"data":null,"meta":null,"error":{"code":"not_allowed","message":"this column does not accept votes","field":null}}
"""
```

Every response envelope carries all three of `data`, `meta` and `error`, and a stub should
too. The package decodes one shape.

## Testing your own screen

The façade holds one client, and it is replaced by calling `start` again, so a test that
drives your own view can point the whole package at a stub:

```swift
VoteFirst.start(project: "demo-product", key: "vf_pk_test",
                host: URL(string: "https://example.invalid")!)
```

That still uses the real transport. For a screen test with no network at all, hold your own
client and pass it into your own view model rather than reaching for the façade. A view model
that takes a `VoteFirstClient` is testable; one that reaches for `VoteFirst.client` is not.

## Running against a local stack

The package's own live checks point at `http://localhost:18080` and the `demo-product`
project.

```swift
VoteFirst.start(project: "demo-product", key: "vf_pk_...",
                host: URL(string: "http://localhost:18080")!)
```

A local board answers exactly as the hosted one does, including the budgets, the moderation
queue and the 409s. It is the right place to try anything that writes.

Point a test at your production board only for reads. A test that votes leaves votes.

## The sample app

`Examples/VoteFirstSample` is a macOS app showing every view in the package.

```
Examples/VoteFirstSample/run.sh
```

It reads `VOTEFIRST_HOST`, `VOTEFIRST_PROJECT` and `VOTEFIRST_KEY`, and falls back to the
local stack and `demo-product`.

Two harnesses sit beside it, and neither is worth copying into an app:

```
swift build --product Shots && .build/debug/Shots /tmp/shots
swift build --product Human && .build/debug/Human /tmp/human
```

`Shots` hosts each view in an offscreen window and writes a PNG, which is how the views get
looked at on a machine with no screen recording permission and no iOS simulator. `Human` does
the same with a person's hands: it types into the real fields, goes offline underneath a
working client, and gets killed between sending a write and clearing the queue.
`Examples/VoteFirstSample/HUMAN-TEST.md` is what that found, including what it could not
reach.

## What the package tests already cover

`swift test` runs 122 tests in about eight seconds, over the client, the models and the views.
Worth knowing what is already proven, so your own tests do not repeat it:

| Area | What is covered |
| --- | --- |
| Keys | A secret key is refused at construction, and the refusal says what to use instead |
| Routes | Every call sends the request its name says it does, in order |
| Identity | Minted once and reused, a held token is presented and renewed, SSO outranks anonymous, forget drops it |
| Votes | A conflict is settled rather than thrown, a missing feature still throws, a result folds back into a feature |
| Retries | What is retried and what is not, a short wait is slept through, a long one is handed over, cancelling surfaces as cancellation |
| Idempotency | Every attempt carries the same key, two writes do not share one |
| The queue | A write with no network is queued, replayed under its first key, survives a relaunch, and leaves the queue when it is refused |
| The wire | Every response shape decodes, timestamps are UTC, an unknown vocabulary value does not fail the decode |
| Queries | Every sort and scope reaches the wire, page size is held to what the server accepts |
| The board model | Ten taps send one vote, a refused vote puts the button back, a closed column disables its own button |
| Safety | Blocking hides every comment by that author, reporting hides one thing, both survive a relaunch |
| Themes | A host override wins, an unreadable colour does not replace a good one, a board with no theme falls back to the system |
| Privacy | The manifest declares no tracking, no required reason API, and reaches the bundle |

## Checking the documentation

```
python3 Tools/check-docs.py
```

Every Swift block on every page in this package is checked. A block quoting a declaration is
matched against the declaration in `Sources`, so a signature on a page cannot drift from the
one in the code. Every other block is compiled against the modules as they are now, for iOS
15, in Swift 5 and Swift 6, and a warning counts as a failure.

It builds what it needs into a temporary directory and takes about forty seconds. Run it
after changing anything public, the same way you would run the tests.

## The stress run

`Tests/Stress` is a separate package that points at a running stack and hammers it: many
voters at once, votes and withdrawals racing, a doubled transport, a cancelled write, the
limiter.

```
cd Tests/Stress && swift run Stress
```

It takes about two and a half minutes and it writes votes, comments and suggestions into
whatever project it is pointed at, so point it at a local stack.

`Tests/Stress/FINDINGS.md` is what it found and what was left standing on purpose. Two of
those are worth reading before you design around the API: what going one request over a
budget costs, and how a cancelled write can lock its own idempotency key for a minute.

## Before you ship

- The key in the binary starts with `vf_pk_`, and it is the right project's.
- The host is the default, not a local stack left over from a test.
- `termsURL` and `privacyURL` are set if your app is on the App Store with content other
  people wrote in it.
- App Store Connect declares User ID and Other User Content. See [Privacy](Privacy.md).
- The board has been opened once on a device in airplane mode, and a vote made there arrived
  after the network came back.
- A column closed to votes draws a disabled button rather than one that fails.
- Somebody the project has banned sees a sentence rather than a form.
