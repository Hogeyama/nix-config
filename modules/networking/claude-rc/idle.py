"""Stop an unused Claude Remote Control service.

  idle.py hook STATE_DIR          Claude Code hook: record what a session does
  idle.py check NAME=STATE_DIR... print the names whose sessions are all unused

Each session has one file in STATE_DIR holding "busy" or "idle"; its mtime is
when that was recorded. STATE_DIR/started is created when the service starts.
"""
import json
import os
import re
import sys
import time
from pathlib import Path

IDLE_LIMIT = 2 * 3600
# A busy session that reports nothing for this long was interrupted, which
# runs no hook, or is stuck.
BUSY_LIMIT = 6 * 3600

BUSY = {"UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure"}


def next_state(event):
    """"busy", "idle", "gone", or None to leave the record alone."""
    name = event.get("hook_event_name")
    if name in BUSY:
        return "busy"
    if name == "Stop":
        return "idle"
    # Waiting for an answer counts as unused. Other notifications, such as
    # idle_prompt a minute after Stop, must not restart the clock.
    if name == "Notification" and event.get("notification_type") == "permission_prompt":
        return "idle"
    if name == "SessionEnd":
        return "gone"
    return None


def record(state_dir, event):
    session = event.get("session_id", "")
    state = next_state(event)
    if state is None or not re.fullmatch(r"[0-9A-Za-z-]{1,64}", session):
        return
    path = Path(state_dir) / f"{session}.session"
    if state == "gone":
        path.unlink(missing_ok=True)
        # The time since the last session ended counts, not since the start.
        (Path(state_dir) / "started").touch()
        return
    tmp = path.with_suffix(f".{os.getpid()}.tmp")
    tmp.write_text(state)
    tmp.replace(path)


def unused(state_dir, now):
    """True if no session is busy and all have been idle for IDLE_LIMIT."""
    try:
        latest = (Path(state_dir) / "started").stat().st_mtime
    except FileNotFoundError:
        return False  # not running
    for path in Path(state_dir).glob("*.session"):
        try:
            state, since = path.read_text(), path.stat().st_mtime
        except FileNotFoundError:
            continue
        if state == "busy" and now - since < BUSY_LIMIT:
            return False
        if state != "busy":
            latest = max(latest, since)
    return now - latest >= IDLE_LIMIT


def main(argv):
    if len(argv) == 3 and argv[1] == "hook":
        # A hook must never get in the way of the session.
        try:
            record(argv[2], json.load(sys.stdin))
        except (OSError, ValueError, AttributeError, TypeError) as e:
            print(f"claude-rc idle hook: {e}", file=sys.stderr)
        return 0
    if len(argv) >= 2 and argv[1] == "check":
        for arg in argv[2:]:
            name, state_dir = arg.split("=", 1)
            if unused(state_dir, time.time()):
                print(name)
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
