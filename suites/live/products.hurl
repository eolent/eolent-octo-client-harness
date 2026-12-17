# Live OC2: the product sync against the sandbox. Its catalogue is not ours, so the suite checks one product it relies on (the
# Osaka walking tour: one option, DEFAULT, with ADULT and CHILD units) and that a second sync changes nothing.
POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.removed" == 0

GET {{host}}/api/v1/products?limit=100
Authorization: Bearer {{token}}
HTTP 200
[Captures]
tour: jsonpath "$.items[?(@.supplierId == '5ff961e0-c1a1-49c7-9705-41697dcfa940')].id"
[Asserts]
jsonpath "$.items" count >= 1
jsonpath "$.items[*].supplierId" contains "5ff961e0-c1a1-49c7-9705-41697dcfa940"

GET {{host}}/api/v1/productoptions?filter[productId]={{tour}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Captures]
option: jsonpath "$.items[?(@.supplierId == 'DEFAULT')].id"

GET {{host}}/api/v1/productunits?filter[productOptionId]={{option}}&limit=50
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items[*].type" contains "ADULT"
jsonpath "$.items[*].type" contains "CHILD"

# nothing changed at the supplier between the two syncs
POST {{host}}/api/v1/products/actions/sync
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.added" == 0
jsonpath "$.removed" == 0
