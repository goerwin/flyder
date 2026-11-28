"""End-to-end check driven like a user: real keystrokes via System Events.
Usage: python3 <script> <Flyder.app> <work dir>. Needs Device Control permission for the terminal."""
import json, os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; SESSION = f"{E}/session.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def osa(script): return sh("osascript", "-e", script)
def keys(k, mods=""):
    using = f" using {{{mods}}}" if mods else ""
    osa('tell application "System Events" to tell process "Flyder" to set frontmost to true')
    osa(f'tell application "System Events" to keystroke "{k}"{using}'); time.sleep(0.35)
def code(c, mods=""):
    using = f" using {{{mods}}}" if mods else ""
    osa(f'tell application "System Events" to key code {c}{using}'); time.sleep(0.35)
# Titles show full paths for files outside a folder (F33); these checks only care about the file name.
def short(t): f, sep, rest = t.partition(" - "); return os.path.basename(f) + sep + rest
def raw_title(): return osa('tell application "System Events" to tell process "Flyder" to get name of front window')
def title(): return short(raw_title())
def windows(): return osa('tell application "System Events" to tell process "Flyder" to count windows')
def front(): return osa('tell application "System Events" to get name of first process whose frontmost is true')
def running(): return sh("pgrep", "-x", "Flyder") != ""
def session(): return json.load(open(SESSION))
def tabs(s): return [os.path.basename(t["path"]) if t.get("path") else None for t in s["windows"][-1]["tabs"]["tabs"]]
def unsaved(s):
    states = s["windows"][-1]["tabStates"][1::2]  # Swift encodes [UUID: TabSession] as [key, value, ...]
    backups = os.path.join(os.path.dirname(SESSION), "backups")  # unsaved text lives in backup files
    return [open(os.path.join(backups, v["unsaved"]["backup"] + ".txt")).read() for v in states if v.get("unsaved")]
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

sh("killall", "Flyder"); time.sleep(0.5)
for f, t in [("alpha", "# Alpha\n\nFirst file.\n"), ("beta", "# Beta\n\nSecond file.\n"), ("gamma", "# Gamma\n\nThird file.\n")]:
    open(f"{E}/{f}.md", "w").write(t)
if os.path.exists(SESSION): os.remove(SESSION)

sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", f"{E}/alpha.md"); time.sleep(1.5)
sh("open", "-a", APP, f"{E}/beta.md"); time.sleep(0.6)
sh("open", "-a", APP, f"{E}/gamma.md"); time.sleep(0.6)
check("F8/F9 three files open as tabs in one window", windows() == "1" and title() == "gamma.md", f"windows={windows()} title={title()}")
def tab_geometry(): return osa('tell application "System Events" to tell process "Flyder" to get {position, size} of every radio button of tab group 1 of front window')
geometry = tab_geometry()
keys("1", "command down")
check("F13 tabs keep their size and position when the active tab changes", geometry == tab_geometry() and geometry.count(",") == 11, geometry)
keys("9", "command down")
code(48, "control down"); check("F15 Ctrl+Tab wraps to first tab", title() == "alpha.md", title())
code(48, "control down, shift down"); check("F15 Ctrl+Shift+Tab goes back", title() == "gamma.md", title())
keys("1", "command down"); check("F15 Cmd+1 jumps to first tab", title() == "alpha.md", title())
keys("9", "command down"); check("F15 Cmd+9 jumps to last tab", title() == "gamma.md", title())
sh("open", "-a", APP, f"{E}/alpha.md"); time.sleep(0.6)
check("F9 reopening an open file focuses its tab", title() == "alpha.md" and windows() == "1", title())
keys("9", "command down")
code(123, "command down, option down, shift down"); time.sleep(1.4)
check("F16 Cmd+Opt+Shift+Left moves tab left", tabs(session()) == ["alpha.md", "gamma.md", "beta.md"], tabs(session()))
code(125, "command down"); keys("Hello from e2e"); time.sleep(1.5)
check("F2 unsaved text is saved in the session", any("Hello from e2e" in u for u in unsaved(session())), unsaved(session()))
check("F2 file on disk is unchanged", "Hello" not in open(f"{E}/gamma.md").read())

keys("q", "command down"); time.sleep(0.8)
check("F4 Cmd+Q keeps Flyder running", running())
check("F4 Cmd+Q hides all windows and leaves front", windows() == "0" and front() != "Flyder", f"windows={windows()} front={front()}")
check("F4 no Dock icon while hidden", "UIElement" in sh("lsappinfo", "info", "-only", "ApplicationType", "Flyder"), sh("lsappinfo", "info", "-only", "ApplicationType", "Flyder"))
sh("open", "-a", APP, f"{E}/beta.md"); time.sleep(0.8)
check("F4 opening a file shows the windows again", windows() == "1" and front() == "Flyder" and title() == "beta.md", f"windows={windows()} front={front()} title={title()}")
check("F4 Dock icon is back", "Foreground" in sh("lsappinfo", "info", "-only", "ApplicationType", "Flyder"))

keys("q", "command down, option down"); time.sleep(1.0)
check("F4 Quit Completely exits the process", not running())
check("F2 session kept unsaved text after Quit Completely", any("Hello from e2e" in u for u in unsaved(session())))

sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
check("F3 relaunch restores the window with its tabs", windows() == "1" and title() == "beta.md", f"windows={windows()} title={title()}")
keys("2", "command down")
check("F3 restored tab still has the unsaved text", title() == "gamma.md")
keys("s", "command down"); time.sleep(0.4)
check("F2 Cmd+S writes the restored unsaved text to disk", "Hello from e2e" in open(f"{E}/gamma.md").read())

keys("x"); keys("w", "command down"); time.sleep(0.5)
sheet = osa('tell application "System Events" to tell process "Flyder" to count sheets of front window')
check("F17 Cmd+W on an unsaved tab asks to save", sheet == "1", sheet)
osa('tell application "System Events" to tell process "Flyder" to click button "Don\'t Save" of sheet 1 of front window'); time.sleep(0.4)
check("F17 Don't Save closes the tab", title() != "gamma.md", title())
keys("t", "command down, shift down")
check("F17 Cmd+Shift+T reopens the closed tab", title() == "gamma.md", title())
check("F17 reopened tab has the saved text, not the discarded change", "Hello from e2ex" not in open(f"{E}/gamma.md").read())

def tab_count(): return osa('tell application "System Events" to tell process "Flyder" to count radio buttons of tab group 1 of front window')
def has_editor(): return osa('tell application "System Events" to tell process "Flyder" to exists text area 1 of scroll area 1 of front window') == "true"
for _ in range(int(tab_count() or 0)): keys("w", "command down"); time.sleep(0.2)
check("F17 closing the last tab keeps the window open and empty", windows() == "1" and tab_count() == "0" and not has_editor(), (windows(), tab_count(), has_editor()))
keys("t", "command down, shift down")
check("F17 Cmd+Shift+T works after closing every tab", tab_count() == "1" and has_editor(), tab_count())
keys("w", "command down"); keys("w", "command down"); time.sleep(0.5)
check("F17 Cmd+W in an empty window closes it (hides Flyder, as the last window)", windows() == "0", windows())
sh("open", "-a", APP); time.sleep(1.0)
check("F17 reopening shows no stale file without tabs", windows() == "1" and not (tab_count() == "0" and has_editor()), (tab_count(), has_editor()))

sh("killall", "Flyder")
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
