"""End-to-end check of the appearance settings (F32): layouts, accent details, window opacity
and glow, changed live through the config file. Reads screen pixels.
Usage: python3 <script> <Flyder.app> <work dir>. Needs Accessibility and Screen Recording permission for the terminal."""
import json, os, struct, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/appearance/session.json"
CONFIG = f"{E}/appearance/config.json"  # next to the session file, so the real config is never touched
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s): return sh("osascript", "-e", f'tell application "System Events" to tell process "Flyder" to {s}')
def frame(element):
    x, y = ui(f"get position of {element}").split(", "); w, h = ui(f"get size of {element}").split(", ")
    return int(x), int(y), int(w), int(h)
def configure(**settings):
    open(CONFIG, "w").write(json.dumps(settings)); time.sleep(1.2)  # picked up by the file watcher
def pixel(x, y):
    """(r, g, b) on screen at point (x, y)."""
    path = f"{E}/appearance/pixel.bmp"
    sh("screencapture", "-x", "-t", "bmp", "-R", f"{x},{y},1,1", path)
    data = open(path, "rb").read()
    offset, height = struct.unpack_from("<I", data, 10)[0], struct.unpack_from("<i", data, 22)[0]
    bits = struct.unpack_from("<H", data, 28)[0] // 8
    width = struct.unpack_from("<i", data, 18)[0]
    row = (width * bits + 3) // 4 * 4
    start = offset + (abs(height) - 1) * row if height > 0 else offset  # the top-left pixel
    b, g, r = data[start:start + 3]
    return r, g, b
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

P = f"{E}/appearance/proj"
os.makedirs(f"{P}/docs", exist_ok=True)
open(f"{P}/README.md", "w").write("# readme")
open(CONFIG, "w").write("{}")
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P, f"{P}/README.md"); time.sleep(1)
ui("set frontmost to true")
ui("set position of front window to {100, 100}"); ui("set size of front window to {800, 500}"); time.sleep(0.4)

WINDOW = frame("front window")
def margins():
    """Space left of the sidebar's list and right of the tab bar, from the window's edges."""
    side = frame("scroll area 1 of front window"); tabs = frame("tab group 1 of front window")
    return side[0] - WINDOW[0], WINDOW[0] + WINDOW[2] - (tabs[0] + tabs[2])
cards = margins()
for layout, sidebar_shift, right in [("flush", -10, 0), ("editorCard", -10, 6), ("glow", -10, 6), ("cards", 0, 10)]:
    configure(layout=layout)
    left, measured_right = margins()
    check(f"the {layout} layout puts the sidebar and editor in place", left - cards[0] == sidebar_shift and measured_right == right,
          (left - cards[0], measured_right))

row = frame("row 1 of outline 1 of scroll area 1 of front window")
for r in range(1, 4):  # the selected row: README.md
    if ui(f"get selected of row {r} of outline 1 of scroll area 1 of front window") == "true":
        row = frame(f"row {r} of outline 1 of scroll area 1 of front window")
spot = (row[0] + row[2] - 30, row[1] + row[3] // 2)  # selected row, right of its name
r, g, b = pixel(*spot)
check("without accent details the selected row is gray", abs(b - r) < 12, (r, g, b))
configure(accentDetails=True)
r, g, b = pixel(*spot)
check("accent details tint the selected row with the accent", b - r > 20, (r, g, b))
ui('set frontmost to true'); sh("osascript", "-e", 'tell application "System Events" to key code 14 using {command down, shift down}'); time.sleep(0.5)
r, g, b = pixel(*spot)
check("the focused sidebar keeps the accent selection, not the system's blue", b - r > 20 and b < 200, (r, g, b))

title_spot = (WINDOW[0] + WINDOW[2] - 40, WINDOW[1] + 12)
configure(windowOpacity=1)
check("window opacity 1 makes the window background solid", all(abs(c - base) <= 8 for c, base in zip(pixel(*title_spot), (0x1B, 0x1C, 0x1F))),
      pixel(*title_spot))
configure(windowOpacity=1, layout="glow")
r, g, b = pixel(WINDOW[0] + 200, WINDOW[1] + 12); r2, g2, b2 = pixel(WINDOW[0] + WINDOW[2] - 40, WINDOW[1] + WINDOW[3] - 8)
check("the glow layout fades the accent from the top to the bottom", (b - r) - (b2 - r2) > 12, ((r, g, b), (r2, g2, b2)))
configure(windowOpacity=1, tint=1)
r, g, b = pixel(*title_spot)
check("tint washes the window with the accent", b - r > 12, (r, g, b))

open(CONFIG, "w").write("{}")
sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
