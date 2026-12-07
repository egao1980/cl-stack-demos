// Validate an OpenAPI 3.1 document (a JSON file) with @hyperjump/json-schema.
// schema-base also checks every Schema Object against the OAS 3.1 dialect.
// Usage: node validate.mjs <openapi.json> → one line per error, then "valid" / "invalid".
import { readFileSync } from "node:fs";
import { validate } from "@hyperjump/json-schema/openapi-3-1";
import { BASIC } from "@hyperjump/json-schema/experimental";

const doc = JSON.parse(readFileSync(process.argv[2], "utf8"));
const output = await validate("https://spec.openapis.org/oas/3.1/schema-base", doc, BASIC);
if (!output.valid) {
  const seen = new Set();
  for (const e of output.errors ?? []) {
    const line = `${e.instanceLocation} ${e.absoluteKeywordLocation.replace(/^.*#/, "#")}`;
    if (!seen.has(line)) { seen.add(line); console.log(`  error at ${line}`); }
  }
}
console.log(output.valid ? "valid" : "invalid");
process.exit(output.valid ? 0 : 1);
