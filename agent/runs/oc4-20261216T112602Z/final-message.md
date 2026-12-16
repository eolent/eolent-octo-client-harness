Stage OC4 is finished: all five oracle suites pass and every check holds. Nothing is committed.

**Oracle result:** `products`, `products-failures`, `availability`, `bookings` and `bookings-failures` all pass (102 requests). `products.hurl` now passes unchanged; the hurl problem I logged in OC2 no longer shows up in this harness.

**Checks:** `dotnet format --verify-no-changes`, `dotnet build` (no warnings), `dotnet test` (6 architecture tests and 203 module tests) and `--manifests=check` all pass.

**What was built**
- **Entities:** `Booking` and `BookingUnitItem` came from `add_entity`, plus a `Bookings` migration. I narrowed the generated create by hand to `{ availabilitySlotId, resellerReference }` and removed the generated update paths, so `status` can only change through the state machine.
- **Drafts:** a draft makes its own `uuid` and copies the supplier's product, option and availability ids from the slot. A refresh that later removes the slot doesn't break it.
- **Unit items** can be added or removed only while the booking is a draft, and only for units of the booking's option.
- **Actions:** `reserve`, `confirm`, `cancel`, `extend`, `read-back` and `mark-failed`, each with its own permission.
- **Unknown is written before the call.** Each action that changes the booking at the supplier first commits it as `Unknown`, then calls the supplier with no transaction open, then commits the result. So a crash or a lost answer leaves the booking `Unknown`, and a second action on it gets a 409 instead of sending `POST /bookings` again.
- **Errors:**
  - A refusal from the supplier answers 409, records the supplier's code in `lastError` and restores the previous state.
  - No answer leaves the booking `Unknown` and the action still answers 200.
  - An action the state doesn't allow answers 409 without calling the supplier.
- **Job:** `Octo.Bookings.ReadBack` runs every minute and reads back the `Unknown` bookings that are due. Each booking's wait grows after every failed read-back: 1, 2, 4… minutes, up to 6 hours.
- **Tests:** they cover every allowed and refused transition, the `Unknown` rule (committed before the call, exactly one `POST /bookings`, back to `Draft` when the supplier has no such booking), refusals, `mark-failed`, the job, and the 409 and permissions over HTTP.

**Deviation (in NOTES.md):** `read-back` is allowed in every state, not only in `Unknown`. It is only a GET, and it lets a person recover a booking that was marked failed or left wrong.

**What's left:** pricing, vouchers and tickets, and the supplier's unit-item ids are not stored. Nothing acts on `utcExpiresAt` locally; an expired hold is learnt from a refused `confirm` or a read-back. The screens come in OC5.

**The three most expensive findings (FINDINGS.md):**
1. **#20, about 20 min:** `add_entity` has no way to mark fields that only the server writes. The generated create, validator, update and tests all accepted `status`, `uuid`, `lastError` and the rest, so I rewrote them by hand.
2. **#21 and #16, about 10 min this stage:** there is still no generator for an action on an entity. I wrote the six endpoints, their permissions and the manifest entries myself.
3. **#22, about 10 min:** the kernel's `ConflictRetry` can't be used from the Application layer, and nothing documents how to handle a call to an outside service between two commits. I turned a lost race into a module 409 (`Octo.Booking.Changed`).
