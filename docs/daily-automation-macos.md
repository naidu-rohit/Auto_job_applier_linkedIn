# Daily Automation on macOS (`launchd`)

This guide sets up **Auto Job Applier** to run automatically every morning at **9:00 AM** local time on your Mac using macOS `launchd`.

Unlike `cron`, macOS `launchd` automatically runs a missed job when your Mac wakes from sleep, runs inside your desktop session (so Google Chrome works reliably), and sends you a macOS notification when each run finishes.

---

## 1. One-time configuration

First, configure your profile, resume, search terms, filters, and LinkedIn credentials using the built-in control panel:

```bash
./start.command
```

In the control panel (saved locally in `user_config.json`, which is git-ignored):

1. Fill in **Account**, **Profile**, **Search**, and **Filters** and click **Save**.
2. In **Run settings**, verify these recommended settings for unattended daily runs:
   - **`stop_before_submit`**: `False` (to submit applications for real; set `True` first if you want a test dry run).
   - **`run_non_stop`**: `False` (so each daily run finishes cleanly after one pass instead of looping forever).
   - **`keep_screen_awake`**: `False` (the daily runner uses macOS `caffeinate -i` natively, so it doesn't need Accessibility permissions for `pyautogui`).
   - **`run_in_background`**: `False` for your first run so you can see Chrome and complete any LinkedIn 2FA/checkpoint; you can switch to `True` later if you prefer headless runs.
   - **`safe_mode`**: `True` (default — uses a dedicated Chrome profile at `~/Library/Application Support/Google/Chrome/auto-job-apply-profile` so your LinkedIn session persists across daily runs without interfering with your personal Chrome).

## 2. One-time LinkedIn sign-in

Before turning on the daily schedule, click **Start** once in the control panel (or run `.venv/bin/python runAiBot.py`) so Chrome opens its dedicated profile and you can complete any LinkedIn 2FA/security check once. After that, the saved cookies in `auto-job-apply-profile` are reused on future daily runs.

> **Note:** If your LinkedIn session later expires or triggers a verification challenge during an unattended run, the bot exits cleanly instead of hanging and sends you a **"Login Needed"** macOS notification. Re-run `./start.command` once to sign in again.

## 3. Install the 9:00 AM daily schedule

From the repository folder in Terminal:

```bash
chmod +x scripts/run_daily.sh scripts/install_macos_schedule.sh
./scripts/install_macos_schedule.sh
```

This creates and loads `~/Library/LaunchAgents/com.autojobapplier.linkedin.daily.plist` scheduled for **09:00** every day.

### Customize the schedule time

```bash
./scripts/install_macos_schedule.sh --hour 8 --minute 30
```

## 4. Test, monitor, and manage

- **Trigger a run immediately** (to verify everything works end-to-end):
  ```bash
  ./scripts/install_macos_schedule.sh --run-now
  ```
- **Check schedule status and latest log:**
  ```bash
  ./scripts/install_macos_schedule.sh --status
  ```
- **Inspect logs:** Per-run logs are saved to `logs/daily/YYYY-MM-DD_HH-MM-SS.log` (automatically pruned after 30 days).
- **Pause / remove the daily schedule:**
  ```bash
  ./scripts/install_macos_schedule.sh --uninstall
  ```

## Notes & Troubleshooting

- **Mac asleep at 9:00 AM?** `launchd` will automatically launch the missed run as soon as your Mac wakes up (as long as your user account is logged in). If the Mac is completely powered off, the run is skipped until the next day.
- **No overlapping runs:** `scripts/run_daily.sh` uses a lock directory (`logs/daily/.daily_run.lock`) so a second run won't start while one is already in progress.
- **Keep Chrome updated:** If Chrome auto-updates, `auto_manage_driver = True` (the default) automatically fetches a matching ChromeDriver.
