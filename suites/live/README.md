# Live suite (against Ventrata's sandbox)

The contract scenarios that make sense against a real supplier, run by `agent/live.sh` with the sandbox key (never by the agent, never on a
pull request; in CI only on `main` and by hand, in the environment `octo-sandbox`). Every booking carries a reseller reference starting
`oc-live-`; `agent/live.sh` cancels any that is still held or confirmed at the end, even after a failure. The files follow stages OC2
to OC4 (`products`, `availability`, `bookings`) on one sandbox product the suite relies on, the Osaka walking tour. The sandbox refuses
an empty `Octo-Capabilities` header, so the suite sets `Octo.Supplier.Capabilities` to `octo/pricing`.
