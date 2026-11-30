import React, { useState } from 'react';
import { Check, Copy, ExternalLink } from 'lucide-react';

interface MarkdownViewerProps {
  content: string;
  onNavigateDoc?: (docId: 'overview' | 'architecture' | 'inspector' | 'changelog' | 'license') => void;
}

type Block =
  | { type: 'heading'; level: number; text: string }
  | { type: 'paragraph'; text: string }
  | { type: 'blockquote'; text: string }
  | { type: 'list'; ordered: boolean; items: string[] }
  | { type: 'code'; lang: string; code: string }
  | { type: 'table'; headers: string[]; rows: string[][] }
  | { type: 'hr' };

function parseMarkdown(source: string): Block[] {
  const lines = source.replace(/\r\n/g, '\n').split('\n');
  const blocks: Block[] = [];
  let i = 0;

  while (i < lines.length) {
    const line = lines[i];
    const trimmed = line.trim();

    if (!trimmed) {
      i += 1;
      continue;
    }

    // Skip external shields.io badge image lines so we render clean unboxed metadata instead
    if (/^!\[[^\]]*\]\(https:\/\/img\.shields\.io\//.test(trimmed)) {
      i += 1;
      continue;
    }

    if (/^---+$/.test(trimmed)) {
      blocks.push({ type: 'hr' });
      i += 1;
      continue;
    }

    // Fenced code blocks
    const fenceMatch = trimmed.match(/^```([A-Za-z0-9_-]*)$/);
    if (fenceMatch) {
      const lang = fenceMatch[1] || 'text';
      const codeLines: string[] = [];
      i += 1;
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        codeLines.push(lines[i]);
        i += 1;
      }
      if (i < lines.length) i += 1;
      blocks.push({ type: 'code', lang, code: codeLines.join('\n') });
      continue;
    }

    // Headings
    const headingMatch = trimmed.match(/^(#{1,4})\s+(.+)$/);
    if (headingMatch) {
      blocks.push({
        type: 'heading',
        level: headingMatch[1].length,
        text: headingMatch[2].trim(),
      });
      i += 1;
      continue;
    }

    // Pipe tables
    if (
      trimmed.startsWith('|') &&
      i + 1 < lines.length &&
      /^\|[\s:|-]+\|?$/.test(lines[i + 1].trim())
    ) {
      const splitRow = (row: string) =>
        row
          .trim()
          .replace(/^\|/, '')
          .replace(/\|$/, '')
          .split(/(?<!\\)\|/)
          .map((cell) => cell.replace(/\\\|/g, '|').trim());

      const headers = splitRow(trimmed);
      i += 2; // skip header and separator
      const rows: string[][] = [];
      while (i < lines.length && lines[i].trim().startsWith('|')) {
        rows.push(splitRow(lines[i]));
        i += 1;
      }
      blocks.push({ type: 'table', headers, rows });
      continue;
    }

    // Lists (unordered or ordered)
    if (/^([*-]|\d+\.)\s+/.test(trimmed)) {
      const ordered = /^\d+\.\s+/.test(trimmed);
      const items: string[] = [];
      while (i < lines.length) {
        const cur = lines[i].trim();
        if (!cur) break;
        const itemMatch = cur.match(/^(?:[*-]|\d+\.)\s+(.+)$/);
        if (itemMatch) {
          items.push(itemMatch[1]);
          i += 1;
        } else if (lines[i].startsWith('  ') && items.length > 0) {
          items[items.length - 1] += ` ${cur}`;
          i += 1;
        } else {
          break;
        }
      }
      blocks.push({ type: 'list', ordered, items });
      continue;
    }

    // Blockquotes
    if (trimmed.startsWith('>')) {
      const quoteLines: string[] = [];
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        quoteLines.push(lines[i].trim().replace(/^>\s?/, ''));
        i += 1;
      }
      blocks.push({ type: 'blockquote', text: quoteLines.join(' ') });
      continue;
    }

    // Paragraph
    const paraLines: string[] = [];
    while (i < lines.length) {
      const cur = lines[i].trim();
      if (
        !cur ||
        /^---+$/.test(cur) ||
        cur.startsWith('```') ||
        /^#{1,4}\s+/.test(cur) ||
        /^([*-]|\d+\.)\s+/.test(cur) ||
        cur.startsWith('|') ||
        cur.startsWith('>') ||
        /^!\[[^\]]*\]\(https:\/\/img\.shields\.io\//.test(cur)
      ) {
        break;
      }
      paraLines.push(cur);
      i += 1;
    }
    if (paraLines.length > 0) {
      blocks.push({ type: 'paragraph', text: paraLines.join(' ') });
    }
  }

  return blocks;
}

function renderInline(
  text: string,
  onNavigateDoc?: MarkdownViewerProps['onNavigateDoc']
): React.ReactNode[] {
  const tokenRegex = /(\[[^\]]+\]\([^)]+\)|<br\s*\/?>|`[^`]+`|\*\*[^*]+\*\*|\*[^*]+\*)/gi;
  const parts = text.split(tokenRegex);

  return parts.map((part, idx) => {
    if (!part) return null;

    if (/^<br\s*\/?>$/i.test(part)) {
      return <br key={idx} />;
    }

    // Link [label](url)
    const linkMatch = part.match(/^\[([^\]]+)\]\(([^)]+)\)$/);
    if (linkMatch) {
      const [, label, href] = linkMatch;
      const isInternalScriptsReadme = href === 'scripts/README.md';
      const isInternalScript =
        href === 'Invoke-EventViewerDiagnostics.cmd' ||
        href === 'Invoke-EventViewerDiagnostics-Compat.cmd' ||
        href === 'scripts/Invoke-EventViewerDiagnostics.cmd' ||
        href === 'scripts/Invoke-EventViewerDiagnostics-Compat.cmd';

      const isInternalChangelog = href === 'CHANGELOG.md';
      const isInternalLicense = href === 'LICENSE';

      if (
        (isInternalScriptsReadme || isInternalScript || isInternalChangelog || isInternalLicense) &&
        onNavigateDoc
      ) {
        const targetDoc = isInternalScript
          ? 'inspector'
          : isInternalChangelog
            ? 'changelog'
            : isInternalLicense
              ? 'license'
              : 'architecture';
        return (
          <button
            key={idx}
            type="button"
            onClick={() => onNavigateDoc(targetDoc)}
            className="text-left text-[#0067C0] hover:text-[#005A9E] underline underline-offset-2 font-medium cursor-pointer"
          >
            {renderInline(label, onNavigateDoc)}
          </button>
        );
      }

      const isLocalPdf = /^docs\/[A-Za-z0-9._-]+\.pdf$/i.test(href);
      if (isLocalPdf) {
        return (
          <a
            key={idx}
            href={`/${href}`}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-1 text-[#0067C0] hover:text-[#005A9E] underline underline-offset-2 font-medium"
          >
            <span>{renderInline(label, onNavigateDoc)}</span>
            <ExternalLink className="w-3.5 h-3.5 shrink-0 opacity-70" aria-hidden="true" />
          </a>
        );
      }

      const isSafeExternal = /^https?:\/\//i.test(href);
      if (isSafeExternal) {
        return (
          <a
            key={idx}
            href={href}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-1 text-[#0067C0] hover:text-[#005A9E] underline underline-offset-2 font-medium"
          >
            <span>{renderInline(label, onNavigateDoc)}</span>
            <ExternalLink className="w-3.5 h-3.5 shrink-0 opacity-70" aria-hidden="true" />
          </a>
        );
      }
      return <span key={idx}>{renderInline(label, onNavigateDoc)}</span>;
    }

    // Inline code
    if (part.startsWith('`') && part.endsWith('`') && part.length >= 2) {
      return (
        <code
          key={idx}
          className="px-1.5 py-0.5 text-[13px] bg-slate-100 text-slate-800 rounded font-mono [overflow-wrap:anywhere]"
        >
          {part.slice(1, -1)}
        </code>
      );
    }

    // Bold
    if (part.startsWith('**') && part.endsWith('**') && part.length >= 4) {
      return (
        <strong key={idx} className="font-semibold text-slate-900">
          {renderInline(part.slice(2, -2), onNavigateDoc)}
        </strong>
      );
    }

    // Italic
    if (part.startsWith('*') && part.endsWith('*') && part.length >= 2) {
      return (
        <em key={idx} className="italic text-slate-600">
          {renderInline(part.slice(1, -1), onNavigateDoc)}
        </em>
      );
    }

    return <React.Fragment key={idx}>{part}</React.Fragment>;
  });
}

function CodeBlock({ lang, code }: { lang: string; code: string }) {
  const [copied, setCopied] = useState(false);

  const handleCopy = async () => {
    try {
      await navigator.clipboard.writeText(code);
      setCopied(true);
      setTimeout(() => setCopied(false), 1800);
    } catch {
      // Clipboard API unavailable
    }
  };

  return (
    <div className="my-5 border border-slate-200 rounded-lg overflow-hidden bg-slate-50">
      <div className="flex items-center justify-between px-4 py-2 border-b border-slate-200 bg-white">
        <span className="text-xs font-mono text-slate-500">{lang}</span>
        <button
          type="button"
          onClick={handleCopy}
          className="inline-flex items-center gap-1.5 px-2.5 py-1 text-xs font-medium text-slate-600 hover:text-slate-900 hover:bg-slate-100 rounded transition-colors cursor-pointer whitespace-nowrap shrink-0"
          aria-label={`Copy ${lang} block`}
        >
          {copied ? (
            <>
              <Check className="w-3.5 h-3.5 text-emerald-600" aria-hidden="true" />
              <span>Copied</span>
            </>
          ) : (
            <>
              <Copy className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Copy</span>
            </>
          )}
        </button>
      </div>
      <pre className="p-4 overflow-x-auto text-[13px] leading-relaxed text-slate-800 font-mono">
        <code>{code}</code>
      </pre>
    </div>
  );
}

export const MarkdownViewer: React.FC<MarkdownViewerProps> = ({ content, onNavigateDoc }) => {
  const blocks = parseMarkdown(content);

  return (
    <article className="max-w-4xl text-[15px] leading-7 text-slate-700">
      {blocks.map((block, index) => {
        if (block.type === 'hr') {
          return <hr key={index} className="my-8 border-t border-slate-200" />;
        }

        if (block.type === 'heading') {
          if (block.level === 1) {
            return (
              <h1
                key={index}
                className="text-3xl font-bold tracking-tight text-slate-900 mb-3 leading-tight"
              >
                {block.text}
              </h1>
            );
          }
          if (block.level === 2) {
            return (
              <h2
                key={index}
                className="text-xl font-semibold tracking-tight text-slate-900 mt-8 mb-3"
              >
                {block.text}
              </h2>
            );
          }
          if (block.level === 3) {
            return (
              <h3 key={index} className="text-base font-semibold text-slate-900 mt-6 mb-2">
                {block.text}
              </h3>
            );
          }
          return (
            <h4 key={index} className="text-sm font-semibold text-slate-800 mt-4 mb-2">
              {block.text}
            </h4>
          );
        }

        if (block.type === 'paragraph') {
          return (
            <p key={index} className="my-3 text-slate-700">
              {renderInline(block.text, onNavigateDoc)}
            </p>
          );
        }

        if (block.type === 'blockquote') {
          return (
            <blockquote
              key={index}
              className="my-4 pl-4 py-2 border-l-4 border-[#0067C0]/40 bg-slate-50/70 rounded-r text-sm text-slate-700"
            >
              {renderInline(block.text, onNavigateDoc)}
            </blockquote>
          );
        }

        if (block.type === 'list') {
          const Tag = block.ordered ? 'ol' : 'ul';
          return (
            <Tag
              key={index}
              className={`my-3 pl-6 space-y-2 ${block.ordered ? 'list-decimal' : 'list-disc'} marker:text-slate-400`}
            >
              {block.items.map((item, itemIdx) => (
                <li key={itemIdx} className="text-slate-700">
                  {renderInline(item, onNavigateDoc)}
                </li>
              ))}
            </Tag>
          );
        }

        if (block.type === 'code') {
          return <CodeBlock key={index} lang={block.lang} code={block.code} />;
        }

        if (block.type === 'table') {
          return (
            <div key={index} className="my-6 overflow-x-auto border border-slate-200 rounded-lg">
              <table className="w-full text-left border-collapse text-sm">
                <thead>
                  <tr className="bg-slate-50 border-b border-slate-200">
                    {block.headers.map((header, hIdx) => (
                      <th
                        key={hIdx}
                        className="px-4 py-2.5 font-semibold text-slate-900 whitespace-nowrap"
                      >
                        {renderInline(header, onNavigateDoc)}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-200 bg-white">
                  {block.rows.map((row, rIdx) => (
                    <tr key={rIdx} className="hover:bg-slate-50/80 transition-colors">
                      {row.map((cell, cIdx) => (
                        <td
                          key={cIdx}
                          className="px-4 py-2.5 align-top text-slate-700 tabular-nums"
                        >
                          {renderInline(cell, onNavigateDoc)}
                        </td>
                      ))}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          );
        }

        return null;
      })}
    </article>
  );
};
