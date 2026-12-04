"""End-to-end check of the sidebar in the window (F25): opening files, focus, Cmd+B, and saving it in
the session. The tree itself is tested offscreen (Tests/FlyderTests/FileTree).
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>. Needs Device Control permission for the terminal."""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session4.json")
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
if not os.path.lexists(f"{P}/link.md"): os.symlink("README.md", f"{P}/link.md")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(); wait_launched()
sh(CLI, P, f"{P}/docs/notes/meeting.md"); time.sleep(1.0)

check("F25 the window's sidebar highlights the active file, its folders expanded", lambda: selected() == "meeting.md" and "notes" in rows(), lambda: (rows(), selected()))
def row_help(name): return ui(f"get help of static text 1 of UI element 1 of row {rows().index(name) + 1} of {OUTLINE}")
check("a symbolic link to a file isn't shown as ignored", lambda: "link.md" in rows() and not row_help("link.md").endswith("(ignored)"), lambda: row_help("link.md"))
check("hovering the sidebar's folder name shows its full path", lambda: ui('get help of (first static text of front window whose description is "Folder side")').endswith("/side"), lambda: ui("get {description, help} of every static text of front window"))
click_row("README.md")
check("F25 clicking a file opens it in the window", lambda: title() == "README.md - side", lambda: title())
click_row("src")
keys("b", "command down")
check("F25 Cmd+B hides the sidebar", lambda: "Show Sidebar" in sidebar_menu() and ui(f"exists {OUTLINE}") == "false", lambda: sidebar_menu())
def focused_role(): return ui('get role of (value of attribute "AXFocusedUIElement")')
keys("e", "command down, shift down")
check("Cmd+Shift+E shows the hidden sidebar and focuses it", lambda: ui(f"exists {OUTLINE}") == "true" and focused_role() == "AXOutline", lambda: focused_role())
def select(name): osa(f'tell application "System Events" to tell process "Flyder" to select row {rows().index(name) + 1} of {OUTLINE}'); time.sleep(0.3)
def selection_color(name):
    """The selection background's color at the left of `name`'s row."""
    x, y = map(int, ui(f"get position of row {rows().index(name) + 1} of {OUTLINE}").split(", "))
    return row_pixels(x + 9, y + 13, 1)[0]
select(".gitignore")
focused_color = selection_color(".gitignore")
osa('tell application "System Events" to key code 125 using command down'); time.sleep(0.4)
check("Cmd+Down opens the file for good and moves the keyboard to the editor",
      lambda: title() == ".gitignore - side" and focused_role() == "AXTextArea", lambda: (title(), focused_role()))
# Needs the real active window: offscreen, AppKit always draws the inactive selection.
check("the selected row turns gray when the tree doesn't have the keyboard, like Cursor",
      lambda: selected() == ".gitignore" and selection_color(".gitignore") != focused_color, lambda: (selection_color(".gitignore"), focused_color))
def row(name): return f"row {rows().index(name) + 1} of {OUTLINE}"
check_row_hover(row("README.md"), row("src"), row(".gitignore"))
gray_color = selection_color(".gitignore")
hover_row(row(".gitignore"))
check("hovering the selected row keeps its selection", lambda: selection_color(".gitignore") == gray_color, lambda: (selection_color(".gitignore"), gray_color))
keys("e", "command down")
check("Cmd+E focuses the editor", lambda: focused_role() == "AXTextArea", lambda: focused_role())
keys("b", "command down")

close_app()
w = next(w for w in json.load(open(SESSION))["windows"] if w.get("folder"))
check("F25 sidebar visibility and expanded folders are saved", lambda: w["sidebar"]["isVisible"] is False and {"docs", "docs/notes", "src"} <= set(w["sidebar"]["expanded"]), lambda: w.get("sidebar"))
tabs = w["tabs"]["tabs"]
check("F14 a single click opens a preview tab", lambda: any(t.get("path", "").endswith("README.md") and t["isPreview"] for t in tabs), lambda: tabs)

open_app(); wait_launched()
sh(CLI, P); time.sleep(0.6)  # focus the restored folder window
keys("b", "command down")
check("F25 the restored window reopens its sidebar with the same expanded folders", lambda: rows() == ["build", "docs", "notes", "meeting.md", "src", "main.swift", ".gitignore", "link.md", "README.md"], lambda: rows())
keys("n", "command down")
check("F25 Cmd+B is disabled in loose-file windows", lambda: sidebar_menu().endswith("false"), lambda: sidebar_menu())

finish()
