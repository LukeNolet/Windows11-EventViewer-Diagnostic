#!/usr/bin/env node
/**
 * check-intune-modules.mjs - Event Viewer repo check (repo-local, not a shared tool).
 *
 * The Intune edition (Invoke-EventViewerDiagnostics-Intune.cmd, BETA) embeds the Intune MDM
 * Diagnostic modules verbatim. modules/intune/IntuneMdm-*.ps1 must be byte-identical copies of
 * components/IntuneMdm-*.ps1 on the main branch of windows11-intune-mdm-diagnostic (IntuneMdm-Main.ps1,
 * the standalone session, is not copied), and every shared component that tool's launcher embeds must be
 * embedded here too, so the guest runs against the same shared code it was tested with.
 *
 * Usage: node tools/check-intune-modules.mjs <path-to-windows11-intune-mdm-diagnostic-checkout>
 *        (the "Intune modules match the guest repository" step in .github/workflows/event-viewer-checks.yml
 *         checks the guest repository out and runs this)
 * Fix a failure by copying the changed files from the guest repository into modules/intune/, running
 * node tools/sync-components.mjs Invoke-EventViewerDiagnostics-Intune.cmd and noting it in CHANGELOG.md.
 *
 * Exit code: 0 when every copy matches, 1 otherwise. No dependencies: Node 18+.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const guestArg = process.argv[2];
if (!guestArg) { console.error('Usage: node tools/check-intune-modules.mjs <guest-checkout>'); process.exit(1); }
const GUEST = path.resolve(guestArg);
const SKIP = new Set(['IntuneMdm-Main.ps1']);
let failures = 0;
const fail = (m) => { failures++; console.error(`[FAIL] ${m}`); };

const guestDir = path.join(GUEST, 'components');
if (!fs.existsSync(guestDir)) { fail(`guest checkout has no components/ folder: ${GUEST}`); process.exit(1); }
const guestFiles = fs.readdirSync(guestDir).filter((f) => /^IntuneMdm-.+\.ps1$/.test(f) && !SKIP.has(f));
const hostDir = path.join(ROOT, 'modules', 'intune');
const hostFiles = fs.existsSync(hostDir) ? fs.readdirSync(hostDir).filter((f) => f.endsWith('.ps1')) : [];

for (const f of guestFiles) {
  const h = path.join(hostDir, f);
  if (!fs.existsSync(h)) { fail(`modules/intune/${f} is missing (the guest repository has components/${f})`); continue; }
  if (!fs.readFileSync(h).equals(fs.readFileSync(path.join(guestDir, f)))) fail(`modules/intune/${f} differs from the guest repository's components/${f}`);
}
for (const f of hostFiles) if (!guestFiles.includes(f)) fail(`modules/intune/${f} has no original in the guest repository`);
if (!failures) console.log(`[ OK ] ${guestFiles.length} Intune modules match the guest repository`);

// Shared components the guest embeds must be embedded in the Intune edition as well.
const guestCmd = path.join(GUEST, 'Invoke-IntuneMdmDiagnostics.cmd');
const hostCmd = path.join(ROOT, 'Invoke-EventViewerDiagnostics-Intune.cmd');
if (fs.existsSync(guestCmd) && fs.existsSync(hostCmd)) {
  const blocks = (p) => new Set([...fs.readFileSync(p, 'latin1').matchAll(/^# >>> COMPONENT (components\/shared\/\S+)\s*$/gm)].map((m) => m[1]));
  const have = blocks(hostCmd);
  const missing = [...blocks(guestCmd)].filter((c) => !have.has(c));
  if (missing.length) fail(`Intune edition lacks shared components the guest embeds: ${missing.join(', ')}`);
  else console.log('[ OK ] every shared component of the guest is embedded in the Intune edition');
} else {
  fail('guest launcher or Intune edition launcher not found');
}
console.log(failures ? `check-intune-modules: ${failures} problem(s)` : 'check-intune-modules: all checks passed');
process.exit(failures ? 1 : 0);
