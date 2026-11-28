"""End-to-end check driven like a user: real keystrokes via System Events.
Usage: python3 <script> <Flyder.app> <work dir>. Needs Device Control permission for the terminal."""
import json, os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session2.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def osa(s): return sh("osascript", "-e", s)
def keys(k, mods=""):
    osa('tell application "System Events" to tell process "Flyder" to set frontmost to true')
    osa(f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.4)
# Titles show full paths for files outside a folder (F33); these checks only care about the file name.
def short(t): f, sep, rest = t.partition(" - "); return os.path.basename(f) + sep + rest
def titles(): return sorted(short(t) for t in filter(None, osa('tell application "System Events" to tell process "Flyder" to get name of every window').split(", ")))
def raw_title(): return osa('tell application "System Events" to tell process "Flyder" to get name of front window')
def title(): return short(raw_title())
def running(): return sh("pgrep", "-x", "Flyder") != ""
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

os.makedirs(f"{E}/notes", exist_ok=True)
for f in ["one", "two"]: open(f"{E}/notes/{f}.md", "w").write(f"# {f}\n")
for f in ["alpha", "beta"]: open(f"{E}/{f}.md", "w").write(f"# {f}\n")  # don't rely on other tests' files
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)

sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", f"{E}/alpha.md"); time.sleep(1.5)
keys("n", "command down")
check("F7 Cmd+N opens a second window", len(titles()) == 2, titles())
keys("w", "command down, shift down")
check("F5 Cmd+Shift+W closes a non-last window for good", titles() == ["alpha.md"], titles())

sh(CLI, f"{E}/notes", f"{E}/notes/one.md"); time.sleep(0.6)
check("F10 `flyder folder file` opens a folder window with the file", title() == "one.md - notes" and len(titles()) == 2, titles())
sh(CLI, f"{E}/notes/two.md"); time.sleep(0.6)
check("F8 a file inside an open folder goes to that folder's window", title() == "two.md - notes" and len(titles()) == 2, titles())
sh(CLI, f"{E}/beta.md"); time.sleep(0.6)
check("F8 a file outside any folder goes to the last active window", title() == "beta.md - notes", title())
check("F33 a file outside the window's folder shows its full path", os.path.realpath(raw_title().removesuffix(" - notes")) == os.path.realpath(f"{E}/beta.md"), raw_title())
sh(CLI, f"{E}/alpha.md"); time.sleep(0.6)
check("F9 CLI focuses a file already open in another window", title() == "alpha.md", title())

keys("w", "command down, shift down"); time.sleep(0.4)
check("F5 closing the other window leaves one", titles() == ["beta.md - notes"], titles())
keys("w", "command down, shift down"); time.sleep(0.6)
check("F4 closing the last window hides Flyder instead of quitting", running() and titles() == [], titles())
sh(CLI); time.sleep(0.6)
check("F4 `flyder` with no args shows the hidden window again", titles() == ["beta.md - notes"], titles())

sh(CLI, "--quit"); time.sleep(1.0)
check("F10 `flyder --quit` quits completely", not running())
s = json.load(open(SESSION))
check("F5 window closed with Cmd+Shift+W is not in the session", len(s["windows"]) == 1 and s["windows"][0].get("folder", "").endswith("/notes"), [w.get("folder") for w in s["windows"]])
check("F12 recents include the folder and files", {"notes", "one.md", "two.md"} <= {os.path.basename(p) for p in s["recents"]["paths"]}, s["recents"]["paths"])
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
