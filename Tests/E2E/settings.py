"""End-to-end check of the config file (F32): Cmd+, opens it, saving applies it, mistakes
are explained and the last good settings stay. Usage: python3 <script> <Flyder.app> <work dir
with the compiled Support/text_styles>. The config lives next to the test session file."""
import json, os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"
SESSION = f"{E}/session14.json"; CONFIG = f"{E}/config.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s): return sh("osascript", "-e", f'tell application "System Events" to tell process "Flyder" to {s}')
def front(): ui("set frontmost to true"); time.sleep(0.2)
def keys(k, mods=""):
    k = k.replace("\\", "\\\\").replace('"', '\\"')  # AppleScript string escaping
    front(); sh("osascript", "-e", f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.5)
def key_code(c, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to key code {c}' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.5)
def title(): return ui("get name of front window")
def text(): return ui("get value of text area 1 of last scroll area of front window")
def font_size():
    front(); return sh(f"{E}/text_styles").splitlines()[0].split("\t")[4]
def sheet(): return ui("get value of every static text of sheet 1 of front window")
def palette(): return ui("get value of static text 1 of every UI element of every row of table 1 of last scroll area of front window")
def configure(json): open(CONFIG, "w").write(json); time.sleep(1.2)  # the watcher groups changes for 0.15s
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

P = f"{E}/settings-proj"
for path, body in {"lines.md": "one\ntwo\n", "build/ignored.md": "x\n", ".gitignore": "build/\n"}.items():
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(body)
for path in [SESSION, CONFIG]:
    if os.path.exists(path): os.remove(path)
sh("killall", "Flyder"); time.sleep(0.5)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P, f"{P}/lines.md"); time.sleep(1.0)
check("F32 the default font size is 15", font_size() == "15", font_size())

keys(",", "command down"); time.sleep(0.5)
check("F32 Cmd+, creates the config file and opens it", os.path.exists(CONFIG) and title().endswith("/config.json - settings-proj"), title())
check("F32 it starts with no overrides", text().strip() == "{\n}", repr(text()))
keys("a", "command down"); keys('{"fontSize": 20, "shortcuts": {"Edit: Move Line Up": "ctrl+shift+u"}}'); keys("s", "command down"); time.sleep(1.0)
keys("1", "command down")
check("F32 saving it applies the font size right away", font_size() == "20", font_size())

keys("p", "command down"); keys(":2"); key_code(36)
# Not Ctrl+K: something outside Flyder takes it on some Macs, before any app sees it.
keys("u", "control down, shift down")
check("F32 a shortcut can be changed (Ctrl+Shift+U moves the line up)", text() == "two\none", repr(text()))
keys("z", "command down")

configure('{"fontSize": 22,')
check("F32 invalid JSON is explained", "couldn't use config.json" in sheet() and "isn't valid JSON" in sheet(), sheet())
ui('click button "OK" of sheet 1 of front window'); time.sleep(0.3)
check("F32 ...and the last good settings stay", font_size() == "20", font_size())

configure('{"shortcuts": {"Edit: Move Lines Up": "ctrl+k"}}')
check("F32 an unknown command name is explained", 'no command named "Edit: Move Lines Up"' in sheet(), sheet())
ui('click button "OK" of sheet 1 of front window'); time.sleep(0.3)

configure('{"includeIgnoredFiles": true}')
check("F32 removing a setting goes back to its default", font_size() == "15", font_size())
keys("p", "command down"); keys("ignored"); time.sleep(0.5)
check("F32 includeIgnoredFiles makes Cmd+P find gitignored files", "ignored.md" in palette(), palette())
key_code(53)

# Zoom and the wrap toggle (F24): on top of the config, for all windows, kept in the session.
def view_state(): return json.load(open(SESSION)).get("view")
keys("=", "command down"); keys("=", "command down")
check("F24 Cmd+= zooms in", font_size() == "17", font_size())
keys("-", "command down")
check("F24 Cmd+- zooms out", font_size() == "16", font_size())
keys("z", "option down"); time.sleep(1.5)
check("F24 Option+Z turns word wrap off (it's on by default), and zoom and wrap are kept in the session",
      view_state() == {"fontZoom": 1, "wrap": False}, view_state())
keys("0", "command down"); keys("z", "option down"); time.sleep(1.5)
check("F24 Cmd+0 resets the zoom, Option+Z turns wrap back on", font_size() == "15" and view_state() == {"fontZoom": 0, "wrap": True}, (font_size(), view_state()))

sh(CLI, "--quit"); time.sleep(0.8)
os.remove(CONFIG)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
