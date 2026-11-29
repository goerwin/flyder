"""End-to-end check of the palette: files with Cmd+P (F27), commands with ">" or Cmd+Shift+P (F31).
Usage: python3 <script> <Flyder.app> <work dir>. Needs Device Control permission for the terminal."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session3.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def osa(s): return sh("osascript", "-e", s)
def keys(k, mods=""):
    osa('tell application "System Events" to tell process "Flyder" to set frontmost to true')
    osa(f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.5)
def key_code(c): osa(f'tell application "System Events" to key code {c}'); time.sleep(0.5)
def cursor_line():
    # The editor's scroll area position depends on whether the sidebar is shown.
    for i in range(1, 5):
        value = osa(f'tell application "System Events" to tell process "Flyder" to get value of attribute "AXInsertionPointLineNumber" of text area 1 of scroll area {i} of front window')
        if value.isdigit(): return int(value) + 1
    return None
def title(): return osa('tell application "System Events" to tell process "Flyder" to get name of front window')
def tabs(): return osa('tell application "System Events" to tell process "Flyder" to get description of every radio button of tab group 1 of front window').split(", ")
def results(): return osa('tell application "System Events" to tell process "Flyder" to get value of static text 1 of every UI element of every row of table 1 of last scroll area of front window')
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

P = f"{E}/proj"
for path, text in {"README.md": "# readme", "docs/notes/meeting.md": "# meeting", "build/out.md": "junk", "lines.md": "one\ntwo\nthree\nfour\nfive", ".gitignore": "build/\n"}.items():
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P, f"{P}/README.md"); time.sleep(0.8)

keys("p", "command down")
keys(".md")
found = results()
check("F29 Cmd+P lists folder files but skips gitignored ones", "README.md" in found and "out.md" not in found, found)
key_code(53)  # Escape
check("F27 Escape closes the picker without opening anything", title() == "README.md - proj", title())

keys("p", "command down")
keys("meet")
key_code(36)  # Enter
check("F27 Cmd+P opens the chosen folder file", title() == "docs/notes/meeting.md - proj", title())
check("F33 the title shows the file's path relative to the folder", title().startswith("docs/notes/"), title())
labels = osa('tell application "System Events" to tell process "Flyder" to get value of every static text of front window')
check("F25 the sidebar shows the root folder's name", "proj" in labels.split(", "), labels)
check("F27 the picked file opens as a new tab", tabs() == ["README.md", "meeting.md"], tabs())

keys("p", "command down")
keys(">")
check("F31 typing > in Cmd+P switches to commands", "View: Hide Sidebar" in results() and "README.md" not in results(), results())
key_code(51)  # Delete the ">"
check("F31 removing the > goes back to files", "README.md" in results() and "View: Hide Sidebar" not in results(), results())
key_code(53)

keys("p", "command down, shift down")
keys("hide sidebar")
check("F31 Cmd+Shift+P fuzzy-filters commands", results().split(", ")[0] == "View: Hide Sidebar", results())
key_code(36)
menu = osa('tell application "System Events" to tell process "Flyder" to get name of menu item 2 of menu "View" of menu bar 1')
check("F31 Enter runs the command", menu == "Show Sidebar", menu)
keys("p", "command down, shift down")
listed = results()
check("F31 the palette lists the important commands only (no Copy, Hide Others, Delete Line, Tab 3)",
      "File: Delete File" in listed and not any(c in listed for c in ["Edit: Copy,", "Flyder: Hide Others", "Edit: Delete Line", "Tab: Tab 3"]), listed)
keys("word wrap"); key_code(36)
keys("p", "command down, shift down")
check("F31 the command run last comes first", results().split(", ")[0] == "View: Word Wrap", results())
key_code(36)  # wrap back on
keys("p", "command down")
check("F27 Cmd+P lists the file opened before this one first", results().split(", ")[0] == "README.md", results())
keys("md")
check("F27 with a query, recent files that match come first", results().split(", ")[0] == "README.md", results())
key_code(53)

keys("p", "command down"); keys("lines:4"); key_code(36)
check("F27 name:line opens the file at that line", title() == "lines.md - proj" and cursor_line() == 4, (title(), cursor_line()))
keys("p", "command down"); keys(":2"); key_code(36)
check("F21 :line goes to that line of the current file", cursor_line() == 2, cursor_line())
keys("p", "command down"); keys(":99"); key_code(36)
check("F21 a line past the end goes to the last line", cursor_line() == 5, cursor_line())

# Files created outside Flyder (git pull, Finder) show up in Cmd+P without reopening the window.
open(f"{P}/fresh-from-outside.md", "w").write("new\n"); time.sleep(1.0)
keys("p", "command down"); keys("fresh"); time.sleep(0.5)
check("F27 Cmd+P finds a file created outside Flyder", "fresh-from-outside.md" in results(), results())
key_code(53)
os.remove(f"{P}/fresh-from-outside.md"); time.sleep(1.0)
keys("p", "command down"); keys("fresh"); time.sleep(0.5)
check("F27 ...and drops it once it's deleted", "fresh-from-outside.md" not in results(), results())
key_code(53)

for name in ["alpha.md", "beta.md"]: open(f"{P}/{name}", "w").write(name)
LONG = "a-really-long-folder-name-for-wrapping/another-quite-long-folder-name/yet-another-long-folder"
os.makedirs(f"{P}/{LONG}", exist_ok=True); open(f"{P}/{LONG}/a-long-file-name-that-should-not-wrap.md", "w").write("x")
time.sleep(0.5)
keys("p", "command down"); keys("alpha"); key_code(36)
keys("p", "command down"); keys("beta"); key_code(36)
check("Cmd+P opens a regular tab, not a preview the next pick replaces", "alpha.md" in tabs() and "beta.md" in tabs(), tabs())

def row_ui(i): return f"UI element 1 of row {i} of table 1 of last scroll area of front window"
keys("p", "command down"); keys("should-not-wrap")
height = osa(f'tell application "System Events" to tell process "Flyder" to get size of static text 1 of {row_ui(1)}').split(", ")[-1]
check("a long name and folder stay on one line", height.isdigit() and int(height) < 22, height)
tip = osa(f'tell application "System Events" to tell process "Flyder" to get help of static text 1 of {row_ui(1)}')
check("hovering a result shows its full path", tip.endswith(f"{LONG}/a-long-file-name-that-should-not-wrap.md"), tip)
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
      first[0].startswith("/docs/notes") and "current" in first[0] and first[1].startswith("/ ") and "root" in first[1]
      and [r for r in first[2:] if r][:3] == ["/a-really-long-folder-name-for-wrapping", "/a-really-long-folder-name-for-wrapping/another-quite-long-folder-name", f"/{LONG}"], first)
check("it creates the file in the picked folder and opens it", os.path.exists(f"{P}/at-root.md") and title().startswith("at-root.md"), title())
keys("p", "command down"); keys("meet"); key_code(36)
second = new_file(0, "in-notes.md")
check("the folder used last time comes second", second[1].startswith("/ ") and "last used" in second[1], second[:3])
check("Enter on the first choice uses the current file's folder", os.path.exists(f"{P}/docs/notes/in-notes.md"), title())

def selected_row():
    flags = osa('tell application "System Events" to tell process "Flyder" to get selected of every row of table 1 of last scroll area of front window').split(", ")
    return flags.index("true") if "true" in flags else -1
keys("p", "command down"); keys(">")
key_code(121)  # Page Down
paged = selected_row()
check("Page Down moves the palette selection by a screenful", paged > 3, paged)
key_code(116)  # Page Up
check("Page Up moves it back", selected_row() == 0, selected_row())
key_code(53)

sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
