# Live OC4: a booking on the sandbox through its whole life (reserve, confirm, cancel) and a hold that is cancelled. Every booking
# carries the reseller reference oc-live-<uid>; agent/live.sh cancels whatever of the suite is still held or confirmed at the end.
POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200

GET {{host}}/api/v1/products?limit=100
Authorization: Bearer {{token}}
HTTP 200
[Captures]
tour: jsonpath "$.items[?(@.supplierId == '5ff961e0-c1a1-49c7-9705-41697dcfa940')].id"

GET {{host}}/api/v1/productoptions?filter[productId]={{tour}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
option: jsonpath "$.items[?(@.supplierId == 'DEFAULT')].id"

GET {{host}}/api/v1/productunits?filter[productOptionId]={{option}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
adult: jsonpath "$.items[?(@.type == 'ADULT')].id"
child: jsonpath "$.items[?(@.type == 'CHILD')].id"

POST {{host}}/api/v1/productoptions/{{option}}/actions/refresh-availability
Authorization: Bearer {{token}}
{"days": 3}
HTTP 200

GET {{host}}/api/v1/availabilityslots?filter[productOptionId]={{option}}&limit=100
Authorization: Bearer {{token}}
HTTP 200
[Captures]
slot: jsonpath "$.items[-1:].id"
slot2: jsonpath "$.items[-2:].id" nth 0

# a booking for an adult and a child: reserve, confirm, cancel
POST {{host}}/api/v1/bookings
Authorization: Bearer {{token}}
{"availabilitySlotId": "{{slot}}", "resellerReference": "oc-live-{{uid}}"}
HTTP 201
[Captures]
booking: jsonpath "$.id"
[Asserts]
jsonpath "$.status" == "Draft"

POST {{host}}/api/v1/bookingunititems
Authorization: Bearer {{token}}
{"bookingId": "{{booking}}", "productUnitId": "{{adult}}"}
HTTP 201

POST {{host}}/api/v1/bookingunititems
Authorization: Bearer {{token}}
{"bookingId": "{{booking}}", "productUnitId": "{{child}}"}
HTTP 201

POST {{host}}/api/v1/bookings/{{booking}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "OnHold"
jsonpath "$.supplierStatus" == "ON_HOLD"
jsonpath "$.supplierReference" exists
jsonpath "$.utcExpiresAt" exists

POST {{host}}/api/v1/bookings/{{booking}}/actions/confirm
Authorization: Bearer {{token}}
{"fullName": "Live Suite", "emailAddress": "live-suite@example.com"}
HTTP 200
[Asserts]
jsonpath "$.status" == "Confirmed"
jsonpath "$.supplierStatus" == "CONFIRMED"

POST {{host}}/api/v1/bookings/{{booking}}/actions/cancel
Authorization: Bearer {{token}}
{"reason": "live suite"}
HTTP 200
[Asserts]
jsonpath "$.status" == "Cancelled"
jsonpath "$.supplierStatus" == "CANCELLED"

# a hold that is cancelled before it is confirmed
POST {{host}}/api/v1/bookings
Authorization: Bearer {{token}}
{"availabilitySlotId": "{{slot2}}", "resellerReference": "oc-live-{{uid}}-2"}
HTTP 201
[Captures]
hold: jsonpath "$.id"

POST {{host}}/api/v1/bookingunititems
Authorization: Bearer {{token}}
{"bookingId": "{{hold}}", "productUnitId": "{{adult}}"}
HTTP 201

POST {{host}}/api/v1/bookings/{{hold}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "OnHold"

POST {{host}}/api/v1/bookings/{{hold}}/actions/cancel
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" matches /^(Cancelled|Expired)$/
