# MultiTimer QA report

Validated on September 16, 2026, on an Apple silicon Mac running macOS 26.6.2 with Swift 6.3.3.

## Automated checks

**26 tests passed** across the timer-engine and local-persistence suites using `./scripts/test.sh`.

Coverage includes:

- Default durations, eight-timer limit, invalid durations, empty sessions, ordering, removal, and setup locking.
- Automatic handoffs, accumulated overdue tasks, acknowledgment without changing the schedule.
- Early completion and cascading carryover preserving the overall deadline.
- Pause/resume, completion while paused, repeated actions, and exact expiration-boundary clicks.
- Single final alerts, final completion while paused, eight-stage catch-up, and duplicate-alert suppression.
- Running and paused save/restore with fractional time, reset, corrupted data archival, unsupported versions,
  invalid state, and write failures preserving existing data.

## Packaged-app checks

The release app compiled without warnings, passed `codesign --verify --deep --strict`, and passed
Info.plist validation. The bundle is approximately **1.2 MB**, contains both original PCM audio assets,
and links only Apple/system frameworks. No third-party packages are required.

Interactive checks passed for:

- Compact light and dark layouts; readable running, paused, expired, completed, and overdue states.
- Task-name and duration entry, keyboard add/start/pause shortcuts, reordering, and removal.
- Eight-timer maximum, disabled Add control, scrolling, fixed controls, and automatic active-timer visibility.
- Setup locking after Start; automatic handoff through two short timers.
- An active timer remaining red until **all** earlier tasks are confirmed.
- Completion while paused carrying time forward without resuming; early final completion.
- Pin toggle state, canceling Reset, and confirmed Reset clearing the UI and removing the saved session file.
- Full quit/relaunch preserving paused time and carried time; running time correctly advancing during a full quit.
- Closing the window without quitting: a separate 30-second session handed off, ended, and persisted both
  expirations while hidden. Reopening restored the correct ended state and outstanding confirmations.

The runtime checks above used isolated temporary session folders. The app was launched under a
per-process sandbox denying outbound networking, so offline operation was exercised without changing
the Mac’s network settings. Both audio assets loaded and playback returned successfully without
an error banner, including during the hidden-window test.

## Limits of this verification

- Physical sleep/wake was not triggered on the user's Mac. Elapsed-time catch-up across multiple timers
  is covered by deterministic tests; the app subscribes to the native wake notification.
- Audible loudness on the user's speakers was not measured. The transition is a one-second double chime at
  70% player volume; the final cue is 1.7 seconds at 90%. System mute and volume still apply.
- The desktop automation tool could not inspect the system menu-bar surface. The status item and its
  Show/Pause/Resume/Quit actions are implemented; direct interaction with those menu items remains
  a manual check. Closing, background timing, reopening, and quitting were verified separately.
- Pin on/off UI state was checked; window stacking across every app/full-screen arrangement was not.
- The app targets macOS 14+, but other macOS versions and Intel hardware were not available for testing.
  The delivered build is locally signed for use on this Mac, not notarized for public distribution.

## Double-chime update

- Replaced the transition with a 1.0-second ascending double chime at 70% player volume.
- Spectral checks found fundamentals at approximately 1,046 Hz and 1,319 Hz in the two note windows.
- The 44.1 kHz, 16-bit PCM asset peaks at 26,000, leaving 2.01 dB of headroom with no clipped samples.
- The final alert remains at 90%; its source and packaged WAV files are byte-for-byte unchanged.
- The release build and strict code-signature verification passed. Packaged audio matches the source assets.
- An isolated playback harness compiled the production `SoundPlayer` and successfully played both packaged
  alerts with normal macOS audio access. The restricted development sandbox denied playback; this was an
  environment restriction, and the same check passed outside that sandbox.
- Timer-engine code and persistence formats were not changed for this audio-only update.

## Reproduce

```sh
./scripts/test.sh
./scripts/build-app.sh
open -n dist/MultiTimer.app --args --data-directory /tmp/multitimer-qa
```

For an offline QA run, quit any running copy first and execute:

```sh
sandbox-exec -p '(version 1) (allow default) (deny network-outbound)' \
  dist/MultiTimer.app/Contents/MacOS/MultiTimer --data-directory /tmp/multitimer-offline-qa
```

For an app-only light-appearance check, add `-NSRequiresAquaSystemAppearance YES` to that launch command.
This does not change the system appearance. Quit the QA instance before opening the app normally.

## Stopwatch mode update (v1.1)

**44 tests passed** in four suites using `./scripts/test.sh`. The parameterized legacy migration
case covers ready, running, paused, and ended Countdown sessions.

Additional automated coverage includes fractional handoffs without gaps, matching task/session totals,
repeated Start/Pause/Resume, completion while paused, future/duplicate completion rejection, running and
paused undo, latest-only undo, final undo without stopped-time accumulation, sleep/quit elapsed-time
restoration, zero-duration stopwatch setup, setup locking, mode switching, Run again, malformed stopwatch
state, disk round trips with persisted undo, legacy storage migration, and original-data preservation.

The release app compiled and passed strict code-signature and Info.plist checks. macOS icon conversion
and Launch Services required normal local access outside the restricted development sandbox.

Native UI checks used `/tmp/multitimer-stopwatch-qa-20261009`, leaving the normal session untouched:

- Stopwatch selection and keyboard task addition; named tasks require no duration entry.
- Keyboard Start/Pause/Resume; card clicks leave the active stopwatch task running.
- Paused handoff freezes the total and leaves the next task paused.
- Readable dark-mode task durations, cumulative finish times, active state, and final session total.
- Final completion, final undo restoring a paused task, quit/relaunch preserving paused progress.
- Closing/reopening the window preserves running timing.
- Run again confirmation: Cancel preserves results; confirmation clears times and preserves names/order/mode.

Physical sleep/wake, audible output levels, direct system menu-bar interaction, light-mode visual layout,
and the maximum eight-task layout were not manually exercised in this update. Core timing, task limit,
and persistence behavior are covered by automated tests. Prior Countdown QA above still applies.
