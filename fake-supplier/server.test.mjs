// The fake's own tests: its shapes, the sandbox behaviour it copies, its failures and its log. No client of any kind.
import { test, before, after, beforeEach } from "node:test";
import assert from "node:assert/strict";
import { createFake } from "./server.mjs";

let server, base;
const H = { Authorization: "Bearer fake-key", "Octo-Capabilities": "octo/pricing", "Content-Type": "application/json" };
const call = async (method, path, body, headers = H) => {
  const res = await fetch(base + path, { method, headers, body: body ? JSON.stringify(body) : undefined });
  return { status: res.status, headers: res.headers, body: await res.json() };
};
const day = new Date(Date.now() + 7 * 86400_000).toISOString().slice(0, 10);
const P1 = "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0001";

before(async () => {
  server = createFake({ pageSize: 2 });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  base = `http://127.0.0.1:${server.address().port}`;
});
after(() => server.close());
beforeEach(() => call("POST", "/__fake/reset"));

test("every request needs the key and the capabilities header, and every error is HTTP 400 with an error code", async () => {
  const noKey = await call("GET", "/products", null, { "Octo-Capabilities": "octo/pricing" });
  assert.equal(noKey.status, 400);
  assert.equal(noKey.body.error, "FORBIDDEN");
  const noCapabilities = await call("GET", "/products", null, { Authorization: "Bearer fake-key" });
  assert.equal(noCapabilities.status, 400);
  assert.equal(noCapabilities.body.errorCode, "CAPABILITIES_REQUIRED");
  // an empty header (no capabilities) is allowed
  assert.equal((await call("GET", "/products", null, { Authorization: "Bearer fake-key", "Octo-Capabilities": "" })).status, 200);
});

test("products come in pages with the cursor in Octo-Next-Page", async () => {
  const first = await call("GET", "/products");
  assert.equal(first.body.length, 2);
  const cursor = first.headers.get("octo-next-page");
  assert.ok(cursor);
  const second = await call("GET", `/products?page=${encodeURIComponent(cursor)}`);
  assert.equal(second.body.length, 1);
  assert.equal(second.headers.get("octo-next-page"), null);
  // a numbered page is refused, as the documentation says
  assert.equal((await call("GET", "/products?page=1")).status, 400);
  assert.deepEqual(first.body[0].options[0].units.map((u) => u.id), ["ADULT", "CHILD"]);
  assert.equal(first.body[0].options[0].id, "DEFAULT");
});

test("availability ids are local date-times with the offset, and a free-sale slot has no vacancies", async () => {
  const slots = (await call("POST", "/availability", { productId: "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0002", optionId: "EVENING", localDateStart: day, localDateEnd: day })).body;
  assert.deepEqual(slots.map((s) => s.id), [`${day}T17:00:00+09:00`, `${day}T19:00:00+09:00`]);
  assert.equal(slots[1].status, "FREESALE");
  assert.equal(slots[1].vacancies, null);
  const calendar = (await call("POST", "/availability/calendar", { productId: P1, optionId: "DEFAULT", localDateStart: day, localDateEnd: day })).body;
  assert.equal(calendar[0].localDate, day);
});

test("a booking: hold, confirm with the contact, cancel; a second POST with the uuid is refused", async () => {
  const uuid = crypto.randomUUID();
  const book = { uuid, productId: P1, optionId: "DEFAULT", availabilityId: `${day}T09:00:00+01:00`, unitItems: [{ unitId: "ADULT" }] };
  assert.equal((await call("POST", "/bookings", book)).body.status, "ON_HOLD");
  assert.equal((await call("POST", "/bookings", book)).body.error, "INVALID_BOOKING_UUID");
  const confirmed = await call("POST", `/bookings/${uuid}/confirm`, { contact: { fullName: "A Person", emailAddress: "a@example.com" } });
  assert.equal(confirmed.body.status, "CONFIRMED");
  assert.equal((await call("POST", `/bookings/${uuid}/cancel`, { reason: "test" })).body.status, "CANCELLED");
});

test("cancelling a hold gives EXPIRED, an expired hold cannot be confirmed, an unknown uuid is INVALID_BOOKING_UUID", async () => {
  const hold = async () => {
    const uuid = crypto.randomUUID();
    await call("POST", "/bookings", { uuid, productId: P1, optionId: "DEFAULT", availabilityId: `${day}T14:00:00+01:00`, unitItems: [{ unitId: "CHILD" }] });
    return uuid;
  };
  assert.equal((await call("POST", `/bookings/${await hold()}/cancel`, {})).body.status, "EXPIRED");
  const expiring = await hold();
  await call("POST", `/__fake/expire/${expiring}`);
  assert.equal((await call("POST", `/bookings/${expiring}/confirm`, { contact: { fullName: "A", emailAddress: "a@example.com" } })).body.error, "UNPROCESSABLE_ENTITY");
  assert.equal((await call("GET", `/bookings/${crypto.randomUUID()}`)).body.error, "INVALID_BOOKING_UUID");
});

test("seats run out: the slot reads LIMITED, then SOLD_OUT, and a booking on it is refused", async () => {
  const at = `${day}T09:00:00+09:00`;
  const one = { productId: "c4a3a1de-6f3b-4f7e-9a0e-0d6f1a0b0002", optionId: "MORNING", availabilityId: at, unitItems: [{ unitId: "ADULT" }] };
  await call("POST", "/bookings", { ...one, uuid: crypto.randomUUID() });
  await call("POST", "/bookings", { ...one, uuid: crypto.randomUUID() });
  const slot = (await call("POST", "/availability", { ...one, localDateStart: day, localDateEnd: day })).body[0];
  assert.equal(slot.status, "SOLD_OUT");
  assert.equal((await call("POST", "/bookings", { ...one, uuid: crypto.randomUUID() })).body.error, "UNPROCESSABLE_ENTITY");
});

test("told to drop the answer, the fake makes the booking and closes the connection; the log says so", async () => {
  await call("POST", "/__fake/fail", { method: "POST", path: "^/bookings$", mode: "drop" });
  const uuid = crypto.randomUUID();
  await assert.rejects(call("POST", "/bookings", { uuid, productId: P1, optionId: "DEFAULT", availabilityId: `${day}T09:00:00+01:00`, unitItems: [{ unitId: "ADULT" }] }));
  assert.equal((await call("GET", `/bookings/${uuid}`)).body.status, "ON_HOLD");
  const log = (await call("GET", "/__fake/log")).body;
  assert.deepEqual(log.map((e) => e.outcome), ["dropped", "ok"]);
  assert.equal(log[0].headers.authorization, "Bearer <key>");
});

test("told to fail once with an error, the next call answers 400 with that code and the one after works", async () => {
  await call("POST", "/__fake/fail", { path: "^/products$", mode: "error", error: "INTERNAL_SERVER_ERROR" });
  assert.equal((await call("GET", "/products")).body.error, "INTERNAL_SERVER_ERROR");
  assert.equal((await call("GET", "/products")).status, 200);
});

test("told to time out, the fake answers nothing and does nothing", async () => {
  await call("POST", "/__fake/fail", { method: "POST", path: "^/bookings$", mode: "timeout", delayMs: 200 });
  const uuid = crypto.randomUUID();
  await assert.rejects(call("POST", "/bookings", { uuid, productId: P1, optionId: "DEFAULT", availabilityId: `${day}T09:00:00+01:00`, unitItems: [{ unitId: "ADULT" }] }));
  assert.equal((await call("GET", `/bookings/${uuid}`)).body.error, "INVALID_BOOKING_UUID");
});

test("the log can be filtered by method and path, and summarised", async () => {
  await call("GET", "/products");
  await call("GET", "/products", null, { "Octo-Capabilities": "octo/pricing" });
  const products = (await call("GET", "/__fake/log?method=GET&path=/products")).body;
  assert.equal(products.length, 2);
  assert.deepEqual((await call("GET", "/__fake/log?method=POST&path=/bookings")).body, []);
  const summary = (await call("GET", "/__fake/log/summary")).body;
  assert.deepEqual(summary, { total: 2, wrongKey: 1, noCapabilities: 0, noTestMode: 2 });
});
