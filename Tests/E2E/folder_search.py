"""End-to-end check of Cmd+Shift+F folder search (F28), with real keystrokes and clicks.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session7.json"
def title(): return ui("get name of front window")
RESULTS = "outline 1 of last scroll area of front window"
def rows(): return [r for r in ui(f"get value of static text 1 of UI element 1 of every row of {RESULTS}").split(", ") if r]
def summary(): return [t for t in ui("get value of every static text of front window").split(", ") if "result" in t or "Invalid" in t]
def click_row(text):
    i = rows().index(text) + 1
    x, y = map(int, ui(f"get position of row {i} of {RESULTS}").split(", "))
    front(); sh(f"{E}/click", str(x + 80), str(y + 10)); time.sleep(0.8)
def selected_text(): return ui('get value of attribute "AXSelectedText" of text area 1 of scroll area 2 of front window')

F = f"{E}/fs"
for path, text in {"notes/list.md": "# Groceries\n- buy milk\n", "story.md": "The milkman came.\n", "build/x.md": "milk\n", ".gitignore": "build/\n"}.items():
    os.makedirs(os.path.dirname(f"{F}/{path}"), exist_ok=True); open(f"{F}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, F, f"{F}/story.md"); time.sleep(0.8)

keys("f", "command down, shift down")
keys("milk")
check("F28 results are grouped by file, skipping gitignored files", lambda: rows() == ["story.md  1", "The milkman came.", "list.md  notes  1", "- buy milk"], lambda: rows())
check("F28 a summary counts results and files", lambda: summary() == ["2 results in 2 files"], lambda: summary())
click_row("- buy milk")
check("F28 clicking a result opens its file", lambda: title() == "notes/list.md - fs", lambda: title())
check("F28 the match is selected in the editor", lambda: selected_text() == "milk", lambda: selected_text())

keys("f", "command down, shift down")
ui('click (first checkbox of front window whose description is "Match Whole Word")'); time.sleep(0.6)
check("F28 Match Whole Word skips partial matches", lambda: rows() == ["list.md  notes  1", "- buy milk"], lambda: rows())
ui('click (first checkbox of front window whose description is "Match Whole Word")'); ui('click (first checkbox of front window whose description is "Match Case")')
keys("MILK")
check("F28 Match Case respects case", lambda: summary() == ["No results"] or rows() == [], lambda: (rows(), summary()))
ui('click (first checkbox of front window whose description is "Match Case")'); ui('click (first checkbox of front window whose description is "Use Regular Expression")')
keys("(")
check("F28 an invalid regex shows a readable error", lambda: summary() == ["Invalid regular expression: unclosed group"], lambda: summary())
key_code(53)  # Escape
check("F28 Escape closes the panel", lambda: ui(f"exists {RESULTS}") == "false")

# Unsaved text is searched instead of the file on disk, like VS Code.
key_code(125); keys(" zebrafish")  # Escape returned to the editor; Down leaves the selected match
keys("f", "command down, shift down"); keys("a", "command down"); keys("zebrafish"); time.sleep(0.6)
check("F28 folder search finds text that isn't saved yet", lambda: any(r.startswith("list.md") for r in rows()), lambda: rows())
key_code(53); keys("z", "command down")

keys("n", "command down")
enabled = ui('get enabled of menu item "Find in Folder..." of menu 1 of menu item "Find" of menu "Edit" of menu bar 1')
check("F28 folder search is disabled in loose-file windows", lambda: enabled == "false", lambda: enabled)

sh(CLI, "--quit"); time.sleep(0.8)
finish()
