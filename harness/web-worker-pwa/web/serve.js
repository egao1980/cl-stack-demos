// Server of the demo, on 127.0.0.1 only: the built site, and the document the application
// asks for. Every request for it gets a new edition, so a refresh is seen.
//   node serve.js SITE_DIR [PORT]
'use strict';
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');

const TYPES = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.wasm': 'application/wasm',
  '.png': 'image/png', '.webmanifest': 'application/manifest+json',
};
const DEPARTURES = [['10:05', 'Porto'], ['10:20', 'Faro'], ['10:35', '\u00c9vora'], ['10:50', 'Coimbra'], ['11:05', 'Braga']];
let edition = 0;

function departures(issued = new Date().toLocaleTimeString('en-GB')) {
  edition++;
  return JSON.stringify({
    edition,
    issued,
    departures: DEPARTURES.map(([time, to], i) => ({ time, to, platform: `platform ${(i * 3 + edition) % 8 + 1}` })),
  });
}

// The packed copy of a file when there is one and the browser takes it, as a static host
// would; 304 and no body when the browser has the file already.
function start(site, port) {
  const log = [];
  const server = http.createServer((request, response) => {
    const name = decodeURIComponent(new URL(request.url, 'http://x').pathname).replace(/^\/+/, '') || 'index.html';
    const answer = (status, headers, body = '') => {
      response.writeHead(status, headers).end(body);
      log.push({ name, status, bytes: body.length });
    };
    if (name === 'api/departures.json') {
      // As GitHub Pages does: the browser may answer the next request itself for ten minutes,
      // unless the application asks otherwise.
      answer(200, { 'Content-Type': 'application/json', 'Cache-Control': 'max-age=600' }, Buffer.from(departures()));
      return;
    }
    const file = path.join(site, name);
    if (!file.startsWith(site) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
      answer(404, {}, 'not found');
      return;
    }
    let body = fs.readFileSync(file);
    const headers = {
      'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream',
      'Cache-Control': 'no-cache',
      ETag: `"${createHash('sha256').update(body).digest('hex').slice(0, 16)}"`,
    };
    if (request.headers['if-none-match'] === headers.ETag) {
      answer(304, headers);
      return;
    }
    const packed = path.join(`${site}.packed`, `${name}.br`);
    if (/\bbr\b/.test(request.headers['accept-encoding'] ?? '') && fs.existsSync(packed)) {
      body = fs.readFileSync(packed);
      headers['Content-Encoding'] = 'br';
    }
    answer(200, headers, body);
  });
  return new Promise((resolve, reject) => {
    server.on('error', reject);
    server.listen(port, '127.0.0.1', () => resolve({
      log,
      port: server.address().port,
      stop: () => new Promise((stopped) => { server.close(stopped); server.closeAllConnections(); }),
    }));
  });
}

module.exports = { start, departures };

if (require.main === module) {
  const site = path.resolve(process.argv[2] || 'work/out/site');
  start(site, Number(process.argv[3] || 8495)).then(({ port }) => console.log(`http://127.0.0.1:${port}/`));
}
