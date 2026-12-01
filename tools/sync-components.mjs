#!/usr/bin/env node
/**
 * sync-components.mjs - embed PowerShell component files into standalone .cmd payloads.
 *
 * Source of truth: github.com/LukeNolet/Powershell-sub-components- tools/sync-components.mjs
 * (first written in Windows11-SecureBoot2023-Audit-Enroll PR #2).
 *
 * A standalone toolkit .cmd must run as a single file, so every component it needs is
 * pasted into its embedded PowerShell payload between two marker lines:
 *
 *   # >>> COMPONENT components/shared/Toolkit-Log.ps1
 *   ...exact copy of that file...
 *   # <<< COMPONENT components/shared/Toolkit-Log.ps1
 *
 * The path is relative to the repo root. The files under components/ are the only
 * place to edit a component; this script copies them into every launcher.
 *
 * Usage:
 *   node tools/sync-components.mjs            rewrite every launcherFiles entry in toolkit.json
 *   node tools/sync-components.mjs a.cmd      rewrite only these files
 *   node tools/sync-components.mjs --check    report drift and exit 1, change nothing (PR check)
 *
 * Files are read and written as ASCII with CRLF line endings. No dependencies: Node 18+.
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const START = /^# >>> COMPONENT (\S+)\s*$/;
const END = /^# <<< COMPONENT (\S+)\s*$/;

const args = process.argv.slice(2);
const check = args.includes('--check');
let targets = args.filter((a) => !a.startsWith('--'));
const cfgPath = path.join(ROOT, 'toolkit.json');
const cfg = fs.existsSync(cfgPath) ? JSON.parse(fs.readFileSync(cfgPath, 'utf8')) : {};
if (targets.length === 0) targets = cfg.launcherFiles || [];

const toLines = (text) => text.replace(/\r\n/g, '\n').replace(/\n$/, '').split('\n');

let problems = 0;
let embedded = 0;
for (const rel of targets) {
  const p = path.resolve(ROOT, rel);
  if (!fs.existsSync(p)) { console.error(`[FAIL] ${rel}: not found`); problems++; continue; }
  const before = fs.readFileSync(p, 'latin1');
  const lines = toLines(before);
  const out = [];
  let count = 0;
  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].match(START);
    if (!m) { out.push(lines[i]); continue; }
    const compRel = m[1];
    let j = i + 1;
    while (j < lines.length && !END.test(lines[j])) j++;
    if (j >= lines.length || lines[j].match(END)[1] !== compRel) {
      console.error(`[FAIL] ${rel}: COMPONENT ${compRel} has no matching end marker`);
      problems++;
      out.push(...lines.slice(i));
      break;
    }
    const compPath = path.join(ROOT, compRel);
    if (!fs.existsSync(compPath)) {
      console.error(`[FAIL] ${rel}: embedded component ${compRel} does not exist`);
      problems++;
      out.push(...lines.slice(i, j + 1));
    } else {
      const buf = fs.readFileSync(compPath);
      if (buf.some((b) => b > 0x7f)) { console.error(`[FAIL] ${compRel}: not pure ASCII`); problems++; }
      out.push(lines[i], ...toLines(buf.toString('latin1')), lines[j]);
      count++;
    }
    i = j;
  }
  embedded += count;
  const after = out.join('\r\n') + (before.endsWith('\n') ? '\r\n' : '');
  if (after === before) {
    console.log(`[SAME] ${rel} (${count} components)`);
  } else if (check) {
    console.error(`[FAIL] ${rel}: embedded components differ from components/. Run: node tools/sync-components.mjs`);
    problems++;
  } else {
    fs.writeFileSync(p, after, 'latin1');
    console.log(`[SYNC] ${rel} (${count} components)`);
  }
}
console.log(problems ? `sync-components: ${problems} problem(s).` : `sync-components: ${embedded} embedded component copies ${check ? 'match' : 'written'}.`);
process.exit(problems ? 1 : 0);
