"""End-to-end check driven like a user: real keystrokes via System Events.
Usage: python3 <script> <Flyder.app> <work dir>. Needs Device Control permission for the terminal."""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session2.json"
# Titles show full paths for files outside a folder (F33); these checks only care about the file name.
def short(t): f, sep, rest = t.partition(" - "); return os.path.basename(f) + sep + rest
def titles(): return sorted(short(t) for t in filter(None, osa('tell application "System Events" to tell process "Flyder" to get name of every window').split(", ")))
def raw_title(): return osa('tell application "System Events" to tell process "Flyder" to get name of front window')
def title(): return short(raw_title())
def running(): return sh("pgrep", "-x", "Flyder") != ""

os.makedirs(f"{E}/notes", exist_ok=True)
for f in ["one", "two"]: open(f"{E}/notes/{f}.md", "w").write(f"# {f}\n")
for f in ["alpha", "beta"]: open(f"{E}/{f}.md", "w").write(f"# {f}\n")  # don't rely on other tests' files
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)

sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", f"{E}/alpha.md"); time.sleep(1.5)
keys("n", "command down")
check("F7 Cmd+N opens a second window", lambda: len(titles()) == 2, lambda: titles())
keys("w", "command down, shift down")
check("F5 Cmd+Shift+W closes a non-last window for good", lambda: titles() == ["alpha.md"], lambda: titles())

sh(CLI, f"{E}/notes", f"{E}/notes/one.md"); time.sleep(0.6)
check("F10 `flyder folder file` opens a folder window with the file", lambda: title() == "one.md - notes" and len(titles()) == 2, lambda: titles())
sh(CLI, f"{E}/notes/two.md"); time.sleep(0.6)
check("F8 a file inside an open folder goes to that folder's window", lambda: title() == "two.md - notes" and len(titles()) == 2, lambda: titles())
sh(CLI, f"{E}/beta.md"); time.sleep(0.6)
check("F8 a file outside any folder goes to the last active window", lambda: title() == "beta.md - notes", lambda: title())
check("F33 a file outside the window's folder shows its full path", lambda: os.path.realpath(raw_title().removesuffix(" - notes")) == os.path.realpath(f"{E}/beta.md"), lambda: raw_title())
sh(CLI, f"{E}/alpha.md"); time.sleep(0.6)
check("F9 CLI focuses a file already open in another window", lambda: title() == "alpha.md", lambda: title())

keys("w", "command down, shift down"); time.sleep(0.4)
check("F5 closing the other window leaves one", lambda: titles() == ["beta.md - notes"], lambda: titles())
keys("w", "command down, shift down"); time.sleep(0.6)
check("F4 closing the last window hides Flyder instead of quitting", lambda: running() and titles() == [], lambda: titles())
sh(CLI); time.sleep(0.6)
check("F4 `flyder` with no args shows the hidden window again", lambda: titles() == ["beta.md - notes"], lambda: titles())

sh(CLI, "--quit"); time.sleep(1.0)
check("F10 `flyder --quit` quits completely", lambda: not running())
s = json.load(open(SESSION))
check("F5 window closed with Cmd+Shift+W is not in the session", lambda: len(s["windows"]) == 1 and s["windows"][0].get("folder", "").endswith("/notes"), lambda: [w.get("folder") for w in s["windows"]])
check("F12 recents include the folder and files", lambda: {"notes", "one.md", "two.md"} <= {os.path.basename(p) for p in s["recents"]["paths"]}, lambda: s["recents"]["paths"])
finish()
