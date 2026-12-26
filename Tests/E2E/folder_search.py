"""End-to-end check of Cmd+Shift+F folder search (F28), with real keystrokes and clicks.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session7.json")
def title(): return ui("get name of front window")
RESULTS = "outline 1 of last scroll area of front window"
def rows(): return [r for r in ui(f"get value of static text 1 of UI element 1 of every row of {RESULTS}").split(", ") if r]
def summary(): return [t for t in ui("get value of every static text of front window").split(", ") if "result" in t or "Invalid" in t]
def click_row(text):
    i = row_number(text, rows)
    x, y = map(int, ui(f"get position of row {i} of {RESULTS}").split(", "))
    front(); sh(f"{E}/click", str(x + 80), str(y + 10)); time.sleep(0.8)
def selected_text(): return ui('get value of attribute "AXSelectedText" of text area 1 of scroll area 2 of front window')

F = f"{E}/fs"
for path, text in {"notes/list.md": "# Groceries\n- buy milk\n", "story.md": "The milkman came.\n", "build/x.md": "milk\n", ".gitignore": "build/\n"}.items():
    os.makedirs(os.path.dirname(f"{F}/{path}"), exist_ok=True); open(f"{F}/{path}", "w").write(text)
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(); wait_launched()
sh(CLI, F, f"{F}/story.md"); time.sleep(0.8)

keys("f", "command down, shift down")
keys("milk")
# Files come in the order rg finishes them: it searches several at once.
STORY, LIST = ["story.md", "The milkman came."], ["list.md  notes", "- buy milk"]
check("F28 results are grouped by file, skipping gitignored files", lambda: rows() in (STORY + LIST, LIST + STORY), lambda: rows())
check("F28 a summary counts results and files", lambda: summary() == ["2 results in 2 files"], lambda: summary())
def result_row(text): return f"row {row_number(text, rows)} of {RESULTS}"
check_row_hover(result_row("The milkman came."), result_row("- buy milk"))
click_row("- buy milk")
check("F28 clicking a result opens its file", lambda: title() == "notes/list.md - fs", lambda: title())
check("F28 the match is selected in the editor", lambda: selected_text() == "milk", lambda: selected_text())

keys("f", "command down, shift down")
ui('click (first checkbox of front window whose description is "Match Whole Word")')
check("F28 Match Whole Word skips partial matches", lambda: rows() == ["list.md  notes", "- buy milk"], lambda: rows())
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
keys("f", "command down, shift down"); keys("a", "command down"); keys("zebrafish")
check("F28 folder search finds text that isn't saved yet", lambda: any(r.startswith("list.md") for r in rows()), lambda: rows())
key_code(53); keys("z", "command down")

# Long paths and lines stay on one line ending in "…", with the full text on hover.
LONG = "a-really-long-folder-name-for-wrapping/another-quite-long-folder-name/yet-another-long-folder"
LINE = "walrus " + "and a very long line of text that keeps going " * 8
os.makedirs(f"{F}/{LONG}", exist_ok=True); open(f"{F}/{LONG}/a-long-file-name-that-should-not-wrap.md", "w").write(LINE + "\n")
keys("f", "command down, shift down"); keys("a", "command down"); keys("walrus"); time.sleep(0.8)
def row_text(i, attribute): return ui(f"get {attribute} of static text 1 of UI element 1 of row {i} of {RESULTS}")
def text_lines(i):
    """Separate lines of text drawn in result row i: runs of pixel rows that have text in them.
    The background can be a translucent blur, so only pixels far from its middle brightness count."""
    x, y = map(int, ui(f"get position of row {i} of {RESULTS}").split(", ")); w, h = map(int, ui(f"get size of row {i} of {RESULTS}").split(", "))
    pixel = screen(x, y, w, h)
    light = [[sum(pixel(px, py / 2)) / 3 for px in range(0, w, 2)] for py in range(0, 2 * h)]
    middle = sorted(v for row in light for v in row)[len(light) * len(light[0]) // 2]
    inked = [any(abs(v - middle) > 60 for v in row) for row in light]
    return sum(1 for py, on in enumerate(inked) if on and (py == 0 or not inked[py - 1]))
check("F28 a long path and a long line stay on one line", lambda: [text_lines(1), text_lines(2)] == [1, 1], lambda: [text_lines(1), text_lines(2)])
def tips(): return [row_text(i, "help") for i in (1, 2)]
check("F28 hovering a result shows its full path or line", lambda: tips() == [f"{LONG}/a-long-file-name-that-should-not-wrap.md", LINE.strip()], tips)
key_code(53)

keys("n", "command down")
def enabled(): return ui('get enabled of menu item "Find in Folder..." of menu 1 of menu item "Find" of menu "Edit" of menu bar 1')
check("F28 folder search is disabled in loose-file windows", lambda: enabled() == "false", enabled)

finish()
