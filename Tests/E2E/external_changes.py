"""End-to-end check of changes made outside Flyder (F23): files edited, renamed or deleted,
and the root folder renamed or moved to the Trash, the way Finder, git or a terminal do it.
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, shutil, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session10.json"
def write(path, text): open(path, "w").write(text); time.sleep(1.0)  # the watcher groups changes for 0.15s
def read(path): return open(path).read() if os.path.exists(path) else None
def title(): return ui("get name of front window")
def tab_titles(): return ui("get description of every radio button of tab group 1 of front window").split(", ")
def labels(): return ui("get description of every UI element of front window")
def editor_text():
    """The active editor's text (accessibility drops a final newline)."""
    # The editor's scroll area position depends on whether the sidebar is shown.
    for i in range(1, 5):
        value = ui(f"get value of text area 1 of scroll area {i} of front window")
        if value and not value.startswith("execution error"): return value
    return None
def press(button): ui(f'click button "{button}" of (first group of front window whose description contains "changed on disk")'); time.sleep(0.5)

P = f"{E}/proj"
for path, text in {"a.md": "# a\n", "b.md": "# b\n", "docs/c.md": "# c\n"}.items():
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P, f"{P}/a.md", f"{P}/b.md", f"{P}/docs/c.md"); time.sleep(1.0)

write(f"{P}/docs/c.md", "# c, edited elsewhere\n")
check("F23 a clean tab reloads when its file changes on disk", lambda: editor_text() == "# c, edited elsewhere", lambda: editor_text())

keys("2", "command down"); keys("mine ")
write(f"{P}/b.md", "# b, edited elsewhere\n")
check("F23 a tab with unsaved changes asks instead of reloading", lambda: "changed on disk" in labels() and "mine" in editor_text(), lambda: editor_text())
press("Keep Mine")
check("F23 Keep Mine keeps the unsaved text", lambda: "changed on disk" not in labels() and editor_text().startswith("mine "), lambda: editor_text())
write(f"{P}/b.md", "# b, edited again\n")
press("Reload")
# Reloading keeps the cursor where it was, so later typing lands mid-text.
check("F23 Reload shows the file from disk", lambda: editor_text() == "# b, edited again" and "changed on disk" not in labels(), lambda: editor_text())

os.rename(f"{P}/a.md", f"{P}/renamed.md"); time.sleep(1.0)
check("F23 a tab follows its file when renamed outside Flyder", lambda: tab_titles()[0] == "renamed.md", lambda: tab_titles())

os.remove(f"{P}/docs/c.md"); time.sleep(1.0)
check("F23 a deleted file keeps its tab, marked deleted", lambda: "c.md (deleted)" in tab_titles(), lambda: tab_titles())
keys("3", "command down"); keys("s", "command down")
check("F23 saving a deleted file recreates it", lambda: read(f"{P}/docs/c.md") == "# c, edited elsewhere\n" and "c.md" in tab_titles(), lambda: tab_titles())

keys("2", "command down"); keys("unsaved ")
os.rename(P, f"{E}/proj2"); P = f"{E}/proj2"; time.sleep(1.0)
check("F23 the window follows its renamed folder", lambda: title() == "b.md - proj2" and "Folder proj2" in labels(), lambda: (title(), labels()))
keys("s", "command down")
check("F23 after the folder is renamed, saving writes into it", lambda: "unsaved" in read(f"{P}/b.md"), lambda: read(f"{P}/b.md"))

os.symlink(f"{P}/b.md", f"{E}/link.md")
sh(CLI, f"{E}/link.md"); time.sleep(0.8)
check("F9 a file opened through a symlink focuses its existing tab", lambda: len(tab_titles()) == 3 and title() == "b.md - proj2", lambda: (tab_titles(), title()))

keys("q", "command down"); time.sleep(0.5)
open(f"{P}/renamed.md", "w").write("# changed while hidden\n"); time.sleep(0.5)
sh(CLI); time.sleep(1.0); keys("1", "command down")
check("F23 changes made while Flyder was hidden show up when it's shown again", lambda: editor_text() == "# changed while hidden", lambda: editor_text())

keys("2", "command down"); keys("kept ")
os.makedirs(f"{E}/.Trash", exist_ok=True); os.rename(P, f"{E}/.Trash/proj2"); time.sleep(1.0)
check("F23 a folder moved to the Trash: the sidebar says so", lambda: "This folder was deleted" in ui("get value of every static text of front window"), lambda: ui("get value of every static text of front window"))
check("F23 ...and unsaved text is kept", lambda: "kept" in editor_text(), lambda: editor_text())
keys("s", "command down"); time.sleep(0.5)
sheet = ui("get value of every static text of sheet 1 of front window")
check("F23 saving explains the folder is gone and offers Save As", lambda: "Can't save" in sheet and "no longer exists" in sheet, lambda: sheet)
ui('click button "Cancel" of sheet 1 of front window'); time.sleep(0.3)

sh(CLI, "--quit"); time.sleep(1.0)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
check("F23 on launch, a window whose folder is gone opens in the same state", lambda: "This folder was deleted" in ui("get value of every static text of front window") and "kept" in editor_text(), lambda: (title(), editor_text()))

sh(CLI, "--quit"); time.sleep(0.8)
shutil.rmtree(f"{E}/.Trash", ignore_errors=True)
finish()
