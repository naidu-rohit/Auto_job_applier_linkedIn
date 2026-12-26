#!/bin/bash
#
# Installs, manages, or removes the macOS launchd LaunchAgent that runs
# LinkedIn Auto Job Applier automatically every day (default: 9:00 AM local).
#
# Usage:
#   ./scripts/install_macos_schedule.sh                   # Install for 9:00 AM daily
#   ./scripts/install_macos_schedule.sh --hour 8 --minute 30
#   ./scripts/install_macos_schedule.sh --status          # Check schedule & latest log
#   ./scripts/install_macos_schedule.sh --run-now         # Trigger a run immediately
#   ./scripts/install_macos_schedule.sh --uninstall       # Remove the daily schedule
#   ./scripts/install_macos_schedule.sh --print-plist     # Preview generated plist XML

set -euo pipefail

LABEL="com.autojobapplier.linkedin.daily"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
RUNNER="$SCRIPT_DIR/run_daily.sh"
LOG_DIR="$REPO_DIR/logs/daily"
PLIST_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$PLIST_DIR/$LABEL.plist"

HOUR=9
MINUTE=0
ACTION="install"

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Schedules LinkedIn Auto Job Applier to run daily via macOS launchd.

Options:
  --hour <0-23>     Hour of day in 24-hour local time (default: 9)
  --minute <0-59>   Minute of the hour (default: 0)
  --status          Show current LaunchAgent status and most recent log
  --run-now         Trigger the scheduled job immediately
  --uninstall       Unload and remove the LaunchAgent
  --print-plist     Print the generated launchd plist XML and exit
  -h, --help        Show this help message
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --hour)
            [ $# -ge 2 ] || { echo "Error: --hour requires a value" >&2; exit 1; }
            HOUR="$2"
            shift 2
            ;;
        --minute)
            [ $# -ge 2 ] || { echo "Error: --minute requires a value" >&2; exit 1; }
            MINUTE="$2"
            shift 2
            ;;
        --status)
            ACTION="status"
            shift
            ;;
        --run-now)
            ACTION="run-now"
            shift
            ;;
        --uninstall)
            ACTION="uninstall"
            shift
            ;;
        --print-plist)
            ACTION="print-plist"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

# Validate hour and minute are integers in range
case "$HOUR" in
    ''|*[!0-9]*) echo "Error: --hour must be an integer between 0 and 23." >&2; exit 1 ;;
esac
case "$MINUTE" in
    ''|*[!0-9]*) echo "Error: --minute must be an integer between 0 and 59." >&2; exit 1 ;;
esac
# Strip leading zeros safely for arithmetic comparison
HOUR_NUM=$((10#$HOUR))
MINUTE_NUM=$((10#$MINUTE))
if [ "$HOUR_NUM" -lt 0 ] || [ "$HOUR_NUM" -gt 23 ]; then
    echo "Error: --hour must be between 0 and 23." >&2
    exit 1
fi
if [ "$MINUTE_NUM" -lt 0 ] || [ "$MINUTE_NUM" -gt 59 ]; then
    echo "Error: --minute must be between 0 and 59." >&2
    exit 1
fi

xml_escape() {
    printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'
}

generate_plist() {
    local esc_runner esc_repo esc_log
    esc_runner="$(xml_escape "$RUNNER")"
    esc_repo="$(xml_escape "$REPO_DIR")"
    esc_log="$(xml_escape "$LOG_DIR/launchd.log")"
    cat <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>

    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$esc_runner</string>
    </array>

    <key>WorkingDirectory</key>
    <string>$esc_repo</string>

    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key>
        <integer>$HOUR_NUM</integer>
        <key>Minute</key>
        <integer>$MINUTE_NUM</integer>
    </dict>

    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    </dict>

    <key>StandardOutPath</key>
    <string>$esc_log</string>

    <key>StandardErrorPath</key>
    <string>$esc_log</string>

    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
EOF
}

if [ "$ACTION" = "print-plist" ]; then
    generate_plist
    exit 0
fi

if [ "$(uname -s)" != "Darwin" ]; then
    echo "Error: launchd scheduling is only supported on macOS (detected: $(uname -s))." >&2
    echo "Tip: use --print-plist to preview the plist XML, or schedule scripts/run_daily.sh with cron/systemd on Linux." >&2
    exit 1
fi

UID_NUM="$(id -u)"
DOMAIN="gui/$UID_NUM"

case "$ACTION" in
    uninstall)
        launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || launchctl unload "$PLIST_PATH" 2>/dev/null || true
        if [ -f "$PLIST_PATH" ]; then
            rm -f "$PLIST_PATH"
            echo "Removed LaunchAgent: $PLIST_PATH"
        else
            echo "LaunchAgent was not installed ($PLIST_PATH not found)."
        fi
        exit 0
        ;;

    status)
        if [ -f "$PLIST_PATH" ]; then
            echo "Plist:  $PLIST_PATH (installed)"
        else
            echo "Plist:  $PLIST_PATH (NOT installed)"
        fi
        echo ""
        if launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
            echo "Status: LOADED in $DOMAIN"
            launchctl print "$DOMAIN/$LABEL" | grep -E 'state =|last exit code|runs =' || true
        else
            echo "Status: NOT loaded"
        fi
        echo ""
        LATEST_LOG="$(ls -t "$LOG_DIR"/2*.log 2>/dev/null | head -n 1 || true)"
        if [ -n "$LATEST_LOG" ]; then
            echo "Latest run log: $LATEST_LOG"
            tail -n 15 "$LATEST_LOG"
        else
            echo "No daily run logs found yet in $LOG_DIR"
        fi
        exit 0
        ;;

    run-now)
        if ! launchctl print "$DOMAIN/$LABEL" >/dev/null 2>&1; then
            echo "LaunchAgent is not loaded yet. Run ./scripts/install_macos_schedule.sh first." >&2
            exit 1
        fi
        echo "Triggering $LABEL now..."
        launchctl kickstart -k "$DOMAIN/$LABEL"
        echo "Started in background. Watch logs in: $LOG_DIR"
        exit 0
        ;;

    install)
        chmod +x "$RUNNER"
        mkdir -p "$PLIST_DIR" "$LOG_DIR"

        generate_plist > "$PLIST_PATH"

        if command -v plutil >/dev/null 2>&1; then
            plutil -lint "$PLIST_PATH" >/dev/null
        fi

        # Unload any previous version cleanly before loading the updated plist
        launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || launchctl unload "$PLIST_PATH" 2>/dev/null || true
        if ! launchctl bootstrap "$DOMAIN" "$PLIST_PATH" 2>/dev/null; then
            launchctl load -w "$PLIST_PATH"
        fi

        FORMATTED_TIME="$(printf '%02d:%02d' "$HOUR_NUM" "$MINUTE_NUM")"
        echo ""
        echo "========================================================"
        echo "  Daily LinkedIn Auto Job Applier schedule installed!"
        echo "========================================================"
        echo "  Schedule:  Every day at $FORMATTED_TIME local time"
        echo "  Plist:     $PLIST_PATH"
        echo "  Runner:    $RUNNER"
        echo "  Logs:      $LOG_DIR/"
        echo ""
        echo "  Useful commands:"
        echo "    Test now:   ./scripts/install_macos_schedule.sh --run-now"
        echo "    Status:     ./scripts/install_macos_schedule.sh --status"
        echo "    Uninstall:  ./scripts/install_macos_schedule.sh --uninstall"
        echo ""
        ;;
esac
