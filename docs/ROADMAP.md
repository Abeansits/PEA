# PEA roadmap

PEA (Personal Everything App) is one menu bar app holding the small Mac tools I use every day, rebuilt so they're private and have no dependencies.

## Rules for every tool

- **macOS only.** AppKit and SwiftUI, public APIs, no third-party packages.
- **One app.** One menu bar icon, one Settings window with a tab per tool.
- **Off means off.** A tool that's switched off registers no shortcuts. Its menu items still run. Clipboard's shortcut switch is separate from Pause recording. Adrenaline's shortcut switch does not end a session. Mouse has no shortcuts; its switch removes the button tap. No Backspace has none either; its switch takes the input method out of the input menu.
- **Private.** Nothing leaves the Mac except your own iCloud sync. No analytics. Models that run on the Mac (Apple's speech and language models) are fine; macOS downloads them from Apple.
- **Tested core.** Logic that doesn't need the OS goes in `PEACore` with unit tests; `App/<Tool>/` holds the OS glue.

## Tools

| # | Tool | Replaces | Status |
|---|---|---|---|
| 1 | Clipboard | — | Shipped |
| 2 | Windows | Magnet | Shipped, drag to snap included. [Spec](specs/windows.md) |
| 3 | Text actions | PopClip | Shipped. [Spec](specs/text-actions.md) |
| 4 | Dictation | Wispr Flow, MacParakeet | Built and tried on one Mac; the full test plan is not done. [Spec](specs/dictation.md) |
| 5 | Adrenaline | Amphetamine | v1 built. Timer, screen on or off, 20% battery, unplug. [Spec](specs/adrenaline.md) |
| 6 | Mouse | Logi Options+, SensibleSideButtons | Built, testing. [Spec](specs/mouse.md) |
| 7 | No Backspace | — | v1 built, not yet tried in real apps. [Spec](specs/no-backspace.md) |

### 1. Clipboard

History, paste stack, secret filtering, iCloud sync. See the [README](../README.md#clipboard).

Next, in order:

1. **Sync without CloudKit.** CloudKit needs a paid Apple Developer membership. An optional encrypted copy of the history file in a folder you pick (iCloud Drive or any synced folder) would cover a free account.

Shipped since: **pinned clips** (⌘P in history). They're listed first, don't count toward the history limit, aren't forgotten, survive Clear History, and sync.

Left out on purpose: Universal Clipboard recording, image and file history, snippet expansion, any sync server that isn't yours.

### 2. Windows

Snap the focused window to halves, quarters, thirds or full screen from the keyboard. [Spec](specs/windows.md).

- **v1 (shipped):** Magnet's default shortcuts, a Move Window menu, Restore, move to next/previous display.
- **v2 (in progress):** drag a window to a screen edge or corner to snap it, with a preview (shipped). Next: rebind each shortcut.

### 3. Text actions

Select text and get a small bar of actions next to it, like PopClip. [Spec](specs/text-actions.md).

- **v1 (tried):** ⌃⌥A opened a large bar. It worked, but was too big and needed the shortcut.
- **v1.1 (shipped):** a compact dark strip appears on its own after a mouse selection, without taking focus. Search, cut, copy, paste, open a link, push to the paste stack, change case (behind "Aa"), word count (behind "#"). Editing actions only in editable text. Clicking the cursor a second time shows Paste and Select All, like iOS. ⌃⌥A still opens it with keyboard focus, in any app.
- **Reading the selection:** Accessibility's `AXSelectedText`. After ⌃⌥A only, where an app doesn't answer (Chrome, Electron apps), a synthetic ⌘C with clipboard recording suspended, and the old clipboard put back.
- **Next:** show on selection in Chrome and Electron apps; a per-app off switch; more actions.

### 4. Dictation

Hold a shortcut, talk, let go, and the text is typed where the cursor is. [Spec](specs/dictation.md).

- **v1 (built):** hold ⌃⌥S (or one key: Right ⌥, Right ⌘, Right ⌃, Fn) to talk, Esc to cancel, Apple's on-device speech model, "um" and "uh" removed, a vocabulary list, optional punctuation and spelling fixes by Apple Intelligence, text on the paste stack when you switched apps. Start and stop from the menu.
- **Next:** try it on a Mac (the spec's test plan), then decide whether Apple's accuracy is enough. If it isn't, Parakeet behind the `Transcriber` protocol, which would be the first third-party package.
- **Later:** a language picker, the text near the cursor as context for cleanup.

Left out on purpose: sending audio or text to a server, rewriting what was said, a history of dictations.

### 5. Adrenaline

Keep the Mac awake for a timer, from the menu bar. [Spec](specs/adrenaline.md).

- **v1 (built):** 15 minutes, 30 minutes, 1 hour, 2 hours, a custom length, or until you turn it off. ⌃⌥W toggles a 1 hour session. The time left sits on the paperclip, after the paste-stack count. "Keep the screen on" is the default. Optional stops: at 20% battery, and when the adapter unplugs (only the AC-to-battery transition). Quitting ends the session. It does not resume at launch.
- **Left out on purpose:** triggers, Drive Alive, AppleScript, closed-lid mode, a second menu bar icon.

### 6. Mouse

Make the side buttons work in every app, with no vendor software. [Spec](specs/mouse.md).

- **v1 (built, testing):** back and forward side buttons send ⌘[ and ⌘]; each extra button (and the wheel click) can be Back, Forward, Previous tab, Next tab or Leave alone. One switch, also in the menu bar.
- **v1.1:** scroll settings for the mouse only: reverse direction while the trackpad keeps natural scrolling, scroll speed, maybe smooth scrolling.
- **Later:** the Logitech thumb gesture button, if it can be reached over Bluetooth without Logitech's software; per-app rules.

### 7. No Backspace

Type a line without going back; Enter fixes the slips and sends it. [Spec](specs/no-backspace.md).

- **v1 (built):** an input method that works in any app, with Apple's on-device model doing the fixing. It stops when a link looks mistyped or it isn't sure. Off until you switch it on; terminals and code editors start off.
- **Next:** try it in real apps (the spec's test plan).
- **Later:** a small model trained for this one job, if it beats Apple's; fixing at spaces, so Enter has nothing to wait for.
- **Left out on purpose:** rewriting, sending text to a server, a history of what was typed.

## Adding a tool

1. Write a short spec in `docs/specs/<tool>.md`: goal, non-goals, shortcuts, permissions, test plan.
2. Put the pure logic in `Core/Sources/PEACore/` with tests.
3. Put the OS code in `App/<Tool>/` as a `PEATool`, then add that value to `PEAHost`'s tool list. The list order is the Settings tab order and the status-menu order. A nil `statusMenuTitle` puts items on the root menu; a title puts them in a submenu. See the [architecture](architecture.md).
4. Add its shortcut switch to `Preferences`, default on. Off registers no shortcuts; the menu items still run.
5. Add it to this table and to the README.
