"""End-to-end check of files that aren't text (images, binaries): they open in a tab that says
"No preview available" instead of an error, and are never written.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session-unsupported.json")
def title(): return ui("get name of front window")
def placeholder(): return ui('exists (first static text of front window whose value is "No preview available")') == "true"
def alerts(): return ui('count (every window whose subrole is "AXDialog")') + "/" + ui("count sheets of front window")
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def click_row(name):
    i = rows().index(name) + 1
    x, y = map(int, ui(f"get position of row {i} of {OUTLINE}").split(", "))
    ui("set frontmost to true"); sh(f"{E}/click", str(x + 60), str(y + 12)); time.sleep(0.6)

P = f"{E}/unsupported"
os.makedirs(P, exist_ok=True)
PNG = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" + bytes(range(256)) * 4
open(f"{P}/photo.png", "wb").write(PNG)
open(f"{P}/latin1.txt", "wb").write("caf\xe9".encode("latin-1"))
open(f"{P}/notes.md", "w").write("# notes")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(); wait_launched()

sh(CLI, P, f"{P}/photo.png")
check("an image opens in a tab, not an error", lambda: title().startswith("photo.png") and alerts() == "0/0", lambda: f"{title()} {alerts()}")
check("the tab says No preview available", lambda: placeholder())
keys("p", "command down"); keys(":3")
def palette(): return ui("get value of static text 1 of every UI element of every row of table 1 of last scroll area of front window")
check("Cmd+P doesn't offer going to a line in it", lambda: ui('exists (first static text of front window whose value is "No results")') == "true" and "Go to line" not in palette(), palette)
key_code(53)
check("it offers to open the file in its default app", lambda: ui('exists (first button of front window whose title is "Open in Default App")') == "true")

click_row("latin1.txt")
check("a non-UTF-8 file also shows the placeholder", lambda: title().startswith("latin1.txt") and placeholder() and alerts() == "0/0", lambda: f"{title()} {alerts()}")
click_row("notes.md")
check("a text file still opens in the editor", lambda: title().startswith("notes.md") and not placeholder(), lambda: title())

keys("1", "command down")
keys("s", "command down")
close_app()
check("the image is never written", lambda: open(f"{P}/photo.png", "rb").read() == PNG)

open_app(); wait_launched()
sh(CLI, P); time.sleep(0.8)
keys("1", "command down")
check("a restored image tab shows the placeholder again", lambda: title().startswith("photo.png") and placeholder(), lambda: title())
keys("w", "command down")
check("Cmd+W closes it", lambda: not title().startswith("photo.png"), lambda: title())

finish()
