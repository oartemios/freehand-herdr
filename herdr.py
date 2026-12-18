"""Herdr (hc) agent integration: live status and resume for the Herdr sidebar.

Active only inside a Herdr terminal (HC_TERMINAL_ID is set). Freehand then reports
its turn state over OSC 7501 (``state=<state>:app=freehand``) so Herdr shows it as a
live agent with a spinner, and advertises an OSC 7577 resume command so ``hc keep``
can recover a lost session. Sequences go to the controlling terminal, bypassing the
TUI's stdout, and are deduplicated. Outside Herdr every method is a no-op.

Protocol (matches opencode/claude): ESC ] 7501 ; state=<state>:app=<name> ESC \\
States: idle, working, done, blocked, error. Resume: ESC ] 7577 ; <command> ESC \\
"""
from __future__ import annotations

import os
import threading

STATES = frozenset(("idle", "working", "done", "blocked", "error"))
_WORKING = frozenset(("model_call", "tool_start", "delivered", "retry", "steered"))
_BLOCKED = frozenset(("blocked", "permission", "need_login"))


class HerdrBridge:
    def __init__(self, app: str = "freehand") -> None:
        self.app = app
        self.enabled = bool(os.environ.get("HC_TERMINAL_ID"))
        self._lock = threading.Lock()
        self._last: str | None = None
        self._fd: int | None = None
        if self.enabled:
            self._fd = self._open()
            if self._fd is None:
                self.enabled = False

    def _open(self) -> int | None:
        try:
            return os.open("/dev/tty", os.O_WRONLY | os.O_NOCTTY)
        except OSError:
            return 1 if os.isatty(1) else None

    def _write(self, payload: str) -> None:
        if not self.enabled or self._fd is None:
            return
        seq = ("\x1b]" + payload + "\x1b\\").encode("utf-8")
        with self._lock:
            try:
                os.write(self._fd, seq)
            except OSError:
                pass

    def status(self, state: str) -> None:
        if state not in STATES or state == self._last:
            return
        self._last = state
        self._write(f"7501;state={state}:app={self.app}")

    def observe(self, kind: str) -> None:
        if kind in _WORKING:
            self.status("working")
        elif kind in _BLOCKED:
            self.status("blocked")

    def resume(self, command: str) -> None:
        self._write(f"7577;{command}")

    def close(self) -> None:
        if self._fd is not None and self._fd > 2:
            try:
                os.close(self._fd)
            except OSError:
                pass
            self._fd = None
