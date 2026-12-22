document.addEventListener("DOMContentLoaded", () => {
  "use strict";
  const byId = id => document.getElementById(id);
  const plot = byId("plot");
  const gain = byId("gain");
  const error = byId("error");
  const connection = byId("connection");

  function svg(name, attrs, text) {
    const node = document.createElementNS("http://www.w3.org/2000/svg", name);
    for (const [key, value] of Object.entries(attrs)) node.setAttribute(key, value);
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function format(n) {
    return String(Number(n.toPrecision(7)));
  }

  // Sample a complete candidate before touching the chart. The grid of
  // 512 equal intervals includes x = 0.5 exactly at index 384.
  function sample(transform, factor) {
    const values = Array.from({length: 513}, (_, i) => transform(i / 256 - 1, factor));
    if (!values.every(Number.isFinite)) throw new Error("Non-finite sample");
    return values;
  }

  function draw(values) {
    const width = plot.clientWidth;
    const height = plot.clientHeight;
    if (!width || !height) return;
    const left = width < 400 ? 48 : 62;
    const right = width - 22;
    const half = (height - 64) / 2;
    const zero = half + 20;
    const peak = Math.max(1, ...values.map(Math.abs));
    const limit = peak < 10 ? Math.ceil(peak * 2) / 2 : peak;
    const x = n => left + (n + 1) / 2 * (right - left);
    const y = n => zero - n / limit * half;
    const group = svg("g", {});
    const line = (x1, y1, x2, y2, type) =>
      group.append(svg("line", {x1, y1, x2, y2, class: type}));
    const label = (px, py, anchor, text) =>
      group.append(svg("text", {x: px, y: py, "text-anchor": anchor}, text));

    for (let i = -4; i <= 4; ++i) {
      const t = i / 4;
      const level = t * limit;
      const style = i === 0 ? "axis" : "gridline";
      line(x(t), y(-limit), x(t), y(limit), style);
      line(left, y(level), right, y(level), style);
      if (i % 2 === 0) {
        label(x(t), y(-limit) + 23, "middle", t);
        const tick = Math.abs(level) >= 1e4 ? level.toExponential(0) : format(level);
        label(left - 9, y(level) + 4, "end", tick);
      }
    }
    label(right + 14, zero + 4, "middle", "x");
    label(x(0) + 11, 11, "middle", "y");
    const path = values.map((n, i) =>
      (i ? "L" : "M") + x(i / 256 - 1).toFixed(2) + " " + y(n).toFixed(2)).join("");
    group.append(svg("path", {d: path + " V" + zero + " H" + left + " Z", class: "area"}));
    group.append(svg("path", {d: path, class: "curve"}));
    line(x(0.5), y(-limit), x(0.5), y(values[384]), "guide");
    group.append(svg("circle", {cx: x(0.5), cy: y(values[384]), r: 6.5}));
    plot.replaceChildren(group);
  }

  let active;
  function display(revision, transform) {
    const factor = gain.valueAsNumber;
    const values = sample(transform, factor);
    draw(values);
    byId("sample").textContent = format(values[384]);
    byId("revision").textContent = "Revision " + revision;
    active = {revision, transform, values};
  }

  let wanted = 0;
  let loading = false;
  let failed = false;
  async function update(revision) {
    wanted = Math.max(revision, wanted);
    if (loading || (active && wanted <= active.revision)) return;
    loading = true;
    let target = wanted;
    try {
      const response = await fetch("/current.wasm", {cache: "no-store", signal: AbortSignal.timeout(10000)});
      if (!response.ok) throw new Error("Fetch failed");
      const version = Number(response.headers.get("X-Revision"));
      if (!Number.isSafeInteger(version) || version < 1) throw new Error("Missing revision");
      if (version < wanted) throw new Error("Stale response");
      target = wanted = version;
      const {instance} = await WebAssembly.instantiate(await response.arrayBuffer());
      if (version < wanted) return;
      display(version, instance.exports.transform);
      failed = false;
      error.textContent = "";
    } catch {
      if (target === wanted) {
        failed = true;
        error.textContent = "Couldn’t load the new curve. Publish another function to retry.";
      }
    } finally {
      loading = false;
      if (wanted > target) update(wanted);
    }
  }

  gain.addEventListener("input", () => {
    byId("value").textContent = gain.valueAsNumber.toFixed(2);
    if (!active) return;
    try {
      display(active.revision, active.transform);
      if (!failed) error.textContent = "";
    } catch {
      error.textContent = "Cannot sample at this gain. Showing the last valid curve.";
    }
  });
  new ResizeObserver(() => { if (active) draw(active.values); }).observe(plot);

  for (const button of document.querySelectorAll(".copy")) {
    button.addEventListener("click", async () => {
      const code = button.closest("article").querySelector("code");
      try {
        await navigator.clipboard.writeText(code.textContent);
        button.textContent = "Copied";
      } catch {
        window.getSelection().selectAllChildren(code);
        button.textContent = "Selected";
      }
      setTimeout(() => { button.textContent = "Copy"; }, 1800);
    });
  }

  update(0);
  const events = new EventSource("/events");
  events.onmessage = event => {
    connection.textContent = "Live";
    connection.classList.add("live");
    update(Number(event.data));
  };
  events.onerror = () => {
    connection.textContent = "Reconnecting";
    connection.classList.remove("live");
  };
});
