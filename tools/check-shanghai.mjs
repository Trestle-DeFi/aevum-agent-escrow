#!/usr/bin/env node
// Fails if a compiled project contract contains an opcode Aevum's Shanghai EVM lacks.
// Based on qday-io/aevum-starter-kit (MIT), adapted for this repository's contracts/ path.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

const CANCUN_ONLY = {
  0x49: "BLOBHASH",
  0x4a: "BLOBBASEFEE",
  0x5c: "TLOAD",
  0x5d: "TSTORE",
  0x5e: "MCOPY",
};
const outDir = process.argv[2] ?? "out";

function* artifacts(dir) {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) yield* artifacts(path);
    else if (name.endsWith(".json")) yield path;
  }
}

function findBad(hex) {
  const code = Buffer.from(hex.replace(/^0x/, ""), "hex");
  if (code.length === 0) return [];
  const metaLength = code.length >= 2 ? code.readUInt16BE(code.length - 2) + 2 : 0;
  const end = metaLength < code.length ? code.length - metaLength : code.length;
  const bad = [];
  for (let i = 0; i < end; i++) {
    const opcode = code[i];
    if (CANCUN_ONLY[opcode]) bad.push(`${CANCUN_ONLY[opcode]} at byte ${i}`);
    if (opcode >= 0x60 && opcode <= 0x7f) i += opcode - 0x5f;
  }
  return bad;
}

let checked = 0;
let failed = 0;
for (const file of artifacts(outDir)) {
  const artifact = JSON.parse(readFileSync(file, "utf8"));
  const source = Object.keys(artifact.metadata?.settings?.compilationTarget ?? {})[0] ?? "";
  if (!source.startsWith("contracts/")) continue;
  for (const [kind, hex] of [
    ["runtime", artifact.deployedBytecode?.object],
    ["creation", artifact.bytecode?.object],
  ]) {
    if (!hex || hex === "0x") continue;
    checked++;
    const bad = findBad(hex);
    if (bad.length) {
      failed++;
      console.error(`✗ ${source} (${kind}): ${bad.join(", ")}`);
    }
  }
}
if (checked === 0) {
  console.error(`No artifacts from contracts/ found in ${outDir}. Run forge build first.`);
  process.exit(1);
}
if (failed) {
  console.error('Cancun-only opcodes are not available on Aevum. Keep evm_version = "shanghai".');
  process.exit(1);
}
console.log(`✓ ${checked} bytecode blobs checked: Shanghai-safe.`);
