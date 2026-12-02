#!/usr/bin/env node
/**
 * check-shared-drift.mjs - prove that a tool repo's shared files are unchanged copies.
 *
 * Source of truth: github.com/LukeNolet/Powershell-sub-components- tools/check-shared-drift.mjs
 *
 * Every tool repo copies files from Powershell-sub-components- without editing them:
 * the components (Toolkit-*.ps1, wherever the tool keeps them), the launcher block and
 * the shared check scripts. tools/sync-components.mjs --check only proves that the
 * embedded copies inside each .cmd match the tool's own components/ folder. This script
 * closes the other half: it compares the tool's copies with a checkout of the shared
 * repository, so a hand edit or a missed update fails the pull request.
 *
 * Usage:  node tools/check-shared-drift.mjs <path-to-Powershell-sub-components-checkout> [repoRoot]
 *         (the "Shared files match Powershell-sub-components-" step in verify-toolkit.yml
 *          checks the shared repo out to .shared-upstream and runs this)
 *
 * What is compared (byte for byte):
 *   - every tracked file named Toolkit-<Name>.ps1, against components/<group>/Toolkit-<Name>.ps1
 *     in the shared repo (a tool copy with no shared original is reported too)
 *   - tools/launcher-block.cmd        against launcher/launcher-block.cmd
 *   - tools/<script> listed in VENDORED_TOOLS below, against tools/<script>
 *   - .github/workflows/verify-toolkit.yml against tools/workflow-template/verify-toolkit.yml
 *   - .gitattributes against .gitattributes (CRLF rules and the PowerShell language bar)
 * A vendored file the tool does not carry is skipped, not failed: not every tool needs
 * every helper.
 *
 * To fix a failure: copy the file from the shared repo, run node tools/sync-components.mjs,
 * and note the update in CHANGELOG.md. Never fix it by editing the shared copy in the tool.
 *
 * Exit code: 0 when every copy matches, 1 otherwise. No dependencies: Node 18+.
 */
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const VENDORED_TOOLS = [
  'check-shared-drift.mjs',
  'sync-components.mjs',
  'sync-launcher.mjs',
  'verify-toolkit.mjs',
  'Test-ToolkitLaunchers.ps1',
  'Test-ToolkitSyntax.ps1',
];

const upstreamArg = process.argv[2];
if (!upstreamArg) {
  console.error('Usage: node tools/check-shared-drift.mjs <path-to-Powershell-sub-components-checkout> [repoRoot]');
  process.exit(1);
}
const UPSTREAM = path.resolve(upstreamArg);
const ROOT = path.resolve(process.argv[3] || path.join(path.dirname(fileURLToPath(import.meta.url)), '..'));
if (!fs.existsSync(path.join(UPSTREAM, 'components'))) {
  console.error(`[FAIL] ${UPSTREAM} is not a Powershell-sub-components- checkout (no components/ folder)`);
  process.exit(1);
}

let failures = 0;
let compared = 0;
const fail = (msg) => { failures++; console.error(`[FAIL] ${msg}`); };

// Map Toolkit-<Name>.ps1 -> its path in the shared repo.
const shared = new Map();
for (const group of fs.readdirSync(path.join(UPSTREAM, 'components'), { withFileTypes: true })) {
  if (!group.isDirectory()) continue;
  for (const f of fs.readdirSync(path.join(UPSTREAM, 'components', group.name))) {
    if (/^Toolkit-[A-Za-z0-9]+\.ps1$/.test(f)) shared.set(f, `components/${group.name}/${f}`);
  }
}

function compare(localRel, upstreamRel) {
  compared++;
  const a = fs.readFileSync(path.join(ROOT, localRel));
  const b = fs.readFileSync(path.join(UPSTREAM, upstreamRel));
  if (!a.equals(b)) fail(`${localRel} differs from Powershell-sub-components- ${upstreamRel}. Copy it again from the shared repo.`);
}

const tracked = execFileSync('git', ['ls-files', '-z'], { cwd: ROOT, encoding: 'utf8' }).split('\0').filter(Boolean);
for (const rel of tracked) {
  const base = path.posix.basename(rel);
  if (!/^Toolkit-[A-Za-z0-9]+\.ps1$/.test(base) || rel.startsWith('tools/')) continue;
  if (!shared.has(base)) { fail(`${rel} looks like a shared component, but Powershell-sub-components- has no ${base}`); continue; }
  compare(rel, shared.get(base));
}

const pairs = [
  ['tools/launcher-block.cmd', 'launcher/launcher-block.cmd'],
  ['.github/workflows/verify-toolkit.yml', 'tools/workflow-template/verify-toolkit.yml'],
  ['.gitattributes', '.gitattributes'],
  ...VENDORED_TOOLS.map((f) => [`tools/${f}`, `tools/${f}`]),
];
for (const [localRel, upstreamRel] of pairs) {
  if (tracked.includes(localRel)) compare(localRel, upstreamRel);
}

console.log('');
if (failures) {
  console.error(`check-shared-drift: ${failures} of ${compared} shared files differ from Powershell-sub-components-.`);
  process.exit(1);
}
console.log(`check-shared-drift: all ${compared} shared files match Powershell-sub-components-.`);
