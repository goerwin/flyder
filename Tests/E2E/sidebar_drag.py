"""End-to-end check of moving files and folders by dragging them in the sidebar (F26), with the real mouse.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/mouse>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session-sidebar-drag.json")
def title(): return ui("get name of front window")
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def selected(): return ui(f"get value of static text 1 of UI element 1 of (every row of {OUTLINE} whose selected is true)")
def center(name):
    x, y = map(int, ui(f"get position of row {rows().index(name) + 1} of {OUTLINE}").split(", "))
    return x + 60, y + 13
def mouse(step, x, y): sh(f"{E}/mouse", step, str(x), str(y)); time.sleep(0.15)
def drag(name, to):
    """Drags `name`'s row to the point `to`, in steps like a hand would."""
    front(); (x, y), (tx, ty) = center(name), to
    mouse("down", x, y); mouse("drag", x + 3, y + 6)
    for i in range(1, 6): mouse("drag", x + (tx - x) * i // 5, y + (ty - y) * i // 5)
    time.sleep(0.4); mouse("up", tx, ty); time.sleep(1.0)

P = f"{E}/dnd"
subprocess.run(["rm", "-rf", P])
for path in ["a.md", "b.md", "docs/c.md", "src/main.swift"]:
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(f"# {path}\n")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(); wait_launched()
sh(CLI, P, f"{P}/a.md"); time.sleep(1.0)
check("the tree starts with folders closed", lambda: rows() == ["docs", "src", "a.md", "b.md"], lambda: rows())

drag("a.md", center("docs"))
check("dragging a file onto a folder moves it there", lambda: os.path.exists(f"{P}/docs/a.md") and not os.path.exists(f"{P}/a.md"), lambda: os.listdir(P))
check("the folder opens and the moved file is selected (folders passed over open on hover)", lambda: rows()[:3] == ["docs", "a.md", "c.md"] and selected() == "a.md", lambda: (rows(), selected()))
check("the open tab follows the moved file", lambda: title() == "docs/a.md - dnd", lambda: title())

drag("src", center("c.md"))
check("dropping on a file moves into that file's folder; folders move with their contents",
      lambda: os.path.exists(f"{P}/docs/src/main.swift") and not os.path.exists(f"{P}/src"), lambda: os.listdir(P))

drag("docs", center("c.md"))
check("a folder can't move into itself", lambda: os.path.exists(f"{P}/docs/c.md") and sorted(os.listdir(P)) == ["b.md", "docs"], lambda: os.listdir(P))

x, y = center(rows()[-1])
drag("a.md", (x, y + 80))
check("dropping below the rows moves to the root folder", lambda: os.path.exists(f"{P}/a.md") and not os.path.exists(f"{P}/docs/a.md"), lambda: os.listdir(P))
check("the tab follows it back", lambda: title() == "a.md - dnd", lambda: title())

finish()
