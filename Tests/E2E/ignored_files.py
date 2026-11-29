"""End-to-end check of gitignored files (F29): muted in the sidebar, skipped by Cmd+P.
Usage: python3 <script> <Flyder.app> <work dir>."""
import os, subprocess, sys, time
APP = os.path.abspath(sys.argv[1]); E = sys.argv[2]; CLI = f"{APP}/Contents/MacOS/flyder-cli"; SESSION = f"{E}/session13.json"
def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
def ui(s): return sh("osascript", "-e", f'tell application "System Events" to tell process "Flyder" to {s}')
def front(): ui("set frontmost to true"); time.sleep(0.2)
def keys(k, mods=""):
    front(); sh("osascript", "-e", f'tell application "System Events" to keystroke "{k}"' + (f" using {{{mods}}}" if mods else "")); time.sleep(0.5)
def key_code(c): front(); sh("osascript", "-e", f'tell application "System Events" to key code {c}'); time.sleep(0.5)
OUTLINE = "outline 1 of scroll area 1 of front window"
def rows(): return ui(f"get value of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")
def ignored(): return [name for name, help in zip(rows(), ui(f"get help of static text 1 of UI element 1 of every row of {OUTLINE}").split(", ")) if help.endswith(" (ignored)")]
def row(name): return f"row {rows().index(name) + 1} of {OUTLINE}"
def palette(): return ui("get value of static text 1 of every UI element of every row of table 1 of last scroll area of front window")
ok = True
def check(name, cond, detail=""):
    global ok; ok &= bool(cond); print(("PASS " if cond else "FAIL ") + name + (f"  [{detail}]" if detail else ""))

P = f"{E}/proj"
for path, text in {"docs/a.md": "# a\n", "build/out.md": "x\n", "node_modules/pkg/index.md": "x\n", ".gitignore": "build/\nnode_modules/\n.env\n",
                   ".env": "S=1\n", "README.md": "# r\n", ".DS_Store": "", ".git/HEAD": "ref\n"}.items():
    os.makedirs(os.path.dirname(f"{P}/{path}"), exist_ok=True); open(f"{P}/{path}", "w").write(text)
sh("killall", "Flyder"); time.sleep(0.5)
if os.path.exists(SESSION): os.remove(SESSION)
sh("open", "-a", APP, "--env", f"FLYDER_SESSION_PATH={SESSION}"); time.sleep(1.5)
sh(CLI, P, f"{P}/README.md"); time.sleep(1.0)

check("F29 the sidebar shows ignored files and dotfiles, but not .git or .DS_Store",
      rows() == ["build", "docs", "node_modules", ".env", ".gitignore", "README.md"], rows())
check("F29 ignored ones are muted", ignored() == ["build", "node_modules", ".env"], ignored())
ui(f'click (first UI element of UI element 1 of {row("node_modules")} whose role is "AXDisclosureTriangle")'); time.sleep(0.4)
ui(f'click (first UI element of UI element 1 of {row("pkg")} whose role is "AXDisclosureTriangle")'); time.sleep(0.4)
check("F29 an ignored folder's contents show when expanded, muted too", "index.md" in rows() and {"pkg", "index.md"} <= set(ignored()), rows())

keys("p", "command down"); keys("md")
check("F29 Cmd+P skips ignored files", "out.md" not in palette() and "index.md" not in palette() and "a.md" in palette(), palette())
key_code(53)
keys("p", "command down"); keys("gitign")
check("F29 Cmd+P finds dotfiles that aren't ignored", ".gitignore" in palette(), palette())
key_code(53)

sh(CLI, f"{P}/build/out.md"); time.sleep(0.8)
selected = ui(f"get value of static text 1 of UI element 1 of (first row of {OUTLINE} whose selected is true)")
check("F25 opening an ignored file reveals it in the sidebar", selected == "out.md", selected)

sh(CLI, "--quit"); time.sleep(0.8)
print("ALL PASS" if ok else "SOME FAILED")
sys.exit(0 if ok else 1)
