# What the stress run found

Run against the local stack on 2026-08-19. The things it caught that were fixed are in the
commits; these are the ones left standing, either because they are server behaviour the
client cannot change or because the right answer is to know about them rather than to work
around them.

## Going one request over a budget costs the whole project a minute

The embed budgets are per project per minute: 3000 reads, 600 writes, 300 identity mints.
What the numbers do not say is the shape. Each is a token bucket with a burst — 300 reads,
60 writes, 30 mints — refilling at the per-minute rate, and **exceeding it does not merely
refuse that one request: it blocks that budget for that project for a full sixty seconds.**

Two consequences an SDK has to live with.

An app that mints a voter on launch is fine, but thirty-one people opening it in the same
second is not: the thirty-first is refused and the next minute of launches with it. The
first draft of this run asked for forty voters at once and got thirty, which is how the
burst was measured.

A burst of writes has the same shape at sixty. The run's first draft fired forty votes and
forty withdrawals back to back and lost eighteen of the withdrawals.

The client answers this as well as a client can: a refusal carries `Retry-After`, it is
treated as retryable, and a wait of a couple of seconds is slept through rather than shown.
A sixty second wait is handed to the caller, because a minute of silence is a hang rather
than a spinner.

## A cancelled write can lock its own idempotency key for a minute

The server claims an idempotency key before running the handler, and records the response
after. If the client's connection goes away in between, the write still happens but its
response is never recorded, so the claim sits at "still being processed" until the claim
timeout of one minute. Every replay of that key in that window is answered 409.

This was found by a transport that sent each request twice and cancelled the loser. The
write landed, and the caller was told it had failed. Nothing in the shipped client cancels a
write in flight, and the run's doubling transport now lets both copies finish, which is what
a flaky connection actually does.

Worth a small server side follow up: completing the claim from the handler's own result
rather than from what reached the client would close it.

## `key_wrong_project` cannot be reached with an embed key

An embed key is resolved together with the slug it arrives on, so a key belonging to another
project is simply not a key for this one and the answer is `invalid_key`. The
`key_wrong_project` code belongs to the secret key path, which this client refuses to carry.
The enum keeps the case because the server can still return it on another credential.

## Reading back your own suggestion

Confirmed again here rather than taken from the plan: `POST /features` answers `201` with
`is_approved: false`, and an immediate `GET` of that id by the same voter answers
`not_found`. The submission view ends in a confirmation for this reason.

## What the run costs

About two and a half minutes, most of it two deliberate waits: five seconds between the vote
and withdrawal waves, and the minute the last scenario spends proving the limiter lets go
again. It writes votes, comments and suggestions into whatever project it is pointed at, so
point it at a local stack.

## The project the run is pointed at decides whether suggestions work at all

Found on 2026-08-21, re-running this against the local stack after Phase 39.

`public_roadmap_settings` has two shapes in the seeded database. A project whose
owner has saved its public settings since `VotableColumns` existed carries the
current keys. One that has not carries whatever the shape was when it was
written, and for the seeded `demo-product` that is a set of `AllowPublic*` keys
no Go field reads at all.

For that older shape both the roadmap page and API v3 take the suggestion flag
from `VBAllowSuggestions`, which the row does not carry, so it comes out false:
the roadmap hides the form and `POST /features` answers `403 not_allowed`. The
standalone suggestion page is the odd one out, because it defaults that flag to
true and accepts. Three surfaces, two answers, and it is settings shape rather
than a client or a server fault.

The run against `demo-product` therefore ends 40 of 42 with two suggestion checks
red. Against `votefirst`, whose settings are in the current shape, it is 43 of 43
clean. `run.sh` now looks at the shape first and says which project to use, so the
403 is not read as the client being broken.
