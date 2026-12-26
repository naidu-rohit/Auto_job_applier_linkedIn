#!/bin/bash
#
# Installs or removes a local Antigravity App Automation (sidecar) that runs
# LinkedIn Auto Job Applier daily via Antigravity's built-in scheduler and
# posts a summary in a fresh Antigravity conversation.
#
# Installs to: ~/.gemini/config/sidecars/linkedin-daily-applier/sidecar.json
# After installing, open the Automations tab in the Antigravity App, review the
# folder & permissions, and turn the automation On.
#
# Usage:
#   ./scripts/install_antigravity_automation.sh
#   ./scripts/install_antigravity_automation.sh --hour 9 --minute 0 --tz Asia/Kolkata
#   ./scripts/install_antigravity_automation.sh --print-json
#   ./scripts/install_antigravity_automation.sh --uninstall

set -euo pipefail

SIDECAR_ID="linkedin-daily-applier"
SIDECAR_DIR="$HOME/.gemini/config/sidecars/$SIDECAR_ID"
SIDECAR_FILE="$SIDECAR_DIR/sidecar.json"

HOUR=9
MINUTE=0
TIMEZONE="Asia/Kolkata"
ACTION="install"

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Installs a local Antigravity App Automation (sidecar.json) for daily LinkedIn
job applications.

Options:
  --hour <0-23>     Hour of day in 24-hour time (default: 9)
  --minute <0-59>   Minute of the hour (default: 0)
  --tz <IANA zone>  IANA timezone for CRON_TZ (default: Asia/Kolkata)
  --print-json      Print the generated sidecar.json and exit
  --uninstall       Remove ~/.gemini/config/sidecars/$SIDECAR_ID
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
        --tz)
            [ $# -ge 2 ] || { echo "Error: --tz requires a value" >&2; exit 1; }
            TIMEZONE="$2"
            shift 2
            ;;
        --print-json)
            ACTION="print-json"
            shift
            ;;
        --uninstall)
            ACTION="uninstall"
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

case "$HOUR" in
    ''|*[!0-9]*) echo "Error: --hour must be an integer between 0 and 23." >&2; exit 1 ;;
esac
case "$MINUTE" in
    ''|*[!0-9]*) echo "Error: --minute must be an integer between 0 and 59." >&2; exit 1 ;;
esac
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

generate_json() {
    local formatted_time
    formatted_time="$(printf '%02d:%02d' "$HOUR_NUM" "$MINUTE_NUM")"
    cat <<EOF
{
  "display_name": "Daily LinkedIn Auto Job Applier",
  "description": "Runs the local LinkedIn Auto Job Applier daily at $formatted_time ($TIMEZONE) and reports applied jobs, external ATS links, and any login/error alerts.",
  "builtin": "schedule",
  "args": [
    "CRON_TZ=$TIMEZONE $MINUTE_NUM $HOUR_NUM * * *",
    "agentapi",
    "new-conversation",
    "--",
    "In \${repo_dir}, run ./scripts/run_daily.sh to execute today's LinkedIn job application run. When it finishes, read the newest log in logs/daily/ and summarize: (1) Jobs Easy Applied, (2) External job links collected, (3) Failed and skipped counts, and (4) any LinkedIn login/2FA or Chrome errors that need my attention."
  ],
  "arguments": [
    {
      "key": "repo_dir",
      "description": "Local folder containing your Auto_job_applier_linkedIn repository",
      "workspace_arg": {}
    }
  ],
  "agent_permissions": {
    "workspace_uris": [
      "\${repo_dir}"
    ],
    "access_grants": [
      "command(./scripts/run_daily.sh)",
      "read_file(\${repo_dir}/logs/daily)"
    ]
  }
}
EOF
}

case "$ACTION" in
    print-json)
        generate_json
        exit 0
        ;;
    uninstall)
        if [ -d "$SIDECAR_DIR" ]; then
            rm -rf "$SIDECAR_DIR"
            echo "Removed Antigravity Automation sidecar: $SIDECAR_DIR"
        else
            echo "Antigravity Automation sidecar not found at $SIDECAR_DIR"
        fi
        exit 0
        ;;
    install)
        mkdir -p "$SIDECAR_DIR"
        generate_json > "$SIDECAR_FILE"
        FORMATTED_TIME="$(printf '%02d:%02d' "$HOUR_NUM" "$MINUTE_NUM")"
        echo ""
        echo "========================================================"
        echo "  Antigravity Automation installed (Paused by default)"
        echo "========================================================"
        echo "  Sidecar:   $SIDECAR_FILE"
        echo "  Schedule:  Daily at $FORMATTED_TIME ($TIMEZONE)"
        echo ""
        echo "  Next steps in the Antigravity App:"
        echo "    1. Open the Automations tab in the left sidebar."
        echo "    2. Find 'Daily LinkedIn Auto Job Applier' under Paused."
        echo "    3. Turn it On -> pick your Auto_job_applier_linkedIn folder -> approve permissions."
        echo "    4. Click 'Run Now' to verify your first automated run."
        echo ""
        ;;
esac
