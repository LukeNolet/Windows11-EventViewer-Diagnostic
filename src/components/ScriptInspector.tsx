import React, { useMemo, useState } from 'react';
import { Check, ChevronDown, ChevronUp, Copy, Search, X } from 'lucide-react';
import { ScriptAnalysis, searchScriptLines } from '../utils/scriptParser';

import type { ScriptVariant } from '../App';

interface ScriptInspectorProps {
  analysis: ScriptAnalysis;
  fileName: string;
  selectedVariant: ScriptVariant;
  onSelectVariant: (variant: ScriptVariant) => void;
}

export const ScriptInspector: React.FC<ScriptInspectorProps> = ({
  analysis,
  fileName,
  selectedVariant,
  onSelectVariant,
}) => {
  const [selectedSectionId, setSelectedSectionId] = useState<string>('all');
  const [searchQuery, setSearchQuery] = useState<string>('');
  const [activeMatchIdx, setActiveMatchIdx] = useState<number>(0);
  const [copied, setCopied] = useState<boolean>(false);

  const visibleRange = useMemo(() => {
    if (selectedSectionId === 'all') {
      return {
        label: 'Complete Polyglot Source',
        startLine: 1,
        endLine: analysis.totalLines,
        lines: analysis.lines,
      };
    }
    const found = analysis.sections.find((s) => s.id === selectedSectionId);
    if (!found) {
      return {
        label: 'Complete Polyglot Source',
        startLine: 1,
        endLine: analysis.totalLines,
        lines: analysis.lines,
      };
    }
    return {
      label: found.label,
      startLine: found.startLine,
      endLine: found.endLine,
      lines: analysis.lines.slice(found.startLine - 1, found.endLine),
    };
  }, [analysis, selectedSectionId]);

  const matchLineNumbers = useMemo(
    () => searchScriptLines(visibleRange.lines, searchQuery, visibleRange.startLine),
    [visibleRange, searchQuery]
  );

  const matchSet = useMemo(() => new Set(matchLineNumbers), [matchLineNumbers]);

  const activeLineNumber =
    matchLineNumbers.length > 0
      ? matchLineNumbers[activeMatchIdx % matchLineNumbers.length]
      : null;

  const jumpToMatch = (direction: 1 | -1) => {
    if (matchLineNumbers.length === 0) return;
    const nextIdx = (activeMatchIdx + direction + matchLineNumbers.length) % matchLineNumbers.length;
    setActiveMatchIdx(nextIdx);
    const targetLine = matchLineNumbers[nextIdx];
    const el = document.getElementById(`script-line-${targetLine}`);
    if (el) {
      el.scrollIntoView({ behavior: 'smooth', block: 'center' });
    }
  };

  const handleCopyVisible = async () => {
    try {
      await navigator.clipboard.writeText(visibleRange.lines.join('\r\n'));
      setCopied(true);
      setTimeout(() => setCopied(false), 1800);
    } catch {
      // Clipboard API unavailable
    }
  };

  const handleSwitchVariant = (variant: ScriptVariant) => {
    onSelectVariant(variant);
    setSelectedSectionId('all');
    setActiveMatchIdx(0);
  };

  return (
    <div className="space-y-6">
      {/* Standalone Script Switcher */}
      <div className="inline-flex rounded-md border border-slate-200 bg-slate-50 p-1 gap-1" role="tablist" aria-label="Standalone script edition">
        <button
          type="button"
          role="tab"
          aria-selected={selectedVariant === 'main'}
          onClick={() => handleSwitchVariant('main')}
          className={`px-3 py-1.5 text-xs font-semibold rounded transition-colors cursor-pointer ${
            selectedVariant === 'main'
              ? 'bg-white text-[#0067C0] shadow-xs border border-slate-200'
              : 'text-slate-600 hover:text-slate-900 border border-transparent'
          }`}
        >
          Main · Windows 11 25H2+ (26200+)
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={selectedVariant === 'compat'}
          onClick={() => handleSwitchVariant('compat')}
          className={`px-3 py-1.5 text-xs font-semibold rounded transition-colors cursor-pointer ${
            selectedVariant === 'compat'
              ? 'bg-white text-[#0067C0] shadow-xs border border-slate-200'
              : 'text-slate-600 hover:text-slate-900 border border-transparent'
          }`}
        >
          Compat · 24H2 &amp; Older / Server 2016–2025
        </button>
      </div>

      {/* Header & Real Static File Audit Summary */}
      <div className="space-y-4">
        <div>
          <h1 className="text-2xl font-bold tracking-tight text-slate-900 font-mono">
            {fileName}
          </h1>
          <div className="mt-1.5 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-slate-500 font-mono tabular-nums">
            <span>v{analysis.version}</span>
            <span aria-hidden="true">·</span>
            <span>{analysis.isPureAscii ? 'Pure 7-bit ASCII' : 'Non-ASCII detected'}</span>
            <span aria-hidden="true">·</span>
            <span>{analysis.hasStrictCrlf ? 'Strict CRLF' : 'Mixed line endings'}</span>
            <span aria-hidden="true">·</span>
            <span>{analysis.totalLines.toLocaleString()} lines</span>
            <span aria-hidden="true">·</span>
            <span>{(analysis.byteLength / 1024).toFixed(1)} KB</span>
          </div>
        </div>

        <dl className="grid grid-cols-2 md:grid-cols-4 gap-4 py-4 border-y border-slate-200">
          <div>
            <dt className="text-xs text-slate-500">CMD Bootstrap Max Line</dt>
            <dd className="mt-1 text-sm font-semibold font-mono tabular-nums text-slate-900">
              {analysis.maxCmdLineLength} / 8,191 chars
            </dd>
          </div>
          <div>
            <dt className="text-xs text-slate-500">Payload Marker Line</dt>
            <dd className="mt-1 text-sm font-semibold font-mono tabular-nums text-slate-900">
              Line {analysis.markerLine}
            </dd>
          </div>
          <div>
            <dt className="text-xs text-slate-500">PowerShell Functions</dt>
            <dd className="mt-1 text-sm font-semibold font-mono tabular-nums text-slate-900">
              {analysis.functionNames.length} PowerShell functions
            </dd>
          </div>
          <div>
            <dt className="text-xs text-slate-500">Bootstrap / Payload Split</dt>
            <dd className="mt-1 text-sm font-semibold font-mono tabular-nums text-slate-900">
              {analysis.cmdLineCount} / {analysis.psLineCount} lines
            </dd>
          </div>
        </dl>
      </div>

      {/* Section Filter Controls */}
      <div className="flex flex-wrap items-center gap-1.5" role="tablist" aria-label="Script sections">
        <button
          type="button"
          role="tab"
          aria-selected={selectedSectionId === 'all'}
          onClick={() => {
            setSelectedSectionId('all');
            setActiveMatchIdx(0);
          }}
          className={`px-3 py-1.5 text-xs font-medium rounded-md transition-colors whitespace-nowrap shrink-0 cursor-pointer ${
            selectedSectionId === 'all'
              ? 'bg-[#0067C0] text-white'
              : 'bg-slate-100 text-slate-700 hover:bg-slate-200'
          }`}
        >
          All ({analysis.totalLines})
        </button>
        {analysis.sections.map((section) => (
          <button
            key={section.id}
            type="button"
            role="tab"
            aria-selected={selectedSectionId === section.id}
            onClick={() => {
              setSelectedSectionId(section.id);
              setActiveMatchIdx(0);
            }}
            className={`px-3 py-1.5 text-xs font-medium rounded-md transition-colors whitespace-nowrap shrink-0 cursor-pointer ${
              selectedSectionId === section.id
                ? 'bg-[#0067C0] text-white'
                : 'bg-slate-100 text-slate-700 hover:bg-slate-200'
            }`}
          >
            {section.shortLabel}
          </button>
        ))}
      </div>

      {/* Search Toolbar + Source Code Surface */}
      <div className="border border-slate-200 rounded-lg overflow-hidden bg-white">
        <div className="flex flex-wrap items-center justify-between gap-3 px-4 py-2.5 border-b border-slate-200 bg-slate-50">
          <div className="flex items-center gap-2 text-xs text-slate-600 min-w-0">
            <span className="font-semibold text-slate-900 truncate">{visibleRange.label}</span>
            <span aria-hidden="true">·</span>
            <span className="font-mono tabular-nums whitespace-nowrap">
              Lines {visibleRange.startLine}–{visibleRange.endLine}
            </span>
          </div>

          <div className="flex items-center gap-2">
            <div className="relative flex items-center">
              <Search
                className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 pointer-events-none"
                aria-hidden="true"
              />
              <input
                type="text"
                value={searchQuery}
                onChange={(e) => {
                  setSearchQuery(e.target.value);
                  setActiveMatchIdx(0);
                }}
                placeholder="Search source..."
                aria-label="Search script source"
                className="w-48 sm:w-60 pl-8 pr-7 py-1.5 text-xs bg-white border border-slate-200 rounded-md text-slate-900 placeholder:text-slate-400 focus:outline-none focus:ring-2 focus:ring-[#0067C0]/30 focus:border-[#0067C0]"
              />
              {searchQuery && (
                <button
                  type="button"
                  onClick={() => {
                    setSearchQuery('');
                    setActiveMatchIdx(0);
                  }}
                  aria-label="Clear search"
                  className="absolute right-2 text-slate-400 hover:text-slate-700 cursor-pointer"
                >
                  <X className="w-3.5 h-3.5" aria-hidden="true" />
                </button>
              )}
            </div>

            {searchQuery.trim() !== '' && (
              <div className="flex items-center gap-1 text-xs font-mono tabular-nums text-slate-600">
                <span>
                  {matchLineNumbers.length === 0
                    ? '0 matches'
                    : `${(activeMatchIdx % matchLineNumbers.length) + 1}/${matchLineNumbers.length}`}
                </span>
                <button
                  type="button"
                  onClick={() => jumpToMatch(-1)}
                  disabled={matchLineNumbers.length === 0}
                  aria-label="Previous search match"
                  className="p-1 rounded hover:bg-slate-200 disabled:opacity-40 cursor-pointer"
                >
                  <ChevronUp className="w-3.5 h-3.5" aria-hidden="true" />
                </button>
                <button
                  type="button"
                  onClick={() => jumpToMatch(1)}
                  disabled={matchLineNumbers.length === 0}
                  aria-label="Next search match"
                  className="p-1 rounded hover:bg-slate-200 disabled:opacity-40 cursor-pointer"
                >
                  <ChevronDown className="w-3.5 h-3.5" aria-hidden="true" />
                </button>
              </div>
            )}

            <button
              type="button"
              onClick={handleCopyVisible}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium text-slate-700 bg-white border border-slate-200 rounded-md hover:bg-slate-100 transition-colors whitespace-nowrap shrink-0 cursor-pointer"
            >
              {copied ? (
                <>
                  <Check className="w-3.5 h-3.5 text-emerald-600" aria-hidden="true" />
                  <span>Copied</span>
                </>
              ) : (
                <>
                  <Copy className="w-3.5 h-3.5" aria-hidden="true" />
                  <span>Copy Section</span>
                </>
              )}
            </button>
          </div>
        </div>

        <div className="max-h-[68vh] overflow-auto bg-[#0F172A] text-slate-100 font-mono text-[12.5px] leading-6">
          <table className="w-full border-collapse">
            <tbody>
              {visibleRange.lines.map((line, idx) => {
                const lineNum = visibleRange.startLine + idx;
                const isMatch = matchSet.has(lineNum);
                const isActiveMatch = activeLineNumber === lineNum;
                const isMarker = line === '#===PS1_START===';
                const isSectionHeader =
                  line.startsWith('# MODULE ') ||
                  line.startsWith('# MAIN ENTRYPOINT') ||
                  line.startsWith(':: 0.') ||
                  line.startsWith(':: 1.') ||
                  line.startsWith(':: 2.') ||
                  line.startsWith(':: 3.');

                return (
                  <tr
                    key={lineNum}
                    id={`script-line-${lineNum}`}
                    className={
                      isActiveMatch
                        ? 'bg-amber-400/25'
                        : isMatch
                          ? 'bg-amber-400/10'
                          : isMarker
                            ? 'bg-sky-500/20'
                            : 'hover:bg-slate-800/60'
                    }
                  >
                    <td className="select-none text-right pr-4 pl-4 py-0 text-slate-500 border-r border-slate-800 w-14 align-top tabular-nums">
                      {lineNum}
                    </td>
                    <td
                      className={`pl-4 pr-6 py-0 whitespace-pre ${
                        isMarker
                          ? 'text-sky-300 font-semibold'
                          : isSectionHeader
                            ? 'text-emerald-300 font-medium'
                            : line.trimStart().startsWith('#') || line.trimStart().startsWith('::')
                              ? 'text-slate-400'
                              : 'text-slate-100'
                      }`}
                    >
                      {line || ' '}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
};
