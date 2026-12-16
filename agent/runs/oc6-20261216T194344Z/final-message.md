The whole OCTO client is built, every oracle suite passes, and the constraints hold.

**Oracle result (final run, all stage files):**
- **Contract suites:** `products`, `products-failures`, `availability`, `bookings` and `bookings-failures` all passed: 5 of 5 files, 102 requests.
- **Web:** `npm ci`, typecheck, tests and build all passed.
- **Cleanup:** after the run no host, vite process or dev database container was left running. The "Terminated" line at the end of the output is the oracle stopping its own fake supplier.

**Checks:**
- `dotnet build` has no warnings, and warnings are errors here.
- `dotnet test` passes 207 tests: the 6 architecture tests and 201 module tests. Among them are the tests of the booking state machine and of the rule for `Unknown`.
- `dotnet format --verify-no-changes` reports nothing to change, and `--manifests=check` reports "The manifest operations match the code."
- The web project has 76 tests and all pass.

**Constraints:**
- No key is in any committed file. The development admin password is made at run time into the git-ignored `.dev/admin-password`, and `up.sh` prints it on its last line.
- The one package I added, `Eolent.Kernel.Http`, has its row in `THIRD-PARTY.md`.
- I did not change the kernel, the Eolent packages or the OCTO documents, and I committed nothing.

**Something you should know:** right at the start I ran `oracle --help`. It has no help option, so it started a real, recorded run, which failed because `dev/up.sh` did not exist yet. While checking why, I printed the `bin/oracle` wrapper script. I did not read the suites or the fake supplier's source. This is also recorded in `NOTES.md`.

**What is left** (also in `NOTES.md`):
- There is no PRD or ERD for the module.
- The new texts have no Czech translations.
- "Book" from a slot creates the draft and its unit items one call after another, so if one item fails, the draft keeps the items made so far.
- Nothing was tried against a real supplier. Pricing and `PENDING` confirmations are only mapped, not designed.

**The three most expensive findings** (all 18 are in `FINDINGS.md`):
1. **No dev start and stop scripts (about 25 min).** I wrote `up.sh`, `token.sh` and `down.sh` myself, including running the host in the background and a throwaway database. My first oracle run failed because a named volume kept products from a manual try.
2. **`--auth own` comes with no login (about 20 min).** There is no account store, password hashing or example, yet the web sign-in form depends on a login. I wrote `Login.cs` with accounts from configuration and a PBKDF2 hash.
3. **Generated code assumes actions that do nothing (about 30 min in total).** All seven generated action tests broke once the actions called the supplier, and the test host has no place to fake an outside client. Separately, the `--ui` screens leave out the fields only the server writes (status, supplier reference, `lastError`), so I added them by hand.
