# Flyder v1 - Features

The source of truth for what Flyder does. Each feature has an ID and pass/fail checks used by automated tests and manual QA. Update this file whenever a feature changes.

Design rationale lives in [DECISIONS.md](DECISIONS.md).

## Launch & session

### F1 - Speed budget
Targets are relative to an empty AppKit app measured on the same Mac (`BenchBaseline`), opened the way Alfred opens files (`NSWorkspace`):
- [ ] Opening a file while Flyder is visible is within 20ms of the empty app (~35ms on a 2026 Mac), and within 35ms while it's hidden (macOS takes longer to hand it over).
- [ ] Cold launch (first open after login or Quit Completely) is within 100ms of the empty app (~240ms).
- [ ] Cmd+P results update within 16ms per keystroke on a 50k-file repo.
- [ ] Clicking a file in the sidebar shows it within 33ms of the click (p90, real clicks).
- [ ] `make bench` measures all of these and fails when a target is missed.

End-to-end checks (`make e2e`, real keystrokes) cover F2-F5, F7-F10 (including drag and drop), F12, F14-F17, F25-F29, F31 and F33.
The editor, sidebar and tab bar are tested without the app: see [UI_TESTS.md](UI_TESTS.md).
`make test-release` checks speed budgets in optimized builds (debug builds are much slower).

### F2 - Quit saves everything (hot exit)
- [ ] Cmd+Q and Quit Completely never prompt, even with unsaved changes.
- [ ] Saved state includes windows, frames, tabs (order, active, preview), cursor, scroll, expanded folders, sidebar visibility and unsaved buffers.
- [ ] Unsaved text is kept in backup files next to the session, rewritten only for tabs edited since the last save of the session, and written off the main thread, so big files never slow typing.

### F3 - Restore on launch
- [ ] Launching without files or folders restores the exact state from F2.
- [ ] Launching with files or folders (Finder, Alfred, CLI) opens only those, plus any window holding unsaved untitled text. The same applies when Flyder is hidden (F4).
- [ ] A file's unsaved text is kept by path, not by window: opening the file again later, in any window, brings it back still unsaved. Saving it, or closing its tab with Don't Save, forgets it.
- [ ] Unsaved buffers come back still marked unsaved, and the file on disk is unchanged.
- [ ] Undo history starts empty after relaunch (by design).
- [ ] If a file changed on disk while the app was closed, F23 rules apply.

### F4 - Hidden mode
- [ ] Cmd+Q and closing the last window (Cmd+Shift+W or the close button) save the session, close all windows, and keep Flyder running hidden.
- [ ] While hidden: no Dock icon and not in Cmd+Tab. A menu bar icon shows Flyder is running.
- [ ] The menu bar icon offers New Window, Open Recent and Quit Completely.
- [ ] While hidden, Flyder does no work: no timers, file watchers stopped, ~0% CPU and 0 idle wakeups.
- [ ] Opening Flyder again (Dock, Alfred, `flyder` with no args) or New Window from the menu bar icon shows the windows. Opening files or folders shows only those (F3).
- [ ] Quit Completely (Cmd+Option+Q, menu bar icon, palette, `flyder --quit`) saves the session and exits the process.

### F5 - Closing a non-last window
- [ ] With 2+ windows, Cmd+Shift+W closes the window permanently (not restored next launch).
- [ ] If it has unsaved tabs, it asks Save / Don't Save / Cancel first.

### F6 - State location
- [ ] Session state is stored under `~/Library/Application Support/Flyder/`.
- [ ] State is written on a debounce after changes and on quit.
- [ ] A missing or corrupt state file starts the app with an empty window instead of crashing.

## Windows & opening

### F7 - Workspace per window
- [ ] Each window shows either one folder or a set of loose files.
- [ ] Cmd+N opens a new empty window.
- [ ] A new window covers 80% of the screen's width and 85% of its height, centered. Later new windows cascade from the active one.
- [ ] The window title shows the folder name or the active file name.

### F8 - Window routing for opened files
- [ ] A file opened from Alfred, Finder or the CLI goes to the window whose folder contains it.
- [ ] If no folder window contains it, it opens in the last active window.
- [ ] If no window exists, a new one opens.
- [ ] Files dropped on a window open as tabs in that window (or focus their tab if already open). Dropping onto the editor doesn't insert the file's path as text.
- [ ] A window has one root folder, so each dropped folder opens in its own window (or focuses the window that has it).

### F9 - One tab per file
- [ ] Opening a file that is already open anywhere focuses that window and tab.
- [ ] This applies to all entry points: CLI, Alfred, Finder, Cmd+P, sidebar, recents.

### F10 - CLI
- [ ] `flyder <folder>` focuses that folder's window, or opens a new one.
- [ ] `flyder <folder> <file...>` focuses or opens the folder window, then opens the files as tabs in it.
- [ ] `flyder <file...>` follows F8.
- [ ] `flyder --quit` quits Flyder completely.
- [ ] When Flyder is running, the CLI sends paths over a message port and Flyder comes to the front. Otherwise it launches Flyder through `NSWorkspace` (never `/usr/bin/open`, which adds ~110ms).
- [ ] Already-open files are focused, not reopened (F9).
- [ ] Files opened via the CLI are permanent tabs, never preview tabs.

### F11 - Finder integration
- [ ] Flyder appears in Finder's "Open With" for `.md` and `.txt`.

### F12a - Launch at login
- [ ] A "Launch at Login" setting starts Flyder hidden at login. Off by default.

### F12 - Recent history
- [ ] Keeps the last 10 opened files and folders, newest first, without duplicates.
- [ ] Shown in File > Open Recent, the palette ("Open Recent..."), and empty windows.
- [ ] Entries whose path no longer exists are hidden or marked missing.

## Tabs

### F13 - Tab bar
- [ ] A custom tab bar shows one tab per open file.
- [ ] Tabs are as wide as their names, with even gaps, and a thin line separates the bar from the editor. The active tab has a small, softly rounded background; hover is fainter.
- [ ] With many tabs, tabs shrink to a readable minimum width (120pt), then the bar scrolls (trackpad or mouse wheel).
- [ ] Edges with more tabs beyond them fade out, and the active tab is always scrolled into view with part of its neighbors showing.
- [ ] Unsaved tabs show an indicator. Undoing back to the saved text removes it, and a save is an undo stop, like VS Code.
- [ ] Tabs of files with the same name show their parent folder ("notes.md  work"), like VS Code. A squeezed tab cuts the folder first, so the name stays whole.
- [ ] Long names are shortened in the middle ("my-lon…tes.md"), and hovering a tab shows the file's full path.
- [ ] Tabs never change size or position when the selection changes or a preview becomes permanent. The active tab is shown by color and background only (no font weight, no borders).
- [ ] Tabs are accessible: a tab group of selectable tab buttons with their titles.

### F14 - Preview tab
- [ ] A single click in the sidebar opens a preview tab with an italic title. Opening from Cmd+P opens a regular tab.
- [ ] Each window has at most one preview tab, and the next preview replaces it.
- [ ] A double-click in the sidebar, an edit, or a save makes it a permanent tab.
- [ ] Files opened via the CLI, Alfred or Finder are permanent tabs.

### F15 - Tab switching
- [ ] Ctrl+Tab / Ctrl+Shift+Tab cycle to the next/previous tab (wrapping).
- [ ] Cmd+1...9 jump to that tab (Cmd+9 = last tab).

### F16 - Moving tabs
- [ ] Cmd+Option+Shift+Left/Right moves the active tab left/right.
- [ ] Palette commands "Move Tab to First" / "Move Tab to Last" work.
- [ ] Tabs can be reordered by drag-and-drop within the window.
- [ ] While a tab is dragged, the other tabs slide to make room, live. It lands past every tab whose center it crossed.

### F17 - Closing tabs
- [ ] Cmd+W closes the active tab and asks Save / Don't Save / Cancel if it has unsaved changes.
- [ ] Closing the last tab leaves the window open and empty, like VS Code. Cmd+W in an empty window closes the window.
- [ ] A window without tabs lists what to do next with its shortcuts (Go to File, Find in Folder, New Tab, Open, Command Palette), as the menus have them.
- [ ] Opening a file replaces an empty Untitled tab that was never typed in, like VS Code.
- [ ] Cmd+Shift+T reopens the most recently closed tab.

## Editor

### F18 - Text engine
- [ ] Editing uses `NSTextView` with TextKit 2 behind the `EditorEngine` abstraction.
- [ ] No code accesses `.layoutManager` (which would fall back to TextKit 1).
- [ ] Tab text lives in Flyder's document model, not in the engine.

### F19 - Syntax highlighting
- [ ] `.md` files highlight headings, emphasis, inline/fenced code, links, lists and quotes.
- [ ] The Markdown stays visible but steps back: markup is dimmer than the words, headings and list markers are in the accent, code blocks sit on a band, and quotes have a bar.
- [ ] Styling never changes the text's size or line height, so typing or deleting markup (like a `#`) never shifts the text around it.
- [ ] Code blocks tagged with a language (```` ```ts ````, `bash`, `python`...) color keywords, strings, numbers and comments. Unknown languages get generic colors; untagged blocks stay plain.
- [ ] Editing only re-colors the affected paragraphs.
- [ ] `.json`, `.jsonc` and `.json5` files color keys, strings, numbers, `true`/`false`/`null` and comments, with keys in their own color. JSON code blocks in Markdown get the same colors.
- [ ] JavaScript/TypeScript (`.js`, `.jsx`, `.mjs`, `.cjs`, `.ts`, `.tsx`, `.mts`, `.cts`) and shell (`.sh`, `.bash`, `.zsh`, plus `.zshrc`, `.zprofile`, `.zshenv`, `.zlogin`, `.zlogout`, `.bashrc`, `.bash_profile`, `.profile`) files get the same basic colors as their code blocks.
- [ ] Other files are plain monospaced text.

### F20 - Move line
- [ ] Option+K / Option+J moves the current line or selected lines up/down.
- [ ] The selection is preserved, and the move is a single undo step.

### F21 - Find & go to line
- [ ] Cmd+F opens a find bar above the editor, with the selected text (single line) or the last search. It searches as you type, from the cursor on, highlights every match and shows "2 of 14". It stops at 20,000 matches ("20000+").
- [ ] It has case-sensitive, whole-word and regex toggles, like folder search (F28). An invalid regex, or one that takes over a second, says so.
- [ ] Return / Shift+Return in the field and Cmd+G / Cmd+Shift+G anywhere go to the next/previous match, wrapping around, also with the bar closed. Escape closes it, from the field or the editor, leaving the match selected. "Use Selection for Find" is in the menu without a shortcut (Cmd+E focuses the editor).
- [ ] Cmd+Option+F, or the bar's arrow, opens the replace row, like VS Code: Return replaces the selected match and goes to the next; Replace All is one undo step. With regex on, `$1` is the first group, and `\n` and `\t` a line break and a tab. Tab moves between both fields.
- [ ] The bar stays open across tabs and searches the active one. It pushes the text down at the top of the file, and never moves it when scrolled.
- [ ] Go to line works like VS Code, with no shortcut of its own: in Cmd+P, ":42" goes to line 42 of the current file, and "notes:42" opens the file matching "notes" at line 42. A line past the end goes to the last line.

### F35 - Editing keys (like VS Code)
- [ ] Cursor moves follow VS Code's source (its macOS bindings), not macOS's text system:
  - Option+Left/Right stop at word starts/ends using VS Code's word separators; a run of punctuation (`](`) is a word, a lone one next to a word is skipped (`foo.bar`). At a line's edge they continue to the last word of the line above / the first word of the line below.
  - Option+Delete deletes back to the word start, or only the spaces before the caret when there are two or more; Option+Fn+Delete deletes forward the same way. At a line's edge they join the lines. One undo step each.
  - Cmd+Left / Home: on a wrapped line, its start first; then the first non-blank character, then the line start, back and forth. Cmd+Right / End: the end of the wrapped line first, then the end of the whole line.
  - Cmd+Delete deletes to the line start (at the start, joins the line above); Cmd+Fn+Delete to the line end.
  - Up/Down keep the caret's column across shorter lines, and go to the text's start/end on the first/last line. With a selection, Left/Right/Up/Down start from its start or end.
  - Ctrl+Option+Left/Right stop at word parts too (`fooBar`, `snake_case`, `kebab-case`, `HTTPResponse`); Ctrl+Option+Delete / Ctrl+Option+Fn+Delete delete by them.
  - Double-click selects a word, a run of punctuation (`](`), or the spaces between words; `foo.bar` is two words. Dragging after it keeps that word and takes whole words where the mouse is inside one. Triple-click selects the line with its line break.
  - Shift moves the selection's moving end (keyboard or mouse), and the caret is drawn there, so a selection shows which way it grows.
- [ ] Indentation follows the file, like VS Code's detection (first 10,000 lines): tabs if most indented lines use tabs, else the file's most common indent step. Files without indentation use 2 spaces in Markdown and 4 elsewhere (`tabWidth` overrides both). Tab inserts one level; with several lines selected, Tab / Shift+Tab indent / outdent them (empty lines are skipped).
- [ ] Line commands: Cmd+] / Cmd+[ indent / outdent, Cmd+Shift+K delete line, Option+Shift+Up/Down copy line up/down, Cmd+L select line (again: the next one too), Cmd+Enter / Cmd+Shift+Enter insert a line below / above with the same indentation. Each is one undo step.
- [ ] Cmd+C / Cmd+X with nothing selected copy / cut the whole line, with its line break. Pasting it with nothing selected puts it above the caret's line, and the caret stays on its text.
- [ ] Enter keeps the line's indentation. In Markdown, lists, tasks and quotes continue ("- ", "2. ", "- [ ] ", "> "), and Enter on an empty item removes its marker, ending the list.

### F22 - File handling
- [ ] Files are read and written as UTF-8.
- [ ] Existing line endings (LF / CRLF) are kept on save.
- [ ] Binary files are refused with a clear message.
- [ ] Highlighted files over 5 MB open with highlighting off, and the status bar says "Highlighting off (large file)". Highlighting costs ~0.7 s of background work and ~26 MB of memory per MB.
- [ ] A file kept only in iCloud opens without freezing the window: its tab and sidebar row show right away, the editor says "Loading..." while it downloads, and the text shows when it's there. A line asked for (Cmd+P "name:12", folder search) is shown then.

### F23 - External changes
- [ ] A clean tab reloads silently when the file changes on disk and keeps the cursor near its position.
- [ ] A dirty tab shows a "Changed on disk - Reload / Keep mine" banner.
- [ ] A deleted file keeps its tab, its name red and struck through (the tab keeps its width), and saving recreates it.
- [ ] An open file renamed or moved outside Flyder (Finder, git, terminal): its tab follows it to the new path.
- [ ] The root folder renamed or moved outside Flyder: the window follows it (title, sidebar label, tabs and session update).
- [ ] The root folder deleted or moved to the Trash: the window stays open, the sidebar says the folder is gone, and tabs with unsaved changes keep their text. Saving explains why it can't and offers Save As.
- [ ] Errors are plain: never "The folder "a.md" doesn't exist" for a missing parent folder.
- [ ] On launch, a restored window whose folder no longer exists opens in the same "folder is gone" state instead of disappearing.
- [ ] A file opened through a symlink, or with different letter case, is the same file: one tab, not two (F9).
- [ ] Saving a read-only file, or onto a full disk, shows a clear error and keeps the text (it stays in the session).
- [ ] File watching costs nothing while Flyder is hidden (F4): watchers pause and catch up when shown.

### F36 - File history
- [ ] Each save keeps a version of the file for 7 days, in `~/Library/Application Support/Flyder/History` (not in the file's folder). Saves within 5 minutes of the save that began a version replace it, so the last save is always kept.
- [ ] The file as it was before Flyder first writes over it is kept too, including changes another app made (even after "Keep mine").
- [ ] Unsaved text thrown away by "Reload" or "Don't Save" is kept.
- [ ] Text the same as the newest version isn't kept again. Files over 1 MB aren't kept. Versions older than 7 days are deleted a few seconds after launch.
- [ ] History follows a file renamed or moved in Flyder, and the files inside a renamed folder.
- [ ] File > Show File History lists the active file's other versions in the palette ("Today at 3:10 PM  Saved · +2 −1"). Choosing one puts its text in the editor as an unsaved change: Cmd+Z goes back, Cmd+S keeps it.
- [ ] File > Restore Deleted File lists the files with history that no longer exist, newest first. Choosing one writes its last version back where it was and opens it.
- [ ] Keeping versions happens off the main thread: saving is as fast as before.

### F24 - Minimal chrome
- [ ] Line numbers are off by default (`"lineNumbers": true` shows them). They sit at the editor's left edge, a wrapped line gets one number, and the current line's number is brighter.
- [ ] No minimap.
- [ ] The full-width status bar at the bottom of the window shows "Ln 12, Col 5", the selection size ("(3 selected)") and an unsaved dot. Columns and selection count UTF-16 units, like VS Code (an emoji counts 2), so they're instant in any file. `"statusBar": false` hides it.
- [ ] Cmd+= / Cmd+- / Cmd+0 zoom the font in all windows, Cmd+Option+= / Cmd+Option+- / Cmd+Option+0 zoom the whole window (10% steps, 50-300%), and Option+Z toggles word wrap. All are kept in the session, on top of the config file.
- [ ] Spellcheck, autocorrect, smart quotes, smart dashes, other text substitutions and Writing Tools are off.

## Sidebar & search

### F25 - Sidebar
- [ ] Cmd+B toggles the sidebar in folder windows. It is disabled in loose-file windows.
- [ ] Files that aren't text (images, PDFs, non-UTF-8) open in a tab saying "No preview available", with "Open in Default App". They are never saved or reloaded.
- [ ] Page Up / Page Down move the caret by a page in the editor (Shift selects), and the selection by a page in the palette and the sidebar, like VS Code.
- [ ] Cursor Undo (Cmd+U) and Cursor Redo (Cmd+Shift+U) step back and forward through earlier carets and selections (the last 50), without changing the text, like VS Code. Moves made by typing or editing aren't steps.
- [ ] Option+; moves the caret to the selection's other end (pressing it again moves it back), so Shift+arrows grow or shrink the selection from that end.
- [ ] When the keyboard moves the caret (arrows, Page Up/Down, Cmd+Up/Down, Home/End, word moves, line commands), the editor keeps 5 lines in view past it and scrolls smoothly (125ms), like Cursor with smooth scrolling. Long jumps animate only their start and end.
- [ ] Cmd+Shift+E focuses the sidebar (showing it if hidden), like VS Code; Cmd+E focuses the editor.
- [ ] Hovering a row shows its full path, like tabs (long names are cut with "...").
- [ ] Each window has one root folder, whose name is shown as a plain label at the top of the sidebar.
- [ ] Expanded folders are remembered per window.
- [ ] The active file is highlighted in the tree, with its parents expanded and the row scrolled into view.
- [ ] Folders come first, names sort like Finder, and gitignored and hidden files are left out (F29).
- [ ] Like Cursor: a click or Space opens a file as a preview tab and keeps the keyboard in the tree; a double-click or Cmd+Down opens it for good and moves the keyboard to the editor. Return renames the selected file or folder.
- [ ] The selected row shows in gray while the tree doesn't have the keyboard, and in the selection color while it does.
- [ ] Dragging the sidebar's edge resizes it, and the width and visibility are remembered per window.
- [ ] The tree updates live when files change on disk (F23), ignoring changes inside `.git`.
- [ ] Arrow keys work like VS Code: Left on a file or collapsed folder selects its parent folder (a second Left collapses it), and Right on an open folder selects its first child.

### F26 - File operations
- [ ] The sidebar's right-click menu offers New File, New Folder, Reveal in Finder, Copy Path, Copy Relative Path, Rename, Move, Duplicate and Move to Trash. Cmd+Delete trashes the selected item, like Finder.
- [ ] Moving to the Trash (from the sidebar, Cmd+Delete or File > Delete File) asks first. Like Finder, Cmd+D presses Move to Trash; Return does nothing and Escape cancels.
- [ ] The File menu (and the command palette) has Reveal in Finder (Opt+Cmd+R), Copy Path (Opt+Cmd+C) and Copy Relative Path (Opt+Shift+Cmd+C) for the active file, like VS Code. They're off for untitled tabs. While the sidebar has the keyboard, they (and Rename, Move to Trash) act on its selected file or folder instead.
- [ ] Duplicate copies a file or folder next to itself, named like Finder ("notes copy.md", "notes copy 2.md"), and opens a copied file.
- [ ] New File asks for a name, creates an empty file in the clicked folder (never overwriting) and opens it.
- [ ] File > Rename File... (F2), File > Move File... and File > Delete File (moves it to the Trash) act on the active file (also in the palette). Trash has no shortcut in the editor, where Cmd+Delete deletes to the line start.
- [ ] File > New File... (Cmd+Option+N, folder windows) first picks the folder from a list: the current file's folder, the folder used last time, the root ("/"), then every folder A-Z (typing filters them). Folders show as "/docs".
- [ ] Dragging a file or folder in the sidebar moves it, like Cursor: onto a folder moves it inside, onto a file into that file's folder, below the rows to the root. The folder opens and the moved item is selected; open tabs and open folders follow it. A folder can't move into itself. Rows dragged out of the sidebar are files (Finder copies them; the editor opens them).
- [ ] Move asks for the item's full path (with `~` for the home folder), with the name before the extension selected, so it can go anywhere, even outside the folder, from the keyboard. Missing folders are created, and an existing folder's path moves the item inside it, like `mv`. Replacing an existing item asks first (Cmd+R presses Replace) and puts it in the Trash. Open tabs follow the moved file.
- [ ] Rename edits the name in its row when the sidebar shows it (otherwise in a sheet), with the name before the extension selected and without moving the text. Return or clicking away renames, Escape cancels, and the keyboard goes back where it was. Open tabs follow a renamed file, or files inside a renamed folder.
- [ ] Tabs of trashed files close, unless they have unsaved changes: those stay, struck through, and saving recreates the file.

### F27 - Cmd+P file picker
- [ ] In folder windows, it fuzzy-searches the folder's files, including ones created or deleted outside Flyder since the window opened.
- [ ] In loose-file windows, it searches only that window's open tabs.
- [ ] Enter opens the selection as a regular tab (not a preview). Pressed before a slow search finishes, it opens what was typed, not a result from before.
- [ ] Like VS Code, files opened recently in the window come first (the one before the current file at the top), also while typing if they match. The list is saved with the window, so it survives quitting.
- [ ] Results show the file name, then its folder, on one line (cut with "..."). Hovering shows the full path.
- [ ] A query that finds nothing says "No results". ":12" is offered only when the current tab is text.

### F28 - Cmd+Shift+F folder search
- [ ] Opens a search panel on the right (folder windows only), in a card like the sidebar's, with a close button. VoiceOver hears the result count.
- [ ] Has case-sensitive, whole-word and regex toggles, in the same field as the find bar (F21).
- [ ] Results are grouped by file (icon, name, folder, match count), each with its line number. Clicking a result opens the file at that line. A row at the bottom shows the list's keys.
- [ ] From the field, Down moves to the first result; Up/Down move through them, Return opens one, Space shows it and keeps the keyboard in the results, Up on the first goes back to the field, and Escape closes the panel, like VS Code.
- [ ] Each result stays on one line, ending in "…" when it doesn't fit. Hovering shows the full path or line.
- [ ] Open files with unsaved changes are searched as they are in the editor, not as saved on disk, like VS Code.
- [ ] There is no replace.
- [ ] Search runs as you type (after a short pause), cancels the previous search, and stops at 2,000 results ("2000+").
- [ ] Gitignored and hidden files are skipped (F29). Regex is off by default; an invalid regex shows a one-line error.
- [ ] It opens with the editor's selected text (single line). Escape closes it and returns to the editor.

### F29 - Ignored and hidden files
- [ ] The sidebar shows gitignored files and folders muted, like VS Code. An ignored folder is only read when expanded, so `node_modules` costs nothing.
- [ ] Cmd+P and Cmd+Shift+F skip gitignored files. One setting includes them (F32).
- [ ] Dotfiles that aren't ignored (`.gitignore`, `.env.example`) show and are searchable. `.git` and `.DS_Store` never show. Empty folders aren't muted: only ignored ones are.
- [ ] Symbolic links are followed, like VS Code: they show, open and are searchable. Broken links show muted.

### F30 - Swappable search backends
- [ ] File listing uses `fd` (bundled), with `rg --files` as an alternative.
- [ ] Fuzzy matching defaults to FuzzyMatch, with `fzf --filter` as an alternative.
- [ ] Backends sit behind small interfaces (`FileLister`, `FileMatcher`, `ContentSearcher`), picked in one place in code (`AppDelegate`), not in the user config. `make bench` compares them.

## Commands & config

### F31 - Command list & palette
- [ ] Every action is one command in a single list: Flyder's own menu items (items macOS adds aren't commands).
- [ ] The palette and the menus show the same commands and shortcuts.
- [ ] The palette fuzzy-filters commands, shows their shortcuts, and only lists commands available right now. The commands run last come first.
- [ ] In the palette, Up/Down wrap around: Down on the last result goes to the first, Up on the first to the last. Page Up/Down stop at the ends.
- [ ] Commands used only by their keys (Copy, Paste, Undo, Delete Line, Tab 1-9, Hide Others, Minimize...) stay in the menus but not in the palette.
- [ ] Like VS Code, Cmd+P searches files, and typing ">" switches to commands. Removing the ">" goes back to files. Cmd+Shift+P opens it with ">" already typed.

### F32 - Config file
- [ ] Cmd+, opens `~/.config/flyder/config.json` in Flyder (created as `{}` if missing).
- [ ] Saving it applies changes immediately, without a restart.
- [ ] It contains only overrides, and missing keys use defaults.
- [ ] A command can have several shortcuts (a list); menus and the palette show the first.
- [ ] A key set in the config is taken from any command that has it by default. Two commands set in the config can't share a key: that's an error naming both.
- [ ] Invalid JSON, wrong types, unknown settings, fonts or command names show a plain error and keep the last valid config.
- [ ] Every setting in the [README's settings table](../README.md#settings) works as described, with its default and values. `windowZoom` keeps the window buttons' size.

### F33 - Appearance
- [ ] Light/dark follow the system appearance, with no themes.
- [ ] All text meets WCAG AA contrast (4.5:1) in both modes, including muted text and line numbers, measured on screenshots. Gitignored files in the sidebar are fainter on purpose, like VS Code.
- [ ] Search matches are shown with a highlight background, not colored text (blue on gray is hard to read).
- [ ] Selection (tabs, sidebar, picker) is a background color only, never bolder text or borders.
- [ ] "Increase contrast" makes muted text and selection stronger; "Reduce transparency" makes the background solid (AppKit).
- [ ] Layout like VS Code: a full-width title bar (window controls, then the active file's full name and folder, centered), the sidebar below it on the left, and the tab bar above the editor on the right, with a full-width status bar at the bottom.
- [ ] The tab bar and editor sit in a rounded card, a little lighter than the translucent frame around it. The sidebar has its own fainter card. Cards are 10pt from the window's edges and from each other.
- [ ] The editor's text keeps the same 16pt from all four card edges (line numbers, when shown, start there).
- [ ] The folder name sits one row above the tree, on the tab titles' baseline. Scrolled rows fade out at a clean edge below it.
- [ ] Flyder's accent is indigo (the caret in the app icon): the text caret, text selection and search highlights use it.
- [ ] Like VS Code, the text selection covers only the selected characters (spaces included), not the rest of each line. It fills each line's full height (no gaps between lines), and a selected line break shows as one space, so empty lines show too.
- [ ] Scrollbars are thin and square like Cursor's: no rail, a translucent thumb (brighter on hover). They're always visible while there's something to scroll, whatever the macOS "Show scroll bars" setting is.
- [ ] The title shows the active file's path relative to the folder, then the folder name ("docs/a.md - notes"). Files outside the folder, and files in loose windows, show their full path ("~/x.md").
- [ ] The title bar drags the window, and double-clicking it follows the system setting (zoom or minimize).
- [ ] Translucent background (dark: HUD glass, light: frosted popover material) that turns nearly solid when the window isn't focused.
- [ ] Default text: SF Mono 15, 1.4 line height, with the text centered in its line, so the caret and selections are centered on it. Text fills the editor's width (wrapping at its edge), like VS Code.

## Default shortcuts

Every command and its shortcut: [COMMANDS.md](COMMANDS.md), generated from the app's menus (`make docs`).

## Project

### F34 - Build & structure
- [ ] SPM package targeting macOS 26 and Swift 6.
- [ ] Targets: `FlyderCore` (logic, unit tested), `Flyder` (app), `flyder` (CLI), plus tests and benchmarks.
- [ ] The editor is its own package, `Packages/FlyderEditor` (text view, Markdown highlighting, editing commands, with its own tests). The app uses only its public API: `EditorEngine`, `EditorSettings`, `EditorTheme`, `EditorActions`.
- [ ] App code is grouped by feature: `FileTree/` (the sidebar's folder tree), `Tabs/`, `Editor/` (documents on top of FlyderEditor), `Palette/`, `FolderSearch/`, `Workspace/` (the window that ties them together).
- [ ] Shared controls live in `UI/`. Every button and field uses one of the two sizes in `UISize`, so controls next to each other line up.
- [ ] The Makefile provides `build`, `run`, `install`, `test`, `bench`, `docs` and `release`.
- [ ] `rg` is bundled in the app.

### F35 - Updates
- [ ] Releases are published on GitHub by the shared Mac release workflow (dotfiles), with a DMG and a signed Sparkle `appcast.xml`.
- [ ] Flyder > Check for Updates... (and the menu bar icon) checks right away and offers to install a newer version.
- [ ] Release builds also check in the background when Flyder launches or is shown, at most once a day. Sparkle's scheduled checks are off, so nothing runs while hidden (F4).
- [ ] Builds from source are version 0.0.0 and check only from the menu.
- [ ] Installing an update quits Flyder completely (saving the session, F2) and relaunches it.

## Backlog (ideas, not scheduled yet)

- **Move by path:** Rename becomes "Rename / Move", showing the full path to edit. Moving outside the folder removes the file from the sidebar; its tab follows it. Missing parent folders are created; existing files are never overwritten.
- **Drag to move in the sidebar:** drop files or folders onto a folder row.
- **Website.**
- **UI polish pass** (after the main features): tab bar separator and tighter spacing, shown as design options first.
- **Mac UI tests in Swift** (once `make e2e` passes reliably on GitHub, to have something to compare against): replaces today's mix of Python, AppleScript and 9 Swift helpers with plain Swift tests that use macOS Accessibility directly. AppleScript errors come back as empty strings, so mistakes are hard to see. Not XCUITest: it needs an Xcode project for the Mac app, and is likely more awkward for the `flyder` command, hiding and relaunching, and drags from outside the app. Move one suite first as a trial, and the other 20 only if it's clearly better.
