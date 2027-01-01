// Serve a directory below /site/ on 127.0.0.1 as GitHub Pages would. Used by check-static.js
// and check-update.js.
'use strict';
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const zlib = require('node:zlib');
const { createHash } = require('node:crypto');

const BASE = '/site/';

// What GitHub Pages does (read off its answers, 2026-12-31): gzip for the types it knows,
// ten minutes in the browser's cache, 304 for a known ETag, everything else as it is.
const PACKED = { '.html': 'text/html; charset=utf-8', '.js': 'application/javascript; charset=utf-8', '.css': 'text/css',
  '.wasm': 'application/wasm', '.webmanifest': 'application/manifest+json', '.json': 'application/json; charset=utf-8' };
const PLAIN = { '.png': 'image/png', '.svg': 'image/svg+xml', '.gz': 'application/gzip' };
function serve(directory, port = 0) {
  const log = [];
  const server = http.createServer((request, response) => {
    const name = decodeURIComponent(new URL(request.url, 'http://x').pathname);
    let file = path.join(directory, name.slice(BASE.length));
    if (name.endsWith('/')) file = path.join(file, 'index.html');
    const answer = (status, headers, body = '') => { response.writeHead(status, headers).end(body); log.push({ name, status, bytes: body.length }); };
    if (!name.startsWith(BASE) || !file.startsWith(directory) || !fs.existsSync(file) || !fs.statSync(file).isFile()) return answer(404, {}, 'not found');
    let body = fs.readFileSync(file);
    const type = path.extname(file);
    const headers = { 'Content-Type': PACKED[type] ?? PLAIN[type] ?? 'application/octet-stream', 'Cache-Control': 'max-age=600',
      ETag: `"${createHash('sha256').update(body).digest('hex').slice(0, 16)}"` };
    if (request.headers['if-none-match'] === headers.ETag) return answer(304, headers);
    if (type in PACKED) { body = zlib.gzipSync(body); headers['Content-Encoding'] = 'gzip'; }
    return answer(200, headers, body);
  });
  return new Promise((resolve) => server.listen(port, '127.0.0.1', () => resolve({ log, port: server.address().port, origin: `http://127.0.0.1:${server.address().port}`,
    stop: () => new Promise((stopped) => { server.close(stopped); server.closeAllConnections(); }) })));
}

module.exports = { BASE, serve };
