#!/bin/bash
# Run from cron as root. drive_temp_hook.sh holds a lock, so extra launches exit immediately.
nohup "$(dirname "$0")/drive_temp_hook.sh" >/dev/null 2>&1 &
