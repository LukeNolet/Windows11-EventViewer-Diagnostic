#!/usr/bin/env node
// Builds docs/Windows11_EventViewer_Diagnostics_Guide.pdf from docs/guide/guide.html.
// Usage: node tools/build-guide.mjs
// Needs Playwright with Chromium (npm install --no-save playwright; npx playwright install chromium).
// Rules for editing the guide: docs/AI_README_GEMINI.md
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SRC = path.join(ROOT, 'docs', 'guide', 'guide.html');
const OUT = path.join(ROOT, 'docs', 'Windows11_EventViewer_Diagnostics_Guide.pdf');
const version = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8')).version;

let chromium;
try {
  ({ chromium } = createRequire(import.meta.url)('playwright'));
} catch {
  console.error('Playwright is not installed. Run: npm install --no-save playwright && npx playwright install chromium');
  process.exit(1);
}

const html = fs.readFileSync(SRC, 'utf8').replaceAll('{{VERSION}}', version);
const tmp = path.join(ROOT, 'docs', 'guide', '.guide.build.html');
fs.writeFileSync(tmp, html);
const browser = await chromium.launch();
try {
  const page = await browser.newPage();
  await page.goto(pathToFileURL(tmp).href, { waitUntil: 'load' });
  await page.pdf({
    path: OUT,
    format: 'A4',
    printBackground: true,
    displayHeaderFooter: true,
    headerTemplate: '<span></span>',
    footerTemplate: `<div style="font-size:7pt;color:#5a6573;width:100%;text-align:center;">Event Viewer Diagnostics v${version} - page <span class="pageNumber"></span> of <span class="totalPages"></span></div>`,
    margin: { top: '16mm', bottom: '18mm', left: '15mm', right: '15mm' },
  });
} finally {
  await browser.close();
  fs.rmSync(tmp, { force: true });
}
console.log(`[GUIDE] ${path.relative(ROOT, OUT)} (v${version})`);
