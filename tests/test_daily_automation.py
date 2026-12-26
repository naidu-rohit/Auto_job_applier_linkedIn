'''
Unit tests for daily automation helpers:
- manual_login_retry fails fast in non-interactive sessions instead of looping forever
- scripts/install_macos_schedule.sh generates valid launchd plist XML and validates arguments
'''

import os
import plistlib
import subprocess
import sys
from pathlib import Path

import pytest

from modules.helpers import manual_login_retry


REPO_ROOT = Path(__file__).resolve().parent.parent
INSTALL_SCRIPT = REPO_ROOT / "scripts" / "install_macos_schedule.sh"
RUNNER_SCRIPT = REPO_ROOT / "scripts" / "run_daily.sh"


# ----------------------- manual_login_retry ---------------------------------
def test_manual_login_retry_returns_immediately_when_logged_in():
    calls = 0

    def is_logged_in():
        nonlocal calls
        calls += 1
        return True

    manual_login_retry(is_logged_in, limit=2)
    assert calls == 1


def test_manual_login_retry_raises_in_non_interactive_session(monkeypatch):
    class FakeStdout:
        def isatty(self):
            return False

    monkeypatch.setattr(sys, "stdout", FakeStdout())
    with pytest.raises(RuntimeError, match="non-interactively"):
        manual_login_retry(lambda: False, limit=2)


# ----------------------- macOS launchd plist generation ---------------------
def test_install_script_generates_valid_default_plist():
    proc = subprocess.run(
        ["bash", str(INSTALL_SCRIPT), "--print-plist"],
        capture_output=True,
        text=True,
        check=True,
    )
    plist = plistlib.loads(proc.stdout.encode("utf-8"))
    assert plist["Label"] == "com.autojobapplier.linkedin.daily"
    assert plist["StartCalendarInterval"] == {"Hour": 9, "Minute": 0}
    assert plist["ProgramArguments"] == ["/bin/bash", str(RUNNER_SCRIPT)]
    assert plist["WorkingDirectory"] == str(REPO_ROOT)


def test_install_script_custom_hour_and_minute():
    proc = subprocess.run(
        ["bash", str(INSTALL_SCRIPT), "--hour", "08", "--minute", "30", "--print-plist"],
        capture_output=True,
        text=True,
        check=True,
    )
    plist = plistlib.loads(proc.stdout.encode("utf-8"))
    assert plist["StartCalendarInterval"] == {"Hour": 8, "Minute": 30}


@pytest.mark.parametrize("args", [
    ["--hour", "24"],
    ["--minute", "60"],
    ["--hour", "abc"],
])
def test_install_script_rejects_invalid_time(args):
    proc = subprocess.run(
        ["bash", str(INSTALL_SCRIPT), *args, "--print-plist"],
        capture_output=True,
        text=True,
    )
    assert proc.returncode != 0


# ----------------------- Antigravity sidecar automation ---------------------
ANTIGRAVITY_INSTALL_SCRIPT = REPO_ROOT / "scripts" / "install_antigravity_automation.sh"


def test_antigravity_automation_generates_valid_sidecar_json():
    import json

    proc = subprocess.run(
        ["bash", str(ANTIGRAVITY_INSTALL_SCRIPT), "--print-json"],
        capture_output=True,
        text=True,
        check=True,
    )
    cfg = json.loads(proc.stdout)
    assert cfg["builtin"] == "schedule"
    assert cfg["args"][0] == "CRON_TZ=Asia/Kolkata 0 9 * * *"
    assert cfg["args"][1:3] == ["agentapi", "new-conversation"]
    assert cfg["arguments"][0]["key"] == "repo_dir"
    assert "${repo_dir}" in cfg["agent_permissions"]["workspace_uris"]


def test_antigravity_automation_custom_schedule():
    import json

    proc = subprocess.run(
        [
            "bash",
            str(ANTIGRAVITY_INSTALL_SCRIPT),
            "--hour", "08",
            "--minute", "30",
            "--tz", "America/Los_Angeles",
            "--print-json",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    cfg = json.loads(proc.stdout)
    assert cfg["args"][0] == "CRON_TZ=America/Los_Angeles 30 8 * * *"
