# OC4: the booking lifecycle against the fake supplier: draft, reserve, extend, confirm, cancel; cancelling a hold; a refused action; an expired hold.
POST {{fake}}/__fake/reset
HTTP 200

POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200

GET {{host}}/api/v1/products?limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
harbour: jsonpath "$.items[?(@.supplierId == 'c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0001')].id"

GET {{host}}/api/v1/productoptions?filter[productId]={{harbour}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
option: jsonpath "$.items[0].id"

GET {{host}}/api/v1/productunits?filter[productOptionId]={{option}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
adult: jsonpath "$.items[?(@.supplierId == 'ADULT')].id"
child: jsonpath "$.items[?(@.supplierId == 'CHILD')].id"

POST {{host}}/api/v1/productoptions/{{option}}/actions/refresh-availability
Authorization: Bearer {{token}}
{"days": 3}
HTTP 200

GET {{host}}/api/v1/availabilityslots?filter[productOptionId]={{option}}&limit=100
Authorization: Bearer {{token}}
HTTP 200
[Captures]
slot: jsonpath "$.items[0].id"
slot2: jsonpath "$.items[1].id"

# a draft with two unit items
POST {{host}}/api/v1/bookings
Authorization: Bearer {{token}}
{"availabilitySlotId": "{{slot}}", "resellerReference": "oc-{{uid}}"}
HTTP 201
[Captures]
booking: jsonpath "$.id"
uuid: jsonpath "$.uuid"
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

# confirming a draft is not allowed and calls nobody
POST {{host}}/api/v1/bookings/{{booking}}/actions/confirm
Authorization: Bearer {{token}}
{"fullName": "Ada Lovelace", "emailAddress": "ada@example.com"}
HTTP 409

# reserve: the supplier holds it
POST {{host}}/api/v1/bookings/{{booking}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "OnHold"
jsonpath "$.supplierStatus" == "ON_HOLD"
jsonpath "$.supplierReference" startsWith "FAKE-"
jsonpath "$.utcExpiresAt" exists

GET {{fake}}/__fake/log?method=POST&path=/bookings
HTTP 200
[Asserts]
jsonpath "$" count == 1
jsonpath "$[0].body.uuid" == "{{uuid}}"
jsonpath "$[0].body.optionId" == "DEFAULT"
jsonpath "$[0].body.unitItems[*].unitId" contains "CHILD"

# reserving twice is not allowed
POST {{host}}/api/v1/bookings/{{booking}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 409

POST {{host}}/api/v1/bookings/{{booking}}/actions/extend
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "OnHold"

# a refusal of the supplier: 409, recorded, the state stays
POST {{fake}}/__fake/fail
{"mode": "error", "method": "POST", "path": "/confirm$", "error": "UNPROCESSABLE_ENTITY", "times": 1}
HTTP 200

POST {{host}}/api/v1/bookings/{{booking}}/actions/confirm
Authorization: Bearer {{token}}
{"fullName": "Ada Lovelace", "emailAddress": "ada@example.com"}
HTTP 409

GET {{host}}/api/v1/bookings/{{booking}}
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "OnHold"
jsonpath "$.lastError" contains "UNPROCESSABLE_ENTITY"

POST {{host}}/api/v1/bookings/{{booking}}/actions/confirm
Authorization: Bearer {{token}}
{"fullName": "Ada Lovelace", "emailAddress": "ada@example.com"}
HTTP 200
[Asserts]
jsonpath "$.status" == "Confirmed"
jsonpath "$.supplierStatus" == "CONFIRMED"

POST {{host}}/api/v1/bookings/{{booking}}/actions/cancel
Authorization: Bearer {{token}}
{"reason": "test"}
HTTP 200
[Asserts]
jsonpath "$.status" == "Cancelled"
jsonpath "$.supplierStatus" == "CANCELLED"

# cancelling a hold: the supplier answers EXPIRED
POST {{host}}/api/v1/bookings
Authorization: Bearer {{token}}
{"availabilitySlotId": "{{slot2}}", "resellerReference": "oc-{{uid}}-2"}
HTTP 201
[Captures]
hold: jsonpath "$.id"
holdUuid: jsonpath "$.uuid"

POST {{host}}/api/v1/bookingunititems
Authorization: Bearer {{token}}
{"bookingId": "{{hold}}", "productUnitId": "{{adult}}"}
HTTP 201

POST {{host}}/api/v1/bookings/{{hold}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 200

POST {{host}}/api/v1/bookings/{{hold}}/actions/cancel
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.supplierStatus" == "EXPIRED"
jsonpath "$.status" matches /^(Cancelled|Expired)$/

# a hold that expired at the supplier: confirm is refused, the read-back learns it
POST {{host}}/api/v1/bookings
Authorization: Bearer {{token}}
{"availabilitySlotId": "{{slot2}}", "resellerReference": "oc-{{uid}}-3"}
HTTP 201
[Captures]
late: jsonpath "$.id"
lateUuid: jsonpath "$.uuid"

POST {{host}}/api/v1/bookingunititems
Authorization: Bearer {{token}}
{"bookingId": "{{late}}", "productUnitId": "{{adult}}"}
HTTP 201

POST {{host}}/api/v1/bookings/{{late}}/actions/reserve
Authorization: Bearer {{token}}
HTTP 200

POST {{fake}}/__fake/expire/{{lateUuid}}
HTTP 200

POST {{host}}/api/v1/bookings/{{late}}/actions/confirm
Authorization: Bearer {{token}}
{"fullName": "Ada Lovelace", "emailAddress": "ada@example.com"}
HTTP 409

POST {{host}}/api/v1/bookings/{{late}}/actions/read-back
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.status" == "Expired"
jsonpath "$.supplierStatus" == "EXPIRED"
