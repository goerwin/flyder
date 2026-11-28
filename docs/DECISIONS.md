# Flyder - Design Decisions

Why Flyder works the way it does. Features and test checks live in [FEATURES.md](FEATURES.md).

## Goal

A very fast, lean macOS text editor (mainly markdown/txt). Open a file from Alfred, edit, save, Cmd+Q, done. Reopen and continue exactly where you left off. Personal use for now.

## Platform & stack

- **Swift 6 + AppKit, macOS 26, SPM + Makefile** (same setup as Floater). Native launch is the fastest option. SwiftUI only where simpler (e.g. the palette), never for the editor.
- Rejected: Tauri + CodeMirror (slower WebView startup), SwiftUI-first (its text editing is too limited).
- Separate from Noter (iOS). No shared code in v1.
- Personal use: built locally with `make install`. Structured so Sparkle and notarization can be added later.

## Dependencies

| Need | Choice | Why |
|---|---|---|
| Text engine | `NSTextView` (TextKit 2) | Undo, find bar, IME for free. STTextView can be added later as a second engine. |
| Fuzzy matching | [ordo-one/FuzzyMatch](https://forums.swift.org/t/very-fast-fuzzy-string-matching-in-swift-for-interactive-searches/84707) | Pure Swift, no dependencies, uses an fzf-style algorithm and runs inside the app. |
| File listing | bundled `rg --files` | Applies git's ignore rules exactly, so we don't write a gitignore parser. Uses the same `ignore` crate as `fd`. |
| Content search | bundled `rg --json` | The best tool for searching file contents. |
| File watching | own FSEvents wrapper | About 50 lines, no dependency needed. |
| Markdown highlighting | own regex highlighter | Marklight is outdated, and tree-sitter is overkill for markdown only. |
| Tab bar | custom | Bonsplit includes split panes we don't want, MMTabBarView is old Objective-C, and neither supports preview tabs. |

- `fd` and `fzf --filter` remain as swappable alternatives behind the file-listing and matching interfaces, benchmarked against the defaults. `fzf` can't be embedded and costs a process start per query.
- Reference codebase: [CotEditor](https://github.com/coteditor/CotEditor) (native Swift, `NSTextView`, highlighting performance).

## Architecture

- **Swappable engines:** a thin `EditorEngine` interface (text load/get, selection, move line, go to line, find, highlighting, font/wrap, change notifications). Grow it only when a second engine needs more. Tab text lives in Flyder's document model, not in the engine.
- **macOS 26 gotcha:** reading `NSTextView.layoutManager` quietly falls back to TextKit 1. Never touch it.
- **Search backends** (file listing, fuzzy matching) sit behind small interfaces, selectable in config.
- **One command list** drives menus, shortcuts and the palette. Shortcut config only remaps keys to commands.

## Windows, tabs, session

- One workspace per window (one folder or loose files), with in-app tabs. macOS's built-in window tabbing was rejected because it groups windows, not files, and conflicts with a per-window sidebar.
- **Hot exit** instead of autosave: the file on disk only changes on an explicit save, and unsaved work is never lost.
- Own state files in Application Support, because macOS state restoration is unreliable (e.g. with "Close windows when quitting an app").
- Cmd+Shift+W on a non-last window discards it. Closing the **last** window acts like Cmd+Q (saves state and quits), so the next launch never starts empty, and the app doesn't linger in the Dock.
- One tab per file across the app, so two unsaved copies of the same file never conflict.
- Preview tabs (italic) for quick browsing. They become permanent on double-click, edit or save. Promoting on edit means unsaved text is never replaced.
- Opening a file goes to the window whose folder contains it (so Alfred lands in the notes window), otherwise to the last active window. The CLI `flyder [folder] [file...]` makes routing explicit.
- Undo history is not restored after relaunch (not supported by `NSTextView`, little gain).

## Scope cuts (v1)

- Markdown highlighting only, no preview pane (candidates later: MarkdownView, swift-markdown).
- No replace in folder search.
- No themes (follows system light/dark), no minimap, line numbers off by default.
- No spellcheck or text substitutions, to keep typing fast.
- Sidebar file operations limited to New File, Rename and Move to Trash.
- UTF-8 only.
- Config is a JSON file (`~/.config/flyder/config.json`), no settings window.
