# Accepted runs

The runs whose output is in eolent-dotnet-octo-client, with the Eolent they were built on and how they were checked. Each run's record
is in `agent/runs/<run>/`.

| Run | Stage | Time | Turns | Cost | Eolent (eolent-dotnet) | Checked |
|---|---|---|---|---|---|---|
| `oc2-20261216T105415Z` | OC2 products | 14 min | 113 | $6.14 | from source | contract suite |
| `oc3-20261216T111347Z` | OC3 availability | 12 min | 63 | $3.06 | from source | contract suite |
| `oc4-20261216T112602Z` | OC4 bookings | 14 min | 88 | $5.72 | from source | contract suite |
| `oc5-20261216T114936Z` | OC5 screens | 18 min | 103 | $5.26 | from source | contract suite, web |
| `oc6-20261216T194344Z` | OC6 the whole client from an empty folder | 43 min | 168 | $13.20 | `247b289` from source | contract suite (5 files, 102 requests), web, live suite |

OC6 replaced the OC2 to OC5 code in the application repository (its pull request #1, with two review fixes in the host on top of the
run's output). No run had a human intervention.

## Live suite

`agent/live.sh` against Ventrata's sandbox (`suites/live`), on the application's main after OC6 (`3974310`), Eolent `247b289` from
source, on 2026-12-17: products, availability and bookings passed (3 files, 28 requests); every booking it made was cancelled.

What the live run showed that the fake supplier did not: the sandbox refuses a request with an empty `Octo-Capabilities` header, which
is the application's default (`Octo.Supplier.Capabilities` empty). The live suite sets `octo/pricing`; the default is a finding for
the next plan.
