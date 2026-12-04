"""End-to-end check of the palette: files with Cmd+P (F27), commands with ">" or Cmd+Shift+P (F31).
Usage: python3 <script> <Flyder.app> <work dir>. Needs Device Control permission for the terminal."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session3.json")
def cursor_line():
    # The editor's scroll area position depends on whether the sidebar is shown.
    for i in range(1, 5):
        value = osa(f'tell application "System Events" to tell process "Flyder" to get value of attribute "AXInsertionPointLineNumber" of text area 1 of scroll area {i} of front window')
        if value.isdigit(): return int(value) + 1
    return None
def title(): return osa('tell application "System Events" to tell process "Flyder" to get name of front window')
def tabs(): return osa('tell application "System Events" to tell process "Flyder" to get description of every radio button of tab group 1 of front window').split(", ")
def results(): return osa('tell application "System Events" to tell process "Flyder" to get value of static text 1 of every UI element of every row of table 1 of last scroll area of front window')

P = f"{E}/proj"
for path, text in {"README.md": "# readme", "docs/notes/meeting.md": "# meeting", "build/out.md": "junk", "lines.md": "one\ntwo\nthree\nfour\nfive", ".gitignore": "build/\n"}.items():
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(text)
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(); wait_launched()
sh(CLI, P, f"{P}/README.md"); time.sleep(0.8)

keys("p", "command down")
keys(".md")
check("F29 Cmd+P lists folder files but skips gitignored ones", lambda: "README.md" in results() and "out.md" not in results(), lambda: results())
key_code(53)  # Escape
check("F27 Escape closes the picker without opening anything", lambda: title() == "README.md - proj", lambda: title())

keys("p", "command down")
keys("meet")
key_code(36)  # Enter
check("F27 Cmd+P opens the chosen folder file", lambda: title() == "docs/notes/meeting.md - proj", lambda: title())
check("F33 the title shows the file's path relative to the folder", lambda: title().startswith("docs/notes/"), lambda: title())
def labels(): return osa('tell application "System Events" to tell process "Flyder" to get value of every static text of front window')
check("F25 the sidebar shows the root folder's name", lambda: "proj" in labels().split(", "), labels)
check("F27 the picked file opens as a new tab", lambda: tabs() == ["README.md", "meeting.md"], lambda: tabs())

keys("p", "command down")
keys(">")
check("F31 typing > in Cmd+P switches to commands", lambda: "View: Hide Sidebar" in results() and "README.md" not in results(), lambda: results())
key_code(51)  # Delete the ">"
check("F31 removing the > goes back to files", lambda: "README.md" in results() and "View: Hide Sidebar" not in results(), lambda: results())
key_code(53)

keys("p", "command down, shift down")
keys("hide sidebar")
check("F31 Cmd+Shift+P fuzzy-filters commands", lambda: results().split(", ")[0] == "View: Hide Sidebar", lambda: results())
key_code(36)
def menu(): return osa('tell application "System Events" to tell process "Flyder" to get name of menu item 2 of menu "View" of menu bar 1')
check("F31 Enter runs the command", lambda: menu() == "Show Sidebar", menu)
keys("p", "command down, shift down")
check("F31 the palette lists the important commands only (no Copy, Hide Others, Delete Line, Tab 3)",
      lambda: "File: Delete File" in results() and not any(c in results() for c in ["Edit: Copy,", "Flyder: Hide Others", "Edit: Delete Line", "Tab: Tab 3"]), lambda: results())
keys("word wrap"); key_code(36)
keys("p", "command down, shift down")
check("F31 the command run last comes first", lambda: results().split(", ")[0] == "View: Word Wrap", lambda: results())
key_code(36)  # wrap back on
keys("p", "command down")
check("F27 Cmd+P lists the file opened before this one first", lambda: results().split(", ")[0] == "README.md", lambda: results())
keys("md")
check("F27 with a query, recent files that match come first", lambda: results().split(", ")[0] == "README.md", lambda: results())
key_code(53)

keys("p", "command down"); keys("lines:4"); key_code(36)
check("F27 name:line opens the file at that line", lambda: title() == "lines.md - proj" and cursor_line() == 4, lambda: (title(), cursor_line()))
keys("p", "command down"); keys(":2"); key_code(36)
check("F21 :line goes to that line of the current file", lambda: cursor_line() == 2, lambda: cursor_line())
keys("p", "command down"); keys(":99"); key_code(36)
check("F21 a line past the end goes to the last line", lambda: cursor_line() == 5, lambda: cursor_line())

# Files created outside Flyder (git pull, Finder) show up in Cmd+P without reopening the window.
open(f"{P}/fresh-from-outside.md", "w").write("new\n"); time.sleep(1.0)
keys("p", "command down"); keys("fresh")
check("F27 Cmd+P finds a file created outside Flyder", lambda: "fresh-from-outside.md" in results(), lambda: results())
key_code(53)
os.remove(f"{P}/fresh-from-outside.md"); time.sleep(1.0)
keys("p", "command down"); keys("fresh")
check("F27 ...and drops it once it's deleted", lambda: "fresh-from-outside.md" not in results(), lambda: results())
key_code(53)

for name in ["alpha.md", "beta.md"]: open(f"{P}/{name}", "w").write(name)
LONG = "a-really-long-folder-name-for-wrapping/another-quite-long-folder-name/yet-another-long-folder"
os.makedirs(f"{P}/{LONG}", exist_ok=True); open(f"{P}/{LONG}/a-long-file-name-that-should-not-wrap.md", "w").write("x")
time.sleep(0.5)
keys("p", "command down"); keys("alpha"); key_code(36)
keys("p", "command down"); keys("beta"); key_code(36)
check("Cmd+P opens a regular tab, not a preview the next pick replaces", lambda: "alpha.md" in tabs() and "beta.md" in tabs(), lambda: tabs())

def row_ui(i): return f"UI element 1 of row {i} of table 1 of last scroll area of front window"
keys("p", "command down"); keys("should-not-wrap")
def height(): return osa(f'tell application "System Events" to tell process "Flyder" to get size of static text 1 of {row_ui(1)}').split(", ")[-1]
check("a long name and folder stay on one line", lambda: height().isdigit() and int(height()) < 22, height)
def tip(): return osa(f'tell application "System Events" to tell process "Flyder" to get help of static text 1 of {row_ui(1)}')
check("hovering a result shows its full path", lambda: tip().endswith(f"{LONG}/a-long-file-name-that-should-not-wrap.md"), tip)
key_code(53)

def new_file(row_down, name):
    keys("n", "command down, option down")
    picked = results().split(", ")
    for _ in range(row_down): key_code(125)
    key_code(36); time.sleep(0.4)
    keys("a", "command down"); keys(name); key_code(36); time.sleep(0.8)
    return picked
keys("p", "command down"); keys("meet"); key_code(36)
first = new_file(1, "at-root.md")
check("New File offers the current file's folder, then the root, then every folder",
      lambda: first[0].startswith("/docs/notes") and "current" in first[0] and first[1].startswith("/ ") and "root" in first[1]
      and [r for r in first[2:] if r][:3] == ["/a-really-long-folder-name-for-wrapping", "/a-really-long-folder-name-for-wrapping/another-quite-long-folder-name", f"/{LONG}"], lambda: first)
check("it creates the file in the picked folder and opens it", lambda: os.path.exists(f"{P}/at-root.md") and title().startswith("at-root.md"), lambda: title())
keys("p", "command down"); keys("meet"); key_code(36)
second = new_file(0, "in-notes.md")
check("the folder used last time comes second", lambda: second[1].startswith("/ ") and "last used" in second[1], lambda: second[:3])
check("Enter on the first choice uses the current file's folder", lambda: os.path.exists(f"{P}/docs/notes/in-notes.md"), lambda: title())

def selected_row():
    flags = osa('tell application "System Events" to tell process "Flyder" to get selected of every row of table 1 of last scroll area of front window').split(", ")
    return flags.index("true") if "true" in flags else -1
keys("p", "command down"); keys(">")
key_code(121)  # Page Down
check("Page Down moves the palette selection by a screenful", lambda: selected_row() > 3, selected_row)
key_code(116)  # Page Up
check("Page Up moves it back", lambda: selected_row() == 0, lambda: selected_row())
def last_row(): return len(osa('tell application "System Events" to tell process "Flyder" to get selected of every row of table 1 of last scroll area of front window').split(", ")) - 1
key_code(126)  # Up on the first
check("Up on the first result goes to the last", lambda: selected_row() == last_row() > 0, lambda: (selected_row(), last_row()))
key_code(125)  # Down on the last
check("Down on the last result goes back to the first", lambda: selected_row() == 0, selected_row)
key_code(116)  # Page Up on the first
check("Page Up stops at the first result", lambda: selected_row() == 0, selected_row)
def palette_row(i): return f"row {i} of table 1 of last scroll area of front window"
check_row_hover(palette_row(3), palette_row(5), palette_row(1))
def cursor(): return sh(f"{E}/cursor")
check("the mouse shows an arrow over the results, not the editor's I-beam under them", lambda: cursor() == "arrow", cursor)
x, y = map(int, ui("get position of text field 1 of front window").split(", "))
sh(f"{E}/mouse", "move", str(x + 60), str(y + 8)); time.sleep(0.3)
check("and an I-beam over the search field", lambda: cursor() == "iBeam", cursor)
key_code(53)

keys("p", "command down"); recent_before = wait_until(lambda: results().split(", ")[:3] if results() else None); key_code(53)
close_app(); open_app(); wait_launched()
keys("p", "command down")
check("F27 Cmd+P keeps its recent files after quitting", lambda: results().split(", ")[:3] == recent_before, lambda: (results(), recent_before))
key_code(53)

finish()
