# OC4: a lost answer. The supplier made the booking but the answer never came: Unknown, never a second POST /bookings, the read-back.
# Then a lost answer for a booking the supplier does not know: the read-back takes it back to Draft. And mark-failed.
POST {{fake}}/__fake/reset
HTTP 200

POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200

GET {{host}}/api/v1/products?limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
river: jsonpath "$.items[?(@.supplierId == 'c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0003')].id"

GET {{host}}/api/v1/productoptions?filter[productId]={{river}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
option: jsonpath "$.items[0].id"

GET {{host}}/api/v1/productunits?filter[productOptionId]={{option}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
adult: jsonpath "$.items[?(@.supplierId == 'ADULT')].id"

POST {{host}}/api/v1/productoptions/{{option}}/actions/refresh-availability
Authorization: Bearer {{token}}
{"days": 3}
HTTP 200

GET {{host}}/api/v1/availabilityslots?filter[productOptionId]={{option}}&limit=100
Authorization: Bearer {{token}}
HTTP 200
[Captures]
slot: jsonpath "$.items[0].id"

POST {{host}}/api/v1/bookings
Authorization: Bearer {{token}}
{"availabilitySlotId": "{{slot}}", "resellerReference": "oc-{{uid}}-lost"}
HTTP 201
[Captures]
booking: jsonpath "$.id"
uuid: jsonpath "$.uuid"

POST {{host}}/api/v1/bookingunititems
Authorization: Bearer {{token}}
{"bookingId": "{{booking}}", "productUnitId": "{{adult}}"}
HTTP 201

# the supplier makes the booking and the answer is lost (every try: no retry of POST /bookings is allowed anyway)
POST {{fake}}/__fake/fail
{"mode": "drop", "method": "POST", "path": "^/bookings$", "times": 5}
HTTP 200

POST {{host}}/api/v1/bookings/{{booking}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "Unknown"

# exactly one POST /bookings was sent for the uuid
GET {{fake}}/__fake/log?method=POST&path=/bookings
HTTP 200
[Asserts]
jsonpath "$" count == 1

# in Unknown, reserve is refused without a call
POST {{host}}/api/v1/bookings/{{booking}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 409

GET {{fake}}/__fake/log?method=POST&path=/bookings
HTTP 200
[Asserts]
jsonpath "$" count == 1

POST {{fake}}/__fake/reset
HTTP 200

# (the reset made the fake forget the booking: start again with one it keeps)
POST {{host}}/api/v1/bookings/{{booking}}/actions/read-back
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "Draft"

POST {{fake}}/__fake/fail
{"mode": "drop", "method": "POST", "path": "^/bookings$", "times": 5}
HTTP 200

POST {{host}}/api/v1/bookings/{{booking}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "Unknown"

# the supplier kept this one: the read-back copies its state
POST {{host}}/api/v1/bookings/{{booking}}/actions/read-back
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "OnHold"
jsonpath "$.supplierStatus" == "ON_HOLD"

GET {{fake}}/__fake/bookings
HTTP 200
[Asserts]
jsonpath "$" count == 1
jsonpath "$[0].uuid" == "{{uuid}}"

# mark-failed: a second booking lost, the supplier unreachable for the read-back too
POST {{host}}/api/v1/bookings
Authorization: Bearer {{token}}
{"availabilitySlotId": "{{slot}}", "resellerReference": "oc-{{uid}}-failed"}
HTTP 201
[Captures]
second: jsonpath "$.id"

POST {{host}}/api/v1/bookingunititems
Authorization: Bearer {{token}}
{"bookingId": "{{second}}", "productUnitId": "{{adult}}"}
HTTP 201

POST {{fake}}/__fake/fail
{"mode": "drop", "path": "^/bookings", "times": 50}
HTTP 200

POST {{host}}/api/v1/bookings/{{second}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "Unknown"

POST {{host}}/api/v1/bookings/{{second}}/actions/read-back
Authorization: Bearer {{token}}
HTTP *
[Asserts]
status < 500

GET {{host}}/api/v1/bookings/{{second}}
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "Unknown"

POST {{host}}/api/v1/bookings/{{second}}/actions/mark-failed
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "Failed"

POST {{fake}}/__fake/reset
HTTP 200
