# VoteFirst for Swift

A roadmap, a feedback board and a changelog inside your iOS or macOS app. One key to set up,
one line to show.

```swift
import VoteFirst

VoteFirst.start("vf_pk_...")
```

```swift
VoteFirst.FeedbackView()
```

That is the whole of it. The board brings its own navigation, so it works on a tab, in a
sheet or on its own, with nothing to wrap it in.

The board and the changelog this package draws are the same ones your customers already use
on the web, and [what VoteFirst connects to, including this package and the REST API behind
it, is written out at votefirst.app/en/integrations](https://votefirst.app/en/integrations).

## What you get

Two things, and you can take either one or both.

**The screens.** Everything people asked for, ranked, with an upvote button and a comment
count on every row, a filter across the stages your board uses, a suggestion form behind the
plus, and threaded comments with likes and replies once a feature is opened. Colours come
from your board, so it matches what your customers already see on the web.

**A message from you.** Write something in the dashboard and your shipped app shows it: a
service outage, a known bug, a fix that is in review, a launch. Change it, retarget it or
switch it off without another release. One line puts it on a screen you already have.

```swift
Home()
    .voteFirstMessages()
```

**The calls.** One call for every route the API has, for an app that would rather draw its
own board. Same key, same voter, same offline queue, and a vote made through a call of your
own shows up on a built in screen that is already on a tab.

```swift
let vote = try await VoteFirst.upvote(featureID: 21519)
```

## Install

Swift Package Manager. In Xcode, File → Add Package Dependencies, and paste the repository
URL. Or in a `Package.swift`:

```swift
.package(url: "https://github.com/votefirst-app/votefirst-swift", from: "0.3.0")
```

While the view API settles, depend on it up to the next minor version:

```swift
.package(url: "https://github.com/votefirst-app/votefirst-swift", .upToNextMinor(from: "0.3.0"))
```

iOS 15 and macOS 12 or later. No dependencies.

There are three products. `VoteFirst` is the one to depend on: it re-exports the other two,
so one import gets you everything. `VoteFirstKit` on its own is the client with no SwiftUI in
it, which is what a server side Swift app or a command line tool wants. `VoteFirstUI` is the
screens.

## The key

Use your project's **embed key**. It starts with `vf_pk_` and you find it in your VoteFirst
dashboard under Share.

It is safe to ship inside an app. It opens exactly the routes a visitor with a browser can
already reach on your public board, and nothing else. It names its own board, which is why it
is the only value you need.

Your secret API key is not safe to ship, so `start` refuses it. A key with any other prefix
leaves the views showing a setup error instead of a board, and trips an assertion in debug
builds.

Rotating the key in the dashboard stops every copy of your app that carries the old one.
A web page can be redeployed in a minute; a shipped app cannot, so rotate only when you have
to, and expect to ship an update behind it.

[Setup](Docs/Setup.md) has the rest: where to call `start`, pointing at another host, and
what happens when the key is wrong.

## Show a board

```swift
import SwiftUI
import VoteFirst

@main
struct MyApp: App {
    init() { VoteFirst.start("vf_pk_...") }

    var body: some Scene {
        WindowGroup {
            TabView {
                Home()
                VoteFirst.FeedbackView()
                    .tabItem { Label("Feedback", systemImage: "lightbulb") }
            }
        }
    }
}
```

Inside navigation of your own, use the link, which pushes the board onto your stack and keeps
your back button:

```swift
List {
    VoteFirst.FeedbackLink()
}
```

UIKit gets a view controller:

```swift
present(VoteFirst.viewController(), animated: true)
```

Every screen, every way to place one, and how to change how they look is in
[The screens](Docs/Views.md).

## Draw your own

Every call the built in screens make is one you can make. There is one call per route and
nothing else.

| Call | Request, under `/api/v3/projects/{project}` |
| --- | --- |
| `me()` | `POST /identity` |
| `board(refresh:)` | `GET /` |
| `features(_:)` | `GET /features` |
| `feature(id:)` | `GET /features/{id}` |
| `comments(featureID:page:perPage:)` | `GET /features/{id}/comments` |
| `changelog(page:perPage:)` | `GET /changelog` |
| `release(id:)` | `GET /changelog/{id}` |
| `messages(page:perPage:)` | `GET /messages` |
| `dismiss(messageID:)` | `POST /messages/{id}/dismiss` |
| `upvote(featureID:)` | `POST /features/{id}/vote` |
| `unvote(featureID:)` | `DELETE /features/{id}/vote` |
| `suggest(_:details:)` | `POST /features` |
| `comment(_:featureID:replyingTo:)` | `POST /features/{id}/comments` |
| `like(commentID:)` | `POST /comments/{id}/like` |
| `delete(commentID:)` | `DELETE /comments/{id}` |

The project is never an argument, because the key names it. The voter is never an argument
either, and cannot be: an argument naming the voter would let anyone vote as anyone. One is
minted on first use, kept on the device, and sent in a header on every request after it.

A whole board, drawn with your own views:

```swift
struct MyBoard: View {
    @State private var features: [Feature] = []

    var body: some View {
        List($features) { $feature in
            HStack {
                Text(feature.heading)
                Spacer()
                Button {
                    Task {
                        let vote = feature.hasVoted
                            ? try await VoteFirst.unvote(featureID: feature.id)
                            : try await VoteFirst.upvote(featureID: feature.id)
                        feature = feature.applying(vote)
                    }
                } label: {
                    Label("\(feature.voteCount ?? 0)",
                          systemImage: feature.hasVoted ? "heart.fill" : "heart")
                }
            }
        }
        .task { features = (try? await VoteFirst.features().items) ?? [] }
    }
}
```

Every call in full, with what it sends and what comes back, is in
[The calls](Docs/Actions.md).

## Documentation

| Page | What is in it |
| --- | --- |
| [Setup](Docs/Setup.md) | Installing, the key, starting, hosts, and holding the client yourself |
| [The screens](Docs/Views.md) | Every built in view, where to put it, what it draws, and how to theme it |
| [The calls](Docs/Actions.md) | One call per route, in full, for an app drawing its own interface |
| [Who is voting](Docs/Identity.md) | Anonymous voters, signing your own users in, bans, and forgetting a device |
| [When things go wrong](Docs/Reliability.md) | Retries, the offline queue, idempotency, caching and your project's budgets |
| [Errors](Docs/Errors.md) | Every error this package can throw, what causes it, and what to do about it |
| [Reference](Docs/Reference.md) | Every public type and every field, with the JSON each one came from |
| [Privacy](Docs/Privacy.md) | The privacy manifest, what App Store Connect wants, and what is stored where |
| [Testing](Docs/Testing.md) | Stubbing the network, running against a local stack, and the sample app |

## Requirements

| | |
| --- | --- |
| Platforms | iOS 15, macOS 12, and later |
| Swift tools | 5.9 |
| Language modes | Swift 5 and Swift 6, both under strict concurrency |
| Dependencies | None |
| Xcode | 15 or later |

`VoteFirstKit` is Foundation only and builds on Linux, so the same client works in a server
side Swift app. `VoteFirstUI` needs SwiftUI, and the UIKit view controller needs UIKit.

## Size

Measured on macOS arm64, release, stripped, against the same app without the package:

| | added to the binary |
|---|---|
| `VoteFirstKit` alone | 451 KB |
| `VoteFirstKit` and `VoteFirstUI` | 1078 KB |

## What this collects

The package ships a privacy manifest declaring the anonymous voter identifier and the
suggestions and comments people write. Tracking is false, there are no tracking domains, and
no required reason API is used. [Privacy](Docs/Privacy.md) has what to tick in App Store
Connect.

## The sample

`Examples/VoteFirstSample` is a macOS app that shows every view in the package against a
local VoteFirst stack on `http://localhost:18080` with the `demo-product` project.

`Examples/iOSSample` is the iPhone equivalent, and it resolves this package by URL the way
anybody else installs it. If you would rather see the board before you build anything,
[the live demo board is open with no account at demo.votefirst.app](https://demo.votefirst.app).

```
Examples/VoteFirstSample/run.sh
```

## Publishing this directory

Swift Package Manager only resolves a package at the root of its own git repository, so this
directory has to be pushed to one of its own before anyone can depend on it.

```bash
swift/Tools/publish.sh 0.2.0
```

It copies the tracked contents of this directory into a clone of the package repository and
commits them there, rather than splitting this repository's history. A subtree split keeps the
full monorepo tree on every commit that did not touch `swift/`, which would publish the whole
private source history. It refuses to run on a working tree with changes, on a version the
remote already carries, because a resolved version is cached and a published tag is never
moved, and on a file larger than 5 MB, which a source package never needs.

The package's identity comes from the repository name, not from the name in `Package.swift`.

## Versions

The view API will not be right the first time, so this stays on 0.x. One tag versions the
whole package, so a breaking change in the views forces a major bump for the client too, and
the view surface is kept deliberately thin because of it. Raising the platform floor or the
tools version is also a breaking change, because it can stop the package resolving for a host
that already depends on it.
