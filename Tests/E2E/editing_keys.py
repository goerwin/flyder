"""End-to-end check of editing keys that follow VS Code: word moves, word delete, Home / End.
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session-keys.json"
def code(c, mods=""):
    front(); osa(f'tell application "System Events" to key code {c}' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.25)
EDITOR = "text area 1 of scroll area 1 of front window"
PATH = f"{E}/keys.txt"
def selection():
    # AppleScript reports {start + 1, end}.
    start, end = map(int, ui(f'get value of attribute "AXSelectedTextRange" of {EDITOR}').split(", "))
    return (start - 1, end - start + 1)
def text(): keys("s", "command down"); time.sleep(0.2); return open(PATH).read()
def load(content):
    open(PATH, "w").write(content); time.sleep(1.0)  # reloads from disk (F23)
    code(125, "command down")  # end of the text
LEFT, RIGHT, DELETE, HOME, END = 123, 124, 51, 115, 119

open(PATH, "w").write("")
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", PATH); time.sleep(1.5)

load("see [link](url) x")
stops = []
for _ in range(7): code(LEFT, "option down"); stops.append(selection()[0])
check("Option+Left stops at brackets too, like VS Code", lambda: stops == [16, 14, 11, 9, 5, 4, 0], lambda: stops)
stops = []
for _ in range(7): code(RIGHT, "option down"); stops.append(selection()[0])
check("Option+Right stops at word and bracket ends", lambda: stops == [3, 5, 9, 11, 14, 15, 17], lambda: stops)

code(LEFT, "option down, shift down"); code(LEFT, "option down, shift down")
check("Option+Shift+Left selects by the same stops", lambda: selection() == (14, 3), lambda: selection())
code(RIGHT, "option down, shift down")
check("Option+Shift+Right shrinks the selection from its moving end", lambda: selection() == (15, 2), lambda: selection())

load("foo(bar) baz")
code(DELETE, "option down"); code(DELETE, "option down")
check("Option+Delete deletes words and bracket runs", lambda: text() == "foo(bar", lambda: text())
keys("z", "command down")
check("each word delete is its own undo step", lambda: text() == "foo(bar) ", lambda: text())

load("one\n    two three")
code(HOME)
check("Home goes to the line start", lambda: selection() == (4, 0), lambda: selection())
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
load("".join(f"line {i}\n" for i in range(300)))
code(126, "command down")  # start of the text
code(PAGE_DOWN)
after_down = selection()
check("Page Down moves the caret a page down, like VS Code", lambda: after_down[0] > 100 and after_down[1] == 0, lambda: after_down)
code(PAGE_UP)
check("Page Up moves it back up", lambda: selection() == (0, 0), lambda: selection())
code(PAGE_DOWN, "shift down")
check("Shift+Page Down selects a page", lambda: selection()[0] == 0 and selection()[1] > 100, lambda: selection())

sh(CLI, "--quit"); time.sleep(0.8)
finish()
