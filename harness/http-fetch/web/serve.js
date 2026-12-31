// Server of the demo, on 127.0.0.1 only: the built site and its API on PORT, and on
// PORT + 1 the same API as another origin, which allows no other page (no CORS headers).
//   node serve.js SITE_DIR [PORT]
'use strict';
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');

const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.wasm': 'application/wasm' };
const FORECAST = { city: 'Lisbon', days: [{ day: 'today', high: 17, sky: 'rain' }, { day: 'tomorrow', high: 19, sky: 'clear' }] };
const DEPARTURES = ['10:05 Porto, platform 2', '10:20 Faro, platform 7', '10:35 \u00c9vora, platform 1',
  '10:50 Coimbra, platform 4', '11:05 Braga, platform 2'];
// 8 MiB that are not text. The Lisp application knows the pattern (map-octet).
const MAP = Uint8Array.from({ length: 8 * 2 ** 20 }, (_, i) => i ^ (i >> 8) ^ (i >> 16));

function api(name, response) {
  if (name === 'api/forecast.json') {
    response.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(FORECAST));
  } else if (name === 'api/map.bin') {
    response.writeHead(200, { 'Content-Type': 'application/octet-stream', 'Cache-Control': 'no-store' }).end(MAP);
  } else if (name === 'api/departures') { // a line every 700 ms
    response.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-cache' });
    const lines = [...DEPARTURES];
    const next = () => {
      if (lines.length === 0) response.end();
      else response.write(lines.shift() + '\n');
    };
    next();
    const timer = setInterval(next, 700);
    response.on('close', () => clearInterval(timer));
  } else {
    return false;
  }
  return true;
}

function start(site, port) {
  const log = [];
  const page = http.createServer((request, response) => {
    const name = decodeURIComponent(new URL(request.url, 'http://x').pathname).replace(/^\/+/, '') || 'index.html';
    if (api(name, response)) return;
    const file = path.join(site, name);
    if (!file.startsWith(site) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
      response.writeHead(404).end('not found');
      log.push({ name, status: 404 });
      return;
    }
    // The packed copy when the browser takes it, as a static host would.
    const headers = { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' };
    const packed = path.join(`${site}.packed`, `${name}.br`);
    let body = fs.readFileSync(file);
    const raw = body.length;
    if (/\bbr\b/.test(request.headers['accept-encoding'] ?? '') && fs.existsSync(packed)) {
      body = fs.readFileSync(packed);
      headers['Content-Encoding'] = 'br';
    }
    response.writeHead(200, headers).end(body);
    log.push({ name, status: 200, bytes: body.length, raw });
  });
  const other = http.createServer((request, response) => {
    if (!api(new URL(request.url, 'http://x').pathname.slice(1), response)) response.writeHead(404).end();
  });
  const listen = (server, at) => new Promise((resolve, reject) => {
    server.on('error', reject);
    server.listen(at, '127.0.0.1', () => resolve(server.address().port));
  });
  return listen(page, port).then(async (pagePort) => {
    await listen(other, pagePort + 1);
    return {
      log,
      port: pagePort,
      close: () => [page, other].forEach((server) => { server.closeAllConnections(); server.close(); }),
    };
  });
}

module.exports = { start };

if (require.main === module) {
  const site = path.resolve(process.argv[2] || 'work/out/site');
  start(site, Number(process.argv[3] || 8490)).then(({ port }) =>
    console.log(`the page: http://127.0.0.1:${port}/   the other origin: http://127.0.0.1:${port + 1}/`));
}
