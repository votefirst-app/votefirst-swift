# Setup

Installing the package, the key it needs, and everything `start` does.

- [Install](#install)
- [The three products](#the-three-products)
- [The key](#the-key)
- [Starting](#starting)
- [Naming the project as well](#naming-the-project-as-well)
- [Another host](#another-host)
- [When the key is wrong](#when-the-key-is-wrong)
- [What happens on the first screen](#what-happens-on-the-first-screen)
- [Holding the client yourself](#holding-the-client-yourself)
- [Concurrency](#concurrency)

## Install

In Xcode: File → Add Package Dependencies, paste the repository URL, and add the `VoteFirst`
library to your app target.

In a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/votefirst-app/votefirst-swift", from: "0.3.0")
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "VoteFirst", package: "votefirst-swift")
    ])
]
```

While the view API settles, `.upToNextMinor(from: "0.3.0")` is the safer requirement. The
package is 0.x, so a minor bump can change the views.

| | |
| --- | --- |
| Platforms | iOS 15, macOS 12, and later |
| Swift tools | 5.9 |
| Language modes | Swift 5 and Swift 6, both under strict concurrency |
| Dependencies | None |

## The three products

| Product | What it holds | When to use it |
| --- | --- | --- |
| `VoteFirst` | Re-exports both of the others | An app. One import, everything available |
| `VoteFirstKit` | The client, the models, the queue | No SwiftUI. A server side Swift app, a command line tool, a Linux build |
| `VoteFirstUI` | The screens and the `VoteFirst` façade | Depends on the kit already, so there is rarely a reason to name it directly |

```swift
import VoteFirst
```

One import brings `VoteFirst`, `VoteFirstClient`, `Feature`, `Board`, `FeatureQuery` and the
rest of the types with it, because the umbrella re-exports both targets.

## The key

Your project's embed key. It starts with `vf_pk_`, and it is in your VoteFirst dashboard
under Share.

**It is public on purpose.** It goes in your binary the way it goes in a web page. It opens
exactly what your public board already shows to anyone with a browser: reading the board,
reading features, comments and releases, and taking part as one voter. It cannot read
another project, cannot see a private project, and cannot reach anything in your dashboard.

**Your secret API key is a different thing.** The keys under API keys in the same dashboard
page open the whole of API v2, including exporting voters and deleting the project. One of
those in a shipped binary is a compromise, and every copy of your app hands it out. The
package refuses to build a client with one rather than warning about it in documentation:

```swift
VoteFirst.start("sk_live_...")   // no client, and an assertion in debug
```

**Rotating it breaks the apps carrying it.** Rotate in the dashboard and every request from
every copy of your app with the old key answers `invalid_key`. A web page is redeployed in a
minute. A shipped app waits for review and then for people to update, so treat rotation as a
release, not a setting.

**The origin allowlist does not apply to you.** The Allowed origins box beside the key is a
browser control. An app sends no `Origin` header, so nothing in that list can refuse it.
Restricting origins for your website does not lock out your app.

## Starting

Once, before any view appears.

```swift
@main
struct MyApp: App {
    init() { VoteFirst.start("vf_pk_...") }

    var body: some Scene { WindowGroup { RootView() } }
}
```

In UIKit, `application(_:didFinishLaunchingWithOptions:)` is the same moment.

`start` is cheap and makes no request. It builds the client, clears anything held from a
previous key, and returns. The first request happens when a view appears or when you make a
call.

It is `@MainActor`, like the rest of the façade. Calling it from a background task is a
compile error rather than a race.

Calling it twice is allowed and replaces the client, which is what a test does between cases.
Anything a previous key cached is dropped with it. What is on disk for that project stays,
so a device that was voter `anon_4a1c...` before is that voter again when the same key comes
back.

## Naming the project as well

```swift
VoteFirst.start(project: "your-project-slug", key: "vf_pk_...")
```

Same thing, with the slug already known. Every route except one hangs off the project's slug,
and the key form has to ask `GET /api/v3/board` for it before the first of them. Naming the
slug saves that one request per launch. The key alone is the simpler thing to paste, and it
is what the dashboard hands you, so it is the form the documentation leads with.

One more difference, and it only matters if you switch between the two forms. What this
device stores is filed under the project slug when you supply one, and under a digest of the
key when you do not. Switching form therefore looks like a different device: a new anonymous
voter, and an empty offline queue. Pick one and stay on it.

## Another host

```swift
VoteFirst.start("vf_pk_...", host: URL(string: "http://localhost:18080")!)
```

The default is `https://app.votefirst.app`. The host parameter is there for a local stack, a
staging deployment, or a self hosted one. It is not a place to put a path: the package
appends `api/v3/...` to whatever you give it.

## When the key is wrong

Nothing throws at `start`, because a screen showing what is wrong is more use than a crash on
launch.

```swift
if let problem = VoteFirst.setupError {
    print(problem.errorDescription ?? "")   // "That is a secret API key. Use the project's embed key, which starts with vf_pk_."
}
```

- `VoteFirst.client` is nil.
- `VoteFirst.setupError` holds the reason.
- Any built in view draws a notice with that reason on it instead of a board.
- Any call throws it.
- Debug builds trip an assertion, so this does not get past the first run.

A key with the right shape but no board behind it cannot be caught here, because that is not
knowable without asking. It surfaces on the first request as `invalid_key`. See
[Errors](Errors.md).

## What happens on the first screen

A built in screen, appearing for the first time, makes these requests in this order:

1. `GET /api/v3/board`, only when the key named no project, to learn the slug.
2. `GET /api/v3/projects/{slug}` for the board document: columns, tags, theme, what is
   allowed.
3. `POST /api/v3/projects/{slug}/identity` to mint or renew this device's voter.
4. `GET /api/v3/projects/{slug}/features` for the first page.

The board document is held for the life of the process and shared by every screen, so a
second tab costs one features call rather than four requests.

The identity call is what gives the screen a vote button in the right state before anybody
presses anything. It counts against the smallest budget your project has, 300 new voters a
minute with a burst of 30, and a burst is only spent when the voter is new. See
[Budgets](Reliability.md#budgets).

If you never show a built in screen, nothing is minted until your first write or your first
`me()`.

## Holding the client yourself

The façade holds one client and one board. An app that needs two boards, or one that has no
SwiftUI in it at all, can build its own.

```swift
let client = try VoteFirstClient(key: "vf_pk_...")
let board = try await client.board()
let page = try await client.features(FeatureQuery(sort: .top))
```

```swift
public init(key: String,
            host: URL = VoteFirstClient.defaultHost,
            transport: Transport = URLSessionTransport(),
            tokenStore: TokenStore = defaultTokenStore()) throws

public init(project: String,
            key: String,
            host: URL = VoteFirstClient.defaultHost,
            transport: Transport = URLSessionTransport(),
            tokenStore: TokenStore = defaultTokenStore()) throws
```

Both throw `VoteFirstError.secretCredentialRefused` for a key without the `vf_pk_` prefix.
That is the only reason either one throws.

`transport` and `tokenStore` are the two seams. A test passes a transport that answers from
an array and a token store that lives in memory, and the whole client runs with no network
and no keychain. See [Testing](Testing.md).

Two clients over two different projects keep separate voters, separate queues and separate
stored files, because everything on disk is filed under the project. Two clients over the
same project share what is on disk, which is what makes a second client in a test see the
first one's queued writes.

The client's method names differ from the façade's in three places, because the façade reads
like the route table and the client reads like a client:

| Façade | Client |
| --- | --- |
| `VoteFirst.suggest(_:details:)` | `client.suggest(heading:description:)` |
| `VoteFirst.comment(_:featureID:replyingTo:)` | `client.comment(featureID:content:parentID:)` |
| `VoteFirst.like(commentID:)` | `client.likeComment(id:)` |
| `VoteFirst.delete(commentID:)` | `client.deleteComment(id:)` |
| `VoteFirst.me()` | `client.ensureIdentity()` |
| `VoteFirst.waiting` | `client.pendingWrites()` |
| `VoteFirst.send()` | `client.flushOutbox()` |

Everything else is spelled the same on both.

## Concurrency

The package compiles clean in both language modes with strict concurrency on, and the shape
that makes that true is worth knowing.

`VoteFirstClient` is an `actor`. Its state is the anonymous token, the resolved slug and the
cached identity, all of which are touched from every screen at once, and an actor is the
cheapest way to make that correct. Every method on it is `async` for that reason and not
because it always makes a request.

`VoteFirst`, the façade, is `@MainActor`. It is where a SwiftUI view calls from, and the
board model it drives publishes to views, so the main actor is where it belongs. Its calls
are `async` and can be awaited from a `Task` in a view.

Every model is `Sendable`, so a `Feature` can cross actors without a warning.

```swift
Task { @MainActor in
    let page = try await VoteFirst.features()
    self.features = page.items
}
```

Cancelling the task cancels the request under it. A cancelled call throws `CancellationError`
rather than a `VoteFirstError`, so a view that disappears mid load does not draw an error
about it.
