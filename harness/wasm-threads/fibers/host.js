// node host.js VM.js app.mir: the host of app.lisp. It drives the scheduler the way a
// web worker does: one call of Lisp for each message, and setTimeout for what
// RUN-SCHEDULER says comes next. Nothing here blocks.
const fs = require('fs');
const path = require('path');
const [vm, world] = process.argv.slice(2).map((file) => path.resolve(file));

const answers = { name: 'Ada', 'the length of Ada': '3' };

function host(miser) {
  let timer = null;
  let statuses = [];
  let waiting = 0; // questions that are not answered yet
  let finished = null;

  function send(text) {
    clearTimeout(timer);
    const [head, ...questions] = miser.call('fiber-demo:handle', text).split('\n');
    const [status, seconds] = head.split(' ');
    if (statuses.at(-1) !== status) statuses.push(status);
    for (const question of questions) {
      const [, id, asked] = question.match(/^(\d+) (.*)$/);
      waiting += 1;
      setTimeout(() => { waiting -= 1; send(`${id} ${answers[asked]}`); }, 60);
    }
    if (status === 'runnable') timer = setTimeout(send, 0, '');
    else if (status === 'waiting') timer = setTimeout(send, Math.ceil(seconds * 1000), '');
    else if (waiting === 0) finished(status);
  }

  return async function scene(name, title) {
    console.log(`\n== ${title}`);
    statuses = [];
    let ticks = 0;
    const ticker = setInterval(() => { ticks += 1; }, 5);
    await new Promise((resolve) => { finished = resolve; send(`start ${name}`); });
    clearInterval(ticker);
    console.log(`  statuses: ${statuses.join(', ')}`);
    return ticks;
  };
}

require(vm)({ print: console.log, printErr: console.error }).then(async (miser) => {
  miser.boot(new Uint8Array(fs.readFileSync(world)));
  console.log(`features: ${miser.call('fiber-demo:features', '')}`);
  const scene = host(miser);
  await scene('sleepers', 'futures: a pool of three workers, timers by setTimeout');
  await scene('questions', 'promises: a thread waits for what JavaScript answers later');
  const ticks = await scene('crunch', 'a thread that computes and yields, with a time limit of 10 ms');
  console.log(`  other timers of the page ran meanwhile: ${ticks > 10}`);
  await scene('host-waits', 'failures: waits outside a thread');
  await scene('crossed-locks', 'failures: a deadlock is a status, and the page goes on');
  process.exit(0);
}).catch((error) => {
  console.error(error);
  process.exit(1);
});
