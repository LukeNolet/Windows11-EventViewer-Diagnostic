import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { analyzeScript, normalizeToCrlf, searchScriptLines } from './scriptParser';

test('analyzes the real Invoke-EventViewerDiagnostics.cmd cleanly', () => {
  const raw = readFileSync(resolve(process.cwd(), 'scripts/Invoke-EventViewerDiagnostics.cmd'), 'utf8');
  const analysis = analyzeScript(raw);

  assert.equal(analysis.version, '2.0.0');
  assert.equal(analysis.isPureAscii, true);
  assert.equal(analysis.hasStrictCrlf, true);
  assert.ok(analysis.markerLine > 100);
  assert.ok(analysis.maxCmdLineLength < 1000);
  assert.equal(analysis.functionNames.length, 22);
  assert.equal(analysis.sections.length, 9); // CMD Bootstrap + Modules 1..7 + Main
});

test('normalizeToCrlf converts LF to strict CRLF', () => {
  const result = normalizeToCrlf('@echo off\necho ok');
  assert.equal(result, '@echo off\r\necho ok\r\n');
  assert.equal(analyzeScript(result).hasStrictCrlf, true);
});

test('searchScriptLines performs case-insensitive line search with offsets', () => {
  const lines = ['Set-StrictMode -Version 2.0', 'wevtutil epl System', 'Compress-Archive'];
  assert.deepEqual(searchScriptLines(lines, 'WEVTUTIL', 100), [101]);
  assert.deepEqual(searchScriptLines(lines, '', 1), []);
});
