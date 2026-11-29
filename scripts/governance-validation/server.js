"use strict";
const fs = require("node:fs");
const path = require("node:path");
const http = require("node:http");
const https = require("node:https");

const [root, certFile, keyFile, portsFile] = process.argv.slice(2);
if (!root || !certFile || !keyFile || !portsFile) {
  process.stderr.write("usage: node server.js ROOT CERT KEY PORTS_FILE\n");
  process.exit(64);
}
const base = path.resolve(root);

function serve(req, res) {
  let file;
  let found;
  try {
    file = path.resolve(base, "." + decodeURIComponent(new URL(req.url, "http://127.0.0.1").pathname));
    found = file.startsWith(base + path.sep) && fs.statSync(file, { throwIfNoEntry: false })?.isFile();
  } catch {
    res.writeHead(400).end("bad request\n");
    return;
  }
  if (!found) {
    res.writeHead(404).end("not found\n");
    return;
  }
  const type = file.endsWith(".html") ? "text/html; charset=utf-8" : "text/plain; charset=utf-8";
  res.writeHead(200, { "content-type": type });
  fs.createReadStream(file).on("error", () => res.destroy()).pipe(res);
}

const plain = http.createServer(serve);
const secure = https.createServer({ cert: fs.readFileSync(certFile), key: fs.readFileSync(keyFile) }, serve);
plain.listen(0, "127.0.0.1", () => {
  secure.listen(0, "127.0.0.1", () => {
    fs.writeFileSync(portsFile + ".tmp", JSON.stringify({ http: plain.address().port, https: secure.address().port }) + "\n");
    fs.renameSync(portsFile + ".tmp", portsFile);
  });
});
