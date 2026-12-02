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
 * The Intune edition (BETA, Invoke-EventViewerDiagnostics-Intune.cmd) is the same payload plus the
 * Intune MDM Diagnostic modules. Its payload with the guest blocks removed (components/shared files
 * that only the guest needs, and every modules/intune/ file) must equal the Main payload, its launcher
 * block must equal Main's, and its EVD_EDITION must be Intune-Beta.
 *
 * Usage: node tools/check-editions.mjs   (exit 0 = in sync, 1 = drift)
 */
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
// --- Intune edition (beta) ---------------------------------------------------------------------
const intuneRel = 'Invoke-EventViewerDiagnostics-Intune.cmd';
const intunePath = path.join(ROOT, intuneRel);
if (fs.existsSync(intunePath) && text.main) {
  const it = fs.readFileSync(intunePath, 'latin1');
  const edI = (it.match(/^set "EVD_EDITION=(.*)"\r?$/m) || [])[1];
  if (edI !== 'Intune-Beta') fail(`${intuneRel}: EVD_EDITION must be Intune-Beta (found ${edI})`);
  const blk = (t) => { const a = t.indexOf(':: >>> LAUNCHER v1'); const b = t.indexOf(':: <<< LAUNCHER v1'); return a < 0 || b < 0 ? '' : t.slice(a, b); };
  if (blk(it) !== blk(text.main) || blk(it) === '') fail(`${intuneRel}: launcher block differs from the Main file`);
  // Remove the guest blocks (shared extras + modules/intune) from the Intune payload, then compare with Main.
  const mainComps = new Set([...text.main.matchAll(/^# >>> COMPONENT (\S+)\s*$/gm)].map((m) => m[1]));
  const lines = it.slice(it.indexOf(MARKER)).split('\r\n');
  const kept = [];
  let skipping = null;
  let removed = 0;
  for (const l of lines) {
    const st = l.match(/^# >>> COMPONENT (\S+)\s*$/);
    if (!skipping && st && !mainComps.has(st[1])) {
      if (!/^components\/shared\/Toolkit-[A-Za-z0-9]+\.ps1$|^modules\/intune\/IntuneMdm-[A-Za-z0-9]+\.ps1$/.test(st[1])) fail(`${intuneRel}: unexpected extra component ${st[1]}`);
      skipping = st[1]; removed++; continue;
    }
    if (skipping) { if (l === `# <<< COMPONENT ${skipping}`) skipping = null; continue; }
    kept.push(l);
  }
  // The guest block comments sit between component blocks: drop the two comment groups the edition adds.
  const cleaned = kept.filter((l) => !/^# Intune edition only: |^# windows11-intune-mdm-diagnostic components\/ /.test(l));
  const mainLines = text.main.slice(text.main.indexOf(MARKER)).split('\r\n');
  if (cleaned.join('\r\n') !== mainLines.join('\r\n')) {
    let i = 0; while (i < cleaned.length && cleaned[i] === mainLines[i]) i++;
    fail(`${intuneRel}: payload minus the guest blocks differs from Main at payload line ${i}: Intune "${(cleaned[i] || '').slice(0, 80)}" vs Main "${(mainLines[i] || '').slice(0, 80)}"`);
  } else {
    console.log(`[ OK ] Intune edition = Main payload + ${removed} guest components`);
  }
  // A function defined twice in one payload silently replaces the first (verify-toolkit check 9a, which does
  // not cover this file because the guest's Imd prefix is not the tool prefix).
  const seen = new Map();
  for (const [n, l] of lines.entries()) {
    const m = l.match(/^\s*function\s+(?:(?:global|script):)?([A-Za-z]+-[A-Za-z0-9_]+)\b/i);
    if (!m) continue;
    const k = m[1].toLowerCase();
    if (seen.has(k)) fail(`${intuneRel}: function ${m[1]} is defined twice (payload lines ${seen.get(k)} and ${n})`);
    else seen.set(k, n);
  }
  console.log(`[ OK ] Intune edition: ${seen.size} functions, none defined twice`);
}
if (fs.existsSync(path.join(ROOT, 'scripts'))) fail('scripts/ folder exists again: both editions live in the repository root');

console.log(failures ? `check-editions: ${failures} problem(s)` : 'check-editions: all checks passed');
process.exit(failures ? 1 : 0);
