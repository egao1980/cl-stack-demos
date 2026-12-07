// Compile once, validate many: the order schema with one valid and one
// invalid order (alternating). node bench.mjs ../cases.json [n]
// → one JSON object per validator: {"name", "n", "ms", "us", "valid"}.
import fs from "node:fs";
import path from "node:path";
import Ajv2020 from "ajv/dist/2020.js";
import { registerSchema, validate } from "@hyperjump/json-schema/draft-2020-12";

const casesFile = path.resolve(process.argv[2] ?? "../cases.json");
const root = path.dirname(casesFile);
const n = Number(process.argv[3] ?? 100000);
const cases = JSON.parse(fs.readFileSync(casesFile, "utf8"));
const order = cases.groups.find((g) => g.id === "order");
const schema = JSON.parse(fs.readFileSync(path.join(root, order.schema), "utf8"));
const pick = (id) => order.instances.find((i) => i.id === id).data;
const instances = [pick("company-pickup-ok"), pick("many-errors")];

const time = (name, fn) => {
  for (let i = 0; i < 2000; i++) fn(instances[i % 2]);
  const t0 = process.hrtime.bigint();
  let valid = 0;
  for (let i = 0; i < n; i++) if (fn(instances[i % 2])) valid++;
  const ms = Number(process.hrtime.bigint() - t0) / 1e6;
  console.log(JSON.stringify({ name, n, ms: Math.round(ms), us: Number((ms * 1000 / n).toFixed(2)), valid }));
};

const ajvFn = new Ajv2020.default({ strict: false, validateFormats: false, logger: false }).compile(schema);
time("ajv", (x) => ajvFn(x));
registerSchema(schema);
const hj = await validate(schema.$id);
time("hyperjump", (x) => hj(x).valid);
