"""End-to-end check of editing keys that follow VS Code: word moves, word delete, Home / End.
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
LEFT, RIGHT, DELETE, HOME, END = 123, 124, 51, 115, 119

open(PATH, "w").write("")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(PATH); wait_launched()

load("see [link](url) x")
stops = []
for _ in range(6): code(LEFT, "option down"); stops.append(selection()[0])
check("Option+Left stops at word starts and bracket runs, skipping a lone bracket after a word, like VS Code", lambda: stops == [16, 11, 9, 5, 4, 0], lambda: stops)
stops = []
for _ in range(6): code(RIGHT, "option down"); stops.append(selection()[0])
check("Option+Right stops at word and bracket ends, skipping a lone bracket before a word", lambda: stops == [3, 9, 11, 14, 15, 17], lambda: stops)

code(LEFT, "option down, shift down"); code(LEFT, "option down, shift down")
check("Option+Shift+Left selects by the same stops", lambda: selection() == (11, 6), lambda: selection())
code(RIGHT, "option down, shift down")
check("Option+Shift+Right shrinks the selection from its moving end", lambda: selection() == (14, 3), lambda: selection())

load("foo(bar) baz")
code(DELETE, "option down"); code(DELETE, "option down")
check("Option+Delete deletes words and bracket runs", lambda: text() == "foo(bar", lambda: text())
keys("z", "command down")
check("each word delete is its own undo step", lambda: text() == "foo(bar) ", lambda: text())

load("one\n    two three")
code(HOME)
check("Home goes to the first non-blank character, like VS Code", lambda: selection() == (8, 0), lambda: selection())
code(HOME)
check("Home again goes to the line start", lambda: selection() == (4, 0), lambda: selection())
code(END, "shift down")
check("Shift+End selects to the line end", lambda: selection() == (4, 13), lambda: selection())

TAB, RETURN, UP, DOWN = 48, 36, 126, 125
load("a\nb")
keys("a", "command down"); code(TAB)
check("Tab with several lines selected indents them", lambda: text() == "    a\n    b", lambda: text())
code(TAB, "shift down")
check("Shift+Tab outdents them", lambda: text() == "a\nb", lambda: text())
code(UP, "command down"); code(TAB)
check("Tab without a selection inserts one indentation level (spaces by default)", lambda: text() == "    a\nb", lambda: text())
load("\tx\ny")
keys("]", "command down")
check("Cmd+] indents with tabs in a tab-indented file", lambda: text() == "\tx\n\ty", lambda: text())
keys("[", "command down"); keys("[", "command down")
check("Cmd+[ outdents, stopping at the line start", lambda: text() == "\tx\ny", lambda: text())

load("one\ntwo\nthree")
code(UP); keys("k", "command down, shift down")
check("Cmd+Shift+K deletes the line", lambda: text() == "one\nthree", lambda: text())
code(DOWN, "option down, shift down")
check("Option+Shift+Down copies the line down", lambda: text() == "one\nthree\nthree", lambda: text())
code(UP, "option down, shift down")
check("Option+Shift+Up copies the line up", lambda: text() == "one\nthree\nthree\nthree", lambda: text())
code(UP, "command down"); keys("l", "command down"); keys("l", "command down")
check("Cmd+L selects the line, then the next one", lambda: selection() == (0, 10), lambda: selection())

load("  - item\nend")
code(UP); code(RETURN, "command down"); keys("x")
check("Cmd+Enter inserts an indented line below", lambda: text() == "  - item\n  x\nend", lambda: text())
code(RETURN, "command down, shift down"); keys("y")
check("Cmd+Shift+Enter inserts an indented line above", lambda: text() == "  - item\n  y\n  x\nend", lambda: text())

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

PAGE_DOWN, PAGE_UP = 121, 116
code(53)  # close the replace bar so keys reach the editor
# Cursor Undo / Redo step through earlier carets and selections, not edits, like VS Code.
load("one two three")
code(126, "command down")
code(RIGHT, "option down"); code(RIGHT, "option down"); code(END, "shift down")  # carets 3, 7, then 7-13 selected
keys("u", "command down")
check("Cmd+U goes back to the previous caret", lambda: selection() == (7, 0), selection)
keys("u", "command down")
check("and again to the one before", lambda: selection() == (3, 0), selection)
keys("u", "command down, shift down"); keys("u", "command down, shift down")
check("Cmd+Shift+U goes forward again, up to the selection", lambda: selection() == (7, 6), selection)
keys("X")
keys("u", "command down")
check("typing isn't a step: Cmd+U goes to the caret before the selection, and keeps the text",
      lambda: selection() == (7, 0) and text() == "one twoX", lambda: (selection(), text()))

LINES = "".join(f"line {i}\n" for i in range(300))
load(LINES)
code(126, "command down")  # start of the text
code(PAGE_DOWN)
check("Page Down moves the caret a page down, like VS Code", lambda: selection()[0] > 100 and selection()[1] == 0, selection)
code(PAGE_UP)
check("Page Up moves it back up", lambda: selection() == (0, 0), lambda: selection())
code(PAGE_DOWN, "shift down")
check("Shift+Page Down selects a page", lambda: selection()[0] == 0 and selection()[1] > 100, lambda: selection())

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

finish()
