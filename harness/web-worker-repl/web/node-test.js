// The packaged application under Node.js, before a browser sees it: the VM for a web worker,
// the world, the JavaScript of the systems, and ui-wire's view end as the page.
//   node web/node-test.js PACKAGE_DIR [IMAGE]
// With IMAGE, a world that the first run saved, only that one is checked. The first run does it.
'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const zlib = require('node:zlib');
const { check, until, failures } = require('../../web-worker-pwa/web/drive.js');

const site = path.resolve(process.argv[2]);
const image = process.argv[3];
const createMiser = require(path.join(site, 'miser-worker.js'));
const WireView = require(path.join(site, 'js/wire-view.js'));
globalThis.importScripts = (...files) => files.forEach((file) => require(path.join(site, file)));

(async () => {
  importScripts('js/modules.js');
  const said = []; // what Lisp tells the page beside the wire
  const view = new WireView({ minor: 2, principal: 'page', reports: [['change', 'value']] });
  let nextId = 1;
  let entry;
  const call = (op, args) => {
    const answer = entry(JSON.stringify({ kind: 'call', id: nextId++, op, args }));
    if (answer !== '' && !JSON.parse(answer).ok) console.log('  failed:', answer);
  };
  const channel = WireView.portChannel((text) => call('wire', text));
  const failed = [];
  jsBridge.register('page.post', (value) => {
    if (typeof value === 'string') channel.deliver(value); else said.push(value);
    return null;
  });
  webWorkerHost.config = {};
  webWorkerHost.postAnswer = (text) => { if (!JSON.parse(text).ok) failed.push(text); };
  const miser = jsBridge.attach(await createMiser({ hostFunctions: jsBridge.hostFunctions, print: console.log, printErr: console.error }));
  miser.boot(image ? fs.readFileSync(image) : zlib.gunzipSync(fs.readFileSync(path.join(site, 'app.mir.gz'))));
  console.log(`  ${miser.call('web-worker-repl:start', '')}`);
  entry = (text) => miser.call('web-worker-repl:entry', text);
  jsBridge.connect(entry);

  call('earlier-world', { history: ['(old)'], stopped: null, image: image ? { state: 'started', savedAt: 'now', bytes: 8300000 } : { state: 'none' } });
  view.connect(channel);
  const at = (...keys) => view.nodeAt(['main', ...keys]);
  const prop = (name, ...keys) => at(...keys)?.props.get(name);
  const settled = (what, test) => until(what, () => { view.pump(); return test(); }, 8000);
  await settled('the first tree', () => at('status'));
  const ready = () => prop('string', 'status') === 'Ready.';
  const results = () => at('transcript').children.at(-1).children.slice(1).map((n) => n.props.get('text') ?? n.props.get('string'));
  const evaluate = async (text, done = ready) => {
    const before = said.length;
    view.fire(['main', 'input', 'form'], 'change', [text]);
    view.fire(['main', 'input', 'form'], 'submit', [text]);
    await settled(text, () => said.slice(before).some((s) => s.idle) && done());
    return results();
  };
  const stopped = (level) => () => (prop('string', 'status') ?? '').startsWith(`Stopped at level ${level}`);
  const restart = async (name, done = ready) => {
    const button = at('stop', 'debugger', 'restarts').children.find((n) => n.props.get('label').startsWith(name));
    view.fire(view.pathOf(button), 'click');
    await settled(name, done);
    return results();
  };

  const saveImage = (to) => {
    const began = performance.now();
    const refusal = miser.call('web-worker-repl:save', '/saved.mir');
    if (refusal === '') {
      fs.writeFileSync(to, miser.FS.readFile('/saved.mir'));
      console.log(`  ${fs.statSync(to).size} bytes written in ${(performance.now() - began).toFixed(0)} ms; memory ${(miser.HEAPU8.length / 1048576).toFixed(1)} MiB`);
    }
    return refusal;
  };
  const again = `${image}.2`;
  if (image) {
    check('the page reads', prop('string', 'image', 'about'), 'This world started from the image saved now (8.3 MB). Save again to keep what you define from now on.');
    check('the transcript is there', at('transcript').children.length > 5, true);
    check('the package, *, a function, an instance and its method',
      await evaluate('(list (package-name *package*) * (twice 21) (cost *tea*))'), ['=> ("SHOP" :LAST 42 3)']);
    check('it compiles', await evaluate('(defun thrice (x) (* 3 x)) (funcall (compile nil (lambda () (thrice 14))))'), ['=> THRICE', '=> 42']);
    check('it stops', (await evaluate('(car 1)', stopped(1)))[0].startsWith('TYPE-ERROR'), true);
    await restart('ABORT');
    check('a wait ends, so timers run', await evaluate('(progn (stack-concurrency:thread-sleep 1/20) :slept)'), ['=> :SLEPT']);
    check('it can be saved again', saveImage(again), '');
    fs.rmSync(again, { force: true });
    check('operations that failed', failed, []);
    process.exit(failures() ? 1 : 0);
  }

  check('a form', await evaluate('(+ 1 2)'), ['=> 3']);
  check('a definition is kept', [await evaluate('(defun twice (x) (* 2 x))'), await evaluate('(twice 21)')], [['=> TWICE'], ['=> 42']]);
  check('output and two values', await evaluate('(progn (format t "hi~%") (floor 7 2))'), ['hi\n', '=> 3\n=> 1']);
  check('a compiled function', await evaluate('(progn (compile \'twice) (compiled-function-p #\'twice))'), ['=> T']);
  check('standard output is where it was, a macro and a class', await evaluate('(defmacro six () 6) (defclass c () ((a :initform (six)))) (slot-value (make-instance \'c) \'a)').then((r) => r.at(-1)), '=> 6');

  console.log('the debugger');
  const sum = '(defun total (items) (loop for i in items sum (restart-case (if (numberp i) i (error "~s has no price." i)) (use-value (v) :report "Use another price." v)))) (total (list 1 :tea 3))';
  await evaluate(sum, stopped(1));
  check('the condition', prop('string', 'stop', 'debugger', 'report'), ':TEA has no price.');
  console.log('  restarts:', JSON.stringify(at('stop', 'debugger', 'restarts').children.map((n) => n.props.get('label'))));
  check('a form while it is stopped', await evaluate('(twice 2)', stopped(1)), ['=> 4']);
  await evaluate('(car 1)', stopped(2));
  check('a stop in the stop, left', (await restart('ABORT', stopped(1))).at(-1), 'given up');
  view.fire(['main', 'stop', 'debugger', 'value'], 'change', ['(twice 5)']);
  await settled('the value', () => at('stop', 'debugger', 'restarts').children[0].props.get('enabled'));
  await restart('USE-VALUE');
  check('USE-VALUE with a value', at('transcript').children.find((n) => n.children[0].props.get('text').includes('total')).children.at(-1).props.get('text'), '=> 14');
  for (const [what, form] of [['an undefined function', '(no-such-function 1)'], ['an unbound variable', 'no-such-variable'], ['a syntax error', '(a . )'],
    ['break', '(break "here")'], ['too deep a recursion', '(progn (defun deep (x) (+ 1 (deep x))) (deep 1))']]) {
    await evaluate(form, stopped(1));
    console.log(`  ${what}: ${JSON.stringify([prop('text', 'stop', 'debugger', 'condition'), prop('string', 'stop', 'debugger', 'report'), at('stop', 'debugger', 'restarts').children.map((n) => n.props.get('label'))])}`);
    await restart('ABORT');
  }
  // It should return NIL. The thread's own handler takes the condition first (README.md, Limits).
  check('SIGNAL of an error that nobody handles is a stop', (await evaluate('(signal (quote error))', stopped(1)))[0].startsWith('ERROR, debugger level 1'), true);
  await restart('ABORT');
  check('an error that the form handles', await evaluate('(handler-case (error "x") (error (c) (princ-to-string c)))'), ['=> "x"']);

  console.log('the cost of a key press');
  const times = [];
  for (let i = 0; i < 40; i++) { const t = performance.now(); view.fire(['main', 'input', 'form'], 'change', ['x'.repeat(i)]); view.pump(); times.push(performance.now() - t); }
  times.sort((a, b) => a - b);
  console.log(`  median ${times[20].toFixed(1)} ms, most ${times.at(-1).toFixed(1)} ms; memory ${(miser.HEAPU8.length / 1048576).toFixed(1)} MiB`);

  console.log('the saved image');
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-repl-'));
  const saved = path.join(directory, 'saved.mir');
  await evaluate('(error "x")', stopped(1));
  check('not while a form waits', saveImage(saved), 'a form is being evaluated or waits in the debugger.');
  await restart('ABORT');
  await evaluate('(defpackage :shop (:use :cl)) (in-package :shop) (defun twice (x) (* 2 x)) (defclass tea () ((price :initform 3))) (defgeneric cost (item) (:method ((item tea)) (slot-value item \'price))) (defvar *tea* (make-instance \'tea)) :last');
  check('saved', saveImage(saved), '');
  check('this world goes on', await evaluate('(twice 4)'), ['=> 8']);
  const other = spawnSync(process.execPath, [__filename, site, saved], { encoding: 'utf8' });
  console.log(`another process starts it\n${other.stdout}${other.stderr}`.trimEnd());
  check('its checks', other.status, 0);
  fs.rmSync(directory, { recursive: true, force: true });
  check('operations that failed', failed, []);
  console.log(failures() ? `${failures()} FAILED` : 'all passed');
  process.exit(failures() ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
