## Stage OC2: the application, the connection and the products mirror

Build, in an empty folder:

1. The application `OctoClient` (single deployment, no web project yet) and its module `Octo` with `Product`, `ProductOption` and `ProductUnit` as "What is decided" says: no native create, update or delete of any of the three.
2. The supplier connection: the typed client for the service `Supplier` with bearer authentication (its settings `Octo.Supplier.BaseAddress` and the secret `Octo.Supplier.ApiKey`), the capabilities and test-mode headers, the settings of decision 4.
3. The product sync: `POST /api/v1/products/actions/sync` and the hourly job; it reads every page of `GET /products`, adds, updates and removes products with their options and units, and answers the counts.
4. `dev/up.sh`, `dev/token.sh`, `dev/down.sh` as the brief says.

**When the supplier fails** (an error answer or no answer), the sync answers `409` (problem details) and the mirror stays as it was.

The oracle files of this stage are `products` and `products-failures`. Bookings, availability and screens come in later stages; do not build them now.
