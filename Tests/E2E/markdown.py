"""End-to-end check of Markdown highlighting while typing (F19).
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/text_styles>."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session12.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s): return sh("osascript", "-e", f'tell application "System Events" to tell process "Flyder" to {s}')
def front(): ui("set frontmost to true"); time.sleep(0.2)
def keys(k, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.4)
def key_code(c, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to key code {c}' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.4)
def text(): return ui("get value of text area 1 of scroll area 1 of front window")
def style(word):
    """(color, font) of the first character of `word` in the editor."""
    front(); offset = text().index(word)
    for line in sh(f"{E}/text_styles").splitlines():
        start, length, color, font, _ = line.split("\t")
        if int(start) <= offset < int(start) + int(length): return color, font.rsplit("-", 1)[-1]
# The font manager's bold for the system monospaced font is Semibold.
BOLD = ("Bold", "Semibold")
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

open(f"{E}/notes.md", "w").write("# Title\nplain\n*slanted* and `code`\n")
open(f"{E}/notes.txt", "w").write("# Title\nplain\n")
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}", f"{E}/notes.md"); time.sleep(1.5)

plain, code = style("plain"), style("code")
check("F19 .md files highlight headings, emphasis and code",
      style("Title")[1] in BOLD and style("slanted")[1] == "RegularItalic" and code[0] != plain[0] and plain[1] == "Regular",
      (style("Title"), style("slanted"), code, plain))

key_code(126, "command down"); keys("```"); key_code(36)  # a fence at the top
time.sleep(0.3)
check("F19 typing a code fence turns the lines below into code", style("Title") == code and style("slanted") == code, (style("Title"), style("slanted")))
keys("z", "command down"); time.sleep(0.3); keys("z", "command down"); time.sleep(0.3)
check("F19 removing it restores them", text().startswith("# Title") and style("Title")[1] in BOLD and style("slanted")[1] == "RegularItalic", (text()[:10], style("Title"), style("slanted")))

key_code(125); key_code(123, "command down"); keys("## ")  # start of "plain"
check("F19 typing # makes the line a heading", style("plain")[1] in BOLD, style("plain"))

sh(CLI, f"{E}/notes.txt"); time.sleep(1.0)
check("F19 other files are plain text", style("Title") == style("plain") and style("Title")[1] == "Regular", (style("Title"), style("plain")))

# Enter continues lists and Enter on an empty item ends them; indenting uses 2 spaces (F35).
open(f"{E}/lists.md", "w").write("")
sh(CLI, f"{E}/lists.md"); time.sleep(1.0)
for typed in ["- [x] one", "\n", "two", "\n", "\n", "1. a", "\n", "b", "\n", "\n", "x"]:
    key_code(36) if typed == "\n" else keys(typed)
keys("]", "command down"); keys("s", "command down"); time.sleep(0.3)
result = open(f"{E}/lists.md").read()
check("F35 Markdown lists continue on Enter, and an empty item ends them", result.startswith("- [x] one\n- [ ] two\n1. a\n2. b\n"), repr(result))
check("F35 Markdown files indent with 2 spaces by default", result.endswith("\n  x"), repr(result))

sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
