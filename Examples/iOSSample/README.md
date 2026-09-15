# VoteFirst iOS Sample

An iPhone app that is one screen, one `start` and one board, so there is something to run
rather than something to take on trust.

```
open iOSSample.xcodeproj
```

Pick a simulator or your own phone and press Run. It resolves the package from
`https://github.com/votefirst-app/votefirst-swift` by URL, the same way anybody else installs
it, which means this project also proves the published package works.

`Sources/App.swift` is the whole of it. One `VoteFirst.start` in the app's `init`, a board
inside your own navigation, and `.voteFirstMessages()` on the screen so anything written in
the dashboard after this build shipped appears at the top of it.

The screens this app draws are the product's own, not a mock of it. The same board runs on
the web, [the live one is open with no account at demo.votefirst.app](https://demo.votefirst.app),
and [what the package connects to is written out at
votefirst.app/en/integrations](https://votefirst.app/en/integrations).

The five screens this sample draws on a phone are photographed and written up in [a post on
mobile app feedback](https://votefirst.app/en/blog/mobile-app-feedback-examples), which is the
quickest way to see what you get before building anything.

## Pointing it somewhere

The three constants at the top of `Sources/App.swift` point at a stack running on this Mac.
For your own board, replace the key with yours and delete the `host` argument.

`host` is the Mac's own name on the network rather than `localhost`, because a phone that
asks for `localhost` asks itself. The name follows the Mac onto whatever network it joins,
which an address handed out by the router does not. Yours is whatever
`scutil --get LocalHostName` prints, with `.local` after it.

`Info.plist` allows plain http on the local network and nothing else, because a local stack
has no certificate. It is here and never in the package: an exception is the host app's
decision, and a package that shipped one would make it for everybody.

## On a phone rather than a simulator

The phone has to be on the same network as the Mac for that name to resolve. If it is not,
point `host` at your hosted board instead. [DEVICE-TEST.md](DEVICE-TEST.md) is the fifteen
minute walk through.

## iOS 15

The project is built for iOS 15.0, which is the package's floor, so anything newer than the
floor fails here rather than in somebody's app. That is why the board sits in a
`NavigationView` and not a `NavigationStack`.
