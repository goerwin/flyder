"""End-to-end check of the config file (F32): Cmd+, opens it, saving applies it, mistakes
are explained and the last good settings stay. Usage: python3 <script> <Flyder.app> <work dir
with the compiled Support/text_styles>. The config lives next to the test session file."""
import json, os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session14.json"); CONFIG = f"{E}/config.json"
def title(): return ui("get name of front window")
def text(): return ui("get value of text area 1 of last scroll area of front window")
def font_size():
    front(); return sh(f"{E}/text_styles").splitlines()[0].split("\t")[4]
def sheet(): return ui("get value of every static text of sheet 1 of front window")
def palette(): return ui("get value of static text 1 of every UI element of every row of table 1 of last scroll area of front window")
def configure(json): open(CONFIG, "w").write(json); time.sleep(1.2)  # the watcher groups changes for 0.15s

P = f"{E}/settings-proj"
for path, body in {"lines.md": "one\ntwo\n", "build/ignored.md": "x\n", ".gitignore": "build/\n"}.items():
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(body)
for path in [SESSION, CONFIG]:
    if os.path.exists(path): os.remove(path)
quit_app()
open_app(); wait_launched()
sh(CLI, P, f"{P}/lines.md")
check("F32 the default font size is 15", lambda: font_size() == "15", lambda: font_size())

keys(",", "command down")
check("F32 Cmd+, creates the config file and opens it", lambda: os.path.exists(CONFIG) and title().endswith("/config.json - settings-proj"), lambda: title())
check("F32 it starts with no overrides", lambda: text().strip() == "{\n}", lambda: repr(text()))
keys("a", "command down"); keys('{"fontSize": 20, "shortcuts": {"Edit: Move Line Up": ["ctrl+shift+u", "ctrl+shift+y", "cmd+l"]}}'); keys("s", "command down"); time.sleep(1.0)
keys("1", "command down")
check("F32 saving it applies the font size right away", lambda: font_size() == "20", lambda: font_size())

keys("p", "command down"); keys(":2"); key_code(36)
# Not Ctrl+K: something outside Flyder takes it on some Macs, before any app sees it.
keys("u", "control down, shift down")
check("F32 a shortcut can be changed (Ctrl+Shift+U moves the line up)", lambda: text() == "two\none", lambda: repr(text()))
keys("z", "command down")
keys("y", "control down, shift down")
check("F32 a command can have a second shortcut (Ctrl+Shift+Y moves the line up too)", lambda: text() == "two\none", lambda: repr(text()))
keys("z", "command down")
keys("l", "command down")
check("F32 a key set in the config is taken from its default command (Cmd+L moves the line, not Select Line)", lambda: text() == "two\none", lambda: repr(text()))
keys("z", "command down")
keys("p", "command down, shift down"); keys("move line up")
def move_up_rows():
    row = "row 1 of table 1 of last scroll area of front window"
    return palette().split(", ").count("Edit: Move Line Up"), ui(f"get value of static text 2 of UI element 1 of {row}")
check("F32 the palette lists the command once, with its first shortcut", lambda: move_up_rows() == (1, "⌃⇧U"), move_up_rows)
key_code(53)

configure('{"fontSize": 22,')
check("F32 invalid JSON is explained", lambda: "couldn't use config.json" in sheet() and "isn't valid JSON" in sheet(), lambda: sheet())
ui('click button "OK" of sheet 1 of front window')
check("F32 ...and the last good settings stay", lambda: font_size() == "20", lambda: font_size())
configure('{"fontSize": 22,'); configure('{"fontSize": 200}')
check("F32 a newer mistake replaces the one shown", lambda: "between 6 and 72" in sheet() and "valid JSON" not in sheet(), lambda: sheet())
configure('{"fontSize": 20, "shortcuts": {"Edit: Move Line Up": ["ctrl+shift+u", "ctrl+shift+y", "cmd+l"]}}')
check("F32 fixing the file closes the message", lambda: ui("count sheets of front window") == "0", lambda: sheet())

configure('{"shortcuts": {"Edit: Move Lines Up": "ctrl+k"}}')
check("F32 an unknown command name is explained", lambda: 'no command named "Edit: Move Lines Up"' in sheet(), lambda: sheet())
ui('click button "OK" of sheet 1 of front window'); time.sleep(0.3)

configure('{"includeIgnoredFiles": true}')
check("F32 removing a setting goes back to its default", lambda: font_size() == "15", lambda: font_size())
keys("p", "command down"); keys(":2"); key_code(36); keys("y", "control down, shift down"); time.sleep(0.3)
check("F32 ...including a command's extra shortcuts", lambda: text() == "one\ntwo", lambda: repr(text()))
def selected(): return ui('get value of attribute "AXSelectedText" of text area 1 of scroll area 2 of front window').strip()
keys("l", "command down")
check("F32 ...and a default command gets its key back (Cmd+L selects the line again)", lambda: selected() == "two", selected)
keys("p", "command down"); keys("ignored")
check("F32 includeIgnoredFiles makes Cmd+P find gitignored files", lambda: "ignored.md" in palette(), lambda: palette())
key_code(53)

# Zoom and the wrap toggle (F24): on top of the config, for all windows, kept in the session.
def view_state(): return json.load(open(SESSION)).get("view")
keys("=", "command down"); keys("=", "command down")
check("F24 Cmd+= zooms in", lambda: font_size() == "17", lambda: font_size())
keys("-", "command down")
check("F24 Cmd+- zooms out", lambda: font_size() == "16", lambda: font_size())
keys("z", "option down")
check("F24 Option+Z turns word wrap off (it's on by default), and zoom and wrap are kept in the session",
      lambda: view_state() == {"fontZoom": 1, "wrap": False}, lambda: view_state())
keys("0", "command down"); keys("z", "option down")
check("F24 Cmd+0 resets the zoom, Option+Z turns wrap back on", lambda: font_size() == "15" and view_state() == {"fontZoom": 0, "wrap": True}, lambda: (font_size(), view_state()))

def height(element): return int(ui(f"get size of {element}").split(", ")[1])
TAB, ROW = "first radio button of tab group 1 of front window", "row 1 of outline 1 of scroll area 1 of front window"
keys("1", "command down"); key_code(125, "command down"); keys(" zoom-draft")  # unsaved text survives the rebuild
def inset():
    """Points from the editor's left edge to its text (the caret at the start)."""
    front(); return int(sh(f"{E}/caret_place", "0").split("\t")[3])
before, windows, text_inset = (height(TAB), height(ROW)), ui("count windows"), inset()
configure('{"windowZoom": 1.5}')
check("F32 windowZoom scales the whole window: tabs, sidebar rows, the editor text and its inset",
      lambda: abs(height(TAB) - before[0] * 1.5) <= 2 and abs(height(ROW) - before[1] * 1.5) <= 1 and abs(float(font_size()) - 22.5) <= 0.5
      and text_inset == 16 and inset() == 24,
      lambda: (height(TAB), height(ROW), before, font_size(), text_inset, inset()))
check("F32 the windows come back with their tabs and unsaved text", lambda: "zoom-draft" in text() and title() == "lines.md - settings-proj" and ui("count windows") == windows, lambda: (text(), title(), ui("count windows")))
configure("{}")
check("F32 windowZoom back to 1 restores the sizes", lambda: (height(TAB), height(ROW)) == before and font_size() == "15" and inset() == 16, lambda: (height(TAB), height(ROW), font_size(), inset()))

# Hiding makes the next window ahead of time: it must not keep the settings it was made with.
keys("q", "command down"); time.sleep(0.5)
configure('{"fontSize": 19}')
open_app(f"{P}/lines.md")
check("F32 a file opened from hidden uses the settings changed meanwhile", lambda: font_size() == "19", lambda: font_size())

# A broken config file at launch is explained once the window is up, and the defaults apply.
quit_app()
open(CONFIG, "w").write('{"fontSize": 20,')
open_app(); wait_launched()
sh(CLI, P, f"{P}/lines.md")
check("F32 a broken config file at launch is explained", lambda: "couldn't use config.json" in sheet() and "isn't valid JSON" in sheet(), lambda: sheet())
key_code(36)  # OK
check("F32 ...and the defaults apply", lambda: font_size() == "15", lambda: font_size())

close_app()
os.remove(CONFIG)
finish()
