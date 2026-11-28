"""End-to-end check of the sidebar's New File / Rename / Move to Trash (F26), with real clicks.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session6.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s): return sh("osascript", "-e", f'tell application "System Events" to tell process "Flyder" to {s}')
def front(): ui("set frontmost to true"); time.sleep(0.2)
def keys(k, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.5)
def key_code(c): front(); sh("osascript", "-e", f'tell application "System Events" to key code {c}'); time.sleep(0.5)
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
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

F = f"{E}/ops"
for path, text in {"docs/a.md": "# a", "b.md": "# b"}.items():
    os.makedirs(os.path.dirname(f"{F}/{path}"), exist_ok=True); open(f"{F}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, F, f"{F}/docs/a.md"); time.sleep(0.8)

menu_on("a.md", "Rename...")
answer("renamed")  # the name before ".md" starts selected, like Finder
check("F26 Rename renames the file on disk", os.path.exists(f"{F}/docs/renamed.md") and not os.path.exists(f"{F}/docs/a.md"), os.listdir(f"{F}/docs"))
check("F26 the open tab follows the renamed file", tabs() == ["renamed.md"] and title() == "docs/renamed.md - ops", (tabs(), title()))

menu_on("docs", "New File...")
answer("new")
check("F26 New File creates an empty file in the clicked folder", open(f"{F}/docs/new.md").read() == "" if os.path.exists(f"{F}/docs/new.md") else False, os.listdir(f"{F}/docs"))
check("F26 the new file opens in a tab", title() == "docs/new.md - ops", title())

menu_on("docs", "Rename...")
answer("notes")
check("F26 renaming a folder moves the tabs of files inside it", title() == "notes/new.md - ops", title())

keys("draft")  # unsaved changes in new.md
menu_on("new.md", "Move to Trash")
check("F26 Move to Trash removes the file", not os.path.exists(f"{F}/notes/new.md"), os.listdir(f"{F}/notes"))
check("F26 a trashed file with unsaved changes keeps its tab, marked deleted", "new.md (deleted)" in tabs(), tabs())
keys("s", "command down")
check("F26 saving a deleted file recreates it", os.path.exists(f"{F}/notes/new.md") and "new.md" in tabs(), tabs())

menu_on("renamed.md", "Move to Trash")
check("F26 a trashed file without unsaved changes closes its tab", tabs() == ["new.md"], tabs())

open(f"{F}/c.md", "w").write("# c"); sh(CLI, f"{F}/c.md"); time.sleep(0.8)
key_code(120)  # F2
answer("c2")
check("F2 renames the active file", os.path.exists(f"{F}/c2.md") and title() == "c2.md - ops", (os.listdir(F), title()))
front(); ui('click menu item "Move File to Trash" of menu "File" of menu bar 1'); time.sleep(0.6)
check("File > Move File to Trash trashes the active file and closes its tab", not os.path.exists(f"{F}/c2.md") and "c2.md" not in tabs(), tabs())

sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
