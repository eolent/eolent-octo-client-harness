Stage OC5 is finished: the suites pass and the constraints hold.

**Oracle result:** all 5 contract files pass (102 requests). The `web` check passes too: `npm ci`, typecheck, tests and build. Format, build (no warnings), the architecture tests, the module's 203 tests, 11 new login tests and `--manifests=check` are all green.

**What was added**
- **Web project** from `add_web_project`, with a password sign-in. Its dev server now sends `/api` to the dev host on port 8000.
- **Login** in the host at `POST /api/v1/login` (`src/OctoClient.Host/OwnLogin.cs`). Accounts and their password hashes come from configuration, so no new package was needed. I also added `GET /api/v1/me/access`, which the web app calls after sign-in to learn what the person may do.
- **Development password:** `dev/up.sh` makes a random password once, keeps it in `dev/.run/admin-password` (not committed) and gives the host only its hash. The last line of `dev/up.sh`'s output says where to sign in: `admin@octoclient.test` and the password. This is also in `NOTES.md`.
- **The three pages:**
  - **Products:** a read-only list with *Sync now*; a product's page shows its options and each option's units.
  - **Availability:** on an option's page, its slots from today on, *Refresh availability*, and *Book* on each slot with room. *Book* creates a draft with one unit item per person.
  - **Bookings:** the list and a draft-only create form. A booking's page shows only the actions its state allows; confirm is a small name-and-e-mail form shown while the booking is on hold. When the supplier refuses (409), its error code is shown and the booking is reloaded so `lastError` appears.
- **Tests:** 71 web tests, including a table of the actions offered in each of the seven states, and a new `tests/OctoClient.Host.Tests` project for the login.

I also smoke-tested in the terminal against the fake supplier, through the Vite dev server: sign-in, sync, refresh, a draft with unit items, reserve, confirm and cancel all worked. I did not open the pages in a browser.

**What is left** (also in `NOTES.md`)
- The login has no lockout or rate limit, and accounts live in configuration, with no account table and no password change.
- The availability section loads all of an option's slots (at most 2,000) and sorts them in the browser, because the list can only sort by creation date. "Today" is the reader's date, not the product's time zone.
- The Czech labels for entity and field names are still in English.

**The three most expensive findings** (all in `FINDINGS.md`)
1. **#27, ~20 min:** with `--auth own`, the login is left entirely to the application. There is no example, no password hasher and no development account, so I wrote the login, a `--hash-password` host command and the `dev/up.sh` wiring.
2. **#29, ~15 min:** the generated screens offer none of the backend's actions. The kit's record actions are buttons that can't ask for input (so confirm needed its own form), and they don't reload the record after a failure (so `lastError` needed a workaround).
3. **#28, ~10 min:** the generated forms treat every field as editable, so the booking and unit-item create forms and their tests had to be narrowed by hand. Close behind at ~8 min (#26): no MCP tool or `eolent` command generates screens for entities that already exist. I found `eolent-web screens --definition` by running the npm package's help.
