"""End-to-end check of the sidebar's New File / Rename / Move to Trash (F26), with real clicks.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session6.json"
def title(): return ui("get name of front window")
def tabs(): return ui("get description of every radio button of tab group 1 of front window").split(", ")
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def menu_on(row_name, item):
    i = rows().index(row_name) + 1
    x, y = map(int, ui(f"get position of row {i} of {OUTLINE}").split(", "))
    front(); sh(f"{E}/click", str(x + 60), str(y + 12), "right"); time.sleep(0.5)
    ui(f'click menu item "{item}" of menu 1 of {OUTLINE}'); time.sleep(0.6)
def answer(name): keys(name); key_code(36); time.sleep(0.6)  # type into the name sheet, press Return

F = f"{E}/ops"
for path, text in {"docs/a.md": "# a", "b.md": "# b"}.items():
    os.makedirs(os.path.dirname(f"{F}/{path}"), exist_ok=True); open(f"{F}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, F, f"{F}/docs/a.md"); time.sleep(0.8)

menu_on("a.md", "Rename...")
answer("renamed")  # the name before ".md" starts selected, like Finder
check("F26 Rename renames the file on disk", lambda: os.path.exists(f"{F}/docs/renamed.md") and not os.path.exists(f"{F}/docs/a.md"), lambda: os.listdir(f"{F}/docs"))
check("F26 the open tab follows the renamed file", lambda: tabs() == ["renamed.md"] and title() == "docs/renamed.md - ops", lambda: (tabs(), title()))

menu_on("docs", "New File...")
answer("new")
check("F26 New File creates an empty file in the clicked folder", lambda: open(f"{F}/docs/new.md").read() == "" if os.path.exists(f"{F}/docs/new.md") else False, lambda: os.listdir(f"{F}/docs"))
check("F26 the new file opens in a tab", lambda: title() == "docs/new.md - ops", lambda: title())

menu_on("docs", "Rename...")
answer("notes")
check("F26 renaming a folder moves the tabs of files inside it", lambda: title() == "notes/new.md - ops", lambda: title())

keys("draft")  # unsaved changes in new.md
menu_on("new.md", "Move to Trash")
check("F26 Move to Trash removes the file", lambda: not os.path.exists(f"{F}/notes/new.md"), lambda: os.listdir(f"{F}/notes"))
check("F26 a trashed file with unsaved changes keeps its tab, marked deleted", lambda: "new.md (deleted)" in tabs(), lambda: tabs())
keys("s", "command down")
check("F26 saving a deleted file recreates it", lambda: os.path.exists(f"{F}/notes/new.md") and "new.md" in tabs(), lambda: tabs())

menu_on("renamed.md", "Move to Trash")
check("F26 a trashed file without unsaved changes closes its tab", lambda: tabs() == ["new.md"], lambda: tabs())

open(f"{F}/c.md", "w").write("# c"); sh(CLI, f"{F}/c.md"); time.sleep(0.8)
key_code(120)  # F2
answer("c2")
check("F2 renames the active file", lambda: os.path.exists(f"{F}/c2.md") and title() == "c2.md - ops", lambda: (os.listdir(F), title()))
front(); ui('click menu item "Delete File" of menu "File" of menu bar 1'); time.sleep(0.6)
check("File > Delete File trashes the active file and closes its tab", lambda: not os.path.exists(f"{F}/c2.md") and "c2.md" not in tabs(), lambda: tabs())

sh(CLI, "--quit"); time.sleep(0.8)
finish()
