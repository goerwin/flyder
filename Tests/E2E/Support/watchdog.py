"""Watches for things outside the test that get in its way while a suite runs: alerts and
dialogs (macOS, other apps, or Flyder's "reopen windows?" prompt after a crash), and other apps
coming to the front. Prints one line per new event, with the time, until it's stopped.
Usage: python3 watchdog.py > log"""
import subprocess, sys, time

# Front app, then the subroles of its windows, one AppleScript call (~50ms).
SCRIPT = '''tell application "System Events"
    set p to first process whose frontmost is true
    set roles to {}
    try
        set roles to subrole of every window of p
    end try
    return (name of p) & "|" & (roles as text)
end tell'''

last = None
while True:
    out = subprocess.run(["osascript", "-e", SCRIPT], capture_output=True, text=True).stdout.strip()
    app, _, roles = out.partition("|")
    event = None
    if "AXDialog" in roles or "AXSystemDialog" in roles:
        event = f"alert or dialog in front: {app}"
    elif app and app != "Flyder":
        event = f"in front: {app}"
    if event and event != last:
        print(time.strftime("%H:%M:%S"), event, flush=True)
    last = event
    time.sleep(0.4)
