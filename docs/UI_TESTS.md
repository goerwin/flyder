# UI tests

The editor, the sidebar and the tab bar are tested without the app, offscreen. The editor's tests are
in `Packages/FlyderEditor/Tests` (`swift test` there, or `make test`). Tests run in about a second
each, in parallel, and never touch the screen, the mouse or the menu bar.

## How

`EditorDriver` (Tests/FlyderEditorTests/Support) puts the editor in an offscreen window and uses it
like a person. The window, keys, mouse and drawing come from `Packages/OffscreenUI`, shared with the
sidebar and tab bar tests (below):

- `press("opt+shift+left")` sends real key events through macOS's key bindings.
- `click(at:count:dragTo:)` sends real mouse events (double- and triple-clicks, drags).
- `choose(_:)` runs a menu command (Select All, Move Line Up) the way its menu item does.
- `state` reads the text back with `|` where the caret is drawn and `^` at the selection's other end.
  `drawing()` and `selectionShare` read what's drawn.

Cases ported from VS Code's own tests keep its expected values and name the test they come from
(`// VS Code: cursorWordLeft - issue #832`), so they check against VS Code itself.

## What must always be tested

| Area | Behavior | Where |
| --- | --- | --- |
| Navigation | Characters (accents, emoji, combining marks) | NavigationTests (VS Code) |
| | Words: Option+Left/Right | NavigationTests (VS Code) |
| | Word parts: Ctrl+Option+Left/Right | NavigationTests (VS Code), WordMoveTests |
| | Line edges: Cmd+Left/Right, Home/End, on wrapped lines too | NavigationTests (VS Code) |
| | Up/Down: kept column, wide characters, first and last line | NavigationTests (VS Code) |
| | Page Up/Down | NavigationTests |
| | Keeping the caret in view while moving, Cmd+Up/Down scrolling | CaretScrollTests (the math), e2e: editing_keys |
| Selection | Shift moves the caret's end; the caret is drawn there | SelectionTests |
| | Option+Shift, Shift+Home/End, across wrap points | SelectionTests (VS Code) |
| | Mouse: click and drag, double-click words, drag after a double-click, triple-click | SelectionTests (VS Code) |
| | Drawn only behind the text | SelectionTests |
| | Nothing left drawn after it's cleared, in parts that scroll back into view | e2e: editing_keys (offscreen drawing always redraws everything, so it can't see this) |
| | Cmd+L, Cursor Undo/Redo, Swap Selection Ends | EditingTests |
| Deleting | Words, word parts, line edges, joining lines, emoji | DeletionTests (VS Code) |
| | Each delete is one undo step | EditingTests |
| Editing | Indent/outdent, Tab, Enter continuing lists, line commands, moving lines | EditingTests; edge cases in LineEditsTests, LineMoveTests, NewlineTests |
| Find | Matches, options, moving, replacing, edits while searching, highlights | FindTests; the matching rules in TextFinderTests |
| | The bar: keyboard, buttons, tabs, never moving scrolled text | FileFindTests (in `Tests/FlyderTests`) |
| Markdown | Highlighting while typing, code fences, one font size | MarkdownStylingTests; each syntax in MarkdownTests, CodeSyntaxTests |

## What stays end-to-end

What needs the app or the real screen: the menu's shortcuts reaching the editor (move_line),
`.md` files opening highlighted and others plain (markdown), the find bar's shortcuts (editing_keys), smooth
scrolling, which runs on the screen's refresh (editing_keys), and drawing left behind on screen
(editing_keys).

## Sidebar and tabs

Tested the same way in `Tests/FlyderTests` (`make test`):

- `FileTreeTests`, with `FileTreeDriver`: the sidebar over a real temporary folder, with a fake
  lister for gitignore (its rules are tested with ripgrep in FlyderCoreTests). Rows, muted
  ignored files, following the active file, clicks, the keyboard (Left/Right, Page Up/Down,
  Space, Cmd+Down) and renaming in place.
- `TabBarTests`: tab sizes, clicks, and dragging tabs.

These stay e2e: dragging rows in the sidebar (a real macOS drag), the right-click menu and the
name sheets (file_ops), the gray selection when the tree loses the keyboard (AppKit draws the
active one only in the real active window), and how the sidebar and tabs fit into the window:
opening files, focus, Cmd+B, and the session (sidebar, sidebar_sync, ignored_files, tab_names).

## VS Code tests that don't apply

Taken from `cursor.test.ts`, `cursorMoveCommand.test.ts`, `wordOperations.test.ts` and
`wordPartOperations.test.ts` (src/vs/editor in VS Code's repository).

- Commands with no Mac shortcut: word start/end variants (`cursorWordStartLeft`...), accessibility
  word moves, `deleteInsideWord`, view top/center/bottom moves, moving by blank lines or folds.
- Features Flyder doesn't have: multiple cursors and column selection, auto-closing brackets and
  quotes, language indentation rules, overtype, folding, custom word separators, and word
  segmentation for Japanese and Chinese (off by default in VS Code too).
- Typing aids that macOS handles: IME composition, dead keys, clipboard modes.
