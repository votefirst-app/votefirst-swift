# VoteFirst Sample

A macOS app that shows every view in the package against a local VoteFirst stack.

```
./run.sh
```

It points at `http://localhost:18080` and the `demo-product` project by default. Override with
`VOTEFIRST_HOST`, `VOTEFIRST_PROJECT` and `VOTEFIRST_KEY`.

`Sources/VoteFirstSample` is the part worth copying: one `start` in the app's `init`, one line
to show a board, and the sidebar exercises the theme, the diagnostics and forgetting a voter.
It names the project as well as the key because it points at a local stack; an app against the
hosted board needs only the key. See [Setup](../../Docs/Setup.md).

`Sources/Shots` is not worth copying. It hosts each view in an offscreen window and writes a
PNG, which is how the views get looked at on a machine that has no screen recording permission
and no iOS simulator.

```
swift build --product Shots && .build/debug/Shots /tmp/shots
```

`Sources/Human` is the same idea with a person's hands: it types into the real fields, goes
offline underneath a working client, gets killed between sending a write and clearing the
queue, and writes out a picture of each. What it found is in HUMAN-TEST.md, along with what it
could not reach.

```
swift build --product Human && .build/debug/Human /tmp/human
```
