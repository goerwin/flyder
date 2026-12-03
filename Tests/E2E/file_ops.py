"""End-to-end check of the sidebar's New File / Rename / Move to Trash (F26), with real clicks.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>."""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session6.json")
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
SHEET = "sheet 1 of front window"
def sheet_text(): return ui(f"get value of every static text of {SHEET}") if ui(f"exists {SHEET}") == "true" else ""
def press(button): ui(f'click button "{button}" of {SHEET}'); time.sleep(0.6)
def file_menu(item): front(); ui(f'click menu item "{item}" of menu "File" of menu bar 1'); time.sleep(0.6)
def history_paths():
    """The files with a history (kept next to the suite's session)."""
    folder = os.path.join(os.path.dirname(SESSION), "History")
    found = []
    for entry in os.listdir(folder) if os.path.isdir(folder) else []:
        index = os.path.join(folder, entry, "history.json")
        if os.path.exists(index): found.append(json.load(open(index))["path"])
    return found

F = f"{E}/ops"
for path, text in {"docs/a.md": "# a", "b.md": "# b"}.items():
    os.makedirs(os.path.dirname(f"{F}/{path}"), exist_ok=True); open(f"{F}/{path}", "w").write(text)
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(); wait_launched()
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
check("F26 Move to Trash asks first", lambda: 'Move "new.md" to the Trash?' in sheet_text(), sheet_text)
press("Cancel")
check("F26 ...and Cancel keeps the file", lambda: os.path.exists(f"{F}/notes/new.md"), lambda: os.listdir(f"{F}/notes"))
menu_on("new.md", "Move to Trash"); key_code(36); time.sleep(0.6)
check("F26 ...Return doesn't delete (no default button)", lambda: os.path.exists(f"{F}/notes/new.md") and sheet_text() != "", lambda: (os.listdir(f"{F}/notes"), sheet_text()))
key_code(53); time.sleep(0.6)
check("F26 ...and Escape cancels", lambda: sheet_text() == "" and os.path.exists(f"{F}/notes/new.md"), sheet_text)
menu_on("new.md", "Move to Trash"); keys("d", "command down"); time.sleep(0.6)  # like Finder's Delete
check("F26 Move to Trash removes the file", lambda: not os.path.exists(f"{F}/notes/new.md"), lambda: os.listdir(f"{F}/notes"))
check("F26 a trashed file with unsaved changes keeps its tab, marked deleted", lambda: "new.md (deleted)" in tabs(), lambda: tabs())
keys("s", "command down")
check("F26 saving a deleted file recreates it", lambda: os.path.exists(f"{F}/notes/new.md") and "new.md" in tabs(), lambda: tabs())

wait_until(lambda: "new.md" in rows())  # its row comes back; wait, so rows don't shift under the click
menu_on("renamed.md", "Move to Trash"); press("Move to Trash")
check("F26 a trashed file without unsaved changes closes its tab", lambda: tabs() == ["new.md"], lambda: tabs())

open(f"{F}/c.md", "w").write("# c"); sh(CLI, f"{F}/c.md"); time.sleep(0.8)
keys("x"); keys("s", "command down"); wait_until(lambda: open(f"{F}/c.md").read() != "# c")
C_TEXT = open(f"{F}/c.md").read()
check("History keeps versions of a saved file", lambda: any(p.endswith("/ops/c.md") for p in history_paths()), history_paths)
key_code(120)  # F2
answer("c2")
check("F2 renames the active file", lambda: os.path.exists(f"{F}/c2.md") and title() == "c2.md - ops", lambda: (os.listdir(F), title()))
check("History follows a renamed file", lambda: any(p.endswith("/ops/c2.md") for p in history_paths()) and not any(p.endswith("/ops/c.md") for p in history_paths()), history_paths)

# Move File: edit the full path, so files go anywhere from the keyboard.
def path_field(): return ui(f"get value of text field 1 of {SHEET}")
def move_to(path): file_menu("Move File..."); keys("a", "command down"); keys(path); key_code(36); time.sleep(0.8)
file_menu("Move File...")
check("F26 Move File shows the file's full path", lambda: path_field().endswith("/ops/c2.md") and path_field().startswith(("/", "~")), path_field)
press("Cancel")
move_to(f"{E}/moved/deep/c3.md")
check("F26 Move File moves outside the folder, creating missing folders", lambda: os.path.exists(f"{E}/moved/deep/c3.md") and not os.path.exists(f"{F}/c2.md"), lambda: os.listdir(E))
check("F26 the tab follows a file moved outside the folder (full path in the title)", lambda: title().endswith("/moved/deep/c3.md - ops"), title)
check("History follows a moved file", lambda: any(p.endswith("/moved/deep/c3.md") for p in history_paths()), history_paths)
move_to(f"{F}/notes")
check("F26 a folder's path moves the file inside it, like mv", lambda: os.path.exists(f"{F}/notes/c3.md") and title() == "notes/c3.md - ops", lambda: (os.listdir(f"{F}/notes"), title()))
open(f"{F}/notes/taken.md", "w").write("old")
move_to("taken.md")  # relative to the file's folder
check("F26 moving onto an existing file asks before replacing it", lambda: 'Replace "taken.md"?' in sheet_text(), sheet_text)
press("Cancel")
check("F26 ...and Cancel leaves both files", lambda: open(f"{F}/notes/taken.md").read() == "old" and os.path.exists(f"{F}/notes/c3.md"), lambda: os.listdir(f"{F}/notes"))
move_to("taken.md"); keys("r", "command down"); time.sleep(0.6)  # Cmd+R presses Replace
check("F26 ...and Replace puts the file in its place", lambda: open(f"{F}/notes/taken.md").read() == C_TEXT and not os.path.exists(f"{F}/notes/c3.md") and title() == "notes/taken.md - ops", lambda: (os.listdir(f"{F}/notes"), title()))

def editor_text():
    for i in (1, 2, 3):
        value = ui(f"get value of text area 1 of scroll area {i} of front window")
        if value: return value
    return ""
file_menu("Show File History...")
key_code(36)  # Return picks the newest version that differs: the file before Flyder first saved it
check("Show File History restores a version into the editor, unsaved", lambda: editor_text() == "# c" and open(f"{F}/notes/taken.md").read() == C_TEXT, editor_text)
keys("z", "command down")
check("...and Cmd+Z undoes the restore", lambda: editor_text() == C_TEXT, editor_text)

file_menu("Delete File")
check("File > Delete File asks first", lambda: 'Move "taken.md" to the Trash?' in sheet_text(), sheet_text)
keys("d", "command down"); time.sleep(0.6)
check("File > Delete File trashes the active file and closes its tab", lambda: not os.path.exists(f"{F}/notes/taken.md") and "taken.md" not in tabs(), lambda: tabs())
file_menu("Restore Deleted File...")
key_code(36)  # the most recently saved deleted file comes first
check("Restore Deleted File writes its last version back and opens it", lambda: os.path.exists(f"{F}/notes/taken.md") and open(f"{F}/notes/taken.md").read() == C_TEXT and "taken.md" in tabs(), lambda: (os.listdir(f"{F}/notes"), tabs()))

finish()
