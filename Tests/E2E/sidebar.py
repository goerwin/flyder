"""End-to-end check of the sidebar (F25), driven with real keystrokes and clicks.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>. Needs Device Control permission for the terminal."""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session4.json"
def title(): return ui("get name of front window")
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def selected(): return ui(f"get value of static text 1 of UI element 1 of (every row of {OUTLINE} whose selected is true)")
def click_row(name):
    i = rows().index(name) + 1
    x, y = map(int, ui(f"get position of row {i} of {OUTLINE}").split(", "))
    ui("set frontmost to true"); sh(f"{E}/click", str(x + 60), str(y + 12)); time.sleep(0.6)
def sidebar_menu(): return ui('get {name, enabled} of (first menu item of menu "View" of menu bar 1 whose name ends with "Sidebar")')

P = f"{E}/side"
for path, text in {"README.md": "# readme", "docs/notes/meeting.md": "# meeting", "src/main.swift": "x", "build/out.md": "junk", ".gitignore": "build/\n"}.items():
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P, f"{P}/docs/notes/meeting.md"); time.sleep(1.0)

check("F25 the sidebar shows the folder tree, folders first (gitignored ones too, muted: F29)",
      lambda: rows() == ["build", "docs", "notes", "meeting.md", "src", ".gitignore", "README.md"], lambda: rows())
check("F25 the active file is highlighted with its folders expanded", lambda: selected() == "meeting.md", lambda: selected())
readme_row = rows().index("README.md") + 1
tip = ui(f"get help of static text 1 of UI element 1 of row {readme_row} of {OUTLINE}")
check("F25 hovering a row shows its full path", lambda: tip.endswith("/side/README.md"), lambda: tip)
click_row("README.md")
check("F25 clicking a file opens it", lambda: title() == "README.md - side", lambda: title())
check("F25 the highlight follows the active file", lambda: selected() == "README.md", lambda: selected())
click_row("src")
check("F25 clicking a folder expands it", lambda: "main.swift" in rows(), lambda: rows())
click_row("meeting.md")
def arrow(c): ui("set frontmost to true"); osa(f'tell application "System Events" to key code {c}'); time.sleep(0.4)
arrow(123)
check("F25 Left on a file selects its folder, like VS Code", lambda: selected() == "notes", lambda: selected())
arrow(123)
check("F25 a second Left collapses that folder", lambda: selected() == "notes" and "meeting.md" not in rows(), lambda: rows())
arrow(123)
check("F25 Left on a collapsed folder selects its parent", lambda: selected() == "docs", lambda: selected())
arrow(124)
check("F25 Right on an open folder selects its first child", lambda: selected() == "notes", lambda: selected())
arrow(124)
check("F25 Right on a collapsed folder still expands it", lambda: "meeting.md" in rows(), lambda: rows())
keys("b", "command down")
check("F25 Cmd+B hides the sidebar", lambda: "Show Sidebar" in sidebar_menu() and ui(f"exists {OUTLINE}") == "false", lambda: sidebar_menu())
def focused_role(): return ui('get role of (value of attribute "AXFocusedUIElement")')
keys("e", "command down, shift down")
check("Cmd+Shift+E shows the hidden sidebar and focuses it", lambda: ui(f"exists {OUTLINE}") == "true" and focused_role() == "AXOutline", lambda: focused_role())
def page(code): ui("set frontmost to true"); osa(f'tell application "System Events" to key code {code}'); time.sleep(0.4)
page(115)  # Home: the first row
first_row = rows()[0]
osa(f'tell application "System Events" to tell process "Flyder" to select row 1 of {OUTLINE}'); time.sleep(0.3)
page(121)
check("Page Down in the sidebar moves the selection a page down", lambda: selected() == rows()[-1], lambda: selected())
page(116)
check("Page Up moves it back up", lambda: selected() == first_row, lambda: selected())
keys("e", "command down")
check("Cmd+E focuses the editor", lambda: focused_role() == "AXTextArea", lambda: focused_role())
keys("b", "command down")

sh(CLI, "--quit"); time.sleep(1.0)
w = next(w for w in json.load(open(SESSION))["windows"] if w.get("folder"))
check("F25 sidebar visibility and expanded folders are saved", lambda: w["sidebar"]["isVisible"] is False and {"docs", "docs/notes", "src"} <= set(w["sidebar"]["expanded"]), lambda: w.get("sidebar"))
tabs = w["tabs"]["tabs"]
check("F14 a single click opens a preview tab", lambda: any(t.get("path", "").endswith("README.md") and t["isPreview"] for t in tabs), lambda: tabs)

sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P); time.sleep(0.6)  # focus the restored folder window
keys("b", "command down")
check("F25 the restored window reopens its sidebar with the same expanded folders", lambda: rows() == ["build", "docs", "notes", "meeting.md", "src", "main.swift", ".gitignore", "README.md"], lambda: rows())
keys("n", "command down")
check("F25 Cmd+B is disabled in loose-file windows", lambda: sidebar_menu().endswith("false"), lambda: sidebar_menu())

sh(CLI, "--quit"); time.sleep(0.8)
finish()
