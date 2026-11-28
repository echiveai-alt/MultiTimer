# MultiTimer

A small, offline Mac app for pacing or measuring an interview or a focused work session.
Choose **Countdown** or **Stopwatch** before starting; both run one task at a time.

## Open the app

Double-click `dist/MultiTimer.app`. You can also drag it into your Applications folder.
The packaged app runs without Swift, Xcode, a browser, an account, or internet access.

Requires macOS 14 or later. The supplied build targets Apple silicon; building from source on
an Intel Mac produces an Intel app. The app is locally ad-hoc signed, not notarized for public distribution.

## Countdown mode

1. Add up to eight timers. Give each a task name and a duration in minutes and seconds.
   Move tasks with the arrows or remove them with the × button before starting.
2. Click **Start**. Timers run in order and advance automatically at zero.
3. Click a timer card or its completion button when that task is actually finished.
   Finishing early transfers its unused time to the next task. An expired task still needs acknowledgment.
4. A running timer turns red while any earlier task remains unfinished. Confirming those
   earlier tasks clears the warning without changing the schedule.
5. **Pause** freezes the sequence; **Resume** continues it. Completing a task while paused
   transfers the remaining time but leaves the next task paused.
6. A one-second, ascending double chime at 70% playback volume marks each handoff.
   The final timer plays a louder three-note cue at 90%, including when you finish the last task early.
   Alerts do not change your Mac’s volume.
7. **Reset** asks for confirmation, then clears the entire session and its saved progress.

Timer names, order, and durations are locked after starting. A new timer defaults to five minutes.
Durations range from one second to 9,999 minutes and 59 seconds. Blank task names become “Task N” on Start.

The pin button keeps the window above other windows, on by default. Closing the window leaves
MultiTimer running in the menu bar; use its timer icon or the Dock to reopen the window.

Keyboard shortcuts: **⌘N** adds a timer, **⌘Return** starts/resumes, **⌘P** pauses,
and **⌘Q** quits. Native text editing and keyboard button navigation are supported.

## Stopwatch mode

1. Select **Stopwatch** during setup and add up to eight named tasks in order. No durations are required.
   Switching back to Countdown before starting preserves any durations you entered.
2. Click **Start**. The active task and **Total elapsed** count up, displayed in whole seconds rounded down.
3. Use **Finish task & start next** to record the current task's duration and immediately start the next.
   The two actions share one timestamp; there is no gap or overlap. Clicking a card does not finish a stopwatch task.
4. **Pause** freezes both the task and total. Completing a task while paused selects the next task but leaves it paused.
5. Completed cards show their durations and cumulative finish times. **Finish session** freezes the final results.
6. **Undo last completion** reverses only the latest completion. Undoing a handoff assigns the next task's accrued
   time back to the preceding task, preserving the total and pause state. Undoing the final completion reopens
   the last task paused and does not count time since finishing. Undo is available after relaunch too.
7. **Run again** asks before replacing the recorded times, then returns to setup with the same names, order,
   mode, and Countdown durations. **Reset** clears the entire session after confirmation.

Elapsed time excludes explicit pauses and includes sleep or a full quit while running. Fractional precision is
kept internally. The handoff and final sounds match Countdown; restoring a stopwatch never replays sounds.
Task setup and mode selection are locked once started. Only the latest session is retained; there is no session
history or export. Mode defaults to Countdown for a fresh or reset session.

## Saved state and closing

Your session is stored only on your Mac at:

```text
~/Library/Application Support/MultiTimer/session.json
```

Configuration edits and timing transitions save automatically with atomic writes. Running Countdown timers
use absolute deadlines; Stopwatch uses accumulated elapsed time plus the current interval start timestamp.
Both keep counting across a full quit, restart, or sleep. Paused timers
remain paused. When you return, the app catches up and plays at most one relevant alert.
Already-handled alerts are not replayed. Version-one Countdown sessions load without changing their
progress; the next save upgrades storage to version two.

The app cannot play sounds while fully quit or while the Mac is asleep. Closing only the window
keeps alerts working while the Mac is awake. System mute/output volume still applies. Manually
changing the system clock changes the elapsed time represented by absolute deadlines.

A save error stays visible and is retried. Unreadable or unsupported saved data is preserved;
Reset archives it as `session-recovery-<UUID>.json` before starting fresh.
Pin and window-placement preferences are kept separately from timer session data.

## Build and test

Requires the macOS Command Line Tools and Swift 6 or later. No package downloads are needed.

```sh
./scripts/test.sh
./scripts/build-app.sh
open dist/MultiTimer.app
```

Build scripts keep compiler and package caches inside `.build/`. They disable SwiftPM’s nested
build-process sandbox to support restricted development environments; the app does not request
extra system permissions. The sound files are bundled original assets; regenerate them with
`python3 scripts/generate_sounds.py` if desired. The icon is drawn locally during packaging.

For QA without touching a real session:

```sh
open -n dist/MultiTimer.app --args --data-directory /tmp/multitimer-qa
```

Quit that QA instance before opening the app normally. The data-directory switch affects session
files; macOS window and pin preferences still belong to the same app identifier.

## Code organization

- `Sources/TimerCore`: separate deterministic Countdown and Stopwatch engines, shared mode routing,
  persisted model validation, and atomic storage.
- `Sources/MultiTimerApp`: SwiftUI interface, native window/menu-bar lifecycle, UI state, and audio.
- `Tests/TimerCoreTests`: timing, carryover, boundary, restore, and storage-failure tests.
- `scripts`: repeatable build, test, icon, and original sound generation.

See `QA.md` for validation results and remaining manual checks.
