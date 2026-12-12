#!/bin/sh
# Claude SessionEnd hook: start one disk-clean pass in the background (systemd unit from
# agent-home's services component). Never blocks or fails the session; prints nothing.
cat >/dev/null 2>&1 || :
if command -v systemctl >/dev/null 2>&1; then
  systemctl --user start --no-block disk-clean.service >/dev/null 2>&1 || :
fi
exit 0
