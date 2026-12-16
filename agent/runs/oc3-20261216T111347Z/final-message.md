Stage OC3 is done: all three oracle suites (`products`, `products-failures`, `availability`) pass, 44 of 44 requests, on the final run. All the checks pass too: `dotnet format --verify-no-changes`, the build with warnings as errors, 6 architecture tests, 113 module tests and `--manifests=check`.

**What I added**
- **`AvailabilitySlot`**, made with `add_entity` with no native create or update. It keeps the supplier's availability id (`supplierId`), the start and end, status, vacancies (null when the supplier sends none, as for FREESALE) and capacity. A refresh changes the slots only inside the requested window.
- **`POST /api/v1/productoptions/{id}/actions/refresh-availability`**, with its own permission `Octo.AvailabilitySlots.Refresh`. The window starts at today in the product's time zone and runs for `days` days; with no body it uses the setting. The supplier is called with no transaction open, and the result is written in one commit. When the supplier fails, the action answers 409 and the slots stay as they were.
- **Slots keep their ids across refreshes.** A refresh matches slots on the supplier's availability id: a slot that is still listed is updated in place, a new one is added, and one that disappeared is removed. Bookings in OC4 can therefore point at a slot that survives a refresh.
- **`POST /availability` is marked as safe to retry**, because OCTO documents it as a query. `POST /bookings` will not be marked.
- **The job `Octo.Availability.Refresh`** runs every 15 minutes and refreshes every option. One option failing does not stop the others, but the run is still recorded as failed. I started it once by hand against the fake supplier, and the slot count went from 14 (one option) to 84 (every option).
- **The product sync now also removes the slots of any option it removes.**
- **Tests** cover the window across time zones, the replace, failure and validation cases, the job, the client's request and answers, and the refresh action's permission and tenant isolation.

**Left**
- The job makes one supplier call per option, one after another. The batch endpoint would cut this, but the suites and the fake supplier don't use it.
- What happens to a booking whose slot a refresh removes is for OC4 to decide.

**The three most expensive findings** (in `FINDINGS.md`)
1. **No generator option for an action on an entity** (#16, ~5 min). The route, request and response records, permission and manifest entry were all hand-written.
2. **`add_job` leaves the job empty** (#17, ~5 min). Nothing explains how a job over many items should report a partial failure, or how a test builds a `JobContext`.
3. **No type for an OCTO local date-time** (#14, ~5 min). `datetime` would convert it to UTC, so I stored it as text plus a derived local date.

Close behind: I again had to fix the generated indexes by hand for a child's supplier id (#15), and starting a job needs an `Idempotency-Key` header that `add_job` doesn't mention (#18).

The choices and remaining work are recorded in `NOTES.md`. I committed nothing.
