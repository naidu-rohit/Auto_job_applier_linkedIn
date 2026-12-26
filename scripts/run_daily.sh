#!/bin/bash
#
# Daily unattended runner for LinkedIn Auto Job Applier (macOS / Linux).
# Invoked automatically by launchd (see scripts/install_macos_schedule.sh),
# or run manually any time via: ./scripts/run_daily.sh

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_DIR" || exit 1

# Ensure common macOS paths (Homebrew on Apple Silicon / Intel) are on PATH
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

LOG_DIR="$REPO_DIR/logs/daily"
mkdir -p "$LOG_DIR"

TIMESTAMP="$(date '+%Y-%m-%d_%H-%M-%S')"
RUN_LOG="$LOG_DIR/$TIMESTAMP.log"
LOCK_DIR="$LOG_DIR/.daily_run.lock"

notify_macos() {
    local title="$1"
    local message="$2"
    if command -v osascript >/dev/null 2>&1; then
        # Escape double quotes and backslashes for AppleScript string literals
        local safe_title safe_msg
        safe_title="$(printf '%s' "$title" | sed 's/\\/\\\\/g; s/"/\\"/g')"
        safe_msg="$(printf '%s' "$message" | sed 's/\\/\\\\/g; s/"/\\"/g')"
        osascript -e "display notification \"$safe_msg\" with title \"$safe_title\"" >/dev/null 2>&1 || true
    fi
}

# Prevent overlapping runs using an atomic lock directory (portable on macOS)
acquire_lock() {
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        echo "$$" > "$LOCK_DIR/pid"
        return 0
    fi

    # Check if the existing lock belongs to a dead/stale process
    if [ -f "$LOCK_DIR/pid" ]; then
        local existing_pid
        existing_pid="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
        if [ -n "$existing_pid" ] && ! kill -0 "$existing_pid" 2>/dev/null; then
            rm -rf "$LOCK_DIR"
            if mkdir "$LOCK_DIR" 2>/dev/null; then
                echo "$$" > "$LOCK_DIR/pid"
                return 0
            fi
        fi
    fi

    return 1
}

cleanup_lock() {
    if [ -f "$LOCK_DIR/pid" ] && [ "$(cat "$LOCK_DIR/pid" 2>/dev/null || true)" = "$$" ]; then
        rm -rf "$LOCK_DIR"
    fi
}

if ! acquire_lock; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Another daily run is already in progress. Skipping." >> "$RUN_LOG"
    exit 0
fi
trap cleanup_lock EXIT INT TERM

# Prune daily logs older than 30 days
find "$LOG_DIR" -maxdepth 1 -name '*.log' -type f -mtime +30 -delete 2>/dev/null || true

{
    echo "========================================================"
    echo "  LinkedIn Auto Job Applier - Daily Run"
    echo "  Started: $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo "  Repo:    $REPO_DIR"
    echo "========================================================"
} >> "$RUN_LOG"

VENV_PY="$REPO_DIR/.venv/bin/python"

# Ensure virtual environment and dependencies exist
if [ ! -x "$VENV_PY" ]; then
    if ! command -v python3 >/dev/null 2>&1; then
        echo "[ERROR] python3 not found on PATH." >> "$RUN_LOG"
        notify_macos "LinkedIn Auto Applier" "Failed: python3 not found. Check $RUN_LOG"
        exit 1
    fi
    echo "Creating virtual environment (.venv)..." >> "$RUN_LOG"
    if ! python3 -m venv "$REPO_DIR/.venv" >> "$RUN_LOG" 2>&1; then
        echo "[ERROR] Failed to create .venv." >> "$RUN_LOG"
        notify_macos "LinkedIn Auto Applier" "Failed to create Python venv. Check $RUN_LOG"
        exit 1
    fi
fi

if [ ! -f "$REPO_DIR/.venv/.deps_installed" ]; then
    echo "Installing Python dependencies..." >> "$RUN_LOG"
    if "$VENV_PY" -m pip install --quiet --upgrade pip >> "$RUN_LOG" 2>&1 \
        && "$VENV_PY" -m pip install --quiet -r "$REPO_DIR/requirements.txt" >> "$RUN_LOG" 2>&1; then
        touch "$REPO_DIR/.venv/.deps_installed"
    else
        echo "[ERROR] Failed to install requirements.txt." >> "$RUN_LOG"
        notify_macos "LinkedIn Auto Applier" "Dependency install failed. Check $RUN_LOG"
        exit 1
    fi
fi

# Run the bot unbuffered; stdout is redirected to a file so runAiBot.py
# automatically runs in non-interactive mode (no blocking Tk dialogs).
# On macOS, caffeinate -i prevents idle sleep during the run cleanly.
BOT_EXIT=0
if command -v caffeinate >/dev/null 2>&1; then
    caffeinate -i "$VENV_PY" -u "$REPO_DIR/runAiBot.py" >> "$RUN_LOG" 2>&1 || BOT_EXIT=$?
else
    "$VENV_PY" -u "$REPO_DIR/runAiBot.py" >> "$RUN_LOG" 2>&1 || BOT_EXIT=$?
fi

{
    echo ""
    echo "========================================================"
    echo "  Finished: $(date '+%Y-%m-%d %H:%M:%S %Z') (exit=$BOT_EXIT)"
    echo "========================================================"
} >> "$RUN_LOG"

# Extract summary counts if present
APPLIED_COUNT="$(grep -E '^Jobs Easy Applied:' "$RUN_LOG" | tail -n 1 | awk '{print $NF}')"
FAILED_COUNT="$(grep -E '^Failed jobs:' "$RUN_LOG" | tail -n 1 | awk '{print $NF}')"

if grep -q "LinkedIn login required" "$RUN_LOG"; then
    notify_macos "LinkedIn Auto Applier — Login Needed" "Session expired or login failed. Run ./start.command to sign in again."
    exit 1
elif [ "$BOT_EXIT" -ne 0 ] || grep -q "In Applier Main" "$RUN_LOG"; then
    notify_macos "LinkedIn Auto Applier — Error" "Run ended with an error. Check logs/daily/$TIMESTAMP.log"
    exit 1
else
    SUMMARY_MSG="Daily run complete."
    if [ -n "$APPLIED_COUNT" ]; then
        SUMMARY_MSG="Applied: ${APPLIED_COUNT}, Failed: ${FAILED_COUNT:-0}. Log: logs/daily/$TIMESTAMP.log"
    fi
    notify_macos "LinkedIn Auto Applier" "$SUMMARY_MSG"
fi

exit 0
