"""End-to-end check of gitignored files (F29): muted in the sidebar, skipped by Cmd+P.
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "Support"))
from e2e import *
SESSION = f"{E}/session13.json"
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def ignored(): return [name for name, help in zip(rows(), ui(f"get help of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")) if help.endswith(" (ignored)")]
def row(name): return f"row {rows().index(name) + 1} of {OUTLINE}"
def palette(): return ui("get value of static text 1 of every UI element of every row of table 1 of last scroll area of front window")

P = f"{E}/proj"
for path, text in {"docs/a.md": "# a\n", "build/out.md": "x\n", "node_modules/pkg/index.md": "x\n", ".gitignore": "build/\nnode_modules/\n.env\n",
                   ".env": "S=1\n", "README.md": "# r\n", ".DS_Store": "", ".git/HEAD": "ref\n"}.items():
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P, f"{P}/README.md"); time.sleep(1.0)

check("F29 the sidebar shows ignored files and dotfiles, but not .git or .DS_Store",
      lambda: rows() == ["build", "docs", "node_modules", ".env", ".gitignore", "README.md"], lambda: rows())
check("F29 ignored ones are muted", lambda: ignored() == ["build", "node_modules", ".env"], lambda: ignored())
ui(f'click (first UI element of UI element 1 of {row("node_modules")} whose role is "AXDisclosureTriangle")'); time.sleep(0.4)
ui(f'click (first UI element of UI element 1 of {row("pkg")} whose role is "AXDisclosureTriangle")'); time.sleep(0.4)
check("F29 an ignored folder's contents show when expanded, muted too", lambda: "index.md" in rows() and {"pkg", "index.md"} <= set(ignored()), lambda: rows())

keys("p", "command down"); keys("md")
check("F29 Cmd+P skips ignored files", lambda: "out.md" not in palette() and "index.md" not in palette() and "a.md" in palette(), lambda: palette())
key_code(53)
keys("p", "command down"); keys("gitign")
check("F29 Cmd+P finds dotfiles that aren't ignored", lambda: ".gitignore" in palette(), lambda: palette())
key_code(53)

sh(CLI, f"{P}/build/out.md"); time.sleep(0.8)
selected = ui(f"get value of static text 1 of UI element 1 of (first row of {OUTLINE} whose selected is true)")
check("F25 opening an ignored file reveals it in the sidebar", lambda: selected == "out.md", lambda: selected)

sh(CLI, "--quit"); time.sleep(0.8)
finish()
