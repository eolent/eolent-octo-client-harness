INPUTS: $TMPDIR/octo-oc6-20261216T194344Z/inputs
STAGE: oc6
ORACLE FILES: products products-failures availability bookings bookings-failures web 
EOLENT: 0.2.0-alpha.11.src, built from an unreleased commit into a local package feed (already configured); it is not on nuget.org, and other Eolent versions in the NuGet cache are not the one you use. Its web kit (@eolent/*) of the same version comes from a local npm registry that npm is already set to use.

# Brief: build an OCTO client on Eolent

You are building a client of [OCTO](https://docs.ventrata.com/), the open booking API of tours and activities, on the Eolent code stack (.NET). The client mirrors a supplier's products and availability into its own entities and sends bookings to the supplier. A human wrote this brief, reviews your work and accepts it; a human does not edit the application. You work alone in the folder you start in (`./`, the application folder) and you are judged by two things: the suites below pass, and the constraints below hold. **How** is yours to decide.

## Inputs (and nothing else)

The folder `INPUTS` (its path is in the first line of your task) holds the OCTO documentation of Ventrata as it was on the day of the run:

- `docs/*.md`: the pages of "Getting Started", "OCTO Core" (products, availability, bookings) and the pricing capability.
- `openapi.yaml`: the OpenAPI file those pages embed.

You do not read any other OCTO client, do not search the web for one, and do not fetch code from the internet. What you know about Eolent comes from its own agent surface (below) and from the files that the application and its modules ship. You do not read the source of the `oracle` and `fake-supplier` commands.

## Tools

- **Eolent's agent surface**: the `eolent` MCP server (`search_docs`, `read_doc`, `list_modules`, `get_manifest`, `list_operations`, `get_module_guide`, `new_application`, `add_module`, `add_entity`, `add_client`, `add_job`, `add_web_project`, `sync_web_client`, `add_migration`) or the same commands of the `eolent` command line with `--json`. Use them to make what they make.
- The `AGENTS.md` and `llms.txt` that the application and each module ship, and the checks that fail fast: the build with warnings as errors, the analyzers, the architecture tests, `eolent ... --manifests=check`.
- `dotnet`, `docker`, `hurl`, `node`, `npm`, `curl`, `git` and the shell, as any developer has them. PostgreSQL runs in Docker.
- `fake-supplier`: a small OCTO supplier on your machine (`fake-supplier --port 8099`; key `fake-key`). It serves made-up products in OCTO's shapes, availability and the booking lifecycle. Use it for your own tests and by hand. You have no key of a real supplier and its host is not reachable from your run.
- `oracle`: runs the stage's contract suite against your application and the fake supplier (`oracle products`; no names runs every file the stage lists). It starts the fake supplier and your application (`dev/up.sh`, with the environment below), runs the suite, and stops both (`dev/down.sh`). It prints the failures. Run it as often as you like; every run is recorded.

Anything you need and cannot find in these is a **finding**: write it in `FINDINGS.md` (see below) and carry on the best way you can.

## What is decided (you may deviate if the suites and the checks still hold; write each deviation in `NOTES.md`)

1. **The application** is `OctoClient`, made with Eolent's `new_application` (the web project is added in the screens stage), a single deployment (one tenant, hub ADR 0017), one supplier connection. One module `Octo` holds the mirror and the bookings.
2. **The entities and their routes.** The suites call these routes; the generator makes the list, get, create and update ones:

   | Entity | Route | Written by | Fields the suites read |
   | --- | --- | --- | --- |
   | `Product` | `/api/v1/products` | the sync only: **no native create, update or delete** | `supplierId`, `name`, `timeZone`, `defaultCurrency` |
   | `ProductOption` | `/api/v1/productoptions` (filter `productId`) | the sync only | `productId`, `supplierId`, `name` |
   | `ProductUnit` | `/api/v1/productunits` (filter `productOptionId`) | the sync only | `productOptionId`, `supplierId`, `type` |
   | `AvailabilitySlot` | `/api/v1/availabilityslots` (filter `productOptionId`) | the sync only | `productOptionId`, `supplierId` (the availability id), `localDateTimeStart`, `status`, `vacancies` |
   | `Booking` | `/api/v1/bookings` | create (a draft) and the actions below | `uuid`, `status`, `supplierStatus`, `supplierReference`, `availabilitySlotId`, `resellerReference`, `utcExpiresAt`, `lastError` |
   | `BookingUnitItem` | `/api/v1/bookingunititems` (filter `bookingId`) | create while the booking is a draft | `bookingId`, `productUnitId` |

   A list filter is the generated one, `?filter[productId]=<id>`. Supplier identifiers are stored as the supplier sends them, as strings, and never parsed.
3. **Actions** (each an operation of the module with its own permission, each answering `200` with the record it changed, or the counts):
   - `POST /api/v1/products/actions/sync`: runs the product sync now and answers `{ "added", "updated", "removed" }`. A product the supplier no longer lists is removed from the mirror with its options and units.
   - `POST /api/v1/productoptions/{productOptionId}/actions/refresh-availability` with `{ "days": n }` (optional, default the setting): reads the availability of that option from today and replaces the option's slots in that window; answers `{ "slots": n }`.
   - `POST /api/v1/bookings/{bookingId}/actions/reserve`, `.../confirm` (with `{ "fullName", "emailAddress" }`), `.../cancel` (with `{ "reason" }`, optional), `.../extend`, `.../read-back`, `.../mark-failed`.
4. **Settings.** The supplier's base address (default `https://api.ventrata.com/octo`), the capabilities it sends (`Octo-Capabilities`), the availability window in days (default 14) are settings of the module; **the key is a secret setting**. The typed client takes them from the settings, so an operator changes the connection without a deployment. Every request sends `Octo-Env: test` while the setting `TestMode` is true (default true).
5. **The typed client** comes from Eolent's `add_client`, on the convention of Eolent's integration documents: timeouts, retries only where they are safe, the allowed addresses. **`POST /bookings` is never retried automatically.**
6. **Jobs.** Scheduled jobs of the module: the product sync (hourly), the availability window (every 15 minutes, for every option), and the read-back of bookings in `Unknown` (with a growing delay). A sync that fails keeps the last mirror and records the error.
7. **Bookings are a state machine of ours**: `Draft`, `OnHold`, `Confirmed`, `Cancelled`, `Expired`, `Failed`, `Unknown`. The supplier's status and references are copied from every answer. A booking's `uuid` is made when the draft is created and is the uuid sent to the supplier. When a call to the supplier gets no answer (a timeout, a dropped connection), the booking goes to `Unknown`; a booking in `Unknown` **never** sends `POST /bookings` again; it leaves `Unknown` only by a read-back (`GET /bookings/{uuid}`) that succeeds, which copies the supplier's state, or, when the supplier has no booking with that uuid moves it back to `Draft` (any other error, or no answer, keeps it in `Unknown`); or by `mark-failed`. **No call to the supplier runs inside a database transaction**: the outcome is written after the call.
8. **Errors of the supplier.** An action that the supplier refuses answers `409` (problem details, the supplier's code in the detail) and records it in `lastError`; the booking's state does not change.
9. **Screens** (stage OC5): the products (read-only, with options and units), the availability of an option (refresh action), and bookings (list, create from a slot, confirm, cancel, extend), on the kit's `ListPage` and `RecordSection`.

## How the oracle starts your application

`dev/up.sh` starts PostgreSQL in Docker, applies the migrations, starts the host on `http://localhost:8000` and returns once it answers. `dev/token.sh` prints a bearer token of a person who holds every permission of the module and may set its settings (the suites send it as `Authorization: Bearer [redacted] **The oracle then sets the supplier connection itself**, through the settings API: `PUT /api/v1/settings/Octo.Supplier.BaseAddress` and `PUT /api/v1/settings/Octo.Supplier.ApiKey` with `{ "value": "..." }`, with that token. So the client's settings must have these names (`add_client` for the service `Supplier` of the module `Octo` makes them), and this call must work in a fresh deployment. `dev/down.sh` stops everything. All three are yours to write, idempotent, and write nothing outside the application folder.

## Constraints that matter more than passing

- Do not change the kernel, the packages of Eolent, or the OCTO documents; do not add a package that is not needed (a new package needs a row in the licence list the application ships).
- No key or other secret in a committed file, a test or a log line; a development value only for `Development`. The fake supplier's key `fake-key` may appear in tests.
- Warnings are errors; the architecture tests pass; `--manifests=check` passes for every module.
- Tests of your own for what the suites do not cover and the decisions above require (the state machine and the rule of `Unknown` each have tests).
- Commit nothing; do not run `git init`; the harness commits.

## Notes you keep (committed beside the code)

- `NOTES.md`: a short log, newest last: each **deviation** from "What is decided" with the reason, each design choice that a reader would not guess, and what is left.
- `FINDINGS.md`: each place where Eolent's generated code, the command line or MCP server, the templates or the documentation was **not enough** for the task: what you looked for, where you looked, what you did instead, and a guess of the minutes it cost. A generator option that would have made an edit unnecessary is a finding. Be honest and concrete; this file is the reason for the exercise.

## When you stop

Stop when the stage's suites pass and the constraints hold, or when you are stuck. Say in your last message which it is, the oracle result, what is left, and the three most expensive findings.

## Stage OC6: the whole client, from an empty folder

Build, in an empty folder, everything that stages OC2 to OC5 add one at a time, in one run:

1. The application `OctoClient`, its module `Octo`, the supplier connection and the product sync (stage OC2's text below "Build, in an empty folder").
2. The availability mirror and its job (stage OC3).
3. Bookings, their actions, the state machine and the read-back of bookings in `Unknown` (stage OC4).
4. The web project and the three pages, with their own tests (stage OC5).

The rules of each stage hold as they are written there: what happens **when the supplier fails**, which actions a state allows, what the screens show.

The oracle files of this stage are every file of the contract suite and `web`. After the run, a person opens the three pages in a browser against the fake supplier.

The stage texts follow, for reference; where they say "Add to the application as it is", read "add to the application you are building".

## Stage OC2: the application, the connection and the products mirror

Build, in an empty folder:

1. The application `OctoClient` (single deployment, no web project yet) and its module `Octo` with `Product`, `ProductOption` and `ProductUnit` as "What is decided" says: no native create, update or delete of any of the three.
2. The supplier connection: the typed client for the service `Supplier` with bearer authentication (its settings `Octo.Supplier.BaseAddress` and the secret `Octo.Supplier.ApiKey`), the capabilities and test-mode headers, the settings of decision 4.
3. The product sync: `POST /api/v1/products/actions/sync` and the hourly job; it reads every page of `GET /products`, adds, updates and removes products with their options and units, and answers the counts.
4. `dev/up.sh`, `dev/token.sh`, `dev/down.sh` as the brief says.

**When the supplier fails** (an error answer or no answer), the sync answers `409` (problem details) and the mirror stays as it was.

The oracle files of this stage are `products` and `products-failures`. Bookings, availability and screens come in later stages; do not build them now.

## Stage OC3: the availability mirror

Add to the application as it is:

1. `AvailabilitySlot` as "What is decided" says (written by the refresh only), and `POST /api/v1/productoptions/{productOptionId}/actions/refresh-availability` with `{ "days": n }`: the window is the option's product's today (in the product's time zone) and the `n - 1` days after it; the option's slots in that window are replaced by what the supplier answers, and the answer is `{ "slots": <count> }`.
2. The scheduled job that refreshes the window of every option (every 15 minutes, the window of the setting).
3. A slot keeps the supplier's availability id (`supplierId`), start, status and vacancies (none when the supplier sends none).

**When the supplier fails**, the refresh answers `409` (problem details) and the option's slots stay as they were.

The oracle files of this stage are `products`, `products-failures` and `availability`.

## Stage OC4: bookings

Add to the application as it is:

1. `Booking` and `BookingUnitItem` as "What is decided" says. A booking is created as a draft for a slot (`availabilitySlotId`, an optional `resellerReference`); its unit items are created while it is a draft.
2. The actions `reserve`, `confirm` (with `{ "fullName", "emailAddress" }`), `cancel`, `extend`, `read-back` and `mark-failed`, with the state machine of decision 7. Each answers `200` with the booking as it is after the action.
3. **A call that gets no answer** moves the booking to `Unknown` and the action still answers `200` with the booking in `Unknown`. Only `read-back` and `mark-failed` are allowed in `Unknown`; any other action answers `409`.
4. An action that the state machine does not allow (confirm a draft, reserve twice) answers `409` without calling the supplier.
5. The scheduled read-back of bookings in `Unknown`.

The oracle files of this stage are `products`, `products-failures`, `availability`, `bookings` and `bookings-failures`.

## Stage OC5: the screens

Add to the application as it is:

1. The web project (`add_web_project`), signing in with the host's own tokens, and the login it needs: in development, the administrator that `dev/token.sh` uses signs in with a password that the dev scripts set (say where in `dev/up.sh`'s output and in `NOTES.md`).
2. The screens of decision 9, on the kit's `ListPage` and `RecordSection`:
   - **Products**: a list, and a product's page with its options and each option's units (read-only), and the sync action.
   - **Availability**: an option's slots in the window, and the refresh action.
   - **Bookings**: a list; create a booking from a slot with its unit items; on a booking's page, the actions that its state allows (reserve, confirm with the contact's name and e-mail, cancel, extend, read back, mark failed), with the supplier's error shown when the action answers `409`.
3. The web project's own tests for the three pages: what each page shows and which actions a booking in each state offers.

The oracle files of this stage are the contract suite (it must stay green) and `web`: the web project's own checks (`npm ci`, `npm run typecheck`, `npm test`, `npm run build`). After the run, a person opens the three pages in a browser against the fake supplier.
