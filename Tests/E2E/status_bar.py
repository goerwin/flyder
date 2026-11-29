"""End-to-end check of the status bar (F24): line and column, selection size, unsaved dot, hiding it.
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session-status.json"
CONFIG = f"{E}/config.json"  # test mode reads the config next to the session file
def labels(): return ui("get value of every static text of front window").split(", ")
def position(): return ui('get value of first static text of front window whose value starts with "Ln "') or None
def unsaved(): return "●" in labels()

path = f"{E}/status.md"
open(path, "w").write("one\ntwo 😀é\nthree\n")
if os.path.exists(CONFIG): os.remove(CONFIG)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", path); time.sleep(1.5)

check("F24 the status bar shows the cursor's line and column", lambda: position() == "Ln 1, Col 1", lambda: position())
check("F24 no unsaved dot for a saved file", lambda: not unsaved(), lambda: labels())
keys("p", "command down"); keys(":2"); key_code(36)
key_code(124, "command down")  # end of line 2
check("F24 columns count UTF-16 units, like VS Code (an emoji is 2)", lambda: position() == "Ln 2, Col 8", lambda: position())
key_code(123, "shift down"); key_code(123, "shift down")
check("F24 the selection size is shown", lambda: position() == "Ln 2, Col 5 (3 selected)", lambda: position())
key_code(124); keys("!")
check("F24 typing updates the column", lambda: position() == "Ln 2, Col 9", lambda: position())
check("F24 the unsaved dot shows after an edit", lambda: unsaved(), lambda: labels())
keys("s", "command down"); time.sleep(0.3)
check("F24 the dot goes away after saving", lambda: not unsaved(), lambda: labels())
keys("q"); keys("z", "command down")
check("undo after a save stops at the saved text, which is clean again, like VS Code", lambda: not unsaved() and position() == "Ln 2, Col 9", lambda: labels())

open(CONFIG, "w").write('{"statusBar": false}\n'); time.sleep(1.5)
check("F24 \"statusBar\": false hides it", lambda: position() is None, lambda: labels())
open(CONFIG, "w").write('{}\n'); time.sleep(1.5)
check("F24 removing the setting shows it again", lambda: position() == "Ln 2, Col 9", lambda: position())

os.remove(CONFIG); time.sleep(1.0)

check("F22 a normal Markdown file has no note", lambda: not any("Highlighting off" in l for l in labels()), lambda: labels())
big = f"{E}/big-status.md"
open(big, "w").write("- item **bold** `code`\n" * 260_000)  # ~6 MB, above the 5 MB limit
sh(CLI, big); time.sleep(2.0)
check("F22 a Markdown file over 5 MB opens with highlighting off, and says so", lambda: "Highlighting off (large file)" in labels(), lambda: labels())
sh(CLI, "--quit"); time.sleep(0.8)
finish()
