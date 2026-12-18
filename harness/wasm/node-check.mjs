// Load demo.wasm in Node (V8), call its exports, list its custom sections.
import { readFile } from 'node:fs/promises';
const bytes = await readFile(new URL('./demo.wasm', import.meta.url));
const mod = new WebAssembly.Module(bytes);
const { exports } = new WebAssembly.Instance(mod);
console.log(`node ${process.version}: add(2, 3) = ${exports.add(2, 3)}, fac(20) = ${exports.fac(20n)}`);
console.log('custom sections:', ['name', 'cl-stack.comments']
  .map(n => `${n} (${WebAssembly.Module.customSections(mod, n).length})`).join(', '));
console.log('greeting:', new TextDecoder().decode(new Uint8Array(exports.mem.buffer, 16, 11)));
