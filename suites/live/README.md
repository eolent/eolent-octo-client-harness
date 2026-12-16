# Live suite (against Ventrata's sandbox)

The contract scenarios that make sense against a real supplier, run by `agent/live.sh` with the sandbox key (never by the agent, never on a
pull request; in CI only on `main` and by hand, in the environment `octo-sandbox`). Every booking carries a reseller reference starting
`oc-live-` and is cancelled by `zz-cleanup.hurl`, which runs last even after a failure. The files come with stages OC2 to OC4.
