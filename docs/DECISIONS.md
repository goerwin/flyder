# Flyder - Design Decisions

Why Flyder works the way it does. Features and test checks live in [FEATURES.md](FEATURES.md).

## Goal

A very fast, lean macOS text editor (mainly markdown/txt). Open a file from Alfred, edit, save, Cmd+Q, done. Reopen and continue exactly where you left off. Personal use for now.

## Platform & stack

- **Swift 6 + AppKit, macOS 26, SPM + Makefile** (same setup as Floater). Native launch is the fastest option. SwiftUI only where simpler (e.g. the palette), never for the editor.
- Rejected: Tauri + CodeMirror (slower WebView startup), SwiftUI-first (its text editing is too limited).
- Separate from Noter (iOS). No shared code in v1.
- Released as a DMG on GitHub, with Sparkle updates, through the same release workflow as the other Mac apps (in dotfiles). Signed with an Apple Development certificate, not notarized. `make install` still builds from source.
- Sparkle's scheduled checks are off: they keep a timer, and while hidden Flyder must do no work. It checks when shown, at most once a day (F35). Sparkle adds no measurable launch time (`make bench`).

## Dependencies

| Need | Choice | Why |
|---|---|---|
| Text engine | `NSTextView` (TextKit 2) | Undo and IME for free. STTextView can be added later as a second engine. |
| Fuzzy matching | [ordo-one/FuzzyMatch](https://forums.swift.org/t/very-fast-fuzzy-string-matching-in-swift-for-interactive-searches/84707) | Pure Swift, no dependencies, uses an fzf-style algorithm (Smith-Waterman mode) and runs inside the app. 50,000 paths search in under 16ms (release). |
| File listing | bundled `fd` | Applies git's ignore rules exactly (the same `ignore` crate as `rg`), so we don't write a gitignore parser. About 2.5x faster than `rg --files` on 20,000 files. The official release builds of `fd` and `rg` (system libraries only) are downloaded by `Scripts/fetch-tool.sh`, checked against a pinned SHA-256, and copied into the app. `rg` does content search. |
| Content search | bundled `rg --json` | The best tool for searching file contents. |
| File watching | own FSEvents wrapper | About 50 lines, no dependency needed. |
| Following moved files | file number + `fsgetpath` | Finds a file or folder after any rename or move on the same disk (Finder, git, Terminal). `NSURL` file references cache the old path, so they don't work for this. |
| Markdown highlighting | own regex highlighter, line by line | Marklight is outdated, and tree-sitter is overkill for markdown only. The only state between lines is the open code fence, stored on the text, so typing restyles just the edited lines. Opening a file styles it in the background, in ~10ms chunks (styling the first screen before the first frame made sidebar clicks ~5ms slower). |
| Tab bar | custom | Bonsplit includes split panes we don't want, MMTabBarView is old Objective-C, and neither supports preview tabs. |

- `rg --files` and `fzf --filter` remain as swappable alternatives behind the file-listing and matching interfaces, benchmarked against the defaults. `fzf` can't be embedded and costs a process start per query.
- Reference codebase: [CotEditor](https://github.com/coteditor/CotEditor) (native Swift, `NSTextView`, highlighting performance).

## Architecture

- **Swappable engines:** a thin `EditorEngine` interface (text load/get, selection, move line, go to line, find, highlighting, font/wrap, change notifications). Grow it only when a second engine needs more. Tab text lives in Flyder's document model, not in the engine.
- **The editor is a separate package** (`Packages/FlyderEditor`), so it can be improved, reused or open-sourced on its own, get another text engine, or back a future diff view. It knows nothing about files, tabs or the config file: the app passes `EditorSettings` and an `EditorTheme` (its accent), and menus reach it through `EditorActions`. The file tree and tabs stay feature folders in the app: they are small, Flyder-specific, and their logic (`FileTree`, `TabList`) is already unit tested in FlyderCore. A folder can become a package later if it needs reuse.
- **macOS 26 gotcha:** reading `NSTextView.layoutManager` quietly falls back to TextKit 1. Never touch it.
- **Search backends** (file listing, fuzzy matching, content search) sit behind small interfaces and are picked in one place in code (`AppDelegate`). It's not a user setting. File listing switched from `rg --files` to `fd` after this comparison: on 20,000 files, `fd` lists in about 40ms vs about 100ms for `rg --files`. The built-in matcher takes about 7ms per query vs about 30ms for `fzf` (a process per query).
- **One command list** drives menus, shortcuts and the palette. Shortcut config only remaps keys to commands.
- **A window is wiring.** `WorkspaceWindowController` lays out the window and connects parts that each own one job: `OpenTabs` (what each tab shows, unsaved text, keeping up with the disk), `FileTreeController`, `FileActions` (rename, move, trash... from the tree and the File menu), `SaveFlow` (saving and closing) and `FolderTracker`. Every question and error goes through one `Dialogs` port, as sheets on the window, so the flows are unit tested with a fake. App-wide, `SettingsController` owns the config file, zoom and wrap, and one routing function opens paths for the CLI, Finder and drops.
- **`Zoom` and `Colors` stay globals.** Every view reads them when it's built, and a change rebuilds the windows, so passing them through every view would add plumbing without making anything testable.

## Windows, tabs, session

- One workspace per window (one folder or loose files), with in-app tabs. macOS's built-in window tabbing was rejected because it groups windows, not files, and conflicts with a per-window sidebar.
- **Hot exit** instead of autosave: the file on disk only changes on an explicit save, and unsaved work is never lost. Unsaved text lives in backup files next to the session (like VS Code), so the session file stays tiny and a big file costs nothing per keystroke.
- Own state files in Application Support, because macOS state restoration is unreliable (e.g. with "Close windows when quitting an app").
- Cmd+Shift+W on a non-last window discards it. Closing the **last** window acts like Cmd+Q.
- **Hidden-resident mode:** Cmd+Q saves the session, closes all windows and keeps Flyder running hidden (no Dock icon, no Cmd+Tab, a menu bar icon so you know it's running). Quit Completely (Cmd+Option+Q) really exits. Launch at login is optional and off by default.
- One tab per file across the app, so two unsaved copies of the same file never conflict.
- Preview tabs (italic) for quick browsing. They become permanent on double-click, edit or save. Promoting on edit means unsaved text is never replaced.
- Opening a file goes to the window whose folder contains it (so Alfred lands in the notes window), otherwise to the last active window. The CLI `flyder [folder] [file...]` makes routing explicit.
- Undo history is not restored after relaunch (not supported by `NSTextView`, little gain).

## Speed

Rule: only what's needed for the first frame (window, active tab's text) runs before it. Disk and text work runs after: folder listing, other tabs (loaded when activated), highlighting, file watching. Small views (tab bar, status bar) cost microseconds, so they aren't deferred. `make bench` checks every change.

Measured on 2026-11-28 (cold start, open request -> first window on screen):

| App | Stack | Cold start |
|---|---|---|
| Empty AppKit app | Swift + AppKit | 231ms |
| Flyder (M1) | Swift + AppKit + TextKit 2 | 340ms |
| TextEdit | AppKit | 464ms |
| Sublime Text | C++, custom drawing | 496ms |
| Ghostty | Zig + Swift/AppKit + Metal | 504ms |
| Zed | Rust + GPUI | 558ms |

- Every Mac app with a window pays a cold-start floor (~230ms: process start, loading system libraries, connecting to the window server). A different language or GPU drawing doesn't remove it. GPU drawing helps with rendering big content, not with launch.
- Flyder's own work is ~50-100ms above the floor. Warm opens (app already running) take ~45ms. That's why Flyder stays running hidden instead of quitting.
- Idle cost measured: 0.1% CPU (blinking cursor), 29MB, 0 idle wakeups with a window open. While hidden, Flyder must do no work at all.
- Warm open (app running, file opened via `NSWorkspace`): empty app 34ms, Flyder M1 63ms (new window per file), Flyder M2 42ms (file opens as a tab in an existing window).
- Don't touch `NSDocumentController` (e.g. for Open Recent): once it exists, AppKit routes every opened file through it, adding ~12ms per open. Recents are kept by Flyder itself.
- `/usr/bin/open` alone adds ~110ms, and a fresh process calling `NSWorkspace` still pays ~90ms to connect to LaunchServices. So the CLI sends paths to a running Flyder over a `CFMessagePort` (36ms end to end) and only uses `NSWorkspace` to launch it.
- Requests from the message port don't come through LaunchServices, so macOS ignores `NSApp.activate()`. The deprecated `activate(ignoringOtherApps:)` still works (macOS 27) and is used on purpose.
- Hidden mode keeps windows in memory (`orderOut`) and switches the activation policy to `.accessory`, so showing them again needs no window creation. Opening a file from hidden starts a new window (F3), so an empty one is made once, just after hiding: the window shows ~10ms sooner (93ms instead of 104ms, about half of it macOS handing the file over).
- Like Floater, which feels instant because it's a menu bar app that's always running.

## Scope cuts (v1)

- Markdown highlighting only, no preview pane (candidates later: MarkdownView, swift-markdown).
- No replace in folder search.
- No themes (follows system light/dark), no minimap, line numbers off by default.
- No spellcheck or text substitutions, to keep typing fast.
- Sidebar file operations: New File, New Folder, Rename, Move (by path or by dragging in the tree), Duplicate, Move to Trash, Reveal in Finder, Copy Path.
- UTF-8 only.
- Config is a JSON file (`~/.config/flyder/config.json`), no settings window.

## Decision log

Every decision worth remembering, including the ones we rejected or postponed, with what it cost. Newest first. Status: **done**, **rejected**, **pending** (waiting for a go/no-go), **later**.

| Date | Decision | Why / cost | Status |
|---|---|---|---|
| 2026-12-25 | Two sizes for every button and field (`UISize`), and one box for fields and grouped buttons | User's call: buttons came in five sizes and didn't line up with the fields next to them. `UISize` says when to use each. No large size: nothing needs one. Tab close buttons are part of the tab and keep their own size. | done |
| 2026-12-25 | Search results as a tidy list: icons, line numbers, counts on the right, a guide line and key hints | User's pick from HTML mockups (over file cards and two-line results). | done |
| 2026-12-25 | Our own find bar (Cmd+F, Cmd+Option+F) instead of AppKit's `NSTextFinder` | Asked by the user. Apple's bar has no regex or match position ("2 of 14"), can't look like the rest of the app, and needed a workaround to not cover the text. Ours searches with `NSRegularExpression` in the editor package, and shares its field with folder search, which still runs on `rg`. The two regex dialects differ slightly (e.g. only find has lookbehind). Plain text takes ~60 ms in a 13 MB file. | done |
| 2026-11-30 | The editor's scroll view moves the text down from under the find bar itself (`EditorScrollView`) | The first time the bar opened in a tab, AppKit gave the text a top inset but didn't scroll it, so the bar covered the first lines. Removed on 2026-12-25 with AppKit's bar. | replaced |
| 2026-11-30 | The file lister lists folders too (`fd --type directory`) | Folders were known only from the files in them, so empty ones looked gitignored and New File couldn't pick them. `rg --files` can't list folders: with it, empty folders still look ignored. | done |
| 2026-11-30 | Always-visible 10pt scrollbars (never overlay) | User's call: overlay thumbs fade when idle, so the editor's seemed to disappear. Forcing overlay had also never worked with a mouse connected, so lists were already always-visible there. Lists lose 10pt only while they scroll. | done |
| 2026-11-28 | Highlighting off for Markdown files over 5 MB, with a status bar note instead of a pop-up | Measured on 17 MB: ~10 s of background CPU and +450 MB, vs none as plain text. The spec's old 20 MB limit was never built. | done |
| 2026-11-28 | E2E runner watchdog: records alerts and apps taking focus; reruns a suite once if an alert got in the way | System alerts appear on their own during runs and made checks fail for the wrong reason. No change to the suites. | done |
| 2026-11-28 | Cmd+P (empty) and Ctrl+Tab in most-recently-used order, like VS Code | User's call: both keep following the tab bar order. | rejected |
| 2026-11-28 | Folder search includes unsaved text of open tabs, like VS Code | It read the disk only, so unsaved edits weren't found and a result's line could be stale. Unsaved text goes through the same `rg` (standard input), so matching rules are identical; those files are excluded from the disk search. One extra `rg` run per unsaved file. | done |
| 2026-11-28 | Unsaved text in backup files, session written off the main thread | A 13 MB unsaved file made every session save re-encode 13 MB of JSON on the main thread (~100% CPU while typing). Now the session is <1 KB and only edited tabs are rewritten. | done |
| 2026-11-28 | Writing Tools (Apple Intelligence) off in the editor | It rescans the whole selection on every selection change: ~3 s to select all in a 13 MB file. Same reason spellcheck is off. Cost: no Writing Tools menu in Flyder. Confirmed by the user. | done |
| 2026-11-28 | Status bar columns count UTF-16 units, like VS Code | Counting characters read the whole line on every cursor move. Cost: an emoji counts as 2 columns (same as VS Code). | done |
| 2026-11-28 | Undo back to the saved text clears the unsaved dot; a save is an undo stop | VS Code behavior. Comparing text only when the length matches the saved length keeps typing free. | done |
| 2026-11-28 | Same-name tabs show their parent folder | VS Code behavior; two "notes.md" tabs were impossible to tell apart. | done |
| 2026-11-28 | Replace in file (Cmd+Option+F) | Was free with the native find bar; since 2026-12-25 it's part of our own. | done |
| 2026-11-28 | Select all in huge files (300,000 lines) takes ~0.75 s | Inside TextKit 2's own layout. Not worth a workaround; fine for normal files. | accepted |
| 2026-11-28 | Text fills the window width, line numbers at the left edge | Asked by the user. Replaced the centered 80-column layout. | done |
| 2026-11-28 | Tab inserts spaces (tabs if the file already uses tabs); Tab/Shift+Tab indent selected lines | VS Code behavior. Tab used to replace a multi-line selection with one tab character. | done |
| 2026-11-28 | VS Code word moves, Home/End, line commands, sidebar arrows, live tab drag | Found in the QA pass ([QA.md](QA.md)). | done |
| 2026-11-28 | Indentation detected from the file (tabs or the most common space step, first 10,000 lines); default 2 spaces in Markdown, 4 elsewhere | Matches VS Code's detection and Prettier's Markdown lists. Detection reads only the start of the file, so Tab costs the same in any file. `tabWidth` overrides the defaults. | done |
| 2026-11-28 | Markdown lists, tasks and quotes continue on Enter; Enter on an empty item ends the list | The most useful Markdown helper. Reads only the current line. Numbers after the new item aren't renumbered. | done |
| 2026-11-28 | Font zoom (Cmd+= / Cmd+- / Cmd+0) and word wrap toggle (Option+Z), for all windows, kept in the session | VS Code shortcuts. Kept in the session, not written to the config file, so the config stays the user's. | done |
| 2026-11-28 | Auto-closing brackets and quotes | In prose, auto-closed quotes and apostrophes get in the way more than they help. | rejected |
| 2026-11-28 | Multiple cursors (Cmd+D, Option+click) | `NSTextView` can't type at several cursors; it would need a custom layer (or another engine). User's call (2026-11-30): not wanted, don't revisit. | rejected |
| 2026-11-28 | Non-UTF-8 files (e.g. Latin-1) | Refused with a clear message; rare for notes. | rejected |
| 2026-11-28 | Trim trailing whitespace / add final newline on save | Off by default in VS Code too. | rejected |
| 2026-11-28 | File listing with `fd` instead of `rg --files` | ~2.5x faster on 20,000 files; same ignore rules. | done |
| 2026-11-28 | Search backends swappable in code, not a setting | User's call: for implementation swaps only. | done |
| 2026-11-28 | Tabs in the title bar row (custom views, or a Safari-style toolbar item), path in the status bar | Saves a row, but the title bar loses the folder name and file path. Custom views also fought macOS: dragging a tab moved the window. Kept the title bar. | rejected |
| 2026-11-28 | Tab style: quiet pills (sized to names, 6pt radius, line under the bar) over flat VS Code-style segments | User's pick from screenshots: cleaner and softer. | done |
| 2026-11-28 | Center text in its line with a custom TextKit 2 layout fragment that draws the text raised | `lineHeightMultiple` puts the extra space above the text; `baselineOffset` cut the selection short; `lineSpacing` laid out empty lines differently. The fragment only moves drawing, so caret, selection and clicks keep TextKit's layout. | done |
| 2026-11-28 | Editor card: tab bar and editor in a rounded, lighter card inside a translucent frame | User's pick from an HTML prototype (over Cursor-like, Notes-like and one tone). The card's edge replaces the lines around the editor. | done |
| 2026-11-28 | Cursor-style scrollbars as overlays (~7pt, set by macOS) instead of an exact 10pt always-visible thumb | An always-visible scroller takes 10pt from lists only when they scroll, so row highlights became uneven (8pt vs 18pt). Overlay keeps insets even; macOS sizes its thumb. | rejected |
| 2026-11-28 | App icon: an italic caret with speed lines, indigo accent (#7C83FF) | User's pick from 8 shapes x 8 accents. Source is `Resources/Icon/*.svg`; `make icons` renders it with macOS's own SVG renderer (no extra tools). | done |
| 2026-11-28 | One accent color (indigo; a darker shade in light mode) for the caret, text selection and search highlights | Icon and app match; tints are the accent with alpha, so changing it is one value. System controls (focus rings) still follow the macOS accent. | done |
| 2026-11-28 | Sidebar in its own faint card (option D) | User's pick from an HTML prototype (over hard cut, soft fade, lines). Rows fade at the list's top edge so they never touch the folder name. | done |
| 2026-11-28 | Same 16pt editor inset on all four sides, measured to the font's text box | Was 37pt left / 12pt top. Caps sit ~3pt lower than the box top; that's the font's own space for accents. | done |
| 2026-11-28 | Files are read with plain reads, never memory-mapped | Mapping a file in iCloud Drive blocked the main thread 0.2-1s per sidebar click (plain read: 0.3ms). `SwitchBench` (`make bench`) times real sidebar clicks; pass a folder to test your own. | done |
| 2026-11-28 | An editor view is made ahead of time, and tab views are reused when a preview is replaced | Saves ~3ms of each sidebar click (now ~20ms from click to frame; the rest is macOS delivering the click and drawing the text). | done |
| 2026-11-28 | Layouts are presets of a few independent settings (margins, cards, hairlines), plus accent color, tint, accent details and window opacity | User wanted several prototype looks without picking one. Each only changes views and static layers when the setting changes, so no per-frame cost. Layouts without a line under the sidebar fade its last rows out (24pt) instead of cutting them. | done |
| 2026-11-28 | Lists draw their own selection (`selectionHighlightStyle = .none`) | The sidebar's source-list style drew macOS's blue selection with white text when focused, ignoring ours. | done |
| 2026-11-28 | Cmd+P lists files opened recently in the window first, also while typing (replaces the rejected row above for Cmd+P; Ctrl+Tab still follows the tab bar) | User's call, like VS Code. | done |
| 2026-11-28 | The palette filters right away on the keystroke instead of in a background task | Measured: matching takes 2-5ms and the main thread was 98% idle, but the async hop showed the list a frame or two after the typed letter. Folders over 20,000 files, and `fzf`, still search in the background so typing never blocks. | done |
| 2026-11-28 | The editor card is solid (`#171717` dark, white light) instead of 5% white over the frosted window | It measured `#353535` and changed with the wallpaper; user found it hard to read next to Cursor (~`#181818`). Text is now ~13:1. The frame and sidebar stay frosted. | done |
| 2026-11-28 | Markdown look "B": dim markup, accent headings (`#` 1.45x, `##` 1.2x, each with its own line height), accent list markers, inline code background, underlined links, italic quotes with a bar, code blocks on a band | User picked it from HTML mockups (A: colors only; B: A + bigger headings). The text stays the Markdown source, like Cursor's editor; hiding the markup (live preview) was left for later. Code inside blocks isn't colored by language. | done |
| 2026-11-28 | Headings keep the text's size (color and bold only) | User's call: editing must never shift the layout; deleting a `#` moved everything below. Replaces the bigger headings of look "B". An e2e check makes sure a Markdown file uses one font size. | done |
| 2026-11-28 | Keyboard caret moves keep 5 lines in view past the caret and scroll smoothly (125ms ease-out; jumps over 2.5 screens animate only their first and last stretch) | User's request, from a video of Cursor (`editor.smoothScrolling: true`): Flyder's minimal, instant scroll felt jumpy. AppKit's own jump is undone inside the command and replaced by a display-link animation; mouse and trackpad scrolling are untouched and stop it. | done |
| 2026-11-28 | File menu path commands act on the sidebar selection while the sidebar is focused | User's request, like VS Code's explorer: Opt+Cmd+R on a selected folder revealed the active tab's file. | done |
| 2026-11-28 | Flyder draws the caret itself (`caretColor`, `caretWidth`); AppKit's is clear | User's request, to match Cursor (`#ffff00`, width 3). AppKit's caret on macOS 26 has a color but no width. Full line height like VS Code, solid for 0.5s after a move, then a soft blink. Shown only for an empty selection, like macOS. Known gap: the drop caret while dragging text is not drawn. | done |
| 2026-11-29 | The selection and line numbers redraw when the view scrolls or resizes and when TextKit lays lines out again, and lay out the lines they draw | They're drawn apart from the text and only redrew on selection changes, so while scrolling (wrapped lines get their real height only when laid out) a line could show without its highlight for a frame or two. Found in a screen recording, frame by frame. No automated test: it shows only mid-scroll. | done |
| 2026-11-29 | Launching with paths opens only those; files' unsaved text is kept by path | The user's model: a plain launch brings back where you were, a launch with a folder is about that folder. Keeping unsaved text per file (not per window) means dropping windows never loses edits: the file comes back unsaved whenever it's opened. Windows with unsaved untitled text are still restored, since that text exists nowhere else. | done |
| 2026-11-29 | Code blocks use a small built-in scanner (keywords, strings, numbers, comments), not tree-sitter | Covers TypeScript/JavaScript, shell, Python and a generic mode for the rest, in ~200 lines with no dependency and no launch cost. It colors 1 MB of code in ~55 ms off the main thread (prose takes ~110 ms). Tree-sitter would add a parser per language to the app for little gain in notes. | done |
| 2026-11-29 | Sidebar keys like Cursor: Space previews, Return renames in place, Cmd+Down opens; gray selection without focus | The user asked for Cursor's behavior. Telling "selected" from "has the keyboard" (gray vs selection color, like VS Code's inactive selection) shows where typing goes. A renamed tab still becomes a regular tab (unchanged). | done |
| 2026-11-29 | Sidebar drag and drop moves only items dragged inside the tree | The tree accepts only its own rows (a private pasteboard type), so files dragged in from Finder still go to the window, which opens them (F10) instead of copying them into the folder. | done |
| 2026-11-29 | Sidebar reloads keep the row picked with the keyboard; folders under /tmp and /var refresh on disk changes | Found while testing: `resolvingSymlinksInPath` drops "/private" while file events keep it, so those folders never reloaded (and e2e tests, which run in /var, never exercised reloads). Once reloads ran, a reload threw the keyboard selection back to the open file, so Return could rename the wrong file. | done |
| 2026-11-29 | `windowZoom` setting scales the whole window, with no shortcut | User's request. UI sizes go through `Zoom` (rounded to whole points so edges stay sharp) and the editor font is multiplied. Scaling the root view's bounds was tried first and broke the title bar and the editor. Sizes are read when views are built, so a change reopens the windows from the session (tabs and unsaved text kept, undo history lost). macOS window buttons can't scale. The editor scales its own spacing (inset, line number gap, code bands) through `EditorSettings.scale`. | done |
| 2026-11-29 | The editor moves to its own package, `FlyderEditor`; file tree and tabs get feature folders | User's request. See Architecture. The editor's Markdown and code colors moved with it; the app only passes its accent. "Sidebar" still names the panel (and the session keys), its content is the file tree. | done |
| 2026-11-29 | The window splits into `OpenTabs`, `FileTreeController`, `SaveFlow` and `FolderTracker`; settings leave `AppDelegate` | Architecture review. See Architecture. Error alerts became sheets on their window. Found and fixed on the way: Cancel on closing a window left another tab's text on screen (reading tabs to ask about them showed them); the session was rewritten every second while idle when a window watched its folder (each write looked like a change on disk; now unchanged sessions aren't written); typing redrew the tab bar and title on every key (~0.65 ms with 20 tabs; now only dirty, title or reload changes do). | done |
| 2026-11-29 | The editor's cursor moves are its own, ported from VS Code's source (its macOS bindings) | The user wants the keyboard to feel like VS Code. macOS's own moves differ: word stops, no smart Home, Cmd+Right at a wrap, and Shift moves that don't know which end of a selection moves. The editor keeps the selection's anchor and moving end, and the side of a wrap the caret is on, so the caret it draws (at the moving end) matches. Up/Down find the target like a click at the kept column: TextKit's navigation ignored the column it was given. Word-move tests take their expected stops from a line-by-line Python port of VS Code's code. | done |
| 2026-11-29 | Editor behavior is tested offscreen in the editor package, with VS Code's own tests as the spec | E2E tests drove the whole app through the screen: slow, one at a time, and flashing the menu bar. `EditorDriver` uses the editor in an offscreen window with real key and mouse events and reads what it draws, so the same checks run in about a second each, in parallel. VS Code's cursor and word tests are ported with their expected values unchanged. The sidebar and tab bar are tested the same way (`Packages/OffscreenUI` holds the shared window, keys, mouse and drawing). E2E keeps how the app fits together (menus, windows, files) and what needs the real screen (smooth scrolling, leftover drawing, the active window's highlight, system drags). | done |
| 2026-11-29 | `make test` runs each package's tests in parallel, the packages one after the other; E2E stays one suite at a time | About 20s down to 14s. Running both packages at once saves 4s more but loads the machine enough to break the speed budgets some tests check (`make test-release` stays serial for them). E2E suites share the one keyboard, mouse and frontmost window, so they can't overlap: what doesn't need the app runs offscreen instead. | done |
| 2026-11-29 | No migrations: the session and config are read only in their current format | User's rule: Flyder is new, so there are no older versions to stay compatible with. Code that read older session formats (unsaved text kept inline or in file tabs, missing zoom, sidebar or recent files) was removed. A file in an older format loads as empty. | done |
| 2026-11-29 | AppKit's own selection view (`_NSTextSelectionView`) is made transparent | AppKit draws it in gray when the app isn't active, over the editor's own selection; there's no setting for it. It relies on a private class name, so a test checks the selection is drawn only behind the text. | done |
| 2026-11-29 | Settings are one list (`Config.settings`) that the parser, its errors and the README table come from | User wanted every setting documented in the README without keeping several lists in sync. Each entry holds its key, default, values and description, so a setting can't exist undocumented. `make docs` writes the table between markers; unit tests fail (locally and in CI) while it or docs/COMMANDS.md is stale. Commands stay in docs/COMMANDS.md: about 80 rows would bury the README. | done |
| 2026-12-02 | Files kept only in iCloud are read in the background, showing "Loading..."; other files are still read right away | Measured with `SwitchBench` on a real iCloud Notes folder: each download blocked the window 0.5-1.8s (median click 4.2s as clicks piled up; after: 15ms, p90 20ms). macOS's "dataless" flag says exactly which files need a download, so local files open in the same step as before, with no waiting or guessing by time. | done |
