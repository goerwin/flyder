"""End-to-end check: unsaved edits in several windows survive Cmd+Q (hide) and opening a new folder (F2, F4).
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session8.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s): return sh("osascript", "-e", f'tell application "System Events" to tell process "Flyder" to {s}')
def keys(k, mods=""):
    ui("set frontmost to true"); time.sleep(0.2)
    sh("osascript", "-e", f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.5)
def titles(): return sorted(t for t in ui('get name of every window whose subrole is "AXStandardWindow"').split(", ") if t)
def texts(): return ui('get value of every text area of every scroll area of every window')
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

H = f"{E}/hidden"
for path, text in {"one/a.md": "# a\n", "two/b.md": "# b\n", "three/c.md": "# c\n"}.items():
    os.makedirs(os.path.dirname(f"{H}/{path}"), exist_ok=True); open(f"{H}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", f"{H}/one/a.md"); time.sleep(1.5)
keys("edit-in-one ")
sh(CLI, f"{H}/two", f"{H}/two/b.md"); time.sleep(0.8)
keys("edit-in-two ")
check("two windows with unsaved edits", len(titles()) == 2 and "edit-in-one" in texts() and "edit-in-two" in texts(), titles())

keys("q", "command down"); time.sleep(0.6)
check("F4 Cmd+Q hides every window", titles() == [], titles())
sh(CLI, f"{H}/three", f"{H}/three/c.md"); time.sleep(1.0)
check("F4 opening another folder shows the hidden windows too, plus the new one", len(titles()) == 3, titles())
check("F2 unsaved edits in the hidden windows are all still there", "edit-in-one" in texts() and "edit-in-two" in texts(), texts())

sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
