"""End-to-end check that tabs of files with the same name show their parent folder (F13). Dragging
tabs is tested offscreen (Tests/FlyderTests/Tabs).
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session-tab-names.json")
TABS = "tab group 1 of front window"
def names(): return ui(f"get description of every radio button of {TABS}").split(", ")

for name in ["one", "two", "three"]: open(f"{E}/{name}.md", "w").write(f"# {name}\n")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(f"{E}/one.md"); wait_launched()
for name in ["two", "three"]: sh(CLI, f"{E}/{name}.md"); time.sleep(0.5)
ui("set frontmost to true")
check("three tabs to start", lambda: names() == ["one.md", "two.md", "three.md"], lambda: names())

# Same-name files: the tab shows its parent folder, like VS Code (F13).
for folder in ["work", "home"]:
    os.makedirs(f"{E}/{folder}", exist_ok=True); open(f"{E}/{folder}/one.md", "w").write("x\n")
    sh(CLI, f"{E}/{folder}/one.md")
check("tabs with the same file name show their parent folder", lambda: {"one.md - work", "one.md - home"} <= set(names()) and "two.md" in names(), lambda: names())

finish()
