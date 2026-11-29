"""End-to-end check of dragging tabs (F16): the other tabs make room while dragging, live. Also same-name tab hints (F13).
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/mouse>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session-drag.json"
TABS = "tab group 1 of front window"
def names(): return ui(f"get description of every radio button of {TABS}").split(", ")
def left_edge(name): return int(ui(f'get item 1 of (get position of (first radio button of {TABS} whose description is "{name}"))'))
def center(name):
    x, y = map(int, ui(f'get position of (first radio button of {TABS} whose description is "{name}")').split(", "))
    w, h = map(int, ui(f'get size of (first radio button of {TABS} whose description is "{name}")').split(", "))
    return x + w // 2, y + h // 2
def mouse(step, x, y): sh(f"{E}/mouse", step, str(x), str(y)); time.sleep(0.3)

for name in ["one", "two", "three"]: open(f"{E}/{name}.md", "w").write(f"# {name}\n")
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", f"{E}/one.md"); time.sleep(1.5)
for name in ["two", "three"]: sh(CLI, f"{E}/{name}.md"); time.sleep(0.5)
ui("set frontmost to true"); time.sleep(0.3)
check("three tabs to start", lambda: names() == ["one.md", "two.md", "three.md"], lambda: names())

one_left = left_edge("one.md")
x, y = center("one.md"); tx, _ = center("two.md")
mouse("down", x, y); mouse("drag", tx + 30, y); time.sleep(0.4)
check("while dragging, the next tab slides into the dragged tab's place", lambda: abs(left_edge("two.md") - one_left) <= 2, lambda: (left_edge("two.md"), one_left))
check("the order isn't changed until the drop", lambda: names() == ["one.md", "two.md", "three.md"], lambda: names())
mouse("up", tx + 30, y); time.sleep(0.4)
check("dropping keeps the new order", lambda: names() == ["two.md", "one.md", "three.md"], lambda: names())

x, y = center("three.md")
mouse("down", x, y); mouse("drag", x + 4, y); mouse("drag", x + 10, y); mouse("up", x + 10, y)
check("a small drag that doesn't pass a neighbor keeps the order", lambda: names() == ["two.md", "one.md", "three.md"], lambda: names())

# Same-name files: the tab shows its parent folder, like VS Code (F13).
for folder in ["work", "home"]:
    os.makedirs(f"{E}/{folder}", exist_ok=True); open(f"{E}/{folder}/one.md", "w").write("x\n")
    sh(CLI, f"{E}/{folder}/one.md"); time.sleep(0.5)
check("tabs with the same file name show their parent folder", lambda: {"one.md - work", "one.md - home"} <= set(names()) and "two.md" in names(), lambda: names())

sh(CLI, "--quit"); time.sleep(0.8)
finish()
