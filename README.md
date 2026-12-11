# NightOwl

Menu bar indicator and switch for keeping a Mac awake.

- Brown owl with closed eyes (as in the app icon): NightOwl's **Keep Mac Awake** switch is on; the display may still sleep.
- Blue owl with open eyes: **Keep Display On Too** is also on.
- White owl with closed eyes: the switch is off, but another source is keeping the Mac from idle sleep.
- Gray owl with closed eyes: the Mac can sleep normally.

Sources that count as keeping the Mac awake:

- System Settings sleep set to "never" for the current power source (Battery > Options > "Prevent automatic sleeping on power adapter when the display is off")
- Any process holding a sleep-prevention power assertion: `caffeinate`, Claude Code (which runs `caffeinate` while working), the Claude desktop app "Keep computer awake" switch, video calls, audio playback, etc.

**Duration** (under Keep Mac Awake) sets how long the switch stays on: Until Turned Off, 15 minutes to 8 hours, or a custom value (minutes or h:mm, up to 7 days). The choice is remembered and applies each time the switch is turned on; changing it while the switch is on restarts the countdown from now. While a countdown runs, the menu and tooltip show when the switch turns off. When it runs out, both Keep Mac Awake and Keep Display On Too turn off.

The menu shows when the Mac last fully woke from sleep and what woke it (keyboard or trackpad, lid, power button, etc.; maintenance dark wakes are not counted), and lists what is currently keeping the Mac awake. Each process row has a **Show in Activity Monitor** button; processes you own also get **Quit** and **Force Quit** buttons (after confirmation). For `caffeinate`, only `caffeinate` itself is ended, not the terminal or Claude Code that started it. Assertions a daemon holds on behalf of an app (e.g. `coreaudiod` for audio playback) are attributed to, and quit, that app.

Ignored: powerd's built-in "prevent sleep while display is on" assertion, runningboardd background-task completions, and assertions younger than 3 seconds.

## Build

```sh
./build.sh            # builds build/NightOwl.app
./build.sh install    # also copies it to /Applications
```

Requires the Xcode command line tools. macOS 13+.

Show in Activity Monitor filters Activity Monitor's list to the process when NightOwl has Accessibility permission (System Settings > Privacy & Security > Accessibility); otherwise it just opens Activity Monitor. Built with `--cert IDENTITY` or `--bundle-id`, the permission carries over to new builds; signed ad hoc (the default), it must be re-granted after each rebuild.

## Limits

- Closing the lid still sleeps the Mac unless it is in clamshell mode (power + external display).
- Processes owned by root or another user (e.g. `sudo caffeinate`) and the System Settings sleep timer cannot be ended from NightOwl; turn them off where they were turned on.
- Some sources come back: Claude Code starts a new `caffeinate` on its next working turn.
- Apps may refuse a normal Quit (e.g. unsaved documents); use Force Quit.
