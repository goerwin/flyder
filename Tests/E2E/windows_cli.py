"""End-to-end check driven like a user: real keystrokes via System Events.
Usage: python3 <script> <Flyder.app> <work dir>. Needs Device Control permission for the terminal."""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session2.json")
# Titles show full paths for files outside a folder (F33); these checks only care about the file name.
def short(t): f, sep, rest = t.partition(" - "); return os.path.basename(f) + sep + rest
def titles(): return sorted(short(t) for t in filter(None, osa('tell application "System Events" to tell process "Flyder" to get name of every window').split(", ")))
def raw_title(): return osa('tell application "System Events" to tell process "Flyder" to get name of front window')
def title(): return short(raw_title())
def running(): return sh("pgrep", "-x", "Flyder") != ""

os.makedirs(f"{E}/notes", exist_ok=True)
for f in ["one", "two"]: open(f"{E}/notes/{f}.md", "w").write(f"# {f}\n")
for f in ["alpha", "beta"]: open(f"{E}/{f}.md", "w").write(f"# {f}\n")  # don't rely on other tests' files
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)

open_app(f"{E}/alpha.md"); wait_launched()
def window_frame():
    (x, y), (w, h) = (tuple(int(n) for n in ui(f"get {p} of front window").split(", ")) for p in ("position", "size"))
    return x, y, w, h
def visible_screen():
    """The main screen's usable area (no menu bar or Dock), top-left origin like System Events."""
    f = osa("""use framework "AppKit"
set s to current application's NSScreen's screens()'s firstObject()
set {{fx, fy}, {fw, fh}} to s's frame() as list
set {{x, y}, {w, h}} to s's visibleFrame() as list
return {x, fh - y - h, w, h}""")
    return tuple(round(float(n)) for n in f.split(", "))
def centered_and_sized():
    (x, y, w, h), (sx, sy, sw, sh_) = window_frame(), visible_screen()
    return abs(w - sw * 0.8) <= 2 and abs(h - sh_ * 0.85) <= 2 and abs((x - sx) - (sx + sw - x - w)) <= 2 and abs((y - sy) - (sy + sh_ - y - h)) <= 2
check("F7 a new window covers 80% x 85% of the screen, centered", centered_and_sized, lambda: (window_frame(), visible_screen()))
keys("n", "command down")
check("F7 Cmd+N opens a second window", lambda: len(titles()) == 2, lambda: titles())
keys("w", "command down, shift down")
check("F5 Cmd+Shift+W closes a non-last window for good", lambda: titles() == ["alpha.md"], lambda: titles())

sh(CLI, f"{E}/notes", f"{E}/notes/one.md")
check("F10 `flyder folder file` opens a folder window with the file", lambda: title() == "one.md - notes" and len(titles()) == 2, lambda: titles())
sh(CLI, f"{E}/notes/two.md")
check("F8 a file inside an open folder goes to that folder's window", lambda: title() == "two.md - notes" and len(titles()) == 2, lambda: titles())
sh(CLI, f"{E}/beta.md")
check("F8 a file outside any folder goes to the last active window", lambda: title() == "beta.md - notes", lambda: title())
check("F33 a file outside the window's folder shows its full path", lambda: os.path.realpath(raw_title().removesuffix(" - notes")) == os.path.realpath(f"{E}/beta.md"), lambda: raw_title())
sh(CLI, f"{E}/alpha.md")
check("F9 CLI focuses a file already open in another window", lambda: title() == "alpha.md", lambda: title())

keys("w", "command down, shift down")
check("F5 closing the other window leaves one", lambda: titles() == ["beta.md - notes"], lambda: titles())
keys("w", "command down, shift down")
check("F4 closing the last window hides Flyder instead of quitting", lambda: running() and titles() == [], lambda: titles())
sh(CLI)
check("F4 `flyder` with no args shows the hidden window again", lambda: titles() == ["beta.md - notes"], lambda: titles())

sh(CLI, "--quit")
check("F10 `flyder --quit` quits completely", lambda: not running())
s = json.load(open(SESSION))
check("F5 window closed with Cmd+Shift+W is not in the session", lambda: len(s["windows"]) == 1 and s["windows"][0].get("folder", "").endswith("/notes"), lambda: [w.get("folder") for w in s["windows"]])
check("F12 recents include the folder and files", lambda: {"notes", "one.md", "two.md"} <= {os.path.basename(p) for p in s["recents"]["paths"]}, lambda: s["recents"]["paths"])
finish()
