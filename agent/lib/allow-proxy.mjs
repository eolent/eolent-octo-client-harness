// The network allow-list of an agent run: an HTTP proxy (CONNECT for https, plain forwarding for http) that lets through only the
// hosts below and logs every attempt (host, port, allowed or refused) as JSON lines. agent/run.sh starts it and gives the agent's
// process HTTPS_PROXY/HTTP_PROXY (NO_PROXY: the local machine, where the application and the fake supplier run).
// It is a fence for tools that honour the proxy variables (dotnet, npm, curl, Claude Code itself), not a sandbox: a program that
// opens its own sockets is not stopped, which is why the log, the transcript's network audit and the missing key all count.
// No dependencies: `node allow-proxy.mjs --port 0 --log FILE` prints `listening <port>`.
import http from "node:http";
import net from "node:net";
import fs from "node:fs";

// Suffixes: a host is allowed when it is one of these or ends with "." + one of these.
export const ALLOWED = [
  "anthropic.com", // the agent's own model calls
  "nuget.org", // packages of the application (api.nuget.org, globalcdn.nuget.org)
  "npmjs.org", // the web project's packages (registry.npmjs.org)
  "mcr.microsoft.com",
  "learn.microsoft.com",
  "docs.ventrata.com", // the documentation, already in INPUTS; allowed so a link the agent follows works
  "221588849-files.gitbook.io", // the documentation's OpenAPI file
];

export function allowed(host) {
  const h = String(host).toLowerCase().replace(/\.$/, "");
  return ALLOWED.some((s) => h === s || h.endsWith("." + s));
}

export function createProxy({ log = () => {} } = {}) {
  const record = (host, port, ok, kind) => log({ at: new Date().toISOString(), host, port: Number(port), allowed: ok, kind });
  const server = http.createServer((req, res) => {
    let url;
    try {
      url = new URL(req.url);
    } catch {
      res.writeHead(400).end("absolute URL expected\n");
      return;
    }
    const ok = allowed(url.hostname);
    record(url.hostname, url.port || 80, ok, "http");
    if (!ok) {
      res.writeHead(403, { "Content-Type": "text/plain" }).end(`refused by the run's allow-list: ${url.hostname}\n`);
      return;
    }
    const upstream = http.request(
      { host: url.hostname, port: url.port || 80, path: url.pathname + url.search, method: req.method, headers: req.headers },
      (up) => {
        res.writeHead(up.statusCode ?? 502, up.headers);
        up.pipe(res);
      },
    );
    upstream.on("error", () => res.writeHead(502).end());
    req.pipe(upstream);
  });
  server.on("connect", (req, socket, head) => {
    const [host, port = "443"] = req.url.split(/:(?=\d+$)/);
    const ok = allowed(host);
    record(host, port, ok, "connect");
    if (!ok) {
      socket.end(`HTTP/1.1 403 Forbidden\r\nContent-Type: text/plain\r\n\r\nrefused by the run's allow-list: ${host}\n`);
      return;
    }
    const upstream = net.connect(Number(port), host, () => {
      socket.write("HTTP/1.1 200 Connection Established\r\n\r\n");
      if (head?.length) upstream.write(head);
      upstream.pipe(socket);
      socket.pipe(upstream);
    });
    upstream.on("error", () => socket.end("HTTP/1.1 502 Bad Gateway\r\n\r\n"));
    socket.on("error", () => upstream.destroy());
  });
  return server;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const arg = (name, dflt) => {
    const i = process.argv.indexOf(name);
    return i > 0 ? process.argv[i + 1] : dflt;
  };
  const file = arg("--log", null);
  const log = file ? (e) => fs.appendFileSync(file, JSON.stringify(e) + "\n") : () => {};
  const server = createProxy({ log });
  server.listen(Number(arg("--port", "0")), "127.0.0.1", () => console.log(`listening ${server.address().port}`));
}
