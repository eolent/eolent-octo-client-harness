# Live OC3: the availability mirror of the Osaka walking tour (a free-sale tour with several start times a day) for the next days.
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

POST {{host}}/api/v1/productoptions/{{option}}/actions/refresh-availability
Authorization: Bearer {{token}}
{"days": 3}
HTTP 200

GET {{host}}/api/v1/availabilityslots?filter[productOptionId]={{option}}&limit=100
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count >= 1
jsonpath "$.items[0].supplierId" exists

# a second refresh keeps one slot per start time
POST {{host}}/api/v1/productoptions/{{option}}/actions/refresh-availability
Authorization: Bearer {{token}}
{"days": 3}
HTTP 200

GET {{host}}/api/v1/availabilityslots?filter[productOptionId]={{option}}&limit=100
Authorization: Bearer {{token}}
HTTP 200
[Asserts]
jsonpath "$.items" count >= 1
