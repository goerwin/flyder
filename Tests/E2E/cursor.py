"""End-to-end check of the caret and keyboard moves that follow VS Code on wrapped lines, and of
the caret drawn at a selection's moving end. Reads screen pixels to find the drawn caret.
Usage: python3 <script> <Flyder.app> <work dir>. Needs Accessibility and Screen Recording permission for the terminal."""
import os, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/cursor/session.json")
os.makedirs(f"{E}/cursor", exist_ok=True)
PATH = f"{E}/cursor/wrap.txt"
AREA = "scroll area 1 of front window"
EDITOR = f"text area 1 of {AREA}"
LEFT, RIGHT, UP, DOWN, DELETE, FORWARD_DELETE = 123, 124, 126, 125, 51, 117
PARAGRAPH = "  an indented paragraph that will certainly wrap in a narrow window because it has many words, more than fit on one line"
TRAILING = "trailing spaces" + " " * 60
WORDS = "see foo.bar](x)  getHTTPResponse_now"
TEXT = "\n".join([PARAGRAPH, "0123456789abcdef", "ab", "0123456789abcdef", TRAILING, WORDS, "one two", "three four"])
def offset(line, column=0): return sum(len(l) + 1 for l in TEXT.split("\n")[:line]) + column

def selection():
    start, end = map(int, ui(f'get value of attribute "AXSelectedTextRange" of {EDITOR}').split(", "))
    return (start - 1, end - start + 1)
def head(): return selection()[0]
def go(target):
    """Puts the caret at `target` one character at a time, from the text's start."""
    key_code(UP, "command down")
    if target: front(); osa(f'tell application "System Events" to repeat {target} times\nkey code {RIGHT}\nend repeat')
    wait_until(lambda: selection() == (target, 0))
def area():
    x, y = map(int, ui(f"get position of {AREA}").split(", ")); w, h = map(int, ui(f"get size of {AREA}").split(", "))
    return x, y, w, h
def caret():
    """(x, top) of the drawn caret in the editor, in points: the solid accent-colored bar. It's
    solid for a moment after each move, then blinks, so a few looks are taken."""
    x, y, w, h = area()
    for _ in range(4):
        pixel = screen(x, y, w, h)
        bar = [(px, py) for py in range(h) for px in range(0, w) if (lambda r, g, b: b - r > 90 and b > 150)(*pixel(px, py))]
        if bar: return min(p[0] for p in bar), min(p[1] for p in bar)
        time.sleep(0.2)
def top(target):
    """The top of the line AppKit lays `target` out on (a wrap point counts as the next line's start)."""
    front(); return int(sh(f"{E}/caret_place", str(target)).split("\t")[0])
def wrap_point(start, end):
    """The first offset in [start, end) on a lower line than `start`: where the first wrap is."""
    low, high, line = start + 1, end, top(start)
    while low < high:
        middle = (low + high) // 2
        if top(middle) > line: high = middle
        else: low = middle + 1
    return low

open(PATH, "w").write(TEXT)
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(PATH); wait_launched()
ui("set position of front window to {100, 100}"); ui("set size of front window to {420, 600}"); time.sleep(0.6)

end = len(PARAGRAPH)
wrap = wrap_point(0, end)
go(0)
first_line = caret()[1]
key_code(RIGHT, "command down")
check("Cmd+Right on a wrapped line goes to the end of the visual line, like VS Code", lambda: selection() == (wrap, 0), selection)
check("...and the caret is drawn there, not at the start of the next line",
      lambda: caret()[1] == first_line and caret()[0] > area()[2] / 2, lambda: (caret(), first_line))
key_code(RIGHT, "command down")
check("Cmd+Right again goes to the end of the whole line", lambda: selection() == (end, 0), selection)
last_line = caret()[1]
key_code(LEFT, "command down")
check("Cmd+Left from there goes to the start of the visual line", lambda: wrap <= head() < end and caret()[1] == last_line, lambda: (head(), caret()))
key_code(LEFT, "command down")
check("Cmd+Left again goes to the first non-blank character of the line", lambda: selection() == (2, 0), selection)
key_code(LEFT, "command down")
check("...and once more to the line start", lambda: selection() == (0, 0), selection)

go(offset(1, 12))
key_code(DOWN); key_code(DOWN)
check("Down through a shorter line comes back to the same column", lambda: selection() == (offset(3, 12), 0), selection)

go(offset(4))
key_code(RIGHT, "command down")
check("At the end of a line whose spaces hang past the edge, the caret stays in view",
      lambda: selection() == (offset(4, len(TRAILING)), 0) and caret() is not None and caret()[0] < area()[2], lambda: (selection(), caret()))

go(offset(6, 7))
key_code(LEFT, "option down, shift down")
check("Option+Shift+Left selects the word to the left", lambda: selection() == (offset(6, 4), 3), selection)
check("...and the caret shows at the selection's moving end, like VS Code", lambda: caret() is not None and caret()[0] < area()[2] / 4, caret)
key_code(RIGHT, "shift down")
check("Shift+Right then moves that end, shrinking the selection", lambda: selection() == (offset(6, 5), 2), selection)

def point(target):
    """The screen point where the caret at `target` is drawn, mid-line."""
    go(target); (left, line), (x, y, _, _) = caret(), area()
    return x + left, y + line + 12
def mouse(step, at, clicks=1): sh(f"{E}/mouse", step, str(at[0]), str(at[1]), str(clicks)); time.sleep(0.1)
start, finish_at = point(offset(6, 7)), point(offset(6, 0))
front(); mouse("down", start); mouse("drag", ((start[0] + finish_at[0]) // 2, start[1])); mouse("drag", finish_at); mouse("up", finish_at)
check("Dragging the mouse leftward selects, with the caret at the end the mouse moved", lambda: selection() == (offset(6), 7) and abs(caret()[0] - (finish_at[0] - area()[0])) <= 3,
      lambda: (selection(), caret(), finish_at[0] - area()[0]))
go(offset(6, 7)); key_code(LEFT, "option down, shift down"); key_code(RIGHT, "shift down")

key_code(DOWN)  # "three four", at the end of the line
key_code(LEFT, "option down"); key_code(LEFT, "option down"); key_code(LEFT, "option down")
check("Option+Left from a line start goes to the start of the last word above", lambda: selection() == (offset(6, 4), 0), selection)

# Word parts, double- and triple-click on WORDS. Expected values come from VS Code's code.
W = offset(5)
go(W + len(WORDS))
stops = []
for _ in range(4): key_code(LEFT, "control down, option down"); stops.append(head() - W)
check("Ctrl+Option+Left stops at word parts (camelCase, capital runs, snake_case), like VS Code", lambda: stops == [33, 24, 20, 17], lambda: stops)
key_code(RIGHT, "control down, option down, shift down")
check("Ctrl+Option+Shift+Right selects to the next part", lambda: selection() == (W + 17, 3), selection)

def inside(target):
    """A screen point over the right half of the character at `target` (a click lands on the
    nearest place between characters, so this is the place after it)."""
    x, y = point(target + 1); return x - 2, y
def clicks(at, count, to=None):
    front()
    for n in range(1, count + 1):
        mouse("down", at, n)
        if n < count: mouse("up", at, n)
    if to: mouse("drag", to, count)
    mouse("up", to or at, count)
bar, bracket, start, see, response = inside(W + 9), inside(W + 11), point(W), inside(W + 1), inside(W + 26)
clicks(bar, 2)
check("Double-click selects \"bar\" in \"foo.bar\" (macOS takes \"foo.bar\"), like VS Code", lambda: selection() == (W + 8, 3), selection)
clicks(bracket, 2)
check("...and a run of punctuation whole", lambda: selection() == (W + 11, 2), selection)
clicks(bar, 2, to=response)
check("Dragging a double-click right keeps the word and takes the whole word under the mouse", lambda: selection() == (W + 8, 28) and caret()[0] > response[0] - area()[0], lambda: (selection(), caret()))
clicks(bar, 2, to=see)
check("...dragging left too, with the caret at the left end", lambda: selection() == (W, 11) and abs(caret()[0] - (start[0] - area()[0])) <= 3, lambda: (selection(), caret()))
clicks(bar, 3)
check("Triple-click selects the whole line with its line break, like VS Code", lambda: selection() == (W, len(WORDS) + 1), selection)

def text(): keys("s", "command down"); time.sleep(0.2); return open(PATH).read()
go(offset(7, 5))
key_code(DELETE, "command down")
check("Cmd+Delete deletes to the line start", lambda: text().endswith("one two\n four"), lambda: text()[-20:])
key_code(DELETE, "command down")
check("...and at the line start joins the line above, like VS Code", lambda: text().endswith("one two four"), lambda: text()[-20:])
key_code(FORWARD_DELETE, "command down")
check("Cmd+Fn+Delete deletes to the line end", lambda: text().endswith("one two"), lambda: text()[-20:])
go(W + len(WORDS))
key_code(DELETE, "control down, option down")
check("Ctrl+Option+Delete deletes the word part before the caret", lambda: "  getHTTPResponse_\n" in text(), lambda: text()[W:W + 40])
go(W + 17)
key_code(FORWARD_DELETE, "control down, option down")
check("Ctrl+Option+Fn+Delete deletes the word part after it", lambda: "](x)  HTTPResponse_\n" in text(), lambda: text()[W:W + 40])

sh("killall", "Flyder")
finish()
