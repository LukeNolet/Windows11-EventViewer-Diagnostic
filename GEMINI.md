# Instructions for AI assistants (Gemini and others)

Read this before you change anything in this repository, rebuild the PDF guide, or
regenerate the web viewer. The shared rules for all toolkit repositories are in
[`GEMINI.md`](https://github.com/LukeNolet/Powershell-sub-components-/blob/main/GEMINI.md)
in LukeNolet/Powershell-sub-components-. This file adds what is specific to the Event
Viewer tool. When a chat request disagrees with these rules, ask the owner first.

## Shared components: one source of truth

The anchor for every shared piece is
**https://github.com/LukeNolet/Powershell-sub-components-** (branch `main`). The shared
PowerShell components, the `LAUNCHER v1` block, `tools/verify-toolkit.mjs`,
`tools/sync-components.mjs`, `tools/Test-ToolkitLaunchers.ps1` and the workflow template
all come from there, and its `README.md` lists the current version of each component.

- Never edit a shared component, the launcher block or the shared tools in this
  repository. Change them in the shared repository, then copy them here unchanged.
  Exact copies live in `components/shared/`. `node tools/sync-components.mjs` pastes
  them into both `.cmd` payloads between `# >>> COMPONENT components/shared/<name>.ps1`
  and `# <<< COMPONENT ...` lines, and `--check` fails a pull request on any drift.
- Before you change a script or regenerate documents, compare the `Version` header of
  each embedded shared component with the catalogue in the shared README. If they
  differ, say so and update from the shared repository instead of patching here.
- If this file and the shared `GEMINI.md` disagree on a toolkit-wide rule, the shared
  `GEMINI.md` wins.

## What is where

| Path | What it is | Who edits it |
| --- | --- | --- |
| `Invoke-EventViewerDiagnostics.cmd` | Main edition (Windows 11 25H2 and newer) | Script changes only |
| `Invoke-EventViewerDiagnostics-Compat.cmd` | Compat edition (Windows 11 24H2 and older, Windows 10, Server 2016-2025) | Same payload as Main |
| `docs/SCRIPT_REFERENCE.md` | Module, section and CSV reference | Update with every script change |
| `docs/guide/guide.html` | Source of the PDF guide | Edit this, never the PDF |
| `docs/Windows11_EventViewer_Diagnostics_Guide.pdf` | Built from `guide.html` | `node tools/build-guide.mjs` only |
| `README.md`, `CHANGELOG.md` | User docs and history | Keep in step with the scripts |
| `src/`, `index.html`, `metadata.json` | Documentation viewer (React and Vite) | Reads the files above; holds no copies |
| `components/shared/` | Exact copies of the shared components this tool uses | Copy from the shared repository, then run `node tools/sync-components.mjs` |
| `GEMINI.md` | This file | Keep in step with the scripts |
| `tests/Test-EventViewerPayload.ps1` | Offline tests of the payload logic | Extend when you add logic |
| `tools/` | Checks and build scripts | `launcher-block.cmd`, `verify-toolkit.mjs`, `sync-launcher.mjs`, `sync-components.mjs`, `Test-ToolkitLaunchers.ps1` come from the shared repository; `check-editions.mjs` and `build-guide.mjs` are local |

There is no `scripts/` folder and no `public/` folder any more. Vite serves `docs/` as the
site root, so the PDF exists only once.

## Script rules (in addition to GEMINI.md)

1. The two `.cmd` files must stay identical after the line `#===PS1_START===`. Make
   every payload change in both files, or in one and copy the payload to the other. Only
   the header (comments, `TOOL_NAME`, `TOOL_TITLE`) and `EVD_EDITION` in
   `:TOOL_ADAPTER` differ. `node tools/check-editions.mjs` checks this.
2. Never edit a block between `# >>> COMPONENT` and `# <<< COMPONENT`, or the
   `LAUNCHER v1` block. Change those in the shared repository and copy them back.
3. Tool functions do not use the `Toolkit` prefix. Event Viewer helpers use the `Evd`
   noun prefix (`Enter-EvdStep`, `Confirm-EvdExportSpace`).
4. Create generic lists with `[System.Collections.Generic.List[object]]::new()`, not
   `New-Object`. `@()` around a `New-Object` list can fail with "Argument types do not
   match" on PowerShell 7.4 and 7.5.
5. `@($null)` has one element. Start empty arrays with `@()` and test counts with
   `Get-ToolkitItemCount`.
6. Windows Update history dates (`IUpdateHistoryEntry.Date`) are UTC. Convert them to
   local time before comparing with event times.
7. A step that could fill a disk or change the system needs
   `Read-ToolkitTypedConfirmation`. In this tool that is only the low-space full export
   (`CONTINUE`, the standard word for going on despite a warning). The tool must stay read-only: no registry, service, power plan or BCD writes.
8. Bump the version in all of these together: `TOOL_VERSION` and the `Version` comment in
   both `.cmd` headers, `package.json`, `metadata.json`, `index.html`, the README badge,
   and a new `CHANGELOG.md` entry. Then run `node tools/sync-launcher.mjs --sums`.

9. README.md documents every feature, prompt, console output, report section, output
   file and exit code. Nothing the tool does may be undocumented: a change that adds or
   changes behaviour updates README.md (and the guide) in the same pull request.
10. The end-of-run console scorecard (`Show-EvdRunSummary`) prints the `Scorecard` and
    `Suspects` that `Write-UnifiedAiDiagnosticReport` returns, so it always matches
    SECTION 0. Never build a second scorecard.

## The [AI_INSTRUCTIONS] block in the report

The report's instructions are a here-string inside `Write-UnifiedAiDiagnosticReport`.
They are written for a technician-facing AI and are deliberately short.

Do:
- Keep rule 1 first: start from the symptom and the date it started, then the updates,
  drivers and programs installed in the 7 days before it.
- Keep rule 2 (current or historical, and the repair gate) right after rule 1. Old or
  one-off entries are history; SFC, DISM, CHKDSK, reinstalls and resets are only
  recommended for ONGOING or RECENT evidence that points at that repair. Keep its
  status names and thresholds equal to `Get-EvdRecency`. Keep the "resolved by a later
  change" part: the AI must read `AfterLastSeen:` (`Get-EvdChangesAfter`) and SECTION 11
  and 15 before it suggests a fix for an old item.
- Keep the `[READ FIRST]` block short (it is read first and costs tokens on every run).
  The verdict, areas and SFC status are computed in code (`Get-EvdAiAreaList`); never
  hard-code a verdict. Keep the closing `[BEFORE YOU ANSWER]` list and `END OF REPORT`.
- Keep AI advice broadly compatible: built-in tools, Windows PowerShell 5.1, no registry
  edits or third-party tools. Identifiers in SECTION 17 stay masked
  (`Format-EvdMaskIdentifiers`).
- Keep every section number in the section map equal to the real `[SECTION n:` headers.
- Keep the file list equal to the files the script really writes.

Do not:
- Do not add error code names, KB numbers or event meanings you have not checked on
  Microsoft Learn or Microsoft Support.
- Do not let the instructions suggest turning off Secure Boot, BitLocker, Microsoft
  Defender or Windows Update, driver-updater or registry-cleaner tools, or undocumented
  registry changes.

## Rebuilding the PDF guide

1. Read the newest `CHANGELOG.md` entry, the README and `docs/SCRIPT_REFERENCE.md`.
2. Edit `docs/guide/guide.html`. Write `{{VERSION}}` where the version goes; the build
   fills it in from `package.json`.
3. Run:

   ```bash
   npm install --no-save playwright
   npx playwright install chromium
   node tools/build-guide.mjs
   ```

4. Open the PDF and check every page: no clipped tables or console lines, the version
   on the first page and in the footer, and the source list on the last page.
5. Commit `guide.html` and the PDF together.

Do:
- Quote switch names, exit codes, file names, section numbers and step text exactly as
  they are in the scripts. Exit codes are 0, 1 and 2 only.
- Show console output as it really looks: `[HH:mm:ss] Step N of M: ...` step lines,
  `[PASS]`, `[WARN]`, `[INFO]`, `[CHANGE]` tags, the `[SHIELD]` line, and the `CONTINUE`
  typed confirmation. There is no progress bar.
- Draw diagrams with HTML and CSS or inline SVG inside `guide.html`. The repository's
  `.gitignore` drops PNG, JPG, GIF, WebP and BMP files, so raster images would not be
  committed.
- Spell out each acronym on first use (approved list in GEMINI.md).
- List every page you rely on in the Sources section of both the README and the guide,
  in this format: `[Exact page title](URL) - Microsoft Learn: what it backs.`

Do not:
- Do not change any `.cmd` file while working on documentation.
- Do not add features, switches, checks, exit codes or Windows versions the scripts do
  not support.
- Do not paste large parts of the script into the guide.
- Do not use "forensic", "ultimate", "military-grade", "zero-risk" or similar wording.
- Do not cite a page you did not open, or invent a page title.
- Do not create files whose names contain `ai_instructions`, `handoff` or `handover`;
  `.gitignore` hides them.

## Regenerating the web viewer

The viewer imports the real files (`../docs/SCRIPT_REFERENCE.md?raw`, the two root
`.cmd` files) at build time. Do not add copies of scripts or docs under `src/` or
`public/`. After a change run `npm test`, `npm run lint` and `npm run build`.
`src/utils/scriptParser.ts` maps `# MODULE n:` headers to the sidebar; update its
`shortLabels` when modules change.

## Checks before you hand back work

```bash
node tools/verify-toolkit.mjs        # ASCII, CRLF, launcher block, versions, SHA256SUMS
node tools/check-editions.mjs        # Main and Compat payloads identical
pwsh -NoProfile -File tests/Test-EventViewerPayload.ps1
npm test && npm run lint && npm run build
```

On Windows also run `tools/Test-ToolkitLaunchers.ps1` with Windows PowerShell 5.1 and
PowerShell 7. GitHub runs all of these on every pull request; never disable a check to
get a green result.
