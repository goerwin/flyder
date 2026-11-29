"""End-to-end check that the sidebar always shows the selected tab's file (F25), and tab tooltips (F13).
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session9.json"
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
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, L, f"{L}/file-60.md", f"{L}/zdeep/last.md"); time.sleep(1.0)

keys("1", "command down")
check("F25 switching tabs scrolls the sidebar to the file", lambda: selected_visible() == ("file-60.md", True), lambda: selected_visible())
keys("b", "command down"); keys("2", "command down"); keys("b", "command down"); time.sleep(0.4)
check("F25 a tab chosen while the sidebar was hidden is shown when it reopens", lambda: selected_visible() == ("last.md", True), lambda: selected_visible())

i = rows().index("zdeep") + 1
# The disclosure arrow, pressed through accessibility: the row may be scrolled out of view.
ui(f"click (first UI element of UI element 1 of row {i} of {OUTLINE} whose role is \"AXDisclosureTriangle\")"); time.sleep(0.6)
check("the folder collapsed", lambda: "last.md" not in rows(), lambda: rows()[:3])
# Focus another window and back: the sidebar reloads. Cmd+W twice: the new window's tab, then the window (F17).
keys("n", "command down"); keys("w", "command down"); keys("w", "command down"); time.sleep(0.6)
check("F25 a folder the user collapsed stays collapsed after the sidebar reloads", lambda: "last.md" not in rows(), lambda: rows()[:3])
keys("1", "command down"); keys("2", "command down")
check("F25 switching back to a file in a collapsed folder expands it", lambda: selected_visible() == ("last.md", True), lambda: selected_visible())

tip = ui('get help of radio button 1 of tab group 1 of front window')
check("F13 hovering a tab shows the file's full path", lambda: os.path.realpath(tip.split(", ")[0]) == os.path.realpath(f"{L}/file-60.md"), lambda: tip)

sh(CLI, "--quit"); time.sleep(0.8)
finish()
