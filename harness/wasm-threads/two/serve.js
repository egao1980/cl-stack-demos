// Static server for the built site, on 127.0.0.1 only.
//   node serve.js SITE_DIR [PORT] [--isolate]
// --isolate sends the two headers that make a page cross-origin isolated
// (Cross-Origin-Opener-Policy: same-origin, Cross-Origin-Embedder-Policy:
// require-corp), which the pthreads VM needs. Without it the server behaves
// like a plain static host such as GitHub Pages. measure.js requires this file.
const fs = require('fs');
const http = require('http');
const path = require('path');

const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.wasm': 'application/wasm', '.mir': 'application/octet-stream' };

function start(site, port, isolate) {
  const server = http.createServer((request, response) => {
    const name = decodeURIComponent(new URL(request.url, 'http://x').pathname).replace(/^\/+/, '') || 'index.html';
    const file = path.join(site, name);
    if (!file.startsWith(site) || !fs.existsSync(file) || !fs.statSync(file).isFile()) { response.writeHead(404).end('not found'); return; }
    const headers = { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' };
    if (isolate) Object.assign(headers, { 'Cross-Origin-Opener-Policy': 'same-origin', 'Cross-Origin-Embedder-Policy': 'require-corp' });
    response.writeHead(200, headers).end(fs.readFileSync(file));
  });
  return new Promise((resolve) => server.listen(port, '127.0.0.1', () => resolve(server)));
}

module.exports = { start };

if (require.main === module) {
  const args = process.argv.slice(2).filter((a) => a !== '--isolate');
  const isolate = process.argv.includes('--isolate');
  const site = path.resolve(args[0] || 'work/out/site');
  if (!fs.existsSync(path.join(site, 'miser.wasm'))) {
    console.error(`${site} has no built site: run build.ps1 first`);
    process.exit(1);
  }
  start(site, Number(args[1] || (isolate ? 8475 : 8474)), isolate).then((server) => {
    const base = `http://127.0.0.1:${server.address().port}/`;
    console.log(`serving ${site} at ${base}` + (isolate ? ` (cross-origin isolated); the pthreads VM: ${base}?vm=miser-pthread.js` : ' (plain static host)'));
  });
}
