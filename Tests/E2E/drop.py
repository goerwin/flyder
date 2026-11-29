"""End-to-end check of dropping files and folders on a window, with a real mouse drag.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/drag>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session5.json"
def titles(): return sorted(t for t in ui("get name of every window whose subrole is \"AXStandardWindow\"").split(", ") if t)
def tabs(): return ui("get description of every radio button of tab group 1 of front window").split(", ")

D = f"{E}/drop"
for path, text in {"proj/a.md": "# a", "loose.md": "# loose", "other/o.md": "# o"}.items():
    os.makedirs(os.path.dirname(f"{D}/{path}"), exist_ok=True); open(f"{D}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", f"{D}/proj"); time.sleep(1.5)
sh(CLI, f"{D}/proj", f"{D}/proj/a.md"); time.sleep(0.8)

ui("set frontmost to true"); time.sleep(0.3)
x, y = map(int, ui("get position of front window").split(", "))
frontmost = osa('tell application "System Events" to get name of first process whose frontmost is true')
if frontmost != "Flyder":  # Never drop on another app.
    print(f"SKIP drag: {frontmost} is in front"); sys.exit(1)
result = subprocess.run([f"{E}/drag", str(x + 500), str(y + 300), f"{D}/loose.md", f"{D}/other"]); time.sleep(1.0)
check("drop is accepted by the window", lambda: result.returncode == 0, lambda: result.returncode)
check("F8 each dropped folder opens in its own window", lambda: len(titles()) == 2 and "other" in titles() and any(t.endswith(" - proj") for t in titles()), lambda: titles())
sh(CLI, f"{D}/proj"); time.sleep(0.6)
check("dropped files open as tabs in the window they were dropped on", lambda: tabs() == ["a.md", "loose.md"], lambda: tabs())

sh(CLI, "--quit"); time.sleep(0.8)
finish()
