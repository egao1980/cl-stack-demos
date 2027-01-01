// The site's files under Node.js: the VM for a web worker, the world, the JavaScript
// modules, without a browser. Node.js has no canvas: a context that writes down what it is
// told stands in, and its text is 6 wide a UTF-16 code unit. So this level shows that the
// worlds load, that canvas-protocol runs on the VM, and that Lisp's batches go through the
// real bridge and are read by the real js/html-canvas.js. It shows no pixel and no font.
//   node node-test.js SITE_DIR WHOLE.mir
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const [site, whole] = process.argv.slice(2).map((name) => path.resolve(name));
const createMiser = require(path.join(site, 'miser-worker.js'));
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
let failed = 0;
let passed = 0;

async function check(name, test) {
  try {
    const note = await test();
    passed++;
    console.log(`  ok   ${name}${note ? ': ' + note : ''}`);
  } catch (error) {
    failed++;
    console.log(`  FAIL ${name}\n${error.stack}`);
  }
}

// A canvas whose context remembers every call and every property that was set.
function fakeCanvas(width, height) {
  const calls = [];
  const state = {};
  const canvas = { width, height, calls };
  const answers = {
    measureText: (text) => ({ width: 6 * text.length, fontBoundingBoxAscent: 10, fontBoundingBoxDescent: 3 }),
    getTransform: () => ({ a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 }),
    createLinearGradient: () => ({ addColorStop() {} }),
    createRadialGradient: () => ({ addColorStop() {} }),
    getImageData: (x, y, w, h) => ({ width: w, height: h, data: new Uint8ClampedArray(4 * w * h) }),
  };
  const context = new Proxy(state, {
    get(target, key) {
      if (key === 'canvas') return canvas;
      if (key in target) return target[key];
      return (...args) => {
        calls.push([key, ...args]);
        return answers[key]?.(...args);
      };
    },
    set(target, key, value) {
      target[key] = value;
      calls.push([`${String(key)}=`, value]);
      return true;
    },
  });
  canvas.getContext = () => context;
  return canvas;
}

async function load(world) {
  globalThis.importScripts = (...files) => files.forEach((file) => {
    delete require.cache[path.join(site, file)];
    require(path.join(site, file));
  });
  importScripts('js/modules.js');
  for (const method of ['debug', 'info', 'warn', 'error']) console[method] = () => {};
  const notes = [];
  const batches = [];
  webWorkerHost.config = {};
  jsBridge.register('page.post', (note) => { notes.push(note); return null; });
  htmlCanvas.createCanvas = fakeCanvas;
  globalThis.ImageData ??= class { constructor(data, width, height) { Object.assign(this, { data, width, height }); } };
  const main = fakeCanvas(300, 150);
  htmlCanvas.attach('main', main, { pixelRatio: 2 });
  htmlCanvas.attachRemote('remote', (batch) => batches.push(batch), { width: 640, height: 360, pixelRatio: 1 });
  const miser = jsBridge.attach(await createMiser({ hostFunctions: jsBridge.hostFunctions }));
  miser.FS.writeFile('/app.toml', fs.readFileSync(path.join(site, 'app.toml')));
  miser.boot(fs.readFileSync(world));
  assert.equal(miser.call('web-worker-canvas:start', '/app.toml'), 'started');
  const entry = (text) => miser.call('web-worker-canvas:entry', text);
  jsBridge.connect(entry);
  const answer = (name, args = null) => JSON.parse(entry(JSON.stringify({ kind: 'call', id: 1, op: name, args })));
  const op = (name, args) => {
    const got = answer(name, args);
    assert.equal(got.ok, true, JSON.stringify(got));
    return got.value;
  };
  return { op, answer, main, notes, batches };
}

async function tests(name, world) {
  console.log(name);
  const { op, answer, main, notes, batches } = await load(world);
  const called = (method) => main.calls.filter(([key]) => key === method);

  await check('canvas-protocol on the VM: a chart, its bounds, the recording renderer, a frozen page', () => {
    const got = op('protocol');
    assert.equal(got.valid, true);
    assert.equal(got.recorded, got.operations);
    assert.ok(got.operations > 30 && got.frozen > 10000, JSON.stringify(got));
    assert.equal(got.bounds.length, 4);
    return `${got.operations} operations, bounds ${got.bounds.join(' ')}, a frozen page of ${got.frozen} characters`;
  });

  // The fixed measurer asks the image's Unicode backend for grapheme clusters. The pure
  // Lisp one, the only one on this VM, has none yet: a condition, not a wrong width.
  await check("canvas-protocol's fixed measurer: a width, or the condition", () => {
    const got = op('fixed', { text: 'hello' });
    if (got.refused) {
      assert.equal(got.refused, 'UNICODE-UNSUPPORTED');
      return `refused: ${got.message}`;
    }
    assert.equal(got.width, 25);
    return 'measures';
  });

  await check('the chart: one batch, drawn by js/html-canvas.js', () => {
    const operations = op('show', { canvas: 'main', width: 640, height: 360, scale: 2, points: 12 });
    assert.deepEqual([main.width, main.height], [1280, 720]);
    assert.deepEqual(called('scale')[0], ['scale', 2, 2]);
    const texts = called('fillText').map(([, text]) => text);
    assert.ok(texts.includes('Drawn by Lisp in a web worker'), texts.join('|'));
    for (const word of ['Supply', 'Demand', 'Stock', 'Hour', 'MW']) assert.ok(texts.includes(word), word);
    assert.ok(called('stroke').length >= 3 && called('fill').length >= 1 && called('rotate').length === 1);
    assert.equal(called('save').length, called('restore').length);
    return `${operations} operations, ${main.calls.length} calls of the context, ${texts.length} texts`;
  });

  await check('a text is laid out with the widths JavaScript measured', () => {
    const got = op('layout', { text: 'hello big world', size: 10, families: ['sans-serif'], width: 50 });
    assert.equal(got.font, '400 10px sans-serif');
    assert.deepEqual(got.lines.map((line) => [line.text, line.width, line.y]), [['hello', 30, 0], ['big', 18, 13], ['world', 30, 26]]);
    assert.deepEqual([got.width, got.height, got.baseline], [30, 39, 10]);
  });

  await check('a canvas that the page draws gets the batch', () => {
    const operations = op('show', { canvas: 'remote', width: 640, height: 360, scale: 1 });
    assert.equal(batches.length, 1);
    assert.deepEqual([batches[0].canvas, batches[0].scale, batches[0].clear, batches[0].ops.length], ['remote', 1, true, operations]);
    assert.equal(batches[0].ops[0][0], 'rect');
  });

  await check('a conformance case is drawn and judged on the VM', () => {
    const got = op('conformance', { canvas: 'main', from: 0, to: 1 });
    assert.equal(got.cases, 41);
    assert.equal(got.names.length, 1);
    assert.ok(got.failures.length > 0, 'pixels that are all zero cannot pass');
    return `${got.names[0]}: refused, as it must be with no pixels (${got.failures.length} probes)`;
  });

  await check('a text from right to left: the condition, and its restart', () => {
    const refused = answer('refused', { canvas: 'main' });
    assert.equal(refused.ok, false);
    assert.equal(refused.error.name, 'UNSUPPORTED-DRAW-OPERATION');
    const before = called('fillText').length;
    assert.equal(op('refused', { canvas: 'main', restart: true }), 1, 'the rectangle, without the text');
    assert.equal(called('fillText').length, before);
    return refused.error.message;
  });

  await check('pixels: an image goes out as octets, a read-back comes in', () => {
    op('picture', { width: 8, height: 4 });
    const made = [];
    const real = globalThis.ImageData;
    globalThis.ImageData = class { constructor(data) { made.push(...data); } };
    try { assert.equal(op('image', { name: 'small' }), 'small'); } finally { globalThis.ImageData = real; }
    assert.equal(made.length, 128);
    assert.deepEqual(made.slice(4 * 11, 4 * 12), [3, 1, 2, 255]);
    main.width = 30; main.height = 20;
    assert.equal(op('read-back', { canvas: 'main' }), 4 * 30 * 20);
    assert.equal(jsBridge.keptOctets(), 0);
    return '8 x 4 out, 30 x 20 in';
  });

  await check('no such canvas: the failure of JavaScript is a condition', () => {
    const got = answer('show', { canvas: 'nowhere' });
    assert.equal(got.ok, false);
    assert.equal(got.error.name, 'JS-CALL-ERROR');
    assert.match(got.error.message, /no canvas nowhere/);
    op('show', { canvas: 'main' });
    return got.error.message;
  });

  await check('frames are later messages; the page hears of each', async () => {
    assert.equal(op('animate', { on: true }), 0);
    await sleep(200);
    const frames = op('animate', { on: false });
    await sleep(60);
    assert.ok(frames >= 2, `${frames} frames`);
    assert.equal(op('animate', { on: false }), frames);
    assert.deepEqual(notes.filter((note) => note.frame).map((note) => note.frame), Array.from({ length: frames }, (_, i) => i + 1));
    return `${frames} frames in 200 ms, with setTimeout: Node.js has no requestAnimationFrame`;
  });

  await check('a font that cannot be loaded: the page is told', async () => {
    op('font', { family: 'Missing', url: 'fonts/missing.woff2' });
    await sleep(50);
    const told = notes.find((note) => note.fontError);
    assert.ok(told, JSON.stringify(notes.slice(-2)));
    return told.fontError;
  });
}

(async () => {
  await tests('the site under Node.js: app.mir, stripped', path.join(site, 'app.mir'));
  await tests('the same with the whole world', whole);
  console.log(failed ? `${failed} FAILED, ${passed} passed` : `all ${passed} passed`);
  process.exitCode = failed ? 1 : 0;
})();
