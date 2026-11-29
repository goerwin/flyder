"""End-to-end check that .md files open highlighted and other files as plain text (F19). The
highlighting itself is in the editor package's tests.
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

sh(CLI, f"{E}/notes.txt")
check("F19 other files are plain text", lambda: style("Title") == style("plain") and style("Title")[1] == "Regular", lambda: (style("Title"), style("plain")))

finish()
