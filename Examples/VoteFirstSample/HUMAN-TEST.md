# Driving it by hand

Run with `swift build --product Human && .build/debug/Human <somewhere for the pictures>`,
against a local stack. It puts the real views in a real window, types into them, and writes a
picture of each one out so there is something to look at rather than something to take on
trust.

## What was really driven, and what was not

Really driven: the views themselves, laid out and loaded in a live window; the text, typed
into the AppKit fields SwiftUI puts underneath its own, so the bindings and the character
counters ran exactly as they would under a finger; the server, which was the local stack
throughout; the network, switched off underneath a working client rather than mocked out.

Not driven: a mouse. Synthetic mouse events posted to a hosted SwiftUI view do not reach its
gesture recognisers on this machine, so the button presses were made by calling what the
buttons call. That layer is under test on its own, in `BoardModelTests` and `SafetyTests`,
which is where blocking, reporting and hammering a vote button ended up.

Not driven here: **iOS**. That has since changed. A simulator was installed on 2026-08-27 and
`Examples/iOSSample` runs the board on it, which is how the messages banner was found drawing
itself over the navigation title. What that run still does not cover is a real device and
**Dynamic Type**: macOS has no such setting and SwiftUI there ignores `dynamicTypeSize`, so
the shot named for it proves nothing and the largest text a person can ask for is untested.
The views use semantic fonts throughout and set no fixed heights on text, which is a reason
to expect it to hold, not evidence that it does. `Examples/iOSSample/DEVICE-TEST.md` is the
list for the phone.

## What broke

**The form let you send a suggestion with nothing in the description.** The server requires
one and answers `validation_failed` on `description`. So a person typed a heading, pressed
Send, waited for a round trip and was told off for something the form already knew. The Send
button now waits for both, the way the server does.

**What a person read when the network was gone was `NSURLErrorDomain error -1009`.** A
`URLError` describes itself for a developer, and one raised in code carries nothing but its
domain and number. Ordinary connection failures are turned into sentences now: "There is no
connection right now.", "The server took too long to answer.", "Could not reach the server."

## What did not break

Pasting 2000 characters into a 254 character field: both counters turn red, Send stays off,
and nothing is sent. The description box grows with what is in it rather than clipping it.

Writing a suggestion with no network: the person is told in a sentence, their words are kept,
and they go out when the network comes back.

Being killed between sending a write and clearing the queue: the queue entry is replayed on
the next launch under the key it was first sent with, and the database ends up with one copy
of the suggestion, not two.

A board with no server behind it: "You are offline", the reason underneath, and a Try again.

Light and dark: both read, both take their colours from the board rather than from us.

## The pictures

- `h1-too-long` — 2000 characters in the heading and 2400 in the description
- `h2a-no-description` — a heading with nothing said about it, Send off
- `h2b-ready-to-send` — both filled in, Send on
- `h3-dark`, `h4-light` — the same board either way round
- `h5-largest-text`, `h6-detail-largest-text` — see the note above; these show nothing
- `h7-board` — a narrow board
- `h8-no-server` — nothing listening on the other end

One thing the pictures show that is not a defect: a prominent button drawn in a window that
is not the key window comes out grey rather than tinted. That is how macOS draws an inactive
window, and the window here is deliberately off to one side.
