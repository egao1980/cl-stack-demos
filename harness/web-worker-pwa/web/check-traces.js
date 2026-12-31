// Fail if a file below DIR has a trace of the machine it was built on: the host name, the
// user name, the workspace or a home directory. A .gz file is unpacked first.
//   node check-traces.js DIR
'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const zlib = require('node:zlib');

const quote = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const names = [os.hostname(), os.userInfo().username].map((name) => `\\b${quote(name)}\\b`);
const traces = new RegExp([...names, 'cl-workspace', '[A-Z]:[\\\\/]+(Users|work)\\b', '/(home|Users)/(?!web_user)\\w'].join('|'), 'i');

const directory = path.resolve(process.argv[2]);
const files = fs.readdirSync(directory, { recursive: true }).map((name) => path.join(directory, name))
  .filter((name) => fs.statSync(name).isFile());
let found = 0;
for (const file of files) {
  const raw = fs.readFileSync(file);
  const match = traces.exec((file.endsWith('.gz') ? zlib.gunzipSync(raw) : raw).toString('latin1'));
  if (match) { found++; console.log(`${path.relative(directory, file)}: ${match[0]}`); }
}
console.log(found ? `${found} files name the build machine` : `no trace of the build machine in ${files.length} files`);
process.exit(found || files.length === 0 ? 1 : 0);
