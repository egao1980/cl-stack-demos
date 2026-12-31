// The page's side of the worker: start it, call Lisp's operations, hear what it says.
//
//   const lisp = new LispWorker();
//   await lisp.start({ canvases: { main: offscreen }, pixelRatio: devicePixelRatio }, [offscreen]);
//   const { value, ms } = await lisp.call('show', { width: 640, height: 360 });
//
// ms is the time the call took inside Lisp. A failure of Lisp rejects with the condition's
// name and report (error.lisp has both).
'use strict';

class LispWorker {
  #worker = new Worker('worker.js');
  #waiting = new Map();
  #next = 1;
  onnote = () => {};   // what Lisp told the page (page.post)
  ondraw = () => {};   // a batch for a canvas that the page draws
  onfailed = () => {}; // the image did not start, or broke

  constructor() {
    this.ready = new Promise((resolve, reject) => {
      this.#worker.onmessage = ({ data }) => {
        if (data.ready) resolve(data.ready);
        else if (data.note) this.onnote(data.note);
        else if (data.draw) this.ondraw(data.draw);
        else if (this.#waiting.has(data.id)) this.#settle(data);
        else if (data.failed) { reject(new Error(data.failed)); this.onfailed(data.failed); }
      };
      this.#worker.onerror = (event) => {
        const message = event.message || 'worker.js or a file it loads is missing';
        reject(new Error(message));
        this.onfailed(message);
      };
    });
    this.ready.catch(() => {});
  }

  #settle(data) {
    const { resolve, reject } = this.#waiting.get(data.id);
    this.#waiting.delete(data.id);
    if (data.failed) return reject(new Error(data.failed));
    if (data.pixels) return resolve(data.pixels);
    const answer = JSON.parse(data.answer);
    if (answer.ok) resolve({ value: answer.value, ms: data.ms });
    else reject(Object.assign(new Error(`${answer.error.name}: ${answer.error.message}`), { lisp: answer.error }));
  }

  #ask(message) {
    const id = this.#next++;
    return new Promise((resolve, reject) => {
      this.#waiting.set(id, { resolve, reject });
      this.#worker.postMessage({ id, ...message(id) });
    });
  }

  start(options, transfer = []) {
    this.#worker.postMessage({ start: options }, transfer);
    return this.ready;
  }

  call(op, args = null) {
    return this.#ask((id) => ({ call: JSON.stringify({ kind: 'call', id, op, args }) }));
  }

  // { width, height, data }: the pixels of a canvas the worker holds, as an ArrayBuffer.
  pixels(name) {
    return this.#ask(() => ({ pixels: name }));
  }

  pixelRatio(ratio) {
    this.#worker.postMessage({ pixelRatio: ratio });
  }
}
