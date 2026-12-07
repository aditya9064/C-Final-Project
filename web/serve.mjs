import { createReadStream, createWriteStream } from "node:fs";
import { rename, stat } from "node:fs/promises";
import http from "node:http";
import net from "node:net";
import { pipeline } from "node:stream/promises";
import { createGzip } from "node:zlib";
import path from "node:path";
import { fileURLToPath } from "node:url";

const web = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(process.env.FIRETEAM_WEB_ROOT ?? path.join(web, "../build-web"));
const lobbyFiles = new Map([["/", "lobby.html"], ["/lobby.js","lobby.js"], ["/lobby.css","lobby.css"], ["/strike-yard.webp","strike-yard.webp"]]);
for (const name of ["laptop.html", "laptop.js", "laptop-renderer.js", "laptop.css", "laptop-yard.json"]) {
  lobbyFiles.set("/" + name, name);
}
for (const sound of ["rifle", "hit", "reload"]) {
  lobbyFiles.set("/sound/" + sound + ".wav", "../godot/assets/audio/" + sound + ".wav");
}
const port = Number(process.env.PORT ?? 8080);
const matchPort = Number(process.env.FIRETEAM_MATCH_PORT ?? 28770);
const types = {
  ".wav": "audio/wav",
  ".json": "application/json",
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".wasm": "application/wasm",
  ".pck": "application/octet-stream",
  ".png": "image/png",
  ".webp": "image/webp",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
};

// Prepare once per export so simultaneous joins share the same compressed files.
const compressed = new Set(["index.wasm", "index.pck", "index.js"]);
await Promise.all([...compressed].map(async (name) => {
  const file = path.join(root, name);
  const gz = file + ".gz";
  const source = await stat(file);
  const existing = await stat(gz).catch(() => null);
  if (existing && existing.mtimeMs >= source.mtimeMs) return;
  const temp = gz + "." + process.pid;
  await pipeline(createReadStream(file), createGzip({ level: 6 }), createWriteStream(temp));
  await rename(temp, gz);
}));

const server = http.createServer(async (req, res) => {
  if (req.method !== "GET" && req.method !== "HEAD") {
    res.writeHead(405, { Allow: "GET, HEAD" }).end();
    return;
  }
  let pathname;
  try {
    pathname = decodeURIComponent(new URL(req.url, "http://localhost").pathname);
  } catch {
    res.writeHead(400).end("Invalid URL");
    return;
  }
  const lobbyFile = lobbyFiles.get(pathname);
  const file = lobbyFile ? path.join(web, lobbyFile) : path.resolve(root, "." + pathname);
  if (!lobbyFile && !file.startsWith(`${root}${path.sep}`)) {
    res.writeHead(403).end("Forbidden");
    return;
  }
  try {
    if (!lobbyFile && (!/^index(?:[.][a-z0-9-]+)+$/.test(path.relative(root, file)) || !(path.extname(file) in types))) {
      res.writeHead(404).end("Not found");
      return;
    }
    const gzip = compressed.has(path.basename(file)) &&
      /(?:^|,)[ ]*gzip(?:[ ]*[,;]|$)/i.test(req.headers["accept-encoding"] ?? "");
    const served = gzip ? file + ".gz" : file;
    const info = await stat(served);
    if (!info.isFile()) {
      res.writeHead(404).end("Not found");
      return;
    }
    const etag = `"${info.size.toString(16)}-${Math.trunc(info.mtimeMs).toString(16)}"`;
    res.setHeader("ETag", etag);
    res.setHeader("Cache-Control", "no-cache");
    res.setHeader("Vary", "Accept-Encoding");
    if (req.headers["if-none-match"] === etag) {
      res.writeHead(304).end();
      return;
    }
    res.writeHead(200, {
      "Content-Type": types[path.extname(file)] ?? "application/octet-stream",
      "Content-Length": info.size,
      ...(gzip ? { "Content-Encoding": "gzip" } : {}),
      "X-Content-Type-Options": "nosniff",
    });
    if (req.method === "HEAD") res.end();
    else createReadStream(served).on("error", (error) => {
      console.error("Failed to read exported file:", error.message);
      res.destroy(error);
    }).pipe(res);
  } catch (error) {
    if (error.code !== "ENOENT") console.error("Could not serve exported file:", error.message);
    res.writeHead(error.code === "ENOENT" ? 404 : 500).end("Could not serve file");
  }
});

server.on("upgrade", (req, socket, head) => {
  let origin;
  try {
    origin = new URL(req.headers.origin);
  } catch {
    socket.end("HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n");
    return;
  }
  if (req.url !== "/game" || origin.host !== req.headers.host ||
      !["http:", "https:"].includes(origin.protocol)) {
    socket.end("HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n");
    return;
  }
  const upstream = net.connect(matchPort, "127.0.0.1");
  upstream.on("connect", () => {
    const headers = [];
    for (let i = 0; i < req.rawHeaders.length; i += 2) {
      headers.push(`${req.rawHeaders[i]}: ${req.rawHeaders[i + 1]}`);
    }
    upstream.write(`GET /game HTTP/1.1\r\n${headers.join("\r\n")}\r\n\r\n`);
    if (head.length) upstream.write(head);
    socket.pipe(upstream).pipe(socket);
  });
  upstream.on("error", (error) => {
    console.error("Game host connection failed:", error.message);
    socket.destroy();
  });
  socket.on("error", (error) => {
    console.error("Browser connection failed:", error.message);
    upstream.destroy();
  });
  socket.on("close", () => upstream.destroy());
  upstream.on("close", () => socket.destroy());
});

const bindHost = process.env.FIRETEAM_BIND_HOST ?? "127.0.0.1";
server.listen(port, bindHost, () => {
  console.log(`Fireteam web server: http://${bindHost}:${port}`);
});
