"""End-to-end check: opening Flyder with paths shows only those, and files' unsaved edits come
back whenever the file is opened again (F2, F3, F4). Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session8.json")
def titles(): return sorted(t for t in ui('get name of every window whose subrole is "AXStandardWindow"').split(", ") if t)
def texts(): return ui('get value of every text area of every scroll area of every window')
def dont_save():
    wait_until(lambda: ui('count sheets of front window') == "1")
    ui('click button "Don\'t Save" of sheet 1 of front window')
    wait_until(lambda: "edit-in-one" not in texts())  # its window closes once the sheet is gone

H = f"{E}/hidden"
for path, text in {"one/a.md": "# a\n", "two/b.md": "# b\n", "three/c.md": "# c\n"}.items():
    os.makedirs(os.path.dirname(f"{H}/{path}"), exist_ok=True); open(f"{H}/{path}", "w").write(text)
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(f"{H}/one/a.md"); wait_launched()
keys("edit-in-one ")
sh(CLI, f"{H}/two", f"{H}/two/b.md"); time.sleep(0.8)
keys("edit-in-two ")
keys("n", "command down"); time.sleep(0.5)
keys("untitled-draft ")
check("three windows with unsaved edits", lambda: len(titles()) == 3 and all(t in texts() for t in ["edit-in-one", "edit-in-two", "untitled-draft"]), lambda: titles())

keys("q", "command down")
check("F4 Cmd+Q hides every window", lambda: titles() == [], lambda: titles())
sh(CLI, f"{H}/three", f"{H}/three/c.md")
check("F3 opening a folder while hidden shows only it, plus the window with unsaved untitled text",
      lambda: len(titles()) == 2 and "untitled-draft" in texts() and "edit-in-one" not in texts(), lambda: (titles(), texts()))
sh(CLI, f"{H}/one/a.md")
check("F2 a file opened again comes back with its unsaved edits", lambda: "edit-in-one" in texts(), lambda: texts())
keys("w", "command down"); dont_save()
sh(CLI, f"{H}/one/a.md")
check("F2 after Don't Save, opening the file again shows it as on disk", lambda: "# a" in texts() and "edit-in-one" not in texts(), lambda: texts())

close_app()
open_app(f"{H}/two"); wait_launched()
check("F3 launching with a folder opens only it, plus the window with unsaved untitled text",
      lambda: len(titles()) == 2 and "untitled-draft" in texts() and "edit-in-two" not in texts(), lambda: (titles(), texts()))
sh(CLI, f"{H}/two/b.md")
check("F2 the file's unsaved edits survive a full quit", lambda: "edit-in-two" in texts(), lambda: texts())
before = titles()

close_app()
open_app(); wait_launched()
check("F3 launching without paths restores the last session", lambda: titles() == before and "edit-in-two" in texts(), lambda: (titles(), before))
check("F2 files on disk are unchanged", lambda: all(open(f"{H}/{p}").read() == f"# {p[-4]}\n" for p in ["one/a.md", "two/b.md"]))
finish()
