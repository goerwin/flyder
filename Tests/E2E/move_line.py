"""End-to-end check of moving lines with Option+K / Option+J (F20).
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session11.json"
EDITOR = "text area 1 of scroll area 1 of front window"
def text(): return ui(f"get value of {EDITOR}")
def selected(): return ui(f'get value of attribute "AXSelectedText" of {EDITOR}')

path = f"{E}/lines.md"
open(path, "w").write("one\ntwo\nthree\nfour\n")
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", path); time.sleep(1.5)

keys("p", "command down"); keys(":2"); key_code(36)
keys("k", "option down")
check("F20 Option+K moves the line up", lambda: text() == "two\none\nthree\nfour", lambda: text())
keys("j", "option down"); keys("j", "option down")
check("F20 Option+J moves it down", lambda: text() == "one\nthree\ntwo\nfour", lambda: text())
keys("z", "command down")
check("F20 each move is one undo step", lambda: text() == "one\ntwo\nthree\nfour", lambda: text())

keys("p", "command down"); keys(":2"); key_code(36)
key_code(125, "shift down"); key_code(125, "shift down")  # selects "two\nthree\n"
keys("j", "option down")
check("F20 selected lines move together", lambda: text() == "one\nfour\ntwo\nthree", lambda: text())
check("F20 the selection is kept", lambda: selected() == "two\nthree", lambda: selected())  # the final newline is trimmed
keys("k", "option down"); keys("k", "option down"); keys("k", "option down")
check("F20 lines stop at the top", lambda: text() == "two\nthree\none\nfour", lambda: text())

keys("e", "option down"); keys("e"); key_code(19, "option down")  # Option+2
check("F20 other Option keys still type characters (é, ™)", lambda: text().startswith("é™"), lambda: text())

sh(CLI, "--quit"); time.sleep(0.8)
finish()
