"""End-to-end check of the sidebar (F25), driven with real keystrokes and clicks.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>. Needs Device Control permission for the terminal."""
import json, os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session4.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def osa(s): return sh("osascript", "-e", s)
def ui(s): return osa(f'tell application "System Events" to tell process "Flyder" to {s}')
def keys(k, mods=""):
    ui("set frontmost to true")
    osa(f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.5)
def title(): return ui("get name of front window")
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def selected(): return ui(f"get value of static text 1 of UI element 1 of (every row of {OUTLINE} whose selected is true)")
def click_row(name):
    i = rows().index(name) + 1
    x, y = map(int, ui(f"get position of row {i} of {OUTLINE}").split(", "))
    ui("set frontmost to true"); sh(f"{E}/click", str(x + 60), str(y + 12)); time.sleep(0.6)
def sidebar_menu(): return ui('get {name, enabled} of (first menu item of menu "View" of menu bar 1 whose name ends with "Sidebar")')
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

P = f"{E}/side"
for path, text in {"README.md": "# readme", "docs/notes/meeting.md": "# meeting", "src/main.swift": "x", "build/out.md": "junk", ".gitignore": "build/\n"}.items():
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P, f"{P}/docs/notes/meeting.md"); time.sleep(1.0)

check("F25 the sidebar shows the folder tree, folders first (gitignored ones too, muted: F29)",
      rows() == ["build", "docs", "notes", "meeting.md", "src", ".gitignore", "README.md"], rows())
check("F25 the active file is highlighted with its folders expanded", selected() == "meeting.md", selected())
readme_row = rows().index("README.md") + 1
tip = ui(f"get help of static text 1 of UI element 1 of row {readme_row} of {OUTLINE}")
check("F25 hovering a row shows its full path", tip.endswith("/side/README.md"), tip)
click_row("README.md")
check("F25 clicking a file opens it", title() == "README.md - side", title())
check("F25 the highlight follows the active file", selected() == "README.md", selected())
click_row("src")
check("F25 clicking a folder expands it", "main.swift" in rows(), rows())
click_row("meeting.md")
def arrow(c): ui("set frontmost to true"); osa(f'tell application "System Events" to key code {c}'); time.sleep(0.4)
arrow(123)
check("F25 Left on a file selects its folder, like VS Code", selected() == "notes", selected())
arrow(123)
check("F25 a second Left collapses that folder", selected() == "notes" and "meeting.md" not in rows(), rows())
arrow(123)
check("F25 Left on a collapsed folder selects its parent", selected() == "docs", selected())
arrow(124)
check("F25 Right on an open folder selects its first child", selected() == "notes", selected())
arrow(124)
check("F25 Right on a collapsed folder still expands it", "meeting.md" in rows(), rows())
keys("b", "command down")
check("F25 Cmd+B hides the sidebar", "Show Sidebar" in sidebar_menu() and ui(f"exists {OUTLINE}") == "false", sidebar_menu())
def focused_role(): return ui('get role of (value of attribute "AXFocusedUIElement")')
keys("e", "command down, shift down")
check("Cmd+Shift+E shows the hidden sidebar and focuses it", ui(f"exists {OUTLINE}") == "true" and focused_role() == "AXOutline", focused_role())
def page(code): ui("set frontmost to true"); osa(f'tell application "System Events" to key code {code}'); time.sleep(0.4)
page(115)  # Home: the first row
first_row = rows()[0]
osa(f'tell application "System Events" to tell process "Flyder" to select row 1 of {OUTLINE}'); time.sleep(0.3)
page(121)
check("Page Down in the sidebar moves the selection a page down", selected() == rows()[-1], selected())
page(116)
check("Page Up moves it back up", selected() == first_row, selected())
keys("e", "command down")
check("Cmd+E focuses the editor", focused_role() == "AXTextArea", focused_role())
keys("b", "command down")

sh(CLI, "--quit"); time.sleep(1.0)
w = next(w for w in json.load(open(SESSION))["windows"] if w.get("folder"))
check("F25 sidebar visibility and expanded folders are saved", w["sidebar"]["isVisible"] is False and {"docs", "docs/notes", "src"} <= set(w["sidebar"]["expanded"]), w.get("sidebar"))
tabs = w["tabs"]["tabs"]
check("F14 a single click opens a preview tab", any(t.get("path", "").endswith("README.md") and t["isPreview"] for t in tabs), tabs)

sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P); time.sleep(0.6)  # focus the restored folder window
keys("b", "command down")
check("F25 the restored window reopens its sidebar with the same expanded folders", rows() == ["build", "docs", "notes", "meeting.md", "src", "main.swift", ".gitignore", "README.md"], rows())
keys("n", "command down")
check("F25 Cmd+B is disabled in loose-file windows", sidebar_menu().endswith("false"), sidebar_menu())

sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
