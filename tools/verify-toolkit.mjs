#!/usr/bin/env node
/**
 * verify-toolkit.mjs - shared repo check for Luke's Windows toolkit scripts.
 *
 * Source of truth: github.com/LukeNolet/Powershell-sub-components- tools/verify-toolkit.mjs
 * Each tool repo vendors this file (plus tools/launcher-block.cmd) and runs it
 * on every pull request. No dependencies: Node 18+ only.
 *
 * Usage:  node tools/verify-toolkit.mjs [repoRoot]
 * Config: <repoRoot>/toolkit.json
 *   {
 *     "tool": "Event Viewer Diagnostic",
 *     "launcherFiles": ["scripts/Invoke-EventViewerDiagnostics.cmd"],
 *     "versionFiles": ["CHANGELOG.md", "package.json", "metadata.json"],   // optional
 *     "sha256sums": "SHA256SUMS.txt",                                       // optional
 *     "ignore": ["node_modules/", "dist/"],                                 // optional prefixes
 *     "functionPrefix": "Evd"                                               // optional, see check 9
 *   }
 *
 * Checks:
 *  1. Every tracked .cmd/.bat/.ps1/.psm1 file is pure ASCII with CRLF line endings.
 *  2. Each launcher file holds exactly one ":: >>> LAUNCHER v1" ... ":: <<< LAUNCHER v1"
 *     block, byte-identical to tools/launcher-block.cmd.
 *  3. Each launcher file sets TOOL_NAME, TOOL_VERSION and TOOL_TITLE before the block,
 *     defines :TOOL_ADAPTER after it, and has exactly one "#===PS1_START===" line after that.
 *  4. The ":: Version : X.Y.Z" header line matches TOOL_VERSION, and all launcher files
 *     in the repo carry the same version.
 *  5. That version agrees with CHANGELOG.md (newest entry), package.json and
 *     metadata.json when they are listed in versionFiles.
 *  6. Forbidden patterns that earlier versions shipped and later fixed are absent.
 *  6b. Batch lines above the payload marker stay under 1000 characters.
 *  7. TOOL_ADMIN_REASON / TOOL_TITLE contain no characters that break cmd echo.
 *  8. SHA256SUMS.txt (when configured) matches the files it lists.
 *  9. Composability (docs/ARCHITECTURE.md in Powershell-sub-components-), so a tool's
 *     modules can be embedded next to other tools' modules in a host or all-in-one script:
 *     a. no PowerShell function is defined twice in one launcher payload (the second
 *        definition would silently replace the first);
 *     b. no tool function uses the shared "Toolkit" noun prefix;
 *     c. when toolkit.json sets "functionPrefix", every function the tool defines
 *        (its own component files and the payload outside COMPONENT blocks) has a noun
 *        that starts with that prefix: Get-EvdRecency, Invoke-SbTool;
 *     d. tool module files (components/*.ps1 that are not shared Toolkit-*.ps1) never
 *        call "exit": only the launcher's last payload lines end the process.
 *
 * Exit code: 0 when every check passes, 1 otherwise.
 */
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ARGS = process.argv.slice(2);
const QUIET = ARGS.includes('--quiet') || ARGS.includes('-q');
const POS_ARGS = ARGS.filter((a) => a !== '--quiet' && a !== '-q');
const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(POS_ARGS[0] || path.join(HERE, '..'));
const BLOCK_START = ':: >>> LAUNCHER v1';
const BLOCK_END = ':: <<< LAUNCHER v1';
const MARKER = '#===PS1_START===';
const SCRIPT_EXT = /\.(cmd|bat|ps1|psm1)$/i;

const FORBIDDEN = [
  { name: 'temp-file UAC elevation (elev_*.ps1)', re: /elev_[^\s"']*\.ps1/i },
  { name: 'wrong High-integrity SID S-1-5-16-12288 (use S-1-16-12288)', re: /S-1-5-16-12288/ },
  { name: 'pwsh lookup via %ProgramFiles% (use %PF64% / ProgramW6432)', re: /%ProgramFiles%\\PowerShell\\7/i },
  { name: 'legacy payload marker ::___PS_BEGIN___', re: /::___PS_BEGIN___/ },
  { name: 'Sysnative cmd.exe passed to Windows Terminal', re: /--\s+"%SYS_DIR%\\cmd\.exe"/i },
];

let failures = 0;
let checks = 0;
const fail = (msg) => { failures++; console.error(`[FAIL] ${msg}`); };
const ok = (msg) => { if (!QUIET) console.log(`[ OK ] ${msg}`); };

function readConfig() {
  const p = path.join(ROOT, 'toolkit.json');
  if (!fs.existsSync(p)) {
    fail('toolkit.json not found at repo root');
    return null;
  }
  try {
    return JSON.parse(fs.readFileSync(p, 'utf8'));
  } catch (e) {
    fail(`toolkit.json is not valid JSON: ${e.message}`);
    return null;
  }
}

function listTracked(ignore) {
  let files;
  try {
    files = execFileSync('git', ['ls-files', '-z'], { cwd: ROOT, encoding: 'utf8' }).split('\0').filter(Boolean);
  } catch {
    files = [];
    const walk = (dir) => {
      for (const ent of fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true })) {
        if (ent.name === '.git' || ent.name === 'node_modules') continue;
        const rel = dir ? `${dir}/${ent.name}` : ent.name;
        if (ent.isDirectory()) walk(rel); else files.push(rel);
      }
    };
    walk('');
  }
  return files.filter((f) => !ignore.some((pre) => f.startsWith(pre)) && fs.existsSync(path.join(ROOT, f)));
}

function checkAsciiCrlf(rel, buf) {
  checks++;
  for (let i = 0; i < buf.length; i++) {
    if (buf[i] > 0x7f) {
      const line = buf.subarray(0, i).toString('latin1').split('\n').length;
      fail(`${rel}: non-ASCII byte 0x${buf[i].toString(16)} on line ${line}`);
      return;
    }
  }
  const text = buf.toString('latin1');
  const lf = (text.match(/\n/g) || []).length;
  const crlf = (text.match(/\r\n/g) || []).length;
  if (lf !== crlf) fail(`${rel}: ${lf - crlf} of ${lf} line endings are LF only (must be CRLF)`);
}

function getSetVar(lines, name) {
  const re = new RegExp(`^set "${name}=(.*)"\\s*$`, 'i');
  for (const l of lines) {
    const m = l.match(re);
    if (m) return m[1];
  }
  return null;
}

function checkLauncher(rel, text, canonicalBlock) {
  const lines = text.split('\r\n');
  const starts = lines.reduce((a, l, i) => (l === BLOCK_START || l.startsWith(BLOCK_START + ' ') ? a.concat(i) : a), []);
  const ends = lines.reduce((a, l, i) => (l === BLOCK_END ? a.concat(i) : a), []);
  checks++;
  if (starts.length !== 1 || ends.length !== 1 || ends[0] < starts[0]) {
    fail(`${rel}: expected exactly one launcher block (found ${starts.length} start / ${ends.length} end markers)`);
    return null;
  }
  const [s, e] = [starts[0], ends[0]];
  const block = lines.slice(s, e + 1).join('\r\n') + '\r\n';
  if (block !== canonicalBlock) {
    const want = canonicalBlock.split('\r\n');
    const got = block.split('\r\n');
    let i = 0;
    while (i < want.length && want[i] === got[i]) i++;
    fail(`${rel}: launcher block differs from the shared launcher-block.cmd at block line ${i + 1} (file line ${s + i + 1}). Run: node tools/sync-launcher.mjs ${rel}`);
  }

  const head = lines.slice(0, s);
  const tail = lines.slice(e + 1);
  const cfg = {};
  for (const v of ['TOOL_NAME', 'TOOL_VERSION', 'TOOL_TITLE', 'TOOL_ADMIN_REASON', 'TOOL_ADMIN_REASON2', 'TOOL_UAC_DEFAULT']) {
    cfg[v] = getSetVar(head, v);
  }
  checks++;
  for (const v of ['TOOL_NAME', 'TOOL_VERSION', 'TOOL_TITLE']) {
    if (cfg[v] === null || cfg[v] === '') fail(`${rel}: ${v} must be set above the launcher block`);
  }
  if (cfg.TOOL_VERSION && !/^\d+\.\d+\.\d+$/.test(cfg.TOOL_VERSION)) {
    fail(`${rel}: TOOL_VERSION "${cfg.TOOL_VERSION}" is not SemVer X.Y.Z`);
  }
  if (cfg.TOOL_UAC_DEFAULT && !/^[YN]$/i.test(cfg.TOOL_UAC_DEFAULT)) {
    fail(`${rel}: TOOL_UAC_DEFAULT must be Y or N`);
  }
  for (const v of ['TOOL_NAME', 'TOOL_ADMIN_REASON', 'TOOL_ADMIN_REASON2']) {
    if (cfg[v] && /[&|<>^%!()"]/.test(cfg[v])) fail(`${rel}: ${v} contains a character that breaks cmd echo (& | < > ^ % ! ( ) ")`);
  }
  if (cfg.TOOL_TITLE && /[;"%]/.test(cfg.TOOL_TITLE)) fail(`${rel}: TOOL_TITLE must not contain ; " or %`);

  checks++;
  const hdr = head.map((l) => l.match(/^::\s*Version\s*:\s*(\S+)\s*$/i)).find(Boolean);
  if (!hdr) fail(`${rel}: missing ":: Version : X.Y.Z" header line above the block`);
  else if (cfg.TOOL_VERSION && hdr[1] !== cfg.TOOL_VERSION) fail(`${rel}: header version ${hdr[1]} != TOOL_VERSION ${cfg.TOOL_VERSION}`);

  checks++;
  const adapter = tail.findIndex((l) => /^:TOOL_ADAPTER\s*$/i.test(l));
  const markers = lines.reduce((a, l, i) => (l === MARKER ? a.concat(i) : a), []);
  if (adapter < 0) fail(`${rel}: :TOOL_ADAPTER label missing after the launcher block`);
  if (markers.length !== 1) fail(`${rel}: expected exactly one "${MARKER}" line, found ${markers.length}`);
  else if (markers[0] < e) fail(`${rel}: payload marker must come after the launcher block`);
  else if (adapter >= 0 && e + 1 + adapter > markers[0]) fail(`${rel}: :TOOL_ADAPTER must come before the payload marker`);
  else if (adapter >= 0) {
    const adapterBody = lines.slice(e + 1 + adapter + 1, markers[0]);
    if (!adapterBody.some((l) => /^\s*goto\s+:eof\s*$/i.test(l) || /^\s*exit\s+\/b\b/i.test(l))) {
      fail(`${rel}: :TOOL_ADAPTER must end with "goto :eof"`);
    }
  }
  return cfg.TOOL_VERSION;
}

function readVersionFrom(rel) {
  const p = path.join(ROOT, rel);
  if (!fs.existsSync(p)) { fail(`versionFiles: ${rel} not found`); return null; }
  const text = fs.readFileSync(p, 'utf8');
  if (rel.toLowerCase().endsWith('.json')) {
    try {
      const j = JSON.parse(text);
      return j.version ?? null;
    } catch { fail(`${rel}: invalid JSON`); return null; }
  }
  if (/changelog/i.test(rel)) {
    const m = text.match(/^##\s*\[?v?(\d+\.\d+\.\d+)\]?/m);
    return m ? m[1] : null;
  }
  const m = text.match(/(\d+\.\d+\.\d+)/);
  return m ? m[1] : null;
}

function checkSums(rel) {
  const p = path.join(ROOT, rel);
  checks++;
  if (!fs.existsSync(p)) { fail(`${rel} configured but not found`); return; }
  for (const line of fs.readFileSync(p, 'utf8').split(/\r?\n/)) {
    const m = line.trim().match(/^([0-9a-fA-F]{64})\s+\*?(.+)$/);
    if (!m) continue;
    const target = path.join(ROOT, m[2].replace(/\\/g, '/'));
    if (!fs.existsSync(target)) { fail(`${rel}: listed file ${m[2]} does not exist`); continue; }
    const h = crypto.createHash('sha256').update(fs.readFileSync(target)).digest('hex');
    if (h.toLowerCase() !== m[1].toLowerCase()) fail(`${rel}: hash mismatch for ${m[2]} (run tools/sync-launcher.mjs --sums or regenerate)`);
  }
}

const FUNC_RE = /^\s*function\s+(?:(?:global|script):)?([A-Za-z]+)-([A-Za-z0-9_]+)\b/i;
const SHARED_FILE = /(^|\/)Toolkit-[A-Za-z0-9]+\.ps1$/;

// Functions defined in tool-owned code: everything outside "# >>> COMPONENT" blocks that
// embed shared Toolkit-*.ps1 files. Returns [{ name, noun, line }].
function toolFunctions(text, { skipShared }) {
  const out = [];
  let inShared = false;
  const lines = text.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i];
    const s = l.match(/^# >>> COMPONENT (\S+)\s*$/);
    if (s) { inShared = skipShared && SHARED_FILE.test(s[1]); continue; }
    if (/^# <<< COMPONENT /.test(l)) { inShared = false; continue; }
    if (inShared) continue;
    const m = l.match(FUNC_RE);
    if (m) out.push({ name: `${m[1]}-${m[2]}`, noun: m[2], line: i + 1 });
  }
  return out;
}

function checkComposability(cfg, files) {
  const prefix = cfg.functionPrefix || '';
  if (prefix && !/^[A-Z][a-z]+$/.test(prefix)) fail(`toolkit.json: functionPrefix "${prefix}" must be one capital letter followed by lower-case letters (Evd, Sb)`);
  const nounOk = (noun) => noun.startsWith(prefix) && (noun.length === prefix.length || /[A-Z0-9]/.test(noun[prefix.length]));
  let defined = 0;

  // (a) duplicates across the whole payload, shared components included.
  for (const rel of cfg.launcherFiles || []) {
    const p = path.join(ROOT, rel);
    if (!fs.existsSync(p)) continue;
    const text = fs.readFileSync(p, 'latin1');
    const idx = text.indexOf(MARKER);
    if (idx < 0) continue;
    const payload = text.slice(idx);
    const offset = text.slice(0, idx).split('\n').length - 1;
    const seen = new Map();
    checks++;
    for (const f of toolFunctions(payload, { skipShared: false })) {
      const key = f.name.toLowerCase();
      if (seen.has(key)) fail(`${rel}: function ${f.name} is defined twice (lines ${seen.get(key) + offset} and ${f.line + offset}); the second silently replaces the first`);
      else seen.set(key, f.line);
    }
    // (b) and (c) for code written inline in the launcher payload.
    for (const f of toolFunctions(payload, { skipShared: true })) {
      if (/^Toolkit/.test(f.noun)) continue; // embedded copies are checked by check-shared-drift
      defined++;
      checks++;
      if (prefix && !nounOk(f.noun)) fail(`${rel}:${f.line + offset}: ${f.name} does not use the tool prefix "${prefix}" (functionPrefix in toolkit.json)`);
    }
  }

  // (b), (c) and (d) for the tool's own component files.
  for (const rel of files.filter((f) => /^(components|modular\/lib\/components)\/.+\.ps1$/i.test(f) && !SHARED_FILE.test(f))) {
    const text = fs.readFileSync(path.join(ROOT, rel), 'latin1');
    for (const f of toolFunctions(text, { skipShared: false })) {
      defined++;
      checks++;
      if (/^Toolkit/.test(f.noun)) fail(`${rel}:${f.line}: ${f.name} uses the shared "Toolkit" prefix; tool functions must not`);
      else if (prefix && !nounOk(f.noun)) fail(`${rel}:${f.line}: ${f.name} does not use the tool prefix "${prefix}" (functionPrefix in toolkit.json)`);
    }
    checks++;
    const lines = text.split(/\r?\n/);
    const ex = lines.findIndex((l) => /^\s*exit(\s|$|;)/i.test(l.replace(/#.*$/, '')) || /[;{]\s*exit(\s+\S+)?\s*(;|}|$)/i.test(l.replace(/#.*$/, '')));
    if (ex >= 0) fail(`${rel}:${ex + 1}: a module file calls exit; return a code and let the launcher exit`);
  }
  ok(`${defined} tool functions checked for duplicates${prefix ? ` and the "${prefix}" prefix` : ' (no functionPrefix set yet)'}`);
}

function main() {
  const cfg = readConfig();
  if (!cfg) return;
  const ignore = cfg.ignore || ['node_modules/', 'dist/'];

  const blockRel = ['tools/launcher-block.cmd', 'launcher/launcher-block.cmd']
    .find((r) => fs.existsSync(path.join(ROOT, r)));
  let canonical = null;
  if (!blockRel) fail('tools/launcher-block.cmd not found');
  else {
    const buf = fs.readFileSync(path.join(ROOT, blockRel));
    checkAsciiCrlf(blockRel, buf);
    canonical = buf.toString('latin1');
  }

  const files = listTracked(ignore);
  const scripts = files.filter((f) => SCRIPT_EXT.test(f));
  for (const rel of scripts) {
    const buf = fs.readFileSync(path.join(ROOT, rel));
    checkAsciiCrlf(rel, buf);
    const text = buf.toString('latin1');
    if (/\.(cmd|bat)$/i.test(rel)) {
      checks++;
      const cmdPart = text.includes(MARKER) ? text.slice(0, text.indexOf(MARKER)) : text;
      const longLine = cmdPart.split('\r\n').findIndex((l) => l.length > 1000);
      if (longLine >= 0) fail(`${rel}: batch line ${longLine + 1} is longer than 1000 characters (split it with ^ continuation)`);
    }
    for (const rule of FORBIDDEN) {
      checks++;
      if (rule.re.test(text)) fail(`${rel}: forbidden pattern - ${rule.name}`);
    }
  }
  ok(`${scripts.length} script files checked for ASCII, CRLF and forbidden patterns`);

  const versions = new Map();
  for (const rel of cfg.launcherFiles || []) {
    const p = path.join(ROOT, rel);
    if (!fs.existsSync(p)) { fail(`launcherFiles: ${rel} not found`); continue; }
    if (!canonical) continue;
    const v = checkLauncher(rel, fs.readFileSync(p).toString('latin1'), canonical);
    if (v) versions.set(rel, v);
  }
  ok(`${(cfg.launcherFiles || []).length} launcher files checked against the shared block`);

  checks++;
  const distinct = [...new Set(versions.values())];
  if (distinct.length > 1) {
    fail(`launcher files disagree on TOOL_VERSION: ${[...versions].map(([f, v]) => `${f}=${v}`).join(', ')}`);
  }
  const repoVersion = distinct[0];
  if (repoVersion) {
    for (const rel of cfg.versionFiles || []) {
      checks++;
      const v = readVersionFrom(rel);
      if (v === null) fail(`${rel}: no version found`);
      else if (v !== repoVersion) fail(`${rel}: version ${v} != launcher TOOL_VERSION ${repoVersion}`);
    }
    ok(`version ${repoVersion} checked against ${(cfg.versionFiles || []).length} version files`);
  }

  if (cfg.sha256sums) checkSums(cfg.sha256sums);

  checkComposability(cfg, files);

  if (!QUIET) console.log('');
  if (failures) {
    console.error(`verify-toolkit: ${failures} problem(s) found in ${checks} checks.`);
  } else {
    console.log(`verify-toolkit: all ${checks} checks passed.`);
  }
}

main();
process.exit(failures ? 1 : 0);
