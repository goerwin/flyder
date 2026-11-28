"""End-to-end check of the status bar (F24): line and column, selection size, unsaved dot, hiding it.
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session-status.json"
CONFIG = f"{E}/config.json"  # test mode reads the config next to the session file
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s): return sh("osascript", "-e", f'tell application "System Events" to tell process "Flyder" to {s}')
def front(): ui("set frontmost to true"); time.sleep(0.2)
def keys(k, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.4)
def key_code(c, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to key code {c}' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.3)
def labels(): return ui("get value of every static text of front window").split(", ")
def position(): return ui('get value of first static text of front window whose value starts with "Ln "') or None
def unsaved(): return "●" in labels()
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail!r}]" if detail else ""))

path = f"{E}/status.md"
open(path, "w").write("one\ntwo 😀é\nthree\n")
if os.path.exists(CONFIG): os.remove(CONFIG)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", path); time.sleep(1.5)

check("F24 the status bar shows the cursor's line and column", position() == "Ln 1, Col 1", position())
check("F24 no unsaved dot for a saved file", not unsaved(), labels())
keys("p", "command down"); keys(":2"); key_code(36)
key_code(124, "command down")  # end of line 2
check("F24 columns count UTF-16 units, like VS Code (an emoji is 2)", position() == "Ln 2, Col 8", position())
key_code(123, "shift down"); key_code(123, "shift down")
check("F24 the selection size is shown", position() == "Ln 2, Col 5 (3 selected)", position())
key_code(124); keys("!")
check("F24 typing updates the column", position() == "Ln 2, Col 9", position())
check("F24 the unsaved dot shows after an edit", unsaved(), labels())
keys("s", "command down"); time.sleep(0.3)
check("F24 the dot goes away after saving", not unsaved(), labels())
keys("q"); keys("z", "command down")
check("undo after a save stops at the saved text, which is clean again, like VS Code", not unsaved() and position() == "Ln 2, Col 9", labels())

open(CONFIG, "w").write('{"statusBar": false}\n'); time.sleep(1.5)
check("F24 \"statusBar\": false hides it", position() is None, labels())
open(CONFIG, "w").write('{}\n'); time.sleep(1.5)
check("F24 removing the setting shows it again", position() == "Ln 2, Col 9", position())

os.remove(CONFIG); time.sleep(1.0)

check("F22 a normal Markdown file has no note", not any("Highlighting off" in l for l in labels()), labels())
big = f"{E}/big-status.md"
open(big, "w").write("- item **bold** `code`\n" * 260_000)  # ~6 MB, above the 5 MB limit
sh(CLI, big); time.sleep(2.0)
check("F22 a Markdown file over 5 MB opens with highlighting off, and says so", "Highlighting off (large file)" in labels(), labels())
sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
