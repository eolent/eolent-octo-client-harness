# OC2: a supplier that fails: an error answer and no answer. The sync answers 409 and the mirror stays as it was.
POST {{fake}}/__fake/reset
HTTP 200

POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200

# an error answer (as the supplier sends every error), on every try: a client may retry a GET
POST {{fake}}/__fake/fail
{"mode": "error", "method": "GET", "path": "^/products$", "error": "INTERNAL_SERVER_ERROR", "times": 20}
HTTP 200

POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 409

GET {{host}}/api/v1/products?limit=50
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count == 3

POST {{fake}}/__fake/reset
HTTP 200

# no answer at all (the connection is dropped), on every try
POST {{fake}}/__fake/fail
{"mode": "drop", "method": "GET", "path": "^/products$", "times": 20}
HTTP 200

POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 409

GET {{host}}/api/v1/products?limit=50
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count == 3

POST {{fake}}/__fake/reset
HTTP 200

# a wrong key: the supplier refuses, the sync answers 409
PUT {{host}}/api/v1/settings/Octo.Supplier.ApiKey
Authorization: Bearer {{token}}
{"value": "not-the-key"}
HTTP *
[Asserts]
status < 300

POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 409

PUT {{host}}/api/v1/settings/Octo.Supplier.ApiKey
Authorization: Bearer {{token}}
{"value": "fake-key"}
HTTP *
[Asserts]
status < 300

POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.added" == 0
