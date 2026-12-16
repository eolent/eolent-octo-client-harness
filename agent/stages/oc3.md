## Stage OC3: the availability mirror

Add to the application as it is:

1. `AvailabilitySlot` as "What is decided" says (written by the refresh only), and `POST /api/v1/productoptions/{productOptionId}/actions/refresh-availability` with `{ "days": n }`: the window is the option's product's today (in the product's time zone) and the `n - 1` days after it; the option's slots in that window are replaced by what the supplier answers, and the answer is `{ "slots": <count> }`.
2. The scheduled job that refreshes the window of every option (every 15 minutes, the window of the setting).
3. A slot keeps the supplier's availability id (`supplierId`), start, status and vacancies (none when the supplier sends none).

**When the supplier fails**, the refresh answers `409` (problem details) and the option's slots stay as they were.

The oracle files of this stage are `products`, `products-failures` and `availability`.
