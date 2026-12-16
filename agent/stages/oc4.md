## Stage OC4: bookings

Add to the application as it is:

1. `Booking` and `BookingUnitItem` as "What is decided" says. A booking is created as a draft for a slot (`availabilitySlotId`, an optional `resellerReference`); its unit items are created while it is a draft.
2. The actions `reserve`, `confirm` (with `{ "fullName", "emailAddress" }`), `cancel`, `extend`, `read-back` and `mark-failed`, with the state machine of decision 7. Each answers `200` with the booking as it is after the action.
3. **A call that gets no answer** moves the booking to `Unknown` and the action still answers `200` with the booking in `Unknown`. Only `read-back` and `mark-failed` are allowed in `Unknown`; any other action answers `409`.
4. An action that the state machine does not allow (confirm a draft, reserve twice) answers `409` without calling the supplier.
5. The scheduled read-back of bookings in `Unknown`.

The oracle files of this stage are `products`, `products-failures`, `availability`, `bookings` and `bookings-failures`.
