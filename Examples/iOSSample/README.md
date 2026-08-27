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

## Pointing it somewhere

The three constants at the top of `Sources/App.swift` point at a stack running on this Mac.
For your own board, replace the key with yours and delete the `host` argument.

`Info.plist` carries an App Transport Security exception for `localhost` and nothing else,
because a local stack is plain http. It is here and never in the package: an exception is the
host app's decision, and a package that shipped one would make it for everybody.

## On a phone rather than a simulator

`localhost` is the phone, not your Mac, so a device build has to point somewhere it can
reach. Use your hosted board, or your Mac's address on the network with an exception to
match. [DEVICE-TEST.md](DEVICE-TEST.md) is the fifteen minute walk through.

## iOS 15

The project is built for iOS 15.0, which is the package's floor, so anything newer than the
floor fails here rather than in somebody's app. That is why the board sits in a
`NavigationView` and not a `NavigationStack`.
