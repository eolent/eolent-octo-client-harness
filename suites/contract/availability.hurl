# OC3: the availability of one option, refreshed by hand: the window, the supplier's ids, FREESALE without vacancies, a replace (not an add), a failing supplier.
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
castle: jsonpath "$.items[?(@.supplierId == 'c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0002')].id"

GET {{host}}/api/v1/productoptions?filter[productId]={{harbour}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
harbourDefault: jsonpath "$.items[0].id"

GET {{host}}/api/v1/productoptions?filter[productId]={{castle}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
evening: jsonpath "$.items[?(@.supplierId == 'EVENING')].id"

# Harbour walk: two start times a day; three days are six slots
POST {{host}}/api/v1/productoptions/{{harbourDefault}}/actions/refresh-availability
Authorization: Bearer {{token}}
{"days": 3}
HTTP 200
[Asserts]
jsonpath "$.slots" == 6

GET {{host}}/api/v1/availabilityslots?filter[productOptionId]={{harbourDefault}}&limit=100
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count == 6
jsonpath "$.items[*].status" contains "AVAILABLE"
jsonpath "$.items[0].supplierId" matches /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}$/
jsonpath "$.items[0].vacancies" == 6

# what was asked: the supplier's product and option ids, a window of three days
GET {{fake}}/__fake/log?method=POST&path=/availability
HTTP 200
[Asserts]
jsonpath "$[0].body.productId" == "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0001"
jsonpath "$[0].body.optionId" == "DEFAULT"

# a second refresh replaces the window: still six
POST {{host}}/api/v1/productoptions/{{harbourDefault}}/actions/refresh-availability
Authorization: Bearer {{token}}
{"days": 3}
HTTP 200
[Asserts]
jsonpath "$.slots" == 6

GET {{host}}/api/v1/availabilityslots?filter[productOptionId]={{harbourDefault}}&limit=100
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count == 6

# Castle tour EVENING: the last start of the day is FREESALE, with no vacancies
POST {{host}}/api/v1/productoptions/{{evening}}/actions/refresh-availability
Authorization: Bearer {{token}}
{"days": 1}
HTTP 200
[Asserts]
jsonpath "$.slots" == 2

GET {{host}}/api/v1/availabilityslots?filter[productOptionId]={{evening}}&limit=100
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count == 2
jsonpath "$.items[?(@.status == 'FREESALE')].status" == "FREESALE"
jsonpath "$.items[?(@.vacancies > 0)].status" == "AVAILABLE"

# the supplier fails on every try: 409, the slots stay
POST {{fake}}/__fake/fail
{"mode": "error", "method": "POST", "path": "^/availability$", "error": "INTERNAL_SERVER_ERROR", "times": 20}
HTTP 200

POST {{host}}/api/v1/productoptions/{{harbourDefault}}/actions/refresh-availability
Authorization: Bearer {{token}}
{"days": 3}
HTTP 409

GET {{host}}/api/v1/availabilityslots?filter[productOptionId]={{harbourDefault}}&limit=100
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count == 6
