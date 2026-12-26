"""End-to-end check of the appearance settings (F32): layouts, accent details, window and editor
opacity and glow, changed live through the config file. Reads screen pixels.
Usage: python3 <script> <Flyder.app> <work dir>. Needs Accessibility and Screen Recording permission for the terminal."""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/appearance/session.json")
CONFIG = f"{E}/appearance/config.json"  # next to the session file, so the real config is never touched
def frame(element):
    x, y = ui(f"get position of {element}").split(", "); w, h = ui(f"get size of {element}").split(", ")
    return int(x), int(y), int(w), int(h)
def configure(**settings):
    open(CONFIG, "w").write(json.dumps(settings)); time.sleep(1.2)  # picked up by the file watcher
def pixel(x, y):
    """(r, g, b) on screen at point (x, y)."""
    return screen(x, y, 1, 1)(0, 0)
P = f"{E}/appearance/proj"
os.makedirs(f"{P}/docs", exist_ok=True)
open(f"{P}/README.md", "w").write("# readme")
open(CONFIG, "w").write("{}")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(); wait_launched()
sh(CLI, P, f"{P}/README.md"); time.sleep(1)
ui("set frontmost to true")
ui("set position of front window to {100, 100}"); ui("set size of front window to {800, 500}"); time.sleep(0.4)

WINDOW = frame("front window")
def margins():
    """Space left of the sidebar's list and right of the tab bar, from the window's edges."""
    side = frame("scroll area 1 of front window"); tabs = frame("tab group 1 of front window")
    return side[0] - WINDOW[0], WINDOW[0] + WINDOW[2] - (tabs[0] + tabs[2])
cards = margins()
for layout, sidebar_shift, right in [("flush", -10, 0), ("editorCard", -10, 10), ("glow", -10, 10), ("cards", 0, 10)]:
    configure(layout=layout)
    def placed(): left, measured_right = margins(); return (left - cards[0], measured_right)
    check(f"the {layout} layout puts the sidebar and editor in place", lambda: placed() == (sidebar_shift, right), placed)

row = frame("row 1 of outline 1 of scroll area 1 of front window")
for r in range(1, 4):  # the selected row: README.md
    if ui(f"get selected of row {r} of outline 1 of scroll area 1 of front window") == "true":
        row = frame(f"row {r} of outline 1 of scroll area 1 of front window")
spot = (row[0] + row[2] - 30, row[1] + row[3] // 2)  # selected row, right of its name
def blueness(color): r, g, b = color; return b - r
check("without accent details the selected row is gray", lambda: abs(blueness(pixel(*spot))) < 12, lambda: pixel(*spot))
configure(accentDetails=True)
check("accent details: the selected row stays gray while the tree doesn't have the keyboard", lambda: abs(blueness(pixel(*spot))) < 12, lambda: pixel(*spot))
key_code(14, "command down, shift down")
check("accent details tint the focused sidebar's selection with the accent, not the system's blue", lambda: blueness(pixel(*spot)) > 20 and pixel(*spot)[2] < 200, lambda: pixel(*spot))

title_spot = (WINDOW[0] + WINDOW[2] - 40, WINDOW[1] + 12)
configure(windowOpacity=1)
check("window opacity 1 makes the window background solid", lambda: all(abs(c - base) <= 8 for c, base in zip(pixel(*title_spot), (0x1B, 0x1C, 0x1F))),
      lambda: pixel(*title_spot))
configure(windowOpacity=1, layout="glow")
top = (WINDOW[0] + 200, WINDOW[1] + 12); bottom = (WINDOW[0] + WINDOW[2] - 40, WINDOW[1] + WINDOW[3] - 8)
check("the glow layout fades the accent from the top to the bottom", lambda: blueness(pixel(*top)) - blueness(pixel(*bottom)) > 12, lambda: (pixel(*top), pixel(*bottom)))
configure(windowOpacity=1, tint=1)
check("tint washes the window with the accent", lambda: blueness(pixel(*title_spot)) > 12, lambda: pixel(*title_spot))
editor_spot = (WINDOW[0] + WINDOW[2] - 100, WINDOW[1] + WINDOW[3] // 2)  # past the text, inside the editor
check("the editor stays solid over the tint by default", lambda: abs(blueness(pixel(*editor_spot))) < 6, lambda: pixel(*editor_spot))
configure(windowOpacity=1, tint=1, editorOpacity=0)
check("editorOpacity 0 shows the window through the editor", lambda: blueness(pixel(*editor_spot)) > 12, lambda: pixel(*editor_spot))

# The caret follows caretColor and caretWidth (F32).
configure(caretColor="#ff0000", caretWidth=4)
keys("e", "command down"); key_code(126, "command down")  # the editor, at the start of the text
editor = frame("last scroll area of front window")
SCALE = len(row_pixels(editor[0], editor[1], 1))  # screen pixels per point: 2 on Retina, 1 on others
def caret_pixels():
    """How many screen pixels of the first line's start are the caret's red, at a moment it's showing."""
    def red(c): return c[0] > 200 and c[1] < 80 and c[2] < 80
    return sum(map(red, row_pixels(editor[0], editor[1] + 28, 40)))
check("the caret is drawn in caretColor, caretWidth wide", lambda: caret_pixels() == 4 * SCALE, caret_pixels)
configure(caretColor="#ff0000", caretWidth=1)
check("a thinner caretWidth draws a thinner caret", lambda: caret_pixels() == SCALE, caret_pixels)

# Cmd+Option+= / Cmd+Option+0 zoom the whole window on top of windowZoom (F24, F32).
def tab_bar_height(): return frame("tab group 1 of front window")[3]
normal = tab_bar_height()
keys("=", "command down, option down"); keys("=", "command down, option down"); time.sleep(1)
check("Cmd+Option+= zooms the whole window", lambda: tab_bar_height() > normal, lambda: (tab_bar_height(), normal))
keys("0", "command down, option down"); time.sleep(1)
check("Cmd+Option+0 resets the window zoom", lambda: tab_bar_height() == normal, lambda: (tab_bar_height(), normal))

open(CONFIG, "w").write("{}")
finish()
