"""End-to-end check of files that aren't text (images, binaries): they open in a tab that says
"No preview available" instead of an error, and are never written.
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/click>."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session-unsupported.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def osa(s): return sh("osascript", "-e", s)
def ui(s): return osa(f'tell application "System Events" to tell process "Flyder" to {s}')
def keys(k, mods=""):
    ui("set frontmost to true")
    osa(f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.5)
def title(): return ui("get name of front window")
def placeholder(): return ui('exists (first static text of front window whose value is "No preview available")') == "true"
def alerts(): return ui('count (every window whose subrole is "AXDialog")') + "/" + ui("count sheets of front window")
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def click_row(name):
    i = rows().index(name) + 1
    x, y = map(int, ui(f"get position of row {i} of {OUTLINE}").split(", "))
    ui("set frontmost to true"); sh(f"{E}/click", str(x + 60), str(y + 12)); time.sleep(0.6)
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

P = f"{E}/unsupported"
os.makedirs(P, exist_ok=True)
PNG = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR" + bytes(range(256)) * 4
open(f"{P}/photo.png", "wb").write(PNG)
open(f"{P}/latin1.txt", "wb").write("caf\xe9".encode("latin-1"))
open(f"{P}/notes.md", "w").write("# notes")
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)

sh(CLI, P, f"{P}/photo.png"); time.sleep(1.0)
check("an image opens in a tab, not an error", title().startswith("photo.png") and alerts() == "0/0", f"{title()} {alerts()}")
check("the tab says No preview available", placeholder())
check("it offers to open the file in its default app", ui('exists (first button of front window whose title is "Open in Default App")') == "true")

click_row("latin1.txt")
check("a non-UTF-8 file also shows the placeholder", title().startswith("latin1.txt") and placeholder() and alerts() == "0/0", f"{title()} {alerts()}")
click_row("notes.md")
check("a text file still opens in the editor", title().startswith("notes.md") and not placeholder(), title())

keys("1", "command down")
keys("s", "command down")
sh(CLI, "--quit"); time.sleep(1.0)
check("the image is never written", open(f"{P}/photo.png", "rb").read() == PNG)

sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P); time.sleep(0.8)
keys("1", "command down")
check("a restored image tab shows the placeholder again", title().startswith("photo.png") and placeholder(), title())
keys("w", "command down")
check("Cmd+W closes it", not title().startswith("photo.png"), title())

sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
