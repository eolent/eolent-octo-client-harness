The application works, but the oracle passes only one of the two suites. I'm stopping because the remaining failure is in the `products` suite itself, not the application.

**Oracle result:** `products-failures.hurl` passes. `products.hurl` fails at line 18. With hurl 8.1.0 (the version installed), a filter like `$.items[?(@.supplierId == '…')].id` that matches exactly one item comes back as a single value rather than a list. So `nth 0` errors out ("actual: string, expected: list") even though the answer is right, and the same happens to the suite's `includes` checks and to its two checks on the fake supplier's request log. I ran a copy in /tmp with only those lines adjusted, and checked the two log assertions by hand against `/__fake/log`. All 14 requests then pass: the sync counts, options and units by filter, the add/update/remove counts and the mirror after a changed supplier list, and the refusal of native create and update. The real suite needs a different hurl version or a fix to those lines.

**What's built:**
- **Application and module:** `OctoClient` (single tenant, the host's own sign-in tokens) with the module `Octo` and the entities `Product`, `ProductOption` and `ProductUnit`. None of the three has a native create, update or delete.
- **Supplier client:** made with `add_client` and bearer auth. The capabilities, test-mode and availability-window settings are added; `Octo-Env: test` is sent while test mode is on. Retries stay at the kernel default, which repeats only GET requests.
- **Sync:** `POST /api/v1/products/actions/sync` and the hourly job. It reads every page from the supplier before touching the database, then writes everything in one commit. Any supplier failure answers 409 with the supplier's code in `detail`, and the mirror is left as it was.
- **Dev scripts:** `dev/up.sh`, `dev/token.sh` and `dev/down.sh`. They use port 55433 because another application's database holds 5432 on this machine.
- **Checks:** the build has no warnings, `dotnet format --verify-no-changes` and `--manifests=check` pass, and all tests pass (6 architecture, 72 module). The new tests cover the client (paging, headers, each kind of failure) and the sync (add, update, remove, removal of options and units, a failing supplier leaving the mirror alone).
- **Secrets:** the key is not in any file in the application folder.

**One deviation from the brief:** Ventrata's pagination page says to send the next-page value back as `page`, but the fake supplier reads it from `cursor` and ignores `page`. The client sends the value under both names.

**What's left:** availability, bookings and screens (stages OC3–OC5). Details are in `NOTES.md`.

**The three most expensive findings** (all in `FINDINGS.md`):
1. The hurl 8.1.0 problem with the `products` suite above (about 25 minutes).
2. The fake supplier disagrees with the OCTO docs: it reads the cursor from `cursor` instead of `page`, and it refuses an empty `Octo-Capabilities` header, which the docs allow. The settings default is therefore `octo/pricing` (about 20 minutes).
3. The generator can't make a mirror that only a sync writes. It makes no remove method and no unique index on the supplier id within its parent product or option, so I wrote a separate store and changed the indexes by hand. It also refuses text longer than 4000 characters (about 15 minutes).
