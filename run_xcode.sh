#!/bin/bash
# OmniSwitch — Native macOS keyboard window switcher & snippet launcher
# Copyright (C) 2026 Orbit
# License: GPL-3.0 (see LICENSE) — https://www.gnu.org/licenses/gpl-3.0.html

open -a Xcode

sleep 2

osascript <<EOF
tell application "Xcode"
    activate
end tell

delay 1

tell application "System Events"

    -- Cmd + R
    keystroke "r" using command down

    delay 5

    -- 第一次 Cmd
    key down command
    delay 0.05
    key up command

    delay 0.1

    -- 第二次 Cmd
    key down command
    delay 0.05
    key up command

end tell
EOF
