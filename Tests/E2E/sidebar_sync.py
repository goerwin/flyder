"""End-to-end check that switching tabs shows the file in the sidebar (F25), and tab tooltips (F13).
How the tree follows the active file is tested offscreen (Tests/FlyderTests/FileTree).
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session9.json")
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def selected_visible():
    """The selected row's name, and whether it's fully inside the sidebar's visible area."""
    sx, sy = map(int, ui("get position of scroll area 1 of front window").split(", "))
    _, height = map(int, ui("get size of scroll area 1 of front window").split(", "))
    row = f"(first row of {OUTLINE} whose selected is true)"
    _, ry = map(int, ui(f"get position of {row}").split(", "))
    return ui(f"get value of static text 1 of UI element 1 of {row}"), sy <= ry and ry + 20 <= sy + height

L = f"{E}/longtree"
os.makedirs(f"{L}/zdeep", exist_ok=True)
for i in range(1, 61): open(f"{L}/file-{i:02}.md", "w").write(f"# {i}\n")
open(f"{L}/zdeep/last.md", "w").write("# deep\n")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(); wait_launched()
sh(CLI, L, f"{L}/file-60.md", f"{L}/zdeep/last.md"); time.sleep(1.0)

keys("1", "command down")
check("F25 switching tabs scrolls the sidebar to the file", lambda: selected_visible() == ("file-60.md", True), lambda: selected_visible())
def tip(): return ui('get help of radio button 1 of tab group 1 of front window')
check("F13 hovering a tab shows the file's full path", lambda: os.path.realpath(tip().split(", ")[0]) == os.path.realpath(f"{L}/file-60.md"), tip)

finish()
