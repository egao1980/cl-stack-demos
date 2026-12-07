// The demo's cases (../cases.json) through ajv and @hyperjump/json-schema.
//   node check.mjs ../cases.json   → one JSON object per run on stdout:
//   {"id": "order/person-ok", "ajv": true, "hyperjump": true}
// A value is true / false, or "error: …" when the validator refused the schema.
import fs from "node:fs";
import path from "node:path";
import Ajv from "ajv";
import Ajv2019 from "ajv/dist/2019.js";
import Ajv2020 from "ajv/dist/2020.js";
import AjvDraft04 from "ajv-draft-04";
import addFormats from "ajv-formats";
import { registerSchema, unregisterSchema, validate, setShouldValidateFormat }
  from "@hyperjump/json-schema/draft-2020-12";
import "@hyperjump/json-schema/draft-2019-09";
import "@hyperjump/json-schema/draft-07";
import "@hyperjump/json-schema/draft-04";
import "@hyperjump/json-schema/formats";

const casesFile = path.resolve(process.argv[2] ?? "../cases.json");
const root = path.dirname(casesFile);
const cases = JSON.parse(fs.readFileSync(casesFile, "utf8"));
const read = (p) => JSON.parse(fs.readFileSync(path.join(root, p), "utf8"));

export const dialects = {
  "2020-12": "https://json-schema.org/draft/2020-12/schema",
  "2019-09": "https://json-schema.org/draft/2019-09/schema",
  "draft-07": "http://json-schema.org/draft-07/schema",
  "draft-04": "http://json-schema.org/draft-04/schema",
};

const makeAjv = (draft, fmt) => {
  const opts = { strict: false, validateFormats: fmt, logger: false };
  const ajv = draft === "2020-12" ? new Ajv2020.default(opts)
    : draft === "2019-09" ? new Ajv2019.default(opts)
    : draft === "draft-07" ? new Ajv.default(opts)
    : new AjvDraft04.default(opts);
  if (fmt) addFormats.default(ajv);
  return ajv;
};

const short = (e) => `error: ${String(e?.message ?? e).split("\n")[0].slice(0, 90)}`;

let counter = 0;
const runs = [];
for (const g of cases.groups) {
  const schema = typeof g.schema === "string" ? read(g.schema) : g.schema;
  const registry = Object.entries(g.registry ?? {}).map(([uri, file]) => [uri, read(file)]);
  for (const draft of g.drafts ?? [null]) {
    for (const fmt of g.format ?? [false]) {
      const d = draft ?? "2020-12";
      // ajv: compile once per group / draft / format
      let ajvFn;
      try {
        const ajv = makeAjv(d, fmt);
        for (const [uri, doc] of registry) ajv.addSchema(doc, uri);
        ajvFn = ajv.compile(schema);
      } catch (e) { ajvFn = e; }
      // hyperjump: register under a fresh URI (or the schema's own $id)
      setShouldValidateFormat(fmt);
      const uri = schema.$id ?? `https://cross-check.invalid/${g.id}/${counter++}`;
      const registered = [];
      let hjFn;
      try {
        for (const [ruri, doc] of registry) { registerSchema(doc, ruri); registered.push(ruri); }
        registerSchema(schema, schema.$id ? undefined : uri, draft ? dialects[draft] : undefined);
        registered.push(uri);
        hjFn = await validate(uri);
      } catch (e) { hjFn = e; }
      for (const inst of g.instances) {
        let id = `${g.id}/${inst.id}`;
        if (g.drafts) id += `@${draft}`;
        if (g.format) id += fmt ? " on" : " off";
        const run = { id };
        try { run.ajv = typeof ajvFn === "function" ? ajvFn(inst.data) : short(ajvFn); }
        catch (e) { run.ajv = short(e); }
        try { run.hyperjump = typeof hjFn === "function" ? hjFn(inst.data).valid : short(hjFn); }
        catch (e) { run.hyperjump = short(e); }
        runs.push(run);
      }
      for (const r of registered) { try { unregisterSchema(r); } catch { /* not there */ } }
    }
  }
}
for (const r of runs) console.log(JSON.stringify(r));
