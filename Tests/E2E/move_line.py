"""End-to-end check that the menu's Option shortcuts reach the editor (Option+K moves a line, F20)
and that other Option keys still type. Moving lines itself is in the editor package's tests.
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session11.json")
EDITOR = "text area 1 of scroll area 1 of front window"
def text(): return ui(f"get value of {EDITOR}")
def selected(): return ui(f'get value of attribute "AXSelectedText" of {EDITOR}')

path = f"{E}/lines.md"
open(path, "w").write("one\ntwo\nthree\nfour\n")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(path); wait_launched()

keys("p", "command down"); keys(":2"); key_code(36)
keys("k", "option down")
check("F20 Option+K moves the line up", lambda: text() == "two\none\nthree\nfour", lambda: text())
keys("e", "option down"); keys("e"); key_code(19, "option down")  # Option+2
check("F20 other Option keys still type characters (é, ™)", lambda: text().startswith("é™"), lambda: text())

finish()
