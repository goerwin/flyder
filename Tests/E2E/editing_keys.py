"""End-to-end check of what the editor needs the app or the real screen for: find and replace (the
find bar), cutting and copying a line (the real clipboard), keeping the caret in view while it
moves, and no leftover selection drawn. Everything else the editor does is in its package's tests
(see docs/UI_TESTS.md).
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session-keys.json")
code = key_code
EDITOR = "text area 1 of scroll area 1 of front window"
PATH = f"{E}/keys.txt"
def selection():
    # AppleScript reports {start + 1, end}.
    start, end = map(int, ui(f'get value of attribute "AXSelectedTextRange" of {EDITOR}').split(", "))
    return (start - 1, end - start + 1)
def text(): keys("s", "command down"); time.sleep(0.2); return open(PATH).read()
def load(content):
    open(PATH, "w").write(content)
    wait_until(lambda: ui(f"get value of {EDITOR}") == content)  # reloads from disk (F23)
    code(125, "command down")  # end of the text
UP, DOWN = 126, 125

open(PATH, "w").write("")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(PATH); wait_launched()

load("cat cat dog")
keys("f", "command down, option down")
# The find bar's fields (find, then replace) sit in the editor's scroll area. Click them like a
# user: Tab goes to a button when the Mac's Full Keyboard Access is on.
def click_on(element):
    x, y = map(int, ui(f"get position of ({element})").split(", ")); w, h = map(int, ui(f"get size of ({element})").split(", "))
    front(); sh(f"{E}/click", str(x + w // 2), str(y + h // 2)); time.sleep(0.3)
for field, value in [(1, "cat"), (2, "cow")]:
    click_on(f"text field {field} of scroll area 1 of front window"); keys("a", "command down"); keys(value)
click_on('first button of group 2 of scroll area 1 of front window whose description is "All"')
check("Cmd+Option+F replaces in the file, like VS Code", lambda: text() == "cow cow dog", lambda: text())

code(53)  # close the replace bar so keys reach the editor
def clipboard(): return subprocess.run(["pbpaste"], capture_output=True, text=True).stdout
saved_clipboard = clipboard()
load("one\ntwo")
code(126, "command down"); code(124)  # on "one", after its first letter
keys("c", "command down"); keys("v", "command down")
check("Cmd+C with nothing selected copies the line, and Cmd+V pastes it above, like VS Code",
      lambda: text() == "one\none\ntwo" and selection() == (5, 0), lambda: (text(), selection()))
keys("x", "command down")
check("Cmd+X with nothing selected cuts the line", lambda: text() == "one\ntwo" and clipboard() == "one\n", lambda: (text(), clipboard()))
subprocess.run(["pbcopy"], input=saved_clipboard, text=True)

LINES = "".join(f"line {i}\n" for i in range(300))
load(LINES)
def place(offset):
    """Points between the caret's line at `offset` and the editor's top and bottom, and the line height."""
    front(); return tuple(map(int, sh(f"{E}/caret_place", str(offset)).split("\t")))
code(126, "command down")
for _ in range(40): code(125, "shift down")
def head(): return sum(selection())
check("Moving the caret down keeps 5 lines in view below it, like Cursor",
      lambda: head() == LINES.index("line 40") and place(head())[1] >= 4 * place(head())[2], lambda: (head(), place(head())))
for _ in range(30): code(126, "shift down")  # up to line 10, past the top of the view
check("Moving it up keeps lines in view above it",
      lambda: head() == LINES.index("line 10") and place(head())[0] >= 3 * place(head())[2], lambda: (head(), place(head())))
code(125, "command down")
check("Cmd+Down scrolls to the end", lambda: selection()[0] == len(LINES) and place(selection()[0])[1] >= 0, lambda: (selection(), place(selection()[0])))
code(126, "command down")
check("Cmd+Up scrolls back to the top", lambda: selection() == (0, 0) and place(0)[0] < place(0)[2], lambda: place(0))

# Needs the real screen: drawing offscreen always redraws everything.
AREA = "scroll area 1 of front window"
def tinted():
    """Percent of the editor tinted like the selection (a shade of the accent)."""
    x, y = map(int, ui(f"get position of {AREA}").split(", ")); w, h = map(int, ui(f"get size of {AREA}").split(", "))
    pixel = screen(x, y, w, h)
    spots = [pixel(px, py) for py in range(0, h, 4) for px in range(0, w, 4)]
    return round(100 * sum(1 for r, g, b in spots if b - r > 40) / len(spots), 1)
load("".join(f"line {i:03} some words here to select and see\n" for i in range(300)))
code(126, "command down"); time.sleep(0.4)
for select, collapse, back, name in [(DOWN, UP, DOWN, "Cmd+Shift+Down, then Up"), (UP, DOWN, UP, "Cmd+Shift+Up, then Down")]:
    code(select, "command down, shift down"); time.sleep(0.4)
    selected = tinted()
    code(collapse); time.sleep(0.4)
    here = tinted()
    code(back, "command down"); time.sleep(0.4)  # back where the selection was drawn
    check(f"{name} leaves no selection drawn anywhere", lambda: selected > 4 and here == 0 and tinted() == 0, lambda: (selected, here, tinted()))

# Holding Page Down / Page Up keeps the caret at its place on screen, also in a zoomed window,
# where TextKit 2 moves the view more while it lays out the text coming into view.
load("".join(f"line {i:03} " + ("long words that wrap across the editor's width " * 5 if i % 7 == 0 else "short") + "\n" for i in range(2000)))
keys("=", "command down, option down"); keys("=", "command down, option down"); time.sleep(1.5)  # window zoom 120%
code(126, "command down"); time.sleep(0.5)
def caret_on_screen():
    """Where the caret is in the view: 0 at its top, 1 at its bottom. (Read once the view has
    settled: Accessibility's visible range lags while it scrolls.)"""
    a, b = map(int, ui(f'get value of attribute "AXVisibleCharacterRange" of {EDITOR}').split(", "))
    start, length = selection()
    return round((start + length - (a - 1)) / max(b - a + 1, 1), 2)
def head(): start, length = selection(); return start + length
for name, key, shift in [("Page Down", 121, False), ("Shift+Page Down", 121, True), ("Page Up", 116, False)]:
    if not shift: code(124 if key == 121 else 123)  # no selection
    before = head()
    hold_key(key, 12, shift); time.sleep(1)  # 12 pages: never as far as the text's end
    check(f"Holding {name} moves the caret by pages in a zoomed window", lambda: head() > before if key == 121 else head() < before, lambda: (before, selection()))
    check(f"...keeping it at its place on screen, near the top", lambda: 0 <= caret_on_screen() < 0.15, caret_on_screen)
keys("0", "command down, option down"); time.sleep(1.5)

# The find bar's first time in a tab: AppKit doesn't move the text down from under it by itself.
open(f"{E}/long.md", "w").write("# Title\n" + "".join(f"line {i}\n" for i in range(100)))
sh(CLI, f"{E}/long.md"); wait_until(lambda: "long.md" in title())
keys("f", "command down")
def first_line_shown():
    """Whether the first line ("# Title", in the accent) is drawn just below the find bar."""
    field = "text field 1 of scroll area 1 of front window"
    x, y = map(int, ui(f"get position of {field}").split(", ")); h = int(ui(f"get size of {field}").split(", ")[1])
    # Past the field's focus ring, and right of the caret at the line's start.
    pixel = screen(x + 25, y + h + 8, 150, 30)
    return sum(b - r > 60 for r, g, b in (pixel(px, py) for py in range(30) for px in range(150))) > 20
check("The find bar pushes the text down instead of covering the first line", first_line_shown)
code(53); keys("w", "command down")

# After pasting a long block into Markdown, Cmd+Up and Cmd+Down reach the very top and end:
# TextKit 2 moves the view while it lays out the pasted text, and the scroll used to stop short.
open(f"{E}/pasted.md", "w").write("# Pasted\n")
sh(CLI, f"{E}/pasted.md"); wait_until(lambda: "pasted.md" in title())
saved_clipboard = clipboard()
subprocess.run(["pbcopy"], input="".join(f"line {i:04} " + ("long words that wrap across the editor's width " * 6 if i % 5 == 0 else "short") + "\n" for i in range(3000)), text=True)
keys("v", "command down"); time.sleep(1); code(126, "command down"); time.sleep(1); code(125, "command down"); time.sleep(1)
keys("v", "command down"); time.sleep(1)
code(126, "command down")
check("After a long paste, Cmd+Up scrolls all the way to the top", lambda: selection() == (0, 0) and -place(0)[2] < place(0)[0] < 0, lambda: place(0))
code(125, "command down")
check("...and Cmd+Down all the way to the end", lambda: place(selection()[0])[1] >= 0, lambda: place(selection()[0]))
subprocess.run(["pbcopy"], input=saved_clipboard, text=True)
keys("z", "command down"); keys("z", "command down"); keys("w", "command down")

finish()
