# OC2: the product sync against the fake supplier (3 products over 2 pages of 2), its counts, the mirror's fields, what was sent, a change of the catalogue.
POST {{fake}}/__fake/reset
HTTP 200

# the first sync adds the three products, following the Octo-Next-Page header
POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.added" == 3
jsonpath "$.updated" == 0
jsonpath "$.removed" == 0

GET {{host}}/api/v1/products?limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
harbour: jsonpath "$.items[?(@.supplierId == 'c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0001')].id"
castle: jsonpath "$.items[?(@.supplierId == 'c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0002')].id"
[Asserts]
jsonpath "$.items" count == 3
jsonpath "$.items[?(@.supplierId == 'c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0001')].name" == "Harbour walk"
jsonpath "$.items[?(@.supplierId == 'c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0002')].timeZone" == "Asia/Tokyo"
jsonpath "$.items[?(@.supplierId == 'c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0003')].defaultCurrency" == "USD"

# options keep the supplier's ids as strings (DEFAULT, MORNING, EVENING)
GET {{host}}/api/v1/productoptions?filter[productId]={{castle}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
evening: jsonpath "$.items[?(@.supplierId == 'EVENING')].id"
[Asserts]
jsonpath "$.items" count == 2
jsonpath "$.items[*].supplierId" contains "MORNING"
jsonpath "$.items[*].supplierId" contains "EVENING"

GET {{host}}/api/v1/productunits?filter[productOptionId]={{evening}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count == 2
jsonpath "$.items[*].type" contains "FAMILY"

# every call carried the key and the capabilities header; both pages were read
GET {{fake}}/__fake/log?method=GET&path=/products
HTTP 200
[Asserts]
jsonpath "$" count >= 2

GET {{fake}}/__fake/log/summary
HTTP 200
[Asserts]
jsonpath "$.wrongKey" == 0
jsonpath "$.noCapabilities" == 0
jsonpath "$.noTestMode" == 0

# a second sync with nothing changed adds and removes nothing
POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.added" == 0
jsonpath "$.removed" == 0

# the catalogue changes: Harbour walk renamed, River cruise gone
POST {{fake}}/__fake/products
{
  "products": [
    {"id": "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0001", "internalName": "Harbour walk at dawn", "reference": "HW", "locale": "en", "timeZone": "Europe/Prague", "offset": "+01:00", "availabilityType": "START_TIME", "allowFreesale": false, "instantConfirmation": true, "defaultCurrency": "EUR",
     "options": [{"id": "DEFAULT", "default": true, "internalName": "Standard", "reference": null, "startTimes": ["09:00"], "capacity": 6, "freesale": false, "units": [{"id": "ADULT", "internalName": "adult", "reference": null, "type": "ADULT", "restrictions": {"minAge": 0, "maxAge": 99}}]}]},
    {"id": "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0002", "internalName": "Castle tour", "reference": "CT", "locale": "en", "timeZone": "Asia/Tokyo", "offset": "+09:00", "availabilityType": "START_TIME", "allowFreesale": true, "instantConfirmation": true, "defaultCurrency": "EUR",
     "options": [{"id": "MORNING", "default": true, "internalName": "Morning", "reference": null, "startTimes": ["09:00"], "capacity": 2, "freesale": false, "units": [{"id": "ADULT", "internalName": "adult", "reference": null, "type": "ADULT", "restrictions": {"minAge": 0, "maxAge": 99}}]}]}
  ]
}
HTTP 200

POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.added" == 0
jsonpath "$.updated" >= 1
jsonpath "$.removed" == 1

GET {{host}}/api/v1/products?limit=50
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count == 2
jsonpath "$.items[*].name" contains "Harbour walk at dawn"
jsonpath "$.items[*].supplierId" not contains "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0003"

# the option EVENING of Castle tour is gone with its units
GET {{host}}/api/v1/productoptions?filter[productId]={{castle}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count == 1

# the mirror is written by the sync only
POST {{host}}/api/v1/products
Authorization: Bearer {{token}}
{"supplierId": "x", "name": "made by hand"}
HTTP *
[Asserts]
status >= 400
status != 500

PATCH {{host}}/api/v1/products/{{harbour}}
Authorization: Bearer {{token}}
Content-Type: application/merge-patch+json
{"name": "changed by hand"}
HTTP *
[Asserts]
status >= 400
status != 500

# without a token nothing is synced
POST {{host}}/api/v1/products/actions/sync
HTTP 401
