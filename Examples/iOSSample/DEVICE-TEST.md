# Fifteen minutes on a real iPhone

A simulator runs the same code on the same SDK, but it shares the Mac's network, its keychain
behaves differently and it never runs out of battery or signal. This is the list for the
device itself.

## Before you start

You need an Apple ID signed in to Xcode. Settings, Accounts, the plus button. A free account
is enough: it signs builds that run for seven days, which is longer than this takes.

Then open the project, select the iOSSample target, Signing & Capabilities, and pick your name
under Team. Nothing on this machine knows your team until you choose it once, and without it
every device build stops at "Signing for iOSSample requires a development team". The
certificate itself is made for you at that moment, on the first build with a phone attached.

`host` in `Sources/App.swift` is already the Mac's own name on the network, so the phone only
has to be on the same wifi. If it cannot be, point `host` at your hosted board instead.

Then pick your phone in the destination menu and press Run. The first build asks to trust the
developer on the phone: Settings, General, VPN & Device Management.

## The walk

1. **It opens.** The board fills the screen, the rows carry titles, votes and comment counts.
   Nothing is a spinner for more than a moment.
2. **The filter works.** Tap through the pills along the top. The list changes with them.
3. **The menu works.** The button beside the plus holds the order, your boards, your tags and
   your stages. Change the order and the list reorders. Turn a stage off and its pill goes.
4. **Search works.** Pull the list down to reach the search field, type three letters, and the
   list narrows. Clear it and the whole board comes back.
5. **A vote sticks.** Tap the arrow on a row. It fills in and the number goes up. Force quit,
   open again: still filled in.
6. **A feature opens.** Tap a row. The description, the Details section, the comments.
7. **A comment sends.** Write one, send it with the arrow, and see it appear in the thread. A
   comment from your own team is badged Team, and your own is badged You.
8. **A suggestion sends.** The plus in the bar. A heading with nothing in the description
   leaves Send off, which is the server's rule enforced before the round trip.
9. **A message shows.** Anything live in the dashboard is a banner at the top. Change it in
   the dashboard, background the app, come back: it changes. Switch it off: it goes.
10. **A message goes away.** Tap the cross. It does not come back on the next open, and it does
    not come back on a second device signed in as the same person.
11. **Offline.** Airplane mode, then vote and write a suggestion. You are told in a sentence and
    your words are kept. Turn the radio back on: both go out without you asking.
12. **Dark.** Control Centre, dark mode. Everything is readable, and the screens follow the
    phone rather than the board, which is what `Theme.appearance` starting at `.system` means.
13. **Large text.** Settings, Accessibility, Display & Text Size, Larger Text, all the way up.
    Nothing clips and nothing runs off the side. This is the one macOS could never check.
14. **Rotate.** Landscape and back. Nothing overlaps the notch or the home indicator.

## What to write down

Anything that surprised you, with the step number. A screenshot is worth more than a
sentence. If nothing surprised you, that is the result and it is worth writing down too.
