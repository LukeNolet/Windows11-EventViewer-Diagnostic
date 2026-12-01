#!/usr/bin/env node
/**
 * sync-launcher.mjs - copy the shared launcher block into .cmd files.
 *
 * Source of truth: github.com/LukeNolet/Powershell-sub-components- tools/sync-launcher.mjs
 *
 * Usage:
 *   node tools/sync-launcher.mjs                 sync every launcherFiles entry in toolkit.json
 *   node tools/sync-launcher.mjs a.cmd b.cmd     sync only these files
 *   node tools/sync-launcher.mjs --sums          also rewrite the SHA256SUMS file from toolkit.json
 *
 * Each target must already contain the ":: >>> LAUNCHER v1" and ":: <<< LAUNCHER v1"
 * marker lines; everything between them (inclusive) is replaced with
 * tools/launcher-block.cmd (or launcher/launcher-block.cmd in the sub-components repo).
 * Files are written as ASCII with CRLF line endings.
 */
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const START = ':: >>> LAUNCHER v1';
const END = ':: <<< LAUNCHER v1';

const args = process.argv.slice(2);
const writeSums = args.includes('--sums');
let targets = args.filter((a) => !a.startsWith('--'));

const cfgPath = path.join(ROOT, 'toolkit.json');
const cfg = fs.existsSync(cfgPath) ? JSON.parse(fs.readFileSync(cfgPath, 'utf8')) : {};
if (targets.length === 0) targets = cfg.launcherFiles || [];

const blockRel = ['tools/launcher-block.cmd', 'launcher/launcher-block.cmd'].find((r) => fs.existsSync(path.join(ROOT, r)));
if (!blockRel) { console.error('launcher-block.cmd not found'); process.exit(1); }
const blockLines = fs.readFileSync(path.join(ROOT, blockRel), 'latin1').replace(/\r\n/g, '\n').replace(/\n$/, '').split('\n');

let errors = 0;
for (const rel of targets) {
  const p = path.resolve(ROOT, rel);
  const lines = fs.readFileSync(p, 'latin1').replace(/\r\n/g, '\n').split('\n');
  const s = lines.findIndex((l) => l === START || l.startsWith(START + ' '));
  const e = lines.findIndex((l) => l === END);
  if (s < 0 || e < s) {
    console.error(`[SKIP] ${rel}: no launcher markers; add the block by hand first (see launcher/README.md)`);
    errors++;
    continue;
  }
  const out = [...lines.slice(0, s), ...blockLines, ...lines.slice(e + 1)].join('\r\n');
  const before = fs.readFileSync(p, 'latin1');
  if (out !== before) {
    fs.writeFileSync(p, out, 'latin1');
    console.log(`[SYNC] ${rel}`);
  } else {
    console.log(`[SAME] ${rel}`);
  }
}

if (writeSums && cfg.sha256sums) {
  const sumsPath = path.join(ROOT, cfg.sha256sums);
  const old = fs.existsSync(sumsPath) ? fs.readFileSync(sumsPath, 'utf8').split(/\r?\n/) : [];
  const listed = old.map((l) => l.trim().match(/^[0-9a-fA-F]{64}\s+\*?(.+)$/)).filter(Boolean).map((m) => m[1]);
  const files = listed.length ? listed : (cfg.launcherFiles || []);
  const body = files.map((f) => {
    const h = crypto.createHash('sha256').update(fs.readFileSync(path.join(ROOT, f.replace(/\\/g, '/')))).digest('hex');
    return `${h}  ${f}`;
  }).join('\n') + '\n';
  fs.writeFileSync(sumsPath, body);
  console.log(`[SUMS] ${cfg.sha256sums} (${files.length} files)`);
}
process.exit(errors ? 1 : 0);
