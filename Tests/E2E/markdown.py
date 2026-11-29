"""End-to-end check of Markdown highlighting while typing (F19).
Usage: python3 <script> <Flyder.app> <work dir with the compiled Support/text_styles>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = use_session(f"{E}/session12.json")
def text(): return ui("get value of text area 1 of scroll area 1 of front window")
def style(word):
    """(color, font) of the first character of `word` in the editor."""
    front(); offset = text().index(word)
    for line in sh(f"{E}/text_styles").splitlines():
        start, length, color, font, _ = line.split("\t")
        if int(start) <= offset < int(start) + int(length): return color, font.rsplit("-", 1)[-1]
def sizes():
    """The font sizes used in the editor's text."""
    front(); return {line.split("\t")[4] for line in sh(f"{E}/text_styles").splitlines()}
# The font manager's bold for the system monospaced font is Semibold.
BOLD = ("Bold", "Semibold")

open(f"{E}/notes.md", "w").write("# Title\nplain\n*slanted* and `code`\n```ts\nconst zz = 'str' // remark\n```\n")
open(f"{E}/notes.txt", "w").write("# Title\nplain\n")
quit_app()
if os.path.exists(SESSION): os.remove(SESSION)
open_app(f"{E}/notes.md"); wait_launched()

plain, code = style("plain"), style("code")
check("F19 .md files highlight headings, emphasis and code",
      lambda: style("Title")[1] in BOLD and style("slanted")[1] == "RegularItalic" and code[0] != plain[0] and plain[1] == "Regular",
      lambda: (style("Title"), style("slanted"), code, plain))

colors = [style(w)[0] for w in ["const", "'str'", "// remark", "zz"]]
check("F19 code blocks tagged with a language color keywords, strings and comments", lambda: len(set(colors)) == 4 and colors[3] == plain[0], lambda: colors)

key_code(126, "command down"); keys("```"); key_code(36)  # a fence at the top
time.sleep(0.3)
# Code block text is plain (on a band drawn behind it): no heading or italics inside.
check("F19 typing a code fence turns the lines below into code", lambda: style("Title") == plain and style("slanted") == plain, lambda: (style("Title"), style("slanted")))
keys("z", "command down"); keys("z", "command down")
check("F19 removing it restores them", lambda: text().startswith("# Title") and style("Title")[1] in BOLD and style("slanted")[1] == "RegularItalic", lambda: (text()[:10], style("Title"), style("slanted")))

key_code(125); key_code(123, "command down"); keys("## ")  # start of "plain"
check("F19 typing # makes the line a heading", lambda: style("plain")[1] in BOLD, lambda: style("plain"))
check("F19 styling never changes the text's size, so editing never shifts the layout", lambda: len(sizes()) == 1, sizes)

sh(CLI, f"{E}/notes.txt")
check("F19 other files are plain text", lambda: style("Title") == style("plain") and style("Title")[1] == "Regular", lambda: (style("Title"), style("plain")))

# Enter continues lists and Enter on an empty item ends them; indenting uses 2 spaces (F35).
open(f"{E}/lists.md", "w").write("")
sh(CLI, f"{E}/lists.md"); time.sleep(1.0)
for typed in ["- [x] one", "\n", "two", "\n", "\n", "1. a", "\n", "b", "\n", "\n", "x"]:
    key_code(36) if typed == "\n" else keys(typed)
keys("]", "command down"); keys("s", "command down"); time.sleep(0.3)
result = open(f"{E}/lists.md").read()
check("F35 Markdown lists continue on Enter, and an empty item ends them", lambda: result.startswith("- [x] one\n- [ ] two\n1. a\n2. b\n"), lambda: repr(result))
check("F35 Markdown files indent with 2 spaces by default", lambda: result.endswith("\n  x"), lambda: repr(result))

finish()
