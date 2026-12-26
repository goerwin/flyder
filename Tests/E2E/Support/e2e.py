"""Shared helpers for the e2e suites: driving Flyder with real keystrokes, reading its UI
through Accessibility, and checks that wait for the UI instead of sleeping a fixed time.
A suite runs as: python3 -I <suite> <Flyder.app> <work dir with the compiled Support tools>."""
import json, os, struct, subprocess, sys, time

APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"
OUTLINE = "outline 1 of scroll area 1 of front window"

# One AppleScript runner for the whole suite (Support/driver.swift): starting osascript
# for every keystroke or query costs ~100ms each.
_driver = subprocess.Popen([f"{E}/driver"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

def osa(script):
    """Runs AppleScript; returns its result as osascript prints it, or "" after an error."""
    _driver.stdin.write(json.dumps(script) + "\n"); _driver.stdin.flush()
    return json.loads(_driver.stdout.readline()).strip()

def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()

def screen(x, y, w, h):
    """The screen's pixels in the rectangle (points), as a function (x, y) -> (r, g, b) in points
    from its top-left corner. Needs Screen Recording permission."""
    path = f"{E}/screen.bmp"
    sh("screencapture", "-x", "-t", "bmp", "-R", f"{x},{y},{w},{h}", path)
    data = open(path, "rb").read()
    offset, width, height = struct.unpack_from("<I", data, 10)[0], struct.unpack_from("<i", data, 18)[0], struct.unpack_from("<i", data, 22)[0]
    bits = struct.unpack_from("<H", data, 28)[0] // 8
    row, scale = (width * bits + 3) // 4 * 4, width / w
    def pixel(px, py):
        line = int(py * scale) if height < 0 else abs(height) - 1 - int(py * scale)  # BMP rows are stored bottom-up
        start = offset + line * row + int(px * scale) * bits
        b, g, r = data[start:start + 3]
        return r, g, b
    return pixel
def ui(s, app="Flyder"): return osa(f'tell application "System Events" to tell process "{app}" to {s}')
def front(): ui("set frontmost to true")

# Long enough for AppKit to handle a keystroke before the next one. Checks wait for results.
SETTLE = 0.05
def keys(k, mods=""):
    k = k.replace("\\", "\\\\").replace('"', '\\"')  # AppleScript string escaping
    front(); osa(f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(SETTLE)
def key_code(c, mods=""):
    front(); osa(f'tell application "System Events" to key code {c}' + (f" using {{{mods}}}" if mods else "")); time.sleep(SETTLE)
def hold_key(c, repeats, shift=False):
    """Holds key code `c` like a person (Support/hold.swift): it repeats `repeats` times, ~30 a second."""
    front(); subprocess.run([f"{E}/hold", str(c), str(repeats)] + (["shift"] if shift else [])); time.sleep(SETTLE)

def title(): return ui("get name of front window")
def tabs(): return ui("get description of every radio button of tab group 1 of front window").split(", ")
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")

def row_number(name, rows=rows):
    """The place (from 1) of the list row `name`, waiting for it to show: lists reload a moment after
    a change. `rows` reads the list's names, by default the sidebar's."""
    if not wait_until(lambda: name in rows(), 10): raise LookupError(f"no {name} row in {rows()}")
    return rows().index(name) + 1

def click_row(name, button="left"):
    """Clicks a sidebar row with the real mouse."""
    x, y = map(int, ui(f"get position of row {row_number(name)} of {OUTLINE}").split(", "))
    front(); sh(f"{E}/click", str(x + 60), str(y + 12), button); time.sleep(0.6)

def menu_on(name, item):
    """Picks `item` in a sidebar row's right-click menu."""
    click_row(name, "right")
    wait_until(lambda: ui(f'exists menu item "{item}" of menu 1 of {OUTLINE}') == "true")
    ui(f'click menu item "{item}" of menu 1 of {OUTLINE}'); time.sleep(0.8)

def use_session(path):
    """Makes every launch, including the CLI's, use this session file (and the config next to
    it) instead of the user's real ones. Returns the path."""
    os.environ["FLYDER_SESSION_PATH"] = path
    return path

def open_app(*paths):
    """Opens Flyder (or files in the running copy) like Finder, with the suite's session."""
    sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={os.environ['FLYDER_SESSION_PATH']}", *paths)

def wait_until(condition, timeout=3.0):
    """Polls `condition` until it's truthy or `timeout` passes; returns its last value. A
    condition that raises (the UI it reads isn't there yet) counts as not yet true."""
    deadline = time.time() + timeout
    while True:
        try: value = condition()
        except Exception: value = None
        if value or time.time() > deadline: return value
        time.sleep(0.05)

def gone():
    """Flyder isn't running, and macOS knows it: it forgets a quit app ~40ms after the process
    ends, and a launch in between goes nowhere."""
    return not sh("pgrep", "-x", "Flyder") and not sh("lsappinfo", "find", "bundleid=com.goerwin.Flyder")

def quit_app():
    """Force-quits Flyder and waits until it's gone."""
    sh("killall", "Flyder"); wait_until(gone, 5)

def close_app():
    """Quits Flyder normally (it saves its session) and waits until it's gone, so a launch
    right after starts a new copy instead of reaching the one still quitting."""
    sh(CLI, "--quit")
    if not wait_until(gone, 5): quit_app()

def wait_launched():
    """Waits until a just-opened Flyder answers Accessibility and shows its first window
    (restored or opened), at most as long as the old fixed wait when it shows none."""
    wait_until(lambda: ui("exists menu bar 1") == "true", 10)
    wait_until(lambda: ui("count windows") not in ("", "0"), 1.5); time.sleep(0.2)

ok = True
_shots = 0
def save_screenshot():
    """Saves the whole screen in the folder FLYDER_E2E_SCREENSHOTS names, if any, and next to it what
    Flyder and the tools it runs were doing, for when it's stuck. Returns the screenshot's file name."""
    global _shots
    folder = os.environ.get("FLYDER_E2E_SCREENSHOTS")
    if not folder: return ""
    _shots += 1
    name = f"{os.path.splitext(os.path.basename(sys.argv[0]))[0]}-{_shots}.png"
    sh("screencapture", "-x", f"{folder}/{name}")
    sh("sample", "Flyder", "1", "-file", f"{folder}/{name}.sample.txt")
    open(f"{folder}/{name}.processes.txt", "w").write(sh("ps", "-axo", "pid,ppid,stat,etime,command"))
    return name

def check(name, condition, detail="", timeout=10.0):
    """Passes when `condition` is (or, if it's a function, becomes within `timeout`) truthy.
    `detail` (a value or a function) is printed to show what was seen."""
    global ok
    result = wait_until(condition, timeout) if callable(condition) else condition
    try: shown = detail() if callable(detail) else detail
    except Exception as error: shown = repr(error)
    ok &= bool(result)
    print(("PASS " if result else "FAIL ") + name + (f"  [{shown}]" if shown != "" else ""))
    if not result and (shot := save_screenshot()): print(f"     screenshot: {shot}")

def _on_crash(*error):
    sys.__excepthook__(*error)
    if shot := save_screenshot(): print(f"     screenshot: {shot}")
sys.excepthook = _on_crash

def finish():
    close_app()
    print("ALL PASS" if ok else "SOME FAILED")
    sys.exit(0 if ok else 1)

def row_pixels(x, y, w):
    """(r, g, b) of each screen pixel (2 per point on Retina) in the row at point y, from x to x + w."""
    path = f"{E}/row.bmp"
    sh("screencapture", "-x", "-t", "bmp", "-R", f"{x},{y},{w},1", path)
    data = open(path, "rb").read()
    offset, width, height = struct.unpack_from("<I", data, 10)[0], struct.unpack_from("<i", data, 18)[0], struct.unpack_from("<i", data, 22)[0]
    bits = struct.unpack_from("<H", data, 28)[0] // 8
    row = (width * bits + 3) // 4 * 4
    start = offset + (abs(height) - 1) * row if height > 0 else offset
    return [tuple(reversed(data[start + i * bits:start + i * bits + 3])) for i in range(width)]

def _row_frame(row):
    x, y = map(int, ui(f"get position of {row}").split(", "))
    return x, y, int(ui(f"get size of {row}").split(", ")[1])

def row_color(row):
    """The background at the left of a list row (a UI element path), just inside its rounded selection."""
    x, y, h = _row_frame(row)
    return row_pixels(x + 9, y + h // 2, 1)[0]

def hover_row(row):
    """Moves the real mouse over a list row (a UI element path)."""
    x, y, h = _row_frame(row)
    sh(f"{E}/mouse", "move", str(x + 60), str(y + h // 2)); time.sleep(0.3)

def check_row_hover(row, other, selected=None):
    """Checks that hovering `row` gives it a background unlike a plain row's and the `selected`
    one's, and that moving to `other` puts it back. All are list row UI element paths."""
    hover_row(other)
    plain = row_color(row)
    chosen = row_color(selected) if selected else plain
    hover_row(row)
    check("hovering a row gives it a background, unlike a plain or selected row",
          lambda: row_color(row) not in (plain, chosen), lambda: (plain, row_color(row), chosen))
    hover_row(other)
    check("moving the mouse away puts the row back", lambda: row_color(row) == plain, lambda: (row_color(row), plain))
