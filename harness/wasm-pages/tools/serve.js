// Static server for the built site, on 127.0.0.1 only.
//   node serve.js SITE_DIR [PORT]      (a path that ends in / is its index.html)
// Serves the packed copy of a file (SITE_DIR.packed/NAME.br, else .gz) when the
// browser accepts it, so transfer sizes are those of a real static host. `log` records one
// entry per request; measure.js requires this file and reads it.
const http = require('http');
const fs = require('fs');
const path = require('path');

const TYPES = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.wasm': 'application/wasm',
  '.mir': 'application/octet-stream', '.webmanifest': 'application/manifest+json', '.svg': 'image/svg+xml',
};

function start(site, port) {
  const log = [];
  const server = http.createServer((request, response) => {
    let name = decodeURIComponent(new URL(request.url, 'http://x').pathname).replace(/^\/+/, '');
    if (name === '' || name.endsWith('/')) name += 'index.html';
    const file = path.join(site, name);
    if (!file.startsWith(site) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
      response.writeHead(404).end('not found');
      log.push({ name, status: 404, bytes: 0 });
      return;
    }
    const headers = { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' };
    let body = fs.readFileSync(file);
    const raw = body.length;
    const accepted = request.headers['accept-encoding'] || '';
    for (const [encoding, extension] of [['br', '.br'], ['gzip', '.gz']]) {
      const compressed = path.join(site + '.packed', name + extension);
      if (new RegExp('\\b' + encoding + '\\b').test(accepted) && fs.existsSync(compressed)) {
        body = fs.readFileSync(compressed);
        headers['Content-Encoding'] = encoding;
        break;
      }
    }
    headers['Content-Length'] = body.length;
    response.writeHead(200, headers).end(body);
    log.push({ name, status: 200, bytes: body.length, raw });
  });
  return new Promise((resolve) => server.listen(port, '127.0.0.1', () => resolve({ server, log, port: server.address().port })));
}

module.exports = { start };

if (require.main === module) {
  const site = path.resolve(process.argv[2] || 'site');
  start(site, Number(process.argv[3] || 8473)).then(({ port }) => console.log(`serving ${site} at http://127.0.0.1:${port}/`));
}
