# Adrenaline: a small keep-awake

First called Caffeine. The code, the saved settings and this file keep that name.

Status: v1 built. The session clock and the power-stop rules are unit-tested. The assertion itself has to be tried on a Mac.

## Goal

Keep the Mac from sleeping for a set time, or until you turn it off, without Amphetamine's triggers. One menu, one shortcut, and the time left on the paperclip.

## Not in v1

- Until a clock time, or while a chosen app is running.
- A delay before the screensaver, separate from "let the display sleep".
- Closed-lid mode. The public assertion is only a hint, and it is mostly honored on AC power with an external display. Amphetamine's version is a separate admin helper. PEA does not ship one.
- Trigger rules, Drive Alive, AppleScript, URL schemes, icon packs, a mouse jiggle, forcing sleep when a session ends, or restoring a session after quit.
- A second menu bar icon.

## Shortcut

**⌃⌥W** starts a session of the default duration, 2 hours, or ends whatever is running. Settings → Adrenaline can pick another default (15 minutes, 30 minutes, 1 hour, 2 hours, or until you turn it off), change the keys, or switch them off. The Adrenaline menu still works with the shortcut off. That switch does not end a session.

W is free: the window shortcuts use ⌃⌥ with U I J K, D F G, E T, and C.

## Behavior

- **Durations.** 15 minutes, 30 minutes, 1 hour, 2 hours, a custom length from 1 to 1,440 minutes, or until you turn it off. Picking one replaces the session and starts the clock over.
- **Screen.** "Keep the screen on" is the default. The display stays up, which also keeps the Mac from idle sleep. Turn it off and the display and screensaver follow macOS, while the Mac stays awake.
- **Time left.** The Adrenaline submenu title shows it when the menu opens (`42m`, `1h 5m`, `< 1m`, or `On`). The paperclip keeps the paste-stack count and adds the same text after it (` 3 · 42m`).
- **End.** The timer, Turn Off, the shortcut, or quitting PEA. A crash drops the assertion with the process. Launching PEA does not resume a session.
- **Low battery.** Settings has "End at 20% battery", off by default. On battery, at 20% or below, a session ends and a new one won't start. Plugged in, the percentage doesn't matter. A level that can't be read doesn't end the session.
- **Unplug.** "End when the power adapter unplugs" is off by default. It ends a session only when power changes from the adapter to the battery while the session is already running. Starting a session on battery does not count.

## Permission

None. No Accessibility prompt, no extra entitlement. PEA is not sandboxed.

## How it's built

| File | Job |
|---|---|
| `Core/Sources/PEACore/Caffeine.swift` | Session clock, labels, battery percent, and the stop rules. Tested in `CaffeineTests.swift`. No IOKit. |
| `App/Caffeine/WakeAssertion.swift` | `IOPMAssertionCreateWithName`. Screen on uses `kIOPMAssertionTypePreventUserIdleDisplaySleep`. Screen off uses `kIOPMAssertionTypePreventUserIdleSystemSleep`. A timed session sets `kIOPMAssertionTimeoutKey` so the kernel releases it if PEA hangs. |
| `App/Caffeine/PowerMonitor.swift` | `IOPSCopyPowerSourcesInfo` and `IOPSNotificationCreateRunLoopSource`. |
| `App/Caffeine/CaffeineTool.swift` | Menu, shortcut, timers, quit. |
| `App/Caffeine/CaffeineSettingsView.swift` | The Adrenaline tab. |

The tool is fifth in the host list: tab and menu order follow Clipboard, Windows, Text Actions, Dictation. Quit releases the assertion before the other tools finish.

`pmset -g assertions` shows `PEA Adrenaline` while a session is on.

## Test plan (on a Mac)

1. ⌃⌥W: the paperclip gains a time, and `pmset -g assertions` lists `PEA Adrenaline` as `PreventUserIdleDisplaySleep`. The display stays on past the normal sleep time.
2. Turn Off, and the assertion is gone. Quit PEA during a session and it is gone too. Open PEA again: nothing is resumed.
3. ⌃⌥W starts 2 hours. Pick another default duration in Settings: ⌃⌥W starts that one, and the menu shows ⌃⌥W next to it. 15 minutes from the menu replaces the session. Custom rejects 0 and 1441 and accepts 45. "Until I Turn It Off" has no end time.
4. "Keep the screen on" off: the assertion type is `PreventUserIdleSystemSleep`, and the display can sleep.
5. Switch the shortcut off: ⌃⌥W reaches the front app, and the menu still starts a session.
6. On battery, turn on "End at 20% battery" only if you can set the level (or wait). At 20% or below the session ends. On the adapter, it does not.
7. Turn on "End when the power adapter unplugs". Start a session on battery: it stays. Start one on the adapter, then unplug: it ends.
