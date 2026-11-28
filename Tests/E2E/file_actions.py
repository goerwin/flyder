"""End-to-end check of New Folder, Duplicate, Copy Path, Copy Relative Path and Reveal in Finder,
from the sidebar menu and the File menu. Usage: python3 <script> <Flyder.app> <work dir with Support/click>."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session-actions.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s, app="Flyder"): return sh("osascript", "-e", f'tell application "System Events" to tell process "{app}" to {s}')
def front(): ui("set frontmost to true"); time.sleep(0.2)
def keys(k, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.5)
def key_code(c): front(); sh("osascript", "-e", f'tell application "System Events" to key code {c}'); time.sleep(0.5)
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
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail!r}]" if detail else ""))

saved_clipboard = clipboard()
F = os.path.realpath(f"{E}/actions")
sh("rm", "-rf", F)
for path, text in {"docs/a.md": "# a", "b.md": "# b"}.items():
    os.makedirs(os.path.dirname(f"{F}/{path}"), exist_ok=True); open(f"{F}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, F, f"{F}/docs/a.md"); time.sleep(0.8)

menu_on("docs", "New Folder...")
keys("drafts"); key_code(36); time.sleep(0.6)  # the whole name starts selected
check("New Folder creates a folder in the clicked folder", os.path.isdir(f"{F}/docs/drafts"), os.listdir(f"{F}/docs"))
check("the new folder shows in the sidebar", "drafts" in rows(), rows())

menu_on("b.md", "Duplicate")
check("Duplicate copies the file next to it, named like Finder", open(f"{F}/b copy.md").read() == "# b" if os.path.exists(f"{F}/b copy.md") else False, os.listdir(F))
check("the copy opens in a tab", title() == "b copy.md - actions", title())
menu_on("b.md", "Duplicate")
check("a second copy gets a number", os.path.exists(f"{F}/b copy 2.md"), os.listdir(F))
menu_on("docs", "Duplicate")
check("Duplicate copies a folder with its files", os.path.exists(f"{F}/docs copy/a.md"), os.listdir(F))

menu_on("a.md", "Copy Path")
check("Copy Path copies the full path", copied_path() == f"{F}/docs/a.md", clipboard())
menu_on("a.md", "Copy Relative Path")
check("Copy Relative Path copies the path inside the folder", clipboard() == "docs/a.md", clipboard())

sh(CLI, f"{F}/docs/a.md"); time.sleep(0.6)
keys("c", "command down, option down")
check("Opt+Cmd+C copies the active file's path", copied_path() == f"{F}/docs/a.md", clipboard())
keys("c", "command down, option down, shift down")
check("Opt+Shift+Cmd+C copies its relative path", clipboard() == "docs/a.md", clipboard())

keys("t", "command down")  # an untitled tab has no path
enabled = ui('get enabled of menu item "Copy Path" of menu "File" of menu bar 1')
check("path actions are disabled for an untitled tab", enabled == "false", enabled)
keys("w", "command down")

sh(CLI, f"{F}/docs/a.md"); time.sleep(0.6)
file_menu("Reveal in Finder"); time.sleep(1.0)
finder = ui("get name of front window", app="Finder")
check("Reveal in Finder opens the file's folder in Finder", finder == "docs", finder)
sh("osascript", "-e", 'tell application "System Events" to tell process "Finder" to keystroke "w" using command down')

subprocess.run(["pbcopy"], input=saved_clipboard, text=True)
sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
