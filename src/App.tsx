import React, { useMemo, useState } from 'react';
import {
  BookOpen,
  Code2,
  Download,
  ExternalLink,
  FileClock,
  FileText,
  Layers,
  Menu,
  X,
} from 'lucide-react';
import rootReadmeRaw from '../README.md?raw';
import scriptsReadmeRaw from '../scripts/README.md?raw';
import changelogRaw from '../CHANGELOG.md?raw';
import licenseRaw from '../LICENSE?raw';
import mainScriptRaw from '../scripts/Invoke-EventViewerDiagnostics.cmd?raw';
import compatScriptRaw from '../scripts/Invoke-EventViewerDiagnostics-Compat.cmd?raw';
import { analyzeScript, normalizeToCrlf } from './utils/scriptParser';
import { MarkdownViewer } from './components/MarkdownViewer';
import { ScriptInspector } from './components/ScriptInspector';

type ViewId = 'overview' | 'architecture' | 'inspector' | 'changelog' | 'license';
export type ScriptVariant = 'main' | 'compat';

interface NavItem {
  id: ViewId;
  label: string;
  filePath: string;
  icon: React.ComponentType<{ className?: string }>;
}

const NAV_ITEMS: NavItem[] = [
  { id: 'overview', label: 'Overview', filePath: 'README.md', icon: BookOpen },
  { id: 'architecture', label: 'Modular Architecture', filePath: 'scripts/README.md', icon: Layers },
  { id: 'inspector', label: 'Script Inspector', filePath: 'scripts/*.cmd', icon: Code2 },
  { id: 'changelog', label: 'Changelog', filePath: 'CHANGELOG.md', icon: FileClock },
  { id: 'license', label: 'License', filePath: 'LICENSE', icon: FileText },
];

export function App() {
  const [activeView, setActiveView] = useState<ViewId>('overview');
  const [selectedVariant, setSelectedVariant] = useState<ScriptVariant>('main');
  const [mobileNavOpen, setMobileNavOpen] = useState(false);

  const mainAnalysis = useMemo(() => analyzeScript(mainScriptRaw), []);
  const compatAnalysis = useMemo(() => analyzeScript(compatScriptRaw), []);

  const activeAnalysis = selectedVariant === 'main' ? mainAnalysis : compatAnalysis;
  const activeFileName =
    selectedVariant === 'main'
      ? 'Invoke-EventViewerDiagnostics.cmd'
      : 'Invoke-EventViewerDiagnostics-Compat.cmd';

  const activeItem = NAV_ITEMS.find((item) => item.id === activeView) ?? NAV_ITEMS[0];
  const activeBreadcrumbPath =
    activeView === 'inspector' ? `scripts/${activeFileName}` : activeItem.filePath;

  const handleDownloadVariant = (variant: ScriptVariant) => {
    const raw = variant === 'main' ? mainScriptRaw : compatScriptRaw;
    const fileName =
      variant === 'main'
        ? 'Invoke-EventViewerDiagnostics.cmd'
        : 'Invoke-EventViewerDiagnostics-Compat.cmd';
    const crlfContent = normalizeToCrlf(raw);
    const blob = new Blob([crlfContent], { type: 'text/plain;charset=ascii' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = fileName;
    document.body.appendChild(link);
    link.click();
    link.remove();
    URL.revokeObjectURL(url);
  };

  const handleSelectView = (viewId: ViewId) => {
    setActiveView(viewId);
    setMobileNavOpen(false);
    window.scrollTo({ top: 0, behavior: 'smooth' });
  };

  return (
    <div className="min-h-screen flex bg-white text-slate-900">
      {/* Desktop Left Sidebar */}
      <aside className="hidden lg:flex lg:flex-col w-64 shrink-0 border-r border-slate-200 bg-slate-50/70">
        <div className="h-14 px-5 flex items-center border-b border-slate-200">
          <span className="font-semibold text-sm tracking-tight text-slate-900 whitespace-nowrap truncate">
            Event Viewer Diagnostics
          </span>
        </div>

        <nav className="flex-1 px-3 py-4 space-y-1" aria-label="Repository documentation">
          {NAV_ITEMS.map((item) => {
            const Icon = item.icon;
            const isActive = item.id === activeView;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => handleSelectView(item.id)}
                className={`w-full flex items-center gap-2.5 px-3 py-2 text-sm rounded-md transition-colors text-left cursor-pointer ${
                  isActive
                    ? 'bg-white text-[#0067C0] font-semibold border border-slate-200'
                    : 'text-slate-600 hover:text-slate-900 hover:bg-slate-100/80 font-medium border border-transparent'
                }`}
              >
                <Icon className="w-4 h-4 shrink-0" aria-hidden="true" />
                <span className="truncate">{item.label}</span>
              </button>
            );
          })}
        </nav>

        <div className="px-3 pb-3">
          <a
            href="/docs/Windows11_EventViewer_Diagnostics_Guide.pdf"
            target="_blank"
            rel="noopener noreferrer"
            className="w-full flex items-center justify-between gap-2 px-3 py-2 text-xs font-semibold rounded-md border border-slate-200 bg-white text-slate-700 hover:text-[#0067C0] hover:border-[#0067C0]/40 transition-colors"
          >
            <span className="inline-flex items-center gap-2 truncate">
              <FileText className="w-3.5 h-3.5 shrink-0 text-[#0067C0]" aria-hidden="true" />
              <span className="truncate">Technician Guide (PDF)</span>
            </span>
            <ExternalLink className="w-3.5 h-3.5 shrink-0 opacity-60" aria-hidden="true" />
          </a>
        </div>

        <div className="px-5 py-4 border-t border-slate-200 text-xs text-slate-500 space-y-1">
          <div className="font-mono tabular-nums text-slate-700">
            v{mainAnalysis.version} · 2 standalone scripts
          </div>
          <div>Main: Win 11 25H2+ (26200+)</div>
          <div>Compat: 24H2 &amp; Older / Server</div>
        </div>
      </aside>

      {/* Mobile Drawer */}
      {mobileNavOpen && (
        <div className="fixed inset-0 z-40 lg:hidden flex">
          <div
            className="fixed inset-0 bg-slate-900/30"
            onClick={() => setMobileNavOpen(false)}
            aria-hidden="true"
          />
          <aside className="relative z-50 w-64 max-w-[80vw] bg-white border-r border-slate-200 flex flex-col">
            <div className="h-14 px-4 flex items-center justify-between border-b border-slate-200">
              <span className="font-semibold text-sm text-slate-900">Event Viewer Diagnostics</span>
              <button
                type="button"
                onClick={() => setMobileNavOpen(false)}
                aria-label="Close navigation menu"
                className="p-2 text-slate-500 hover:text-slate-900 rounded-md cursor-pointer"
              >
                <X className="w-4 h-4" aria-hidden="true" />
              </button>
            </div>
            <nav className="flex-1 px-3 py-4 space-y-1" aria-label="Mobile documentation navigation">
              {NAV_ITEMS.map((item) => {
                const Icon = item.icon;
                const isActive = item.id === activeView;
                return (
                  <button
                    key={item.id}
                    type="button"
                    onClick={() => handleSelectView(item.id)}
                    className={`w-full flex items-center gap-2.5 px-3 py-2.5 text-sm rounded-md transition-colors text-left cursor-pointer ${
                      isActive
                        ? 'bg-slate-100 text-[#0067C0] font-semibold'
                        : 'text-slate-600 hover:text-slate-900 hover:bg-slate-50 font-medium'
                    }`}
                  >
                    <Icon className="w-4 h-4 shrink-0" aria-hidden="true" />
                    <span>{item.label}</span>
                  </button>
                );
              })}
            </nav>
            <div className="p-3 border-t border-slate-200">
              <a
                href="/docs/Windows11_EventViewer_Diagnostics_Guide.pdf"
                target="_blank"
                rel="noopener noreferrer"
                className="w-full flex items-center justify-between gap-2 px-3 py-2 text-xs font-semibold rounded-md border border-slate-200 bg-slate-50 text-slate-700 hover:text-[#0067C0]"
              >
                <span className="inline-flex items-center gap-2">
                  <FileText className="w-3.5 h-3.5 text-[#0067C0]" aria-hidden="true" />
                  <span>Technician Guide (PDF)</span>
                </span>
                <ExternalLink className="w-3.5 h-3.5 opacity-60" aria-hidden="true" />
              </a>
            </div>
          </aside>
        </div>
      )}

      {/* Main Content Column */}
      <div className="flex-1 min-w-0 flex flex-col">
        <header className="sticky top-0 z-30 h-14 px-4 sm:px-8 flex items-center justify-between gap-4 border-b border-slate-200 bg-white/95 backdrop-blur-sm">
          <div className="flex items-center gap-3 min-w-0">
            <button
              type="button"
              onClick={() => setMobileNavOpen(true)}
              aria-label="Open navigation menu"
              className="lg:hidden p-2 -ml-2 text-slate-600 hover:text-slate-900 rounded-md cursor-pointer"
            >
              <Menu className="w-5 h-5" aria-hidden="true" />
            </button>
            <div className="flex items-center gap-2 text-sm min-w-0">
              <span className="text-slate-500 hidden sm:inline whitespace-nowrap">
                Toolkit Docs
              </span>
              <span className="text-slate-300 hidden sm:inline" aria-hidden="true">
                /
              </span>
              <span className="font-semibold text-slate-900 truncate">{activeItem.label}</span>
              <span className="text-slate-300 hidden md:inline" aria-hidden="true">
                ·
              </span>
              <span className="text-xs font-mono text-slate-500 hidden md:inline truncate">
                {activeBreadcrumbPath}
              </span>
            </div>
          </div>

          <div className="flex items-center gap-2 shrink-0">
            <a
              href="/docs/Windows11_EventViewer_Diagnostics_Guide.pdf"
              target="_blank"
              rel="noopener noreferrer"
              className="hidden sm:inline-flex items-center gap-1.5 px-3 py-2 text-xs font-semibold text-slate-700 bg-white border border-slate-200 hover:border-slate-300 hover:text-[#0067C0] rounded-md transition-colors whitespace-nowrap shrink-0"
            >
              <FileText className="w-3.5 h-3.5" aria-hidden="true" />
              <span>PDF Guide</span>
            </a>
            <button
              type="button"
              onClick={() => handleDownloadVariant('compat')}
              className="hidden md:inline-flex items-center gap-1.5 px-3 py-2 text-xs font-semibold text-slate-700 bg-white border border-slate-200 hover:border-slate-300 hover:text-slate-900 rounded-md transition-colors whitespace-nowrap shrink-0 cursor-pointer"
            >
              <Download className="w-3.5 h-3.5" aria-hidden="true" />
              <span>Compat .cmd</span>
            </button>
            <button
              type="button"
              onClick={() => handleDownloadVariant(selectedVariant === 'compat' && activeView === 'inspector' ? 'compat' : 'main')}
              className="inline-flex items-center gap-2 px-3.5 py-2 text-xs font-semibold text-white bg-[#0067C0] hover:bg-[#005A9E] rounded-md transition-colors whitespace-nowrap shrink-0 cursor-pointer"
            >
              <Download className="w-3.5 h-3.5" aria-hidden="true" />
              <span>{selectedVariant === 'compat' && activeView === 'inspector' ? 'Download Compat .cmd' : 'Download 25H2+ .cmd'}</span>
            </button>
          </div>
        </header>

        <main className="flex-1 px-4 sm:px-8 py-8 max-w-6xl w-full">
          {activeView === 'overview' && (
            <div className="space-y-6">
              <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-slate-500 font-mono tabular-nums">
                <span>Release v{mainAnalysis.version}</span>
                <span aria-hidden="true">·</span>
                <span>Main: Win 11 25H2+ ({mainAnalysis.totalLines} lines)</span>
                <span aria-hidden="true">·</span>
                <span>Compat: 24H2 &amp; Older / Server ({compatAnalysis.totalLines} lines)</span>
                <span aria-hidden="true">·</span>
                <span>Pure ASCII CRLF</span>
              </div>
              <MarkdownViewer content={rootReadmeRaw} onNavigateDoc={handleSelectView} />
            </div>
          )}

          {activeView === 'architecture' && (
            <MarkdownViewer content={scriptsReadmeRaw} onNavigateDoc={handleSelectView} />
          )}

          {activeView === 'inspector' && (
            <ScriptInspector
              analysis={activeAnalysis}
              fileName={activeFileName}
              selectedVariant={selectedVariant}
              onSelectVariant={setSelectedVariant}
            />
          )}

          {activeView === 'changelog' && (
            <MarkdownViewer content={changelogRaw} onNavigateDoc={handleSelectView} />
          )}

          {activeView === 'license' && (
            <div className="max-w-3xl space-y-4">
              <h1 className="text-2xl font-bold tracking-tight text-slate-900">License</h1>
              <pre className="p-6 border border-slate-200 rounded-lg bg-slate-50 text-sm leading-relaxed text-slate-700 font-mono whitespace-pre-wrap">
                {licenseRaw}
              </pre>
            </div>
          )}
        </main>
      </div>
    </div>
  );
}

export default App;
