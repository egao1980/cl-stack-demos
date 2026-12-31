// Make a copy of the built site for a host that only serves files, such as GitHub Pages:
//   node static-host.js SITE_DIR TARGET_DIR
//
//   - the world is packed as app.mir.gz and unpacked by worker.js: such a host sends a file
//     of a type it does not know uncompressed;
//   - api/departures.json is a file. It is always the same edition, and the page says so;
//   - the service worker's list and build id are made again for these files.
//
// All addresses are relative, so TARGET_DIR can be served from any directory of the host.
'use strict';
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { departures } = require('./serve.js');

const DEMO = 'https://github.com/egao1980/cl-stack-demos/tree/main/harness/web-worker-pwa';
const NOTE = `<section id="host">
<p><strong>What you are seeing.</strong> The program behind this page, its user interface included, is a Common Lisp image in a web worker. It fetched the board from this site and stored it in your browser. The departures are invented.</p>
<p><strong>This site only serves files, so the board is always edition 1.</strong> Refresh fetches the document again and gets the same one. (With the demo's own server every answer is a new edition.) What does change is the line below the edition:</p>
<ul>
<li>Reload the page: it shows the copy stored in this browser, and does not ask for the board.</li>
<li>Turn the network off and reload: the application still starts, from its service worker's cache. Refresh then shows the condition that Lisp got.</li>
</ul>
<p><a href="${DEMO}">Source, and the version with a server</a> · <a href="../posts/lisp-in-a-web-worker.html">The post about it</a></p>
</section>
`;

const [site, target] = process.argv.slice(2, 4).map((name) => path.resolve(name));
const file = (name) => path.join(target, name);

function change(name, from, to) {
  const before = fs.readFileSync(file(name), 'utf8');
  if (!before.includes(from)) throw new Error(`${name} has no ${from}`);
  fs.writeFileSync(file(name), before.replace(from, () => to));
}

fs.rmSync(target, { recursive: true, force: true });
fs.cpSync(site, target, { recursive: true });

fs.writeFileSync(file('app.mir.gz'), zlib.gzipSync(fs.readFileSync(file('app.mir')), { level: 9 }));
fs.rmSync(file('app.mir'));
change('worker.js', "const WORLD = 'app.mir';", "const WORLD = 'app.mir.gz';");
change('index.html', '<p id="stats">', `${NOTE}<p id="stats">`);

// The service worker keeps every file but itself and the document.
const names = fs.readdirSync(target, { recursive: true, withFileTypes: true })
  .filter((entry) => entry.isFile() && entry.name !== 'sw.js')
  .map((entry) => path.relative(target, path.join(entry.parentPath ?? entry.path, entry.name)).replaceAll('\\', '/'))
  .sort();
const hash = createHash('sha256');
for (const name of names) hash.update(fs.readFileSync(file(name)));
fs.writeFileSync(file('sw.js'), fs.readFileSync(path.join(__dirname, 'sw.js'), 'utf8').replaceAll('\r\n', '\n')
  .replace('BUILD_ID`', () => `${hash.digest('hex').slice(0, 12)}\``)
  .replace('APP_FILES]', () => `${names.map((name) => `'${name}'`).join(',')}]`));

fs.mkdirSync(file('api'));
fs.writeFileSync(file('api/departures.json'), departures(`${new Date().toISOString().slice(0, 16).replace('T', ' ')} UTC`) + '\n');
console.log(`${target}: ${names.length + 2} files`);
