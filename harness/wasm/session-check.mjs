// Load the saved session (session.wasm, or the file named) in Node (V8) and print its state.
import { readFile } from 'node:fs/promises';
const file = process.argv[2] ?? new URL('./session.wasm', import.meta.url);
const { instance } = await WebAssembly.instantiate(await readFile(file));
const e = instance.exports;
const octets = new Uint8Array(e.mem.buffer);
const log = new Int32Array(e.mem.buffer, 20, 2);
const text = new TextDecoder().decode(octets.subarray(1000, 1015));
console.log(`count=${e.count.value} total=${e.total.value} mode=${e.mode.value} log=${log.join(',')}`
  + ` text=${JSON.stringify(text)} pages=${e.mem.buffer.byteLength / 65536} at70000=${octets[70000]}`
  + ` note=${e.note.value === null ? 'null' : 'set'}`
  + ` via(2)=${e.via(2)} visit(10)=${e.visit(10)} average=${e.average()}`);
