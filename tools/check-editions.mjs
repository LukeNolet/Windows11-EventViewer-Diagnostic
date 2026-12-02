#!/usr/bin/env node
/**
 * check-editions.mjs - Event Viewer repo check (repo-local, not a shared tool).
 *
 * The Main and Compat .cmd files are two standalone downloads of ONE tool. Their
 * PowerShell payload (everything after #===PS1_START===) must stay byte-identical;
 * only the header comment, the TOOL_* settings and :TOOL_ADAPTER (EVD_EDITION)
 * may differ. Edition-specific behaviour is chosen at runtime from EVD_EDITION
 * and the detected Windows build, so a fix can never land in one file only.
 *
 * Usage: node tools/check-editions.mjs   (exit 0 = in sync, 1 = drift)
 */
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const MARKER = '#===PS1_START===';
const files = { main: 'Invoke-EventViewerDiagnostics.cmd', compat: 'Invoke-EventViewerDiagnostics-Compat.cmd' };
let failures = 0;
const fail = (m) => { failures++; console.error(`[FAIL] ${m}`); };

const text = {};
for (const [k, rel] of Object.entries(files)) {
  const p = path.join(ROOT, rel);
  if (!fs.existsSync(p)) { fail(`${rel} not found in the repository root`); continue; }
  text[k] = fs.readFileSync(p, 'latin1');
}
if (text.main && text.compat) {
  const payload = (t) => t.slice(t.indexOf(MARKER));
  const a = payload(text.main);
  const b = payload(text.compat);
  if (a !== b) {
    const la = a.split('\r\n');
    const lb = b.split('\r\n');
    let i = 0;
    while (i < la.length && la[i] === lb[i]) i++;
    fail(`payloads differ at payload line ${i}: Main "${(la[i] || '').slice(0, 80)}" vs Compat "${(lb[i] || '').slice(0, 80)}"`);
  } else {
    console.log(`[ OK ] Main and Compat payloads are identical (${a.split('\r\n').length} lines)`);
  }
  const ed = (t) => (t.match(/^set "EVD_EDITION=(.*)"\r?$/m) || [])[1];
  if (ed(text.main) !== 'Main-25H2Plus') fail(`${files.main}: EVD_EDITION must be Main-25H2Plus (found ${ed(text.main)})`);
  if (ed(text.compat) !== 'Compat-24H2AndOlder') fail(`${files.compat}: EVD_EDITION must be Compat-24H2AndOlder (found ${ed(text.compat)})`);
}
// The guide PDF must be rebuilt (node tools/build-guide.mjs) whenever guide.html or the version changes
try {
  const guideSrc = path.join(ROOT, 'docs', 'guide', 'guide.html');
  const recorded = path.join(ROOT, 'docs', 'guide', 'guide.source.sha256');
  const version = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8')).version;
  const want = crypto.createHash('sha256').update(fs.readFileSync(guideSrc, 'utf8').replace(/\r\n/g, '\n') + '\nversion=' + version).digest('hex');
  const have = fs.existsSync(recorded) ? fs.readFileSync(recorded, 'utf8').split(/\s+/)[0] : '';
  if (have !== want) fail('docs/guide/guide.html or the version changed since the PDF was built: run "node tools/build-guide.mjs" and commit the PDF and docs/guide/guide.source.sha256');
  else console.log('[ OK ] Guide PDF matches guide.html and the version (docs/guide/guide.source.sha256)');
} catch (e) { fail('guide staleness check could not run: ' + e.message); }
if (fs.existsSync(path.join(ROOT, 'scripts'))) fail('scripts/ folder exists again: both editions live in the repository root');

console.log(failures ? `check-editions: ${failures} problem(s)` : 'check-editions: all checks passed');
process.exit(failures ? 1 : 0);
