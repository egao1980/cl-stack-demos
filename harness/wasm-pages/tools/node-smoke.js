// Smoke test under Node of the files the browser worker loads: boot each page's
// world from the in-memory file system and make the calls the page would.
//   node node-smoke.js SITE_DIR
// The to-do page is driven through the JavaScript view end itself (wire-view.js):
// hello, the tree, events, their results and frames. Exits 1 when an answer is
// not what the page needs.
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const site = process.argv[2];

async function boot(app, world) {
  const t0 = performance.now();
  const createMiser = require(path.join(site, app, 'miser.js'));
  const M = await createMiser({ print: (s) => console.log('  [lisp out]', s), printErr: (s) => console.log('  [lisp err]', s) });
  M.FS.writeFile('/app.mir', zlib.gunzipSync(fs.readFileSync(path.join(site, app, world))));
  const status = M.ccall('miser_boot', 'number', ['string'], ['/app.mir']);
  console.log(`${app}/${world}: boot status ${status} in ${(performance.now() - t0).toFixed(1)} ms`);
  if (status !== 0) throw new Error('boot failed');
  return (request) => {
    const a = performance.now();
    M.FS.writeFile('/req', request);
    M.ccall('miser_run', 'number', [], []);
    return { response: M.FS.readFile('/resp', { encoding: 'utf8' }), ms: performance.now() - a, memoryMiB: M.HEAPU8.length / 1048576 };
  };
}

function check(condition, what) {
  if (!condition) throw new Error('not as expected: ' + what);
}

async function repl() {
  const call = await boot('repl', 'repl.mir.gz');
  const expected = [
    ['(hello "node")', /^ok "Hello, node, from Miser/],
    ['(reduce #\'+ (loop for i below 100000 collect i))', /^ok 4999950000$/],
    ['(defun fact (n) (if (< n 2) 1 (* n (fact (1- n)))))', /^ok FACT$/],
    ['(fact 30)', /^ok 265252859812191058636308480000000$/],
    ['(defvar *seen* (list 1 2))', /^ok \*SEEN\*$/],
    ['(push 0 *seen*)', /^ok \(0 1 2\)$/],
    ['(defmacro twice (form) `(progn ,form ,form))', /^ok TWICE$/],
    ['(twice (princ "hi "))', /^ok hi hi "hi "$/],
    ['(defclass point () ((x :initarg :x :reader x)))', /^ok #<STANDARD-CLASS/],
    ['(defmethod norm ((p point)) (abs (x p)))', /^ok #<STANDARD-METHOD/],
    ['(norm (make-instance (quote point) :x -3))', /^ok 3$/],
    ['(format t "~r~%" 1234567)', /^ok one million two hundred thirty-four thousand five hundred sixty-seven\nNIL$/],
    ['(floor 17 5)', /^ok 3\n2$/],
    ['(car 1)', /^error TYPE-ERROR/],
    ['(hello "node again")', /call 15/],
  ];
  for (const [request, pattern] of expected) {
    const answer = call(request);
    console.log(`  ${answer.ms.toFixed(2).padStart(8)} ms  ${request}\n            => ${answer.response.replace(/\n/g, '\n               ')}`);
    check(pattern.test(answer.response), request + ' => ' + answer.response);
  }
  console.log(`  wasm memory ${call('(+ 1 2)').memoryMiB.toFixed(1)} MiB`);
}

async function todo() {
  const call = await boot('todo', 'todo.mir.gz');
  const WireView = require(path.join(site, 'todo', 'wire-view.js'));
  const view = new WireView({ minor: 2, principal: 'node', reports: [['ui-protocol:checkbox', 'change', 'checked'], ['change', 'value']] });
  let outgoing = [];
  const channel = WireView.portChannel((text) => outgoing.push(text));
  // One exchange with the world, as the page does it, until the view has nothing more to say.
  const settle = (label) => {
    while (outgoing.length) {
      const texts = outgoing;
      outgoing = [];
      const answer = call(texts.join('\n'));
      const lines = answer.response.split('\n').filter(Boolean);
      const types = (list) => list.map((t) => (t.startsWith('{') ? JSON.parse(t).type : t)).join(', ') || '(nothing)';
      console.log(`  ${answer.ms.toFixed(2).padStart(8)} ms  ${label}: ${types(texts)} => ${types(lines)}`);
      for (const line of lines) {
        check(!line.startsWith('lisp-error'), line);
        channel.deliver(line);
      }
      view.pump();
    }
  };
  const titles = () => view.nodeAt(['main', 'items']).children.map((item) => `${item.children[0].props.get('checked') ? '[x]' : '[ ]'} ${item.children[0].props.get('label')}`);
  const string = (key) => view.nodeAt(['main', ...key]).props.get('string');

  view.connect(channel);
  settle('hello');
  check(view.link === 'connected' && view.commit === 1, 'connected at commit 1');
  console.log('            tree: ' + titles().join(' | ') + ' | ' + string(['foot', 'summary']));
  console.log('            ' + string(['where']));
  check(/on WASM32/.test(string(['where'])), 'the tree was computed on the wasm VM');

  view.fire(['main', 'entry', 'new'], 'change', ['Publish the post']);
  settle('type a title');
  check(view.nodeAt(['main', 'entry', 'add']).props.get('enabled') === true, 'Add is enabled once there is a draft');
  view.fire(['main', 'entry', 'add'], 'click');
  settle('click Add');
  check(titles().length === 3 && titles()[2] === '[ ] Publish the post', 'the item was added: ' + titles());
  view.fire(['main', 'items', 2, 'done'], 'change', [true]);
  settle('tick item 2');
  check(string(['foot', 'summary']) === '2 of 3 done', string(['foot', 'summary']));
  view.fire(['main', 'items', 1, 'remove'], 'click');
  settle('remove item 1');
  check(titles().length === 2, 'two items left: ' + titles());
  // The failure path: an event on a node that has no handler for it is refused by the run, with its reason.
  view.fire(['main', 'title'], 'click');
  settle('click the heading');
  const refusal = view.results[view.results.length - 1];
  console.log('            refused: ' + JSON.stringify(refusal));
  check(refusal.status === 'refused' && refusal.reason === 'no-handler', 'a refusal with its reason');
  view.fire(['main', 'foot', 'clear'], 'click');
  settle('click Clear done');
  check(titles().length === 1 && string(['foot', 'summary']) === '0 of 1 done', 'one item left: ' + titles());
  console.log('            tree: ' + titles().join(' | ') + ' | ' + string(['foot', 'summary']) + '; commit ' + view.commit + ', ' + view.results.length + ' results, every event answered up to ' + view.settled);
  check(view.settled === view.history.size, 'every event has its result');
  console.log(`  wasm memory ${call('').memoryMiB.toFixed(1)} MiB`);
}

(async () => { await repl(); await todo(); })().catch((e) => { console.error('FAILED', e); process.exit(1); });
