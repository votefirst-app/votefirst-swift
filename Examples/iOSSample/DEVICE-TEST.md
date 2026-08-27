# Fifteen minutes on a real iPhone

A simulator runs the same code on the same SDK, but it shares the Mac's network, its keychain
behaves differently and it never runs out of battery or signal. This is the list for the
device itself.

## Before you start

You need an Apple ID signed in to Xcode. Settings, Accounts, the plus button. A free account
is enough: it signs builds that run for seven days, which is longer than this takes.

`localhost` on a phone means the phone. Point `host` in `Sources/App.swift` at your hosted
board and delete nothing else, or at your Mac's address on the network with a matching
exception added to `Info.plist`.

Then pick your phone in the destination menu and press Run. The first build asks to trust the
developer on the phone: Settings, General, VPN & Device Management.

## The walk

1. **It opens.** The board fills the screen, the rows carry titles, votes and comment counts.
   Nothing is a spinner for more than a moment.
2. **The filter works.** Tap through the stages along the top. The list changes and the count
   with it.
3. **A vote sticks.** Tap the arrow on a row. It fills in and the number goes up. Force quit,
   open again: still filled in.
4. **A feature opens.** Tap a row. The description, the comments, the reply box.
5. **A comment sends.** Write one, send it, and see it appear in the thread.
6. **A suggestion sends.** The plus button. A heading with nothing in the description leaves
   Send off, which is the server's rule enforced before the round trip.
7. **A message shows.** Anything live in the dashboard is a banner at the top. Change it in
   the dashboard, background the app, come back: it changes. Switch it off: it goes.
8. **A message goes away.** Tap the cross. It does not come back on the next open, and it does
   not come back on a second device signed in as the same person.
9. **Offline.** Airplane mode, then vote and write a suggestion. You are told in a sentence and
   your words are kept. Turn the radio back on: both go out without you asking.
10. **Dark.** Control Centre, dark mode. Everything is readable and the colours still come from
    your board.
11. **Large text.** Settings, Accessibility, Display & Text Size, Larger Text, all the way up.
    Nothing clips and nothing runs off the side. This is the one macOS could never check.
12. **Rotate.** Landscape and back. Nothing overlaps the notch or the home indicator.

## What to write down

Anything that surprised you, with the step number. A screenshot is worth more than a
sentence. If nothing surprised you, that is the result and it is worth writing down too.
