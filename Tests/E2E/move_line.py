"""End-to-end check of moving lines with Option+K / Option+J (F20).
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session11.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s): return sh("osascript", "-e", f'tell application "System Events" to tell process "Flyder" to {s}')
def front(): ui("set frontmost to true"); time.sleep(0.2)
def keys(k, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.4)
def key_code(c, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to key code {c}' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.3)
EDITOR = "text area 1 of scroll area 1 of front window"
def text(): return ui(f"get value of {EDITOR}")
def selected(): return ui(f'get value of attribute "AXSelectedText" of {EDITOR}')
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail!r}]" if detail else ""))

path = f"{E}/lines.md"
open(path, "w").write("one\ntwo\nthree\nfour\n")
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", path); time.sleep(1.5)

keys("p", "command down"); keys(":2"); key_code(36)
keys("k", "option down")
check("F20 Option+K moves the line up", text() == "two\none\nthree\nfour", text())
keys("j", "option down"); keys("j", "option down")
check("F20 Option+J moves it down", text() == "one\nthree\ntwo\nfour", text())
keys("z", "command down")
check("F20 each move is one undo step", text() == "one\ntwo\nthree\nfour", text())

keys("p", "command down"); keys(":2"); key_code(36)
key_code(125, "shift down"); key_code(125, "shift down")  # selects "two\nthree\n"
keys("j", "option down")
check("F20 selected lines move together", text() == "one\nfour\ntwo\nthree", text())
check("F20 the selection is kept", selected() == "two\nthree", selected())  # the final newline is trimmed
keys("k", "option down"); keys("k", "option down"); keys("k", "option down")
check("F20 lines stop at the top", text() == "two\nthree\none\nfour", text())

keys("e", "option down"); keys("e"); key_code(19, "option down")  # Option+2
check("F20 other Option keys still type characters (é, ™)", text().startswith("é™"), text())

sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
