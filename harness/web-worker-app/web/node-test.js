// The site's files under Node.js: the VM for a web worker, the world, the JavaScript
// modules, without a browser. Then two known defects, on the real bridge.
//   node node-test.js SITE_DIR PROBES.mir
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const [site, probes] = process.argv.slice(2).map((name) => path.resolve(name));
const createMiser = require(path.join(site, 'miser-worker.js'));
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
let failed = 0;

async function check(name, test) {
  try {
    const note = await test();
    console.log(`  ok   ${name}${note ? ': ' + note : ''}`);
  } catch (error) {
    failed++;
    console.log(`  FAIL ${name}\n${error.stack}`);
  }
}

async function load(world, config) {
  globalThis.importScripts = (...files) => files.forEach((file) => {
    delete require.cache[path.join(site, file)];
    require(path.join(site, file));
  });
  importScripts('js/modules.js');
  const records = [];
  const results = []; // the messages with later results, and Lisp's answers
  const late = []; // the answers of operations that waited
  let title = 'Shop';
  webWorkerHost.config = config;
  webWorkerHost.postAnswer = (text) => late.push(JSON.parse(text));
  webWorkerHost.postRecord = (record) => records.push(record);
  for (const method of ['debug', 'info', 'warn', 'error']) console[method] = () => {}; // the records are checked instead
  jsBridge.register('page.title', () => title);
  jsBridge.register('page.setTitle', (text) => { title = text; return null; });
  jsBridge.register('shop.price', async (item) => {
    await sleep(40);
    if (item !== 'tea') throw new RangeError(`no price for ${item}`);
    return '3.50';
  });
  const miser = jsBridge.attach(await createMiser({ hostFunctions: jsBridge.hostFunctions }));
  miser.FS.writeFile('/app.toml', fs.readFileSync(path.join(site, 'app.toml')));
  miser.boot(fs.readFileSync(world));
  const octets = miser.call('web-worker-app:start', '/app.toml');
  const entry = (text) => miser.call('web-worker-app:entry', text);
  jsBridge.connect((text) => results.push([JSON.parse(text), JSON.parse(entry(text))]));
  const post = (id, name, args) => entry(JSON.stringify({ kind: 'call', id, op: name, args }));
  const op = (name, args) => JSON.parse(post(1, name, args));
  return { miser, octets, entry, post, op, records, results, late, title: () => title };
}

(async () => {
  console.log('the site under Node.js, app.mir');
  const { octets, op, post, entry, records, results, late, title } = await load(path.join(site, 'app.mir'), { greeting: 'Bonjour' });
  await check('octets cross the bridge through the memory of the VM', () => assert.equal(octets, 'native'));
  await check('greet: the page\'s configuration wins', () => {
    assert.deepEqual(op('greet', { name: 'Ada' }), { id: 1, ok: true, value: 'Bonjour, Ada!' });
  });
  await check('title: Lisp calls JavaScript, and logs', () => {
    assert.equal(op('title', 'Shop (1)').value, 'Shop');
    assert.equal(title(), 'Shop (1)');
    assert.deepEqual(records.pop(), { level: 'info', logger: 'shop', msg: 'title changed', fields: { from: 'Shop', to: 'Shop (1)' }, page: true });
  });
  await check('remind: answered at once, the timer is a later message', async () => {
    assert.equal(op('remind', { text: 'tea', seconds: 0.05 }).value, 'set');
    assert.deepEqual(results, []);
    await sleep(120);
    assert.equal(results.length, 1);
    assert.deepEqual(results[0][1], { ok: true });
    assert.equal(records.pop().msg, 'tea');
  });
  await check('order, refund, no message: failures with the condition\'s name', () => {
    assert.deepEqual(op('order', { item: 'tea' }).error, { name: 'SIMPLE-ERROR', message: 'no stock for tea' });
    assert.equal(op('refund').error.name, 'UNKNOWN-OPERATION');
    assert.equal(JSON.parse(entry('not json')).error.name, 'BAD-MESSAGE');
  });
  const answered = async (count) => {
    for (let i = 0; late.length < count && i < 400; i++) await sleep(5);
    return late.splice(0);
  };
  await check('price waits for JavaScript, greet after it keeps its turn', async () => {
    assert.deepEqual([post(1, 'price', 'tea'), post(2, 'greet', { name: 'Ada' })], ['', '']);
    assert.deepEqual(await answered(2), [{ id: 1, ok: true, value: 'tea costs 3.50' }, { id: 2, ok: true, value: 'Bonjour, Ada!' }]);
  });
  await check('stocktake is independent: greet passes it', async () => {
    assert.equal(post(1, 'stocktake', 0.3), '');
    assert.equal(JSON.parse(post(2, 'greet', { name: 'Ada' })).id, 2);
    assert.deepEqual(await answered(1), [{ id: 1, ok: true, value: 'all counted' }]);
  });
  await check('a failure can be late too', async () => {
    assert.equal(post(1, 'price', 'saffron'), '');
    assert.equal((await answered(1))[0].error.name, 'JS-CALL-ERROR');
    assert.deepEqual(jsBridge.openCalls(), []);
  });

  console.log('without a configuration from the page');
  const plain = await load(path.join(site, 'app.mir'), {});
  await check('greet: app.toml\'s value', () => assert.equal(plain.op('greet', { name: 'Ada' }).value, 'Hello, Ada!'));

  console.log('known defects on the real bridge');
  const probe = await load(probes, {});
  await check('js-bridge-protocol#2, a canceled timer whose bridge came from use-value', async () => {
    const pending = probe.miser.call('web-worker-probes:canceled-timer', '50');
    const open = jsBridge.openCalls().length;
    await sleep(120);
    return `after cancel ${pending} pending in Lisp, ${open} open in JavaScript; ` +
      `the result still came: ${JSON.stringify(probe.results)}; open now ${jsBridge.openCalls().length}`;
  });
  await check('cl-stack-config#22, an empty :environ', () => {
    const [environment, plainCall, facade] = probe.miser.call('web-worker-probes:empty-environ', '/app.toml').split('|');
    return `the VM's environment has "${environment}"; :environ nil gives "${plainCall}", with :env nil "${facade}"`;
  });
  console.log(failed ? `${failed} FAILED` : 'all passed');
  process.exitCode = failed ? 1 : 0;
})();
