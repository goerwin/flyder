"""End-to-end check driven like a user: real keystrokes via System Events.
Usage: python3 <script> <Flyder.app> <work dir>. Needs Device Control permission for the terminal."""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session.json")
def code(c, mods=""):
    using = f" using {{{mods}}}" if mods else ""
    osa(f'tell application "System Events" to key code {c}{using}'); time.sleep(0.35)
# Titles show full paths for files outside a folder (F33); these checks only care about the file name.
def short(t): f, sep, rest = t.partition(" - "); return os.path.basename(f) + sep + rest
def raw_title(): return osa('tell application "System Events" to tell process "Flyder" to get name of front window')
def title(): return short(raw_title())
def windows(): return osa('tell application "System Events" to tell process "Flyder" to count windows')
def frontmost(): return osa('tell application "System Events" to get name of first process whose frontmost is true')
def running(): return sh("pgrep", "-x", "Flyder") != ""
def session(): return json.load(open(SESSION))
def tabs(s): return [os.path.basename(t["path"]) if t.get("path") else None for t in s["windows"][-1]["tabs"]["tabs"]]
def unsaved(s):
    """Unsaved text of files (kept by path) and of untitled tabs, read from the backup files."""
    states = s["windows"][-1]["tabStates"][1::2] if s["windows"] else []  # Swift encodes [UUID: TabSession] as [key, value, ...]
    kept = list(s.get("unsavedFiles", {}).values()) + [v["unsaved"] for v in states if v.get("unsaved")]
    backups = os.path.join(os.path.dirname(SESSION), "backups")
    return [open(os.path.join(backups, k["backup"] + ".txt")).read() for k in kept]

quit_app()
for f, t in [("alpha", "# Alpha\n\nFirst file.\n"), ("beta", "# Beta\n\nSecond file.\n"), ("gamma", "# Gamma\n\nThird file.\n")]:
    open(f"{E}/{f}.md", "w").write(t)
if os.path.exists(SESSION): os.remove(SESSION)

open_app(f"{E}/alpha.md"); wait_launched()
open_app(f"{E}/beta.md"); time.sleep(0.6)
open_app(f"{E}/gamma.md")
check("F8/F9 three files open as tabs in one window", lambda: windows() == "1" and title() == "gamma.md", lambda: f"windows={windows()} title={title()}")
def tab_geometry(): return osa('tell application "System Events" to tell process "Flyder" to get {position, size} of every radio button of tab group 1 of front window')
geometry = tab_geometry()
keys("1", "command down")
check("F13 tabs keep their size and position when the active tab changes", lambda: geometry == tab_geometry() and geometry.count(",") == 11, lambda: geometry)
keys("9", "command down")
code(48, "control down"); check("F15 Ctrl+Tab wraps to first tab", lambda: title() == "alpha.md", lambda: title())
code(48, "control down, shift down"); check("F15 Ctrl+Shift+Tab goes back", lambda: title() == "gamma.md", lambda: title())
keys("1", "command down"); check("F15 Cmd+1 jumps to first tab", lambda: title() == "alpha.md", lambda: title())
keys("9", "command down"); check("F15 Cmd+9 jumps to last tab", lambda: title() == "gamma.md", lambda: title())
open_app(f"{E}/alpha.md")
check("F9 reopening an open file focuses its tab", lambda: title() == "alpha.md" and windows() == "1", lambda: title())
keys("9", "command down")
code(123, "command down, option down, shift down")
check("F16 Cmd+Opt+Shift+Left moves tab left", lambda: tabs(session()) == ["alpha.md", "gamma.md", "beta.md"], lambda: tabs(session()))
code(125, "command down"); keys("Hello from e2e")
check("F2 unsaved text is saved in the session", lambda: any("Hello from e2e" in u for u in unsaved(session())), lambda: unsaved(session()))
# The session folder is watched here (the config lives next to it): wait out the echo of the
# last write, so only the edit itself can save the session.
time.sleep(2)
keys(" again")  # already unsaved: each edit is saved too, not only the first
check("F2 later edits are saved in the session too", lambda: any("Hello from e2e again" in u for u in unsaved(session())), lambda: unsaved(session()))
check("F2 file on disk is unchanged", lambda: "Hello" not in open(f"{E}/gamma.md").read())

keys("q", "command down")
check("F4 Cmd+Q keeps Flyder running", lambda: running())
check("F4 Cmd+Q hides all windows and leaves front", lambda: windows() == "0" and frontmost() != "Flyder", lambda: f"windows={windows()} front={frontmost()}")
check("F4 no Dock icon while hidden", lambda: "UIElement" in sh("lsappinfo", "info", "-only", "ApplicationType", "Flyder"), lambda: sh("lsappinfo", "info", "-only", "ApplicationType", "Flyder"))
open_app()
check("F4 opening Flyder again shows the windows", lambda: windows() == "1" and frontmost() == "Flyder" and title() == "gamma.md", lambda: f"windows={windows()} front={frontmost()} title={title()}")
check("F4 Dock icon is back", lambda: "Foreground" in sh("lsappinfo", "info", "-only", "ApplicationType", "Flyder"))
keys("9", "command down")

keys("q", "command down, option down")
check("F4 Quit Completely exits the process", lambda: not running())
check("F2 session kept unsaved text after Quit Completely", lambda: any("Hello from e2e" in u for u in unsaved(session())))

open_app()
check("F3 relaunch restores the window with its tabs", lambda: windows() == "1" and title() == "beta.md", lambda: f"windows={windows()} title={title()}")
keys("2", "command down")
check("F3 restored tab still has the unsaved text", lambda: title() == "gamma.md")
keys("s", "command down")
check("F2 Cmd+S writes the restored unsaved text to disk", lambda: "Hello from e2e" in open(f"{E}/gamma.md").read())

keys("x"); keys("w", "command down"); time.sleep(0.5)
sheet = osa('tell application "System Events" to tell process "Flyder" to count sheets of front window')
check("F17 Cmd+W on an unsaved tab asks to save", lambda: sheet == "1", lambda: sheet)
osa('tell application "System Events" to tell process "Flyder" to click button "Don\'t Save" of sheet 1 of front window')
check("F17 Don't Save closes the tab", lambda: title() != "gamma.md", lambda: title())
keys("t", "command down, shift down")
check("F17 Cmd+Shift+T reopens the closed tab", lambda: title() == "gamma.md", lambda: title())
check("F17 reopened tab has the saved text, not the discarded change", lambda: "Hello from e2e againx" not in open(f"{E}/gamma.md").read())

def tab_count(): return osa('tell application "System Events" to tell process "Flyder" to count radio buttons of tab group 1 of front window')
def has_editor(): return osa('tell application "System Events" to tell process "Flyder" to exists text area 1 of scroll area 1 of front window') == "true"
for _ in range(int(tab_count() or 0)): keys("w", "command down")
check("F17 closing the last tab keeps the window open and empty", lambda: windows() == "1" and tab_count() == "0" and not has_editor(), lambda: (windows(), tab_count(), has_editor()))
keys("t", "command down, shift down")
check("F17 Cmd+Shift+T works after closing every tab", lambda: tab_count() == "1" and has_editor(), lambda: tab_count())
keys("w", "command down"); keys("w", "command down")
check("F17 Cmd+W in an empty window closes it (hides Flyder, as the last window)", lambda: windows() == "0", lambda: windows())
open_app()
check("F17 reopening shows no stale file without tabs", lambda: windows() == "1" and not (tab_count() == "0" and has_editor()), lambda: (tab_count(), has_editor()))

# Closing a window reads its restored tabs that have unsaved text, to ask about them, without
# showing them: after Cancel the window still shows its active tab.
sh(CLI, f"{E}/alpha.md"); sh(CLI, f"{E}/beta.md"); time.sleep(0.5)
keys("draft ")
sh(CLI, f"{E}/alpha.md"); time.sleep(0.3)
keys("n", "command down"); time.sleep(0.5)  # a second window, so closing the first one asks
keys("q", "command down, option down")
check("F4 Quit Completely exits (second time)", lambda: not running())
open_app()
check("F3 both windows come back", lambda: windows() == "2", windows)
ui('perform action "AXRaise" of (first window whose name contains "alpha.md")')
keys("w", "command down, shift down"); time.sleep(0.5)
def sheet_text(): return ui("get value of every static text of sheet 1 of front window")
check("F17 closing the window asks about the restored tab's unsaved text", lambda: 'Save changes to "beta.md"?' in sheet_text(), sheet_text)
key_code(53)  # Escape: Cancel
def editor_text(): return ui("get value of text area 1 of last scroll area of front window")
check("F17 after Cancel the window still shows its active tab", lambda: title().startswith("alpha.md") and "First file." in editor_text(),
      lambda: (title(), editor_text()))

sh("killall", "Flyder")
finish()
