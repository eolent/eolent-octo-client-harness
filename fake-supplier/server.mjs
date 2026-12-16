// A small OCTO supplier for the contract suite: the documented shapes, the sandbox's behaviour (every error is
// HTTP 400 with an `error` code, a second POST /bookings with the same uuid is refused, a GET of an unknown uuid is
// INVALID_BOOKING_UUID, cancelling a hold gives EXPIRED), a request log, and failures it can be told to produce.
// No dependencies: `node server.mjs [--port N]` (or PORT; FAKE_KEY, PAGE_SIZE). The control endpoints are under /__fake/.
import http from "node:http";
import { randomUUID } from "node:crypto";
import { products as seedProducts } from "./fixtures.mjs";

const HOLD_MINUTES = 30;

export function createFake({ key = "fake-key", pageSize = 100, now = () => new Date() } = {}) {
  let bookings = new Map();
  let log = [];
  let failures = []; // { method, path (RegExp source), mode: error|timeout|drop, error, delayMs, times }
  let products = structuredClone(seedProducts);

  const send = (res, status, body, headers = {}) => {
    res.writeHead(status, { "Content-Type": "application/json", "Octo-Env": "test", ...headers });
    res.end(JSON.stringify(body));
  };
  const fail = (res, error, errorMessage, extra = {}) => send(res, 400, { error, errorMessage, ...extra });

  const slotsFor = (product, option, from, to) => {
    const slots = [];
    for (let d = new Date(from + "T00:00:00Z"); d <= new Date(to + "T00:00:00Z"); d.setUTCDate(d.getUTCDate() + 1)) {
      const day = d.toISOString().slice(0, 10);
      for (const [i, time] of option.startTimes.entries()) {
        const start = `${day}T${time}:00${product.offset}`;
        const sold = bookingsAt(start).length;
        const freesale = option.freesale && i === option.startTimes.length - 1;
        const capacity = option.capacity;
        const vacancies = freesale ? null : Math.max(capacity - sold, 0);
        const status = freesale ? "FREESALE" : vacancies === 0 ? "SOLD_OUT" : vacancies <= 2 ? "LIMITED" : "AVAILABLE";
        slots.push({
          id: start,
          localDateTimeStart: start,
          localDateTimeEnd: `${day}T${String(Number(time.slice(0, 2)) + 2).padStart(2, "0")}${time.slice(2)}:00${product.offset}`,
          allDay: false,
          available: status !== "SOLD_OUT" && status !== "CLOSED",
          status,
          vacancies,
          capacity: freesale ? null : capacity,
          maxUnits: null,
          utcCutoffAt: null,
          openingHours: [],
        });
      }
    }
    return slots;
  };
  const bookingsAt = (availabilityId) =>
    [...bookings.values()].filter((b) => b.availabilityId === availabilityId && ["ON_HOLD", "CONFIRMED"].includes(b.status));

  const findOption = (productId, optionId) => {
    const product = products.find((p) => p.id === productId);
    if (!product) return { error: "INVALID_PRODUCT_ID" };
    const option = product.options.find((o) => o.id === optionId);
    if (!option) return { error: "INVALID_OPTION_ID" };
    return { product, option };
  };

  const publicProduct = ({ offset, ...p }) => ({
    ...p,
    options: p.options.map(({ startTimes, capacity, freesale, ...o }) => ({ ...o, availabilityLocalStartTimes: startTimes })),
  });

  const view = (b) => structuredClone(b);

  async function handle(req, res, body) {
    const url = new URL(req.url, "http://fake");
    const path = url.pathname.replace(/\/+$/, "") || "/";

    if (path.startsWith("/__fake/")) return control(req, res, path, body);

    const entry = {
      at: now().toISOString(),
      method: req.method,
      path,
      query: Object.fromEntries(url.searchParams),
      headers: {
        authorization: req.headers.authorization === `Bearer ${key}` ? "Bearer <key>" : req.headers.authorization ? "<other>" : null,
        "octo-capabilities": req.headers["octo-capabilities"] ?? null,
        "octo-env": req.headers["octo-env"] ?? null,
      },
      body: body ? safeJson(body) : null,
      outcome: null,
    };
    log.push(entry);

    const failure = takeFailure(req.method, path);
    if (failure?.mode === "timeout") {
      entry.outcome = "timeout";
      await new Promise((r) => setTimeout(r, failure.delayMs ?? 30_000));
      if (!res.writableEnded) req.socket.destroy();
      return;
    }
    if (failure?.mode === "error") {
      entry.outcome = "error:" + (failure.error ?? "INTERNAL_SERVER_ERROR");
      return fail(res, failure.error ?? "INTERNAL_SERVER_ERROR", "A failure the test asked for.");
    }

    if (req.headers.authorization !== `Bearer ${key}`) {
      entry.outcome = "error:FORBIDDEN";
      return fail(res, "FORBIDDEN", "The key is missing or wrong.");
    }
    // The header must be there; an empty value (no capabilities) is allowed, as the documentation says.
    if (req.headers["octo-capabilities"] === undefined) {
      entry.outcome = "error:BAD_REQUEST";
      return fail(res, "BAD_REQUEST", "Octo-Capabilities header is required.", { errorCode: "CAPABILITIES_REQUIRED" });
    }

    const answer = route(req.method, path, url, entry.body);
    entry.outcome = answer.status === 200 ? "ok" : "error:" + answer.body.error;
    if (failure?.mode === "drop") {
      // The supplier did the work; the answer is lost.
      entry.outcome = "dropped";
      req.socket.destroy();
      return;
    }
    send(res, answer.status, answer.body, answer.headers);
  }

  function route(method, path, url, body) {
    const ok = (b, headers) => ({ status: 200, body: b, headers });
    const no = (error, errorMessage) => ({ status: 400, body: { error, errorMessage } });
    let m;
    if (method === "GET" && path === "/products") {
      // Cursor pagination as documented: the opaque Octo-Next-Page value comes back as `page`; a numbered page is refused.
      const cursor = url.searchParams.get("page");
      if (url.searchParams.has("perPage") || (cursor !== null && /^\d+$/.test(cursor))) return no("BAD_REQUEST", "Numbered pages are no longer supported.");
      let start = 0;
      if (cursor !== null) {
        const m = /^p([0-9]+)$/.exec(Buffer.from(cursor, "base64url").toString("utf8"));
        if (!m) return no("BAD_REQUEST", "Unknown page cursor.");
        start = Number(m[1]);
      }
      const limit = Math.min(Number(url.searchParams.get("limit") ?? pageSize), 100, pageSize);
      const page = products.slice(start, start + limit).map(publicProduct);
      const headers = start + limit < products.length ? { "Octo-Next-Page": Buffer.from(`p${start + limit}`).toString("base64url") } : {};
      return ok(page, headers);
    }
    if (method === "GET" && (m = path.match(/^\/products\/([^/]+)$/))) {
      const p = products.find((x) => x.id === decodeURIComponent(m[1]));
      return p ? ok(publicProduct(p)) : no("INVALID_PRODUCT_ID", "Unknown product.");
    }
    if (method === "POST" && (path === "/availability" || path === "/availability/calendar")) {
      const found = findOption(body?.productId, body?.optionId);
      if (found.error) return no(found.error, "Unknown product or option.");
      if (!body.localDateStart || !body.localDateEnd) return no("BAD_REQUEST", "localDateStart and localDateEnd are required.");
      const slots = slotsFor(found.product, found.option, body.localDateStart, body.localDateEnd);
      if (path === "/availability") return ok(slots);
      const days = new Map();
      for (const s of slots) {
        const day = s.localDateTimeStart.slice(0, 10);
        const d = days.get(day) ?? { localDate: day, available: false, status: "SOLD_OUT", vacancies: 0, capacity: 0 };
        d.available ||= s.available;
        d.vacancies += s.vacancies ?? 0;
        d.capacity += s.capacity ?? 0;
        if (s.available) d.status = s.status === "FREESALE" ? "FREESALE" : d.status === "AVAILABLE" ? "AVAILABLE" : s.status;
        days.set(day, d);
      }
      return ok([...days.values()]);
    }
    if (method === "POST" && path === "/bookings") {
      if (!body?.uuid || bookings.has(body.uuid)) return no("INVALID_BOOKING_UUID", "The booking uuid was already used, missing or invalid");
      const found = findOption(body.productId, body.optionId);
      if (found.error) return no(found.error, "Unknown product or option.");
      const slot = slotsFor(found.product, found.option, body.availabilityId?.slice(0, 10), body.availabilityId?.slice(0, 10)).find(
        (s) => s.id === body.availabilityId,
      );
      if (!slot) return no("INVALID_AVAILABILITY_ID", "Unknown availability.");
      if (!slot.available) return no("UNPROCESSABLE_ENTITY", "The slot is sold out.");
      const units = new Set(found.option.units.map((u) => u.id));
      if (!Array.isArray(body.unitItems) || body.unitItems.length === 0 || body.unitItems.some((u) => !units.has(u.unitId)))
        return no("INVALID_UNIT_ID", "Unknown unit.");
      const created = now();
      const booking = {
        id: randomUUID(),
        uuid: body.uuid,
        testMode: true,
        resellerReference: body.resellerReference ?? null,
        supplierReference: "FAKE-" + body.uuid.slice(0, 8).toUpperCase(),
        status: "ON_HOLD",
        utcCreatedAt: created.toISOString(),
        utcUpdatedAt: created.toISOString(),
        utcExpiresAt: new Date(created.getTime() + (body.expirationMinutes ?? HOLD_MINUTES) * 60_000).toISOString(),
        utcConfirmedAt: null,
        productId: body.productId,
        optionId: body.optionId,
        availabilityId: body.availabilityId,
        cancellable: true,
        confirmable: true,
        cancellation: null,
        contact: { fullName: null, emailAddress: null, phoneNumber: null },
        notes: body.notes ?? null,
        unitItems: body.unitItems.map((u) => ({
          uuid: u.uuid ?? randomUUID(),
          unitId: u.unitId,
          resellerReference: u.resellerReference ?? null,
          supplierReference: null,
          status: "ON_HOLD",
        })),
      };
      bookings.set(booking.uuid, booking);
      return ok(view(booking));
    }
    if ((m = path.match(/^\/bookings\/([^/]+)(\/(confirm|cancel|extend))?$/))) {
      const booking = bookings.get(decodeURIComponent(m[1]));
      if (!booking) return no("INVALID_BOOKING_UUID", "The booking uuid was already used, missing or invalid");
      expireIfDue(booking);
      const action = m[3];
      const touch = (status) => {
        booking.status = status;
        booking.utcUpdatedAt = now().toISOString();
        for (const u of booking.unitItems) u.status = status;
      };
      if (method === "GET" && !action) return ok(view(booking));
      if (method !== "POST" || !action) return no("BAD_REQUEST", "Unknown operation.");
      if (action === "confirm") {
        if (booking.status === "CONFIRMED") return ok(view(booking));
        if (booking.status !== "ON_HOLD") return no("UNPROCESSABLE_ENTITY", `A ${booking.status} booking cannot be confirmed.`);
        const contact = body?.contact ?? {};
        if (!contact.fullName || !contact.emailAddress) return no("BAD_REQUEST", "contact.fullName and contact.emailAddress are required.");
        booking.contact = { fullName: contact.fullName, emailAddress: contact.emailAddress, phoneNumber: contact.phoneNumber ?? null };
        booking.utcConfirmedAt = now().toISOString();
        booking.utcExpiresAt = null;
        booking.confirmable = false;
        touch("CONFIRMED");
        return ok(view(booking));
      }
      if (action === "cancel") {
        if (["CANCELLED", "EXPIRED"].includes(booking.status)) return ok(view(booking));
        booking.cancellation = { refund: "NONE", reason: body?.reason ?? null, utcCancelledAt: now().toISOString() };
        booking.cancellable = false;
        booking.confirmable = false;
        // The sandbox: a hold that is cancelled reads EXPIRED, a confirmed booking CANCELLED.
        touch(booking.status === "ON_HOLD" ? "EXPIRED" : "CANCELLED");
        return ok(view(booking));
      }
      if (action === "extend") {
        if (booking.status !== "ON_HOLD") return no("UNPROCESSABLE_ENTITY", `A ${booking.status} booking cannot be extended.`);
        booking.utcExpiresAt = new Date(now().getTime() + (body?.expirationMinutes ?? HOLD_MINUTES) * 60_000).toISOString();
        booking.utcUpdatedAt = now().toISOString();
        return ok(view(booking));
      }
    }
    return { status: 404, body: { error: "NOT_FOUND", errorMessage: `No route for ${method} ${path}.` } };
  }

  function expireIfDue(booking) {
    if (booking.status === "ON_HOLD" && booking.utcExpiresAt && new Date(booking.utcExpiresAt) <= now()) {
      booking.status = "EXPIRED";
      booking.confirmable = false;
      for (const u of booking.unitItems) u.status = "EXPIRED";
    }
  }

  function takeFailure(method, path) {
    const i = failures.findIndex((f) => (!f.method || f.method === method) && new RegExp(f.path ?? ".*").test(path));
    if (i < 0) return null;
    const f = failures[i];
    if (--f.times <= 0) failures.splice(i, 1);
    return f;
  }

  function control(req, res, path, body) {
    const input = body ? safeJson(body) : {};
    if (req.method === "POST" && path === "/__fake/reset") {
      bookings = new Map();
      log = [];
      failures = [];
      products = structuredClone(seedProducts);
      return send(res, 200, { reset: true });
    }
    // The log, optionally only the requests of one method and path (?method=POST&path=/bookings): always an array.
    if (req.method === "GET" && path === "/__fake/log") {
      const q = new URL(req.url, "http://fake").searchParams;
      return send(res, 200, log.filter((e) => (!q.get("method") || e.method === q.get("method")) && (!q.get("path") || e.path === q.get("path"))));
    }
    // Counts for the checks every suite makes: requests without the right key, without the capabilities header, without Octo-Env.
    if (req.method === "GET" && path === "/__fake/log/summary") {
      return send(res, 200, {
        total: log.length,
        wrongKey: log.filter((e) => e.headers.authorization !== "Bearer <key>").length,
        noCapabilities: log.filter((e) => e.headers["octo-capabilities"] === null).length,
        noTestMode: log.filter((e) => e.headers["octo-env"] !== "test").length,
      });
    }
    if (req.method === "POST" && path === "/__fake/fail") {
      const f = { times: 1, ...input };
      if (!["error", "timeout", "drop"].includes(f.mode)) return send(res, 400, { error: "mode is error, timeout or drop" });
      failures.push(f);
      return send(res, 200, { queued: f });
    }
    let m;
    if (req.method === "POST" && (m = path.match(/^\/__fake\/expire\/([^/]+)$/))) {
      const b = bookings.get(decodeURIComponent(m[1]));
      if (!b) return send(res, 404, { error: "no such booking" });
      b.utcExpiresAt = new Date(now().getTime() - 1000).toISOString();
      expireIfDue(b);
      return send(res, 200, view(b));
    }
    if (req.method === "POST" && path === "/__fake/products") {
      // Change the catalogue (a product renamed, one removed, one added) to test the sync.
      products = input.products ?? products;
      return send(res, 200, { products: products.length });
    }
    if (req.method === "GET" && path === "/__fake/bookings") return send(res, 200, [...bookings.values()].map(view));
    return send(res, 404, { error: "unknown control endpoint" });
  }

  return http.createServer((req, res) => {
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => {
      handle(req, res, chunks.length ? Buffer.concat(chunks).toString("utf8") : "").catch((e) => {
        if (!res.headersSent) send(res, 500, { error: "FAKE_BROKEN", errorMessage: String(e) });
      });
    });
  });
}

function safeJson(text) {
  try {
    return JSON.parse(text);
  } catch {
    return { unparsed: text };
  }
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const i = process.argv.indexOf("--port");
  const port = Number(i > 0 ? process.argv[i + 1] : process.env.PORT ?? 8099);
  createFake({ key: process.env.FAKE_KEY ?? "fake-key", pageSize: Number(process.env.PAGE_SIZE ?? 100) }).listen(port, "127.0.0.1", () =>
    console.log(`fake OCTO supplier on http://127.0.0.1:${port}`),
  );
}
