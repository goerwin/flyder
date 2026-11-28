"""End-to-end check of Cmd+Shift+F folder search (F28), with real keystrokes and clicks.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session7.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s): return sh("osascript", "-e", f'tell application "System Events" to tell process "Flyder" to {s}')
def front(): ui("set frontmost to true"); time.sleep(0.2)
def keys(k, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.6)
def key_code(c): front(); sh("osascript", "-e", f'tell application "System Events" to key code {c}'); time.sleep(0.6)
def title(): return ui("get name of front window")
RESULTS = "outline 1 of last scroll area of front window"
def rows(): return [r for r in ui(f"get value of static text 1 of UI element 1 of every row of {RESULTS}").split(", ") if r]
def summary(): return [t for t in ui("get value of every static text of front window").split(", ") if "result" in t or "Invalid" in t]
def click_row(text):
    i = rows().index(text) + 1
    x, y = map(int, ui(f"get position of row {i} of {RESULTS}").split(", "))
    front(); sh(f"{E}/click", str(x + 80), str(y + 10)); time.sleep(0.8)
def selected_text(): return ui('get value of attribute "AXSelectedText" of text area 1 of scroll area 2 of front window')
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

F = f"{E}/fs"
for path, text in {"notes/list.md": "# Groceries\n- buy milk\n", "story.md": "The milkman came.\n", "build/x.md": "milk\n", ".gitignore": "build/\n"}.items():
    os.makedirs(os.path.dirname(f"{F}/{path}"), exist_ok=True); open(f"{F}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, F, f"{F}/story.md"); time.sleep(0.8)

keys("f", "command down, shift down")
keys("milk")
check("F28 results are grouped by file, skipping gitignored files", rows() == ["story.md  1", "The milkman came.", "list.md  notes  1", "- buy milk"], rows())
check("F28 a summary counts results and files", summary() == ["2 results in 2 files"], summary())
click_row("- buy milk")
check("F28 clicking a result opens its file", title() == "notes/list.md - fs", title())
check("F28 the match is selected in the editor", selected_text() == "milk", selected_text())

keys("f", "command down, shift down")
ui('click (first checkbox of front window whose description is "Match Whole Word")'); time.sleep(0.6)
check("F28 Match Whole Word skips partial matches", rows() == ["list.md  notes  1", "- buy milk"], rows())
ui('click (first checkbox of front window whose description is "Match Whole Word")'); ui('click (first checkbox of front window whose description is "Match Case")')
keys("MILK")
check("F28 Match Case respects case", summary() == ["No results"] or rows() == [], (rows(), summary()))
ui('click (first checkbox of front window whose description is "Match Case")'); ui('click (first checkbox of front window whose description is "Use Regular Expression")')
keys("(")
check("F28 an invalid regex shows a readable error", summary() == ["Invalid regular expression: unclosed group"], summary())
key_code(53)  # Escape
check("F28 Escape closes the panel", ui(f"exists {RESULTS}") == "false")

# Unsaved text is searched instead of the file on disk, like VS Code.
key_code(125); keys(" zebrafish")  # Escape returned to the editor; Down leaves the selected match
keys("f", "command down, shift down"); keys("a", "command down"); keys("zebrafish"); time.sleep(0.6)
check("F28 folder search finds text that isn't saved yet", any(r.startswith("list.md") for r in rows()), rows())
key_code(53); keys("z", "command down")

keys("n", "command down")
enabled = ui('get enabled of menu item "Find in Folder..." of menu 1 of menu item "Find" of menu "Edit" of menu bar 1')
check("F28 folder search is disabled in loose-file windows", enabled == "false", enabled)

sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
