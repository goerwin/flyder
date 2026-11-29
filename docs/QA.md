# QA findings

Found by testing the app like a user, compared with VS Code. Checked items are fixed and covered by tests.

## Bugs

- [x] **Closing the last tab leaves a broken window.** Cmd+W on the last tab hides the window (it's the last one), with no tabs but the old file still showing. Reopening Flyder shows that window. Expected (VS Code): the window stays open and empty; Cmd+W again closes the window. Cmd+Shift+T then works too (today it does nothing once all tabs are closed).
- [x] **Tab dragging isn't live.** Only the dragged tab moves; the others jump into place on release. Expected: the other tabs make room while dragging. Also found: dragging a tab that wasn't active did nothing at all (activating it rebuilt the tab views mid-drag).
- [x] **Tab with several lines selected deletes them**, replacing the selection with one tab. Expected: indent the lines. Shift+Tab does nothing (expected: outdent).

## Round 2 (big files, undo, tabs, find)

- [x] **Typing in a big unsaved file used ~100% CPU.** Each session save (1 s after any change) encoded the whole unsaved text as JSON on the main thread. Fixed with backup files and a background writer.
- [x] **Select all in a 13 MB file froze for ~3 s.** Caused by macOS Writing Tools; turned off. What's left (~0.75 s) is TextKit 2 itself.
- [x] **Undo back to the saved text kept the unsaved dot.** Also, typing before and after a save was one undo step. Both now match VS Code.
- [x] **Two tabs with the same name looked identical.** They now show their parent folder.
- [x] **No in-file Replace.** Cmd+Option+F now opens the find bar with replace.
- Checked and working: rich text pastes as plain text; Cmd+G / Esc in the find bar; files of 3.5 MB and 13.5 MB open and type without lag.

## Round 3 (editor tests)

- [x] **A gray selection covered the text while Flyder wasn't the active app.** macOS drew its own selection then, as wide blocks the editor's width, and only on some lines. Found by the offscreen editor tests.
- [x] **Up on the first line forgot the column.** VS Code goes to the line start but comes back to the column on the next Down (and Down on the last line likewise).

## VS Code behaviors that differ

- [x] **Text layout:** wrapped text stays in a centered ~80-character column, so maximizing or full screen leaves wide empty margins, and line numbers float next to the column. Decided: text fills the editor width, and line numbers sit at the editor's left edge.
- [x] **Word jumps (Option+Left/Right):** they skip punctuation, so `[link](url)` jumps straight between words. VS Code also stops at runs of punctuation (`](`, `(`), and Option+Delete deletes the same way.
- [x] **Sidebar Left arrow:** on a file (or a collapsed folder), it does nothing. VS Code selects the parent folder, so a second Left collapses it.
- [x] **Home / End** only scroll (macOS default). VS Code moves the cursor to the line start / end.
- [x] **Missing line commands:** Cmd+] / Cmd+[ (indent / outdent), Cmd+Shift+K (delete line), Option+Shift+Up/Down (copy line up/down), Cmd+L (select line), Cmd+Enter / Cmd+Shift+Enter (insert line below / above).

## Checked and working

- Enter keeps the line's indentation. Cmd+Backspace deletes to the line start. Undo restores typing.
- CRLF line endings are kept on save.
- Binary and non-UTF-8 files are refused with a clear message (per F22).
- Full screen and Zoom resize the editor (the empty margins come from the centered column above).

## Not planned (say if you want them)

- Auto-closing brackets and quotes.
- Continuing Markdown lists on Enter (VS Code needs an extension for it).
- Opening non-UTF-8 files (e.g. Latin-1). They're refused today, per F22.
