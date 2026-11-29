"""End-to-end check of New Folder, Duplicate, Copy Path, Copy Relative Path and Reveal in Finder,
from the sidebar menu and the File menu. Usage: python3 <script> <Flyder.app> <work dir with Support/click>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session-actions.json")
def title(): return ui("get name of front window")
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def menu_on(row_name, item):
    i = rows().index(row_name) + 1
    x, y = map(int, ui(f"get position of row {i} of {OUTLINE}").split(", "))
    front(); sh(f"{E}/click", str(x + 60), str(y + 12), "right"); time.sleep(0.5)
    ui(f'click menu item "{item}" of menu 1 of {OUTLINE}'); time.sleep(0.8)
def file_menu(item): front(); ui(f'click menu item "{item}" of menu "File" of menu bar 1'); time.sleep(0.6)
def clipboard(): return sh("pbpaste")
def copied_path(): return os.path.realpath(clipboard())  # Flyder shows /private/tmp as /tmp

def close_finder_window():
    """Closes Finder's front window and waits for Flyder to be in front: keys sent before would go to Finder."""
    osa('tell application "System Events" to tell process "Finder" to keystroke "w" using command down')
    front(); wait_until(lambda: osa('tell application "System Events" to get name of first process whose frontmost is true') == "Flyder")

saved_clipboard = clipboard()
F = os.path.realpath(f"{E}/actions")
sh("rm", "-rf", F)
for path, text in {"docs/a.md": "# a", "b.md": "# b"}.items():
    os.makedirs(os.path.dirname(f"{F}/{path}"), exist_ok=True); open(f"{F}/{path}", "w").write(text)
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(); wait_launched()
sh(CLI, F, f"{F}/docs/a.md"); time.sleep(0.8)

menu_on("docs", "New Folder...")
keys("drafts"); key_code(36)  # the whole name starts selected
check("New Folder creates a folder in the clicked folder", lambda: os.path.isdir(f"{F}/docs/drafts"), lambda: os.listdir(f"{F}/docs"))
check("the new folder shows in the sidebar", lambda: "drafts" in rows(), lambda: rows())

menu_on("b.md", "Duplicate")
check("Duplicate copies the file next to it, named like Finder", lambda: open(f"{F}/b copy.md").read() == "# b" if os.path.exists(f"{F}/b copy.md") else False, lambda: os.listdir(F))
check("the copy opens in a tab", lambda: title() == "b copy.md - actions", lambda: title())
menu_on("b.md", "Duplicate")
check("a second copy gets a number", lambda: os.path.exists(f"{F}/b copy 2.md"), lambda: os.listdir(F))
menu_on("docs", "Duplicate")
check("Duplicate copies a folder with its files", lambda: os.path.exists(f"{F}/docs copy/a.md"), lambda: os.listdir(F))

menu_on("a.md", "Copy Path")
check("Copy Path copies the full path", lambda: copied_path() == f"{F}/docs/a.md", lambda: clipboard())
menu_on("a.md", "Copy Relative Path")
check("Copy Relative Path copies the path inside the folder", lambda: clipboard() == "docs/a.md", lambda: clipboard())

sh(CLI, f"{F}/docs/a.md"); time.sleep(0.6)
keys("c", "command down, option down")
check("Opt+Cmd+C copies the active file's path", lambda: copied_path() == f"{F}/docs/a.md", lambda: clipboard())
keys("c", "command down, option down, shift down")
check("Opt+Shift+Cmd+C copies its relative path", lambda: clipboard() == "docs/a.md", lambda: clipboard())

keys("t", "command down")  # an untitled tab has no path
def enabled(): return ui('get enabled of menu item "Copy Path" of menu "File" of menu bar 1')
check("path actions are disabled for an untitled tab", lambda: enabled() == "false", enabled)
keys("w", "command down")

sh(CLI, f"{F}/docs/a.md"); time.sleep(0.6)
file_menu("Reveal in Finder"); time.sleep(1.0)
def finder():
    """What Finder has selected (not its window title, which depends on its view mode)."""
    path = osa('tell application "Finder" to get POSIX path of (item 1 of (get selection as alias list))')
    return os.path.realpath(path.rstrip("/")) if path else ""
check("Reveal in Finder selects the file in Finder", lambda: finder() == os.path.realpath(f"{F}/docs/a.md"), finder)
close_finder_window()

# With the sidebar focused, they act on its selected row instead of the tab, like VS Code.
keys("e", "command down, shift down"); key_code(123)  # Left: from a.md to its folder
keys("c", "command down, option down")
check("with the sidebar focused, Opt+Cmd+C copies the selected folder's path", lambda: copied_path() == f"{F}/docs", lambda: clipboard())
keys("r", "command down, option down"); time.sleep(1.0)
check("and Opt+Cmd+R reveals the folder, not the tab's file", lambda: finder() == os.path.realpath(f"{F}/docs"), finder)
close_finder_window()
keys("e", "command down")
keys("c", "command down, option down")
check("back in the editor, Opt+Cmd+C copies the tab's file again", lambda: copied_path() == f"{F}/docs/a.md", lambda: clipboard())

subprocess.run(["pbcopy"], input=saved_clipboard, text=True)
finish()
