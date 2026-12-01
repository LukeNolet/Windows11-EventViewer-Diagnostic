export interface ScriptSection {
  id: string;
  label: string;
  shortLabel: string;
  startLine: number; // 1-based inclusive
  endLine: number;   // 1-based inclusive
  lineCount: number;
}

export interface ScriptAnalysis {
  version: string;
  lines: string[];
  totalLines: number;
  byteLength: number;
  isPureAscii: boolean;
  hasStrictCrlf: boolean;
  markerLine: number; // 1-based, or -1 if missing
  cmdLineCount: number;
  psLineCount: number;
  maxCmdLineLength: number;
  functionNames: string[];
  sections: ScriptSection[];
}

export function normalizeToCrlf(raw: string): string {
  const lf = raw.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
  const crlf = lf.replace(/\n/g, '\r\n');
  return crlf.endsWith('\r\n') ? crlf : `${crlf}\r\n`;
}

export function analyzeScript(raw: string): ScriptAnalysis {
  let isPureAscii = true;
  for (let i = 0; i < raw.length; i += 1) {
    const code = raw.charCodeAt(i);
    if (code > 127 || (code < 32 && code !== 9 && code !== 10 && code !== 13)) {
      isPureAscii = false;
      break;
    }
  }

  let hasBareLf = false;
  let hasBareCr = false;
  for (let i = 0; i < raw.length; i += 1) {
    const c = raw.charCodeAt(i);
    if (c === 10 && (i === 0 || raw.charCodeAt(i - 1) !== 13)) {
      hasBareLf = true;
      break;
    }
    if (c === 13 && (i + 1 >= raw.length || raw.charCodeAt(i + 1) !== 10)) {
      hasBareCr = true;
      break;
    }
  }
  const hasStrictCrlf = raw.length > 0 && !hasBareLf && !hasBareCr;

  const lines = raw.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
  if (lines.length > 0 && lines[lines.length - 1] === '') {
    lines.pop();
  }

  let version = 'Unknown';
  let markerLine = -1;
  const functionNames: string[] = [];

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (version === 'Unknown') {
      const vm = line.match(/^::\s*Version\s*:\s*([0-9.]+)/i);
      if (vm) version = vm[1];
    }
    if (markerLine === -1 && line === '#===PS1_START===') {
      markerLine = i + 1;
    }
    const fm = line.match(/^function\s+([A-Za-z0-9-]+)\s*\{/);
    if (fm) {
      functionNames.push(fm[1]);
    }
  }

  const cmdLines = markerLine > 0 ? lines.slice(0, markerLine - 1) : lines;
  const maxCmdLineLength = cmdLines.reduce((max, l) => Math.max(max, l.length), 0);
  const psLineCount = markerLine > 0 ? lines.length - markerLine : 0;

  // Discover section headers in PowerShell payload
  const anchors: Array<{ id: string; label: string; shortLabel: string; startLine: number }> = [
    {
      id: 'cmd-bootstrap',
      label: 'CMD Bootstrap & In-Memory Loader',
      shortLabel: 'CMD Bootstrap',
      startLine: 1,
    },
  ];

  const shortLabels: Record<string, string> = {
    '1': 'Module 1: Run State',
    '2': 'Module 2: System Context',
    '3': 'Module 3: Safe Queries',
    '4': 'Module 4: Triage Engine',
    '5': 'Module 5: Update Timeline',
    '6': 'Module 6: .evtx Exports',
    '7': 'Module 7: Companion',
    '8': 'Module 8: AI Report',
    '9': 'Module 9: ZIP Packaging',
  };

  let sawComponent = false;
  for (let i = Math.max(0, markerLine); i < lines.length; i += 1) {
    const line = lines[i];
    const modMatch = line.match(/^#\s*MODULE\s+(\d+)\s*:\s*(.+)$/);
    if (!sawComponent && /^#\s*>>>\s*COMPONENT\s+/.test(line)) {
      // Shared components are copied verbatim from LukeNolet/Powershell-sub-components-
      sawComponent = true;
      anchors.push({
        id: 'shared-components',
        label: 'Shared Components (verbatim copies)',
        shortLabel: 'Shared Components',
        startLine: i + 1,
      });
    } else if (modMatch) {
      const num = modMatch[1];
      const title = toTitleCase(modMatch[2].trim());
      anchors.push({
        id: `module-${num}`,
        label: `Module ${num}: ${title}`,
        shortLabel: shortLabels[num] ?? `Module ${num}`,
        startLine: Math.max(1, i), // include preceding separator border line
      });
    } else if (/^#\s*MAIN ENTRYPOINT\s*$/i.test(line)) {
      anchors.push({
        id: 'main-entrypoint',
        label: 'Main Entrypoint',
        shortLabel: 'Main',
        startLine: Math.max(1, i),
      });
    }
  }

  const sections: ScriptSection[] = anchors.map((anchor, idx) => {
    const nextStart = idx + 1 < anchors.length ? anchors[idx + 1].startLine - 1 : lines.length;
    const endLine = Math.max(anchor.startLine, nextStart);
    return {
      ...anchor,
      endLine,
      lineCount: endLine - anchor.startLine + 1,
    };
  });

  const byteLength = new TextEncoder().encode(raw).length;

  return {
    version,
    lines,
    totalLines: lines.length,
    byteLength,
    isPureAscii,
    hasStrictCrlf,
    markerLine,
    cmdLineCount: cmdLines.length,
    psLineCount,
    maxCmdLineLength,
    functionNames,
    sections,
  };
}

export function searchScriptLines(lines: string[], query: string, offsetStartLine = 1): number[] {
  const needle = query.trim().toLowerCase();
  if (!needle) return [];
  const matches: number[] = [];
  for (let i = 0; i < lines.length; i += 1) {
    if (lines[i].toLowerCase().includes(needle)) {
      matches.push(offsetStartLine + i);
    }
  }
  return matches;
}

function toTitleCase(input: string): string {
  const preserve = new Set([
    'WIN32', 'OSC', 'GET-WINEVENT', 'WEVTUTIL', 'EPL', 'AL', 'LOCALEMETADATA',
    'RAC', 'PNP', 'ZIP', 'GB', 'PS', 'EVTX', '.EVTX', 'CSV', 'UAC', 'CMD',
    'AI', 'WINRE', 'SB', 'DUMPS', 'TAR.EXE', '.NET', 'ZIPFILE', '25H2+', '<=24H2', 'WIN10',
  ]);
  return input
    .split(/\s+/)
    .map((word) => {
      const clean = word.replace(/[(),]/g, '');
      if (preserve.has(clean.toUpperCase())) {
        return word;
      }
      if (/^[0-9;:.]+$/.test(clean) || clean === '&' || clean === '/' || clean === '+') {
        return word;
      }
      return word.charAt(0).toUpperCase() + word.slice(1).toLowerCase();
    })
    .join(' ');
}
