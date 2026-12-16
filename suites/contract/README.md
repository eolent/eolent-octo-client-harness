# Contract suite (against the fake supplier)

Hurl files, one per scenario group, run by `agent/oracle.sh` (the agent's `oracle` command). Each file gets the variables `host` (the application),
`fake` (the fake supplier, for its control endpoints `/__fake/reset`, `/__fake/log`, `/__fake/fail`, `/__fake/expire/{uuid}`, `/__fake/products`),
`uid` (unique per run) and the secret `token` (from the application's `dev/token.sh`). A file starts with `POST {{fake}}/__fake/reset`.

The scenarios come with the stages of the plan (strategy repository, `OCTO-CLIENT-PLAN.md`):

| Stage | Files | What they check |
| --- | --- | --- |
| OC2 | `products.hurl`, `products-sync.hurl` | the sync's counts; the mirror's fields; a second page; a renamed and a removed product; the key and `Octo-Capabilities` sent on every call (the fake's log); no native create or update of `Product` |
| OC3 | `availability.hurl` | the refresh of one option's window; `FREESALE` slots without vacancies; a supplier error keeps the last slots |
| OC4 | `bookings.hurl`, `bookings-failures.hurl` | reserve, confirm, cancel, extend; a refused action is `409` and changes nothing; a lost answer: `Unknown`, one `POST /bookings` per uuid in the log, the read-back; an expired hold |

The routes and fields the files use are the ones `agent/brief.md` fixes.
