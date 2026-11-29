# Mouse: the side buttons, without the vendor app

Status: v1 built, waiting for a test on a Mac with a multi-button mouse.

## Goal

Make a mouse's back and forward buttons work in every app, not just the browsers that read them, so a Logitech MX (or any five-button mouse) doesn't need Logi Options+.

macOS already handles the scroll wheel, the sideways thumb wheel, and the wheel click. Logitech's ratchet/free-spin button works inside the mouse. What's missing is the side buttons: Chrome and Firefox read buttons 4 and 5, but Safari, Finder and most other apps ignore them.

## Not in v1

- **The thumb gesture button** on Logitech MX mice. It sends nothing a Mac understands until software switches it over with Logitech's own HID++ protocol. Worth trying later over Bluetooth and the Bolt/Unifying receiver, but it's a separate project.
- Smooth scrolling, scroll speed, or reversing scroll direction for the mouse only (keeping natural scrolling on the trackpad). The likeliest v1.1.
- Per-app rules (a different action, or leave alone, in one app).
- Remapping left or right click, or any keyboard key.

## Buttons and actions

| Button | `CGEvent` number | Default |
|---|---|---|
| Back (rear side button, "button 4") | 3 | Back |
| Forward (front side button, "button 5") | 4 | Forward |
| Wheel click | 2 | Leave alone |

Each one can be set in Settings → Mouse to:

| Action | Sends |
|---|---|
| Leave alone | nothing; the app gets the click |
| Back | ⌘[ |
| Forward | ⌘] |
| Previous tab | ⌃⇧⇥ |
| Next tab | ⌃⇥ |

⌘[ and ⌘] are the standard Back and Forward keys in Safari, Chrome, Firefox, Finder, Xcode's editor history and most apps with a history. They follow the keyboard layout: PEA sends the key that types `[` with ⌘ held, falling back to the ANSI position.

Button numbers above 4 pass through untouched.

## Behavior

- **One switch.** "Remap mouse buttons" in Settings → Mouse, default on. Off removes the tap entirely, so every button reaches apps as before. The status menu's **Mouse → Remap Mouse Buttons** is the same switch, for a quick off before a game.
- **Whole clicks.** A remapped button's press sends the keystroke once, on the way down. Its drags and its release are swallowed too, so an app never sees half a click (and Chrome doesn't go back twice). A press that passed through has its release pass through as well, even if the setting changed in between.
- **No shortcuts.** Mouse registers no hot keys.

## Permission

Swallowing a click needs an active `CGEvent` tap, which macOS allows only with **Accessibility**, the same switch Windows uses. Sending the keystroke needs the paste permission (`CGPreflightPostEventAccess`), which Clipboard already asks for. Both are in the same Privacy & Security list.

PEA doesn't prompt for it at launch. While remapping is on and the tap can't be created, PEA tries again every 3 seconds, so it starts working as soon as the switch is turned on, with no relaunch. Settings → Mouse shows both permissions with an Allow… button.

## How it's built

| File | Job |
|---|---|
| `Core/Sources/PEACore/MouseButtons.swift` | `MouseButton`, `MouseButtonAction`, `MouseKeystroke`, and `MouseButtonRouter`, which decides per event whether to pass it, swallow it, or run an action. Tested in `MouseButtonsTests.swift`. |
| `App/Mouse/MouseButtonTap.swift` | The `CGEvent` tap, its retry timer, and turning it back on when macOS disables it. |
| `App/Mouse/MouseTool.swift` | The `PEATool`: follows the preferences, turns an action into a key press, the status-menu switch. |
| `App/Mouse/MouseSettingsView.swift` | The Mouse tab in Settings. |

Details that matter:

- **What the tap sees.** Only `otherMouseDown`, `otherMouseDragged` and `otherMouseUp`. Never key events, left or right clicks, pointer moves or scrolling. The README's "no keyboard tap" still holds.
- **Main run loop.** The tap's source is on the main run loop, so it waits on the main thread. A stall there only delays the extra buttons. If it runs past the system's limit, macOS disables the tap and sends `tapDisabledByTimeout`; PEA turns it back on and forgets held buttons.
- **Posting.** The keystroke goes out on the next main-queue turn, after the tap callback returns, through `Paster.postKey`, the same code that sends ⌘V.

## Test plan (on a Mac)

1. Fresh install with Accessibility allowed: Settings → Mouse shows both permissions allowed.
2. Safari: open a few pages, then back and forward with the side buttons. Same in Finder (folders), Chrome (goes back once, not twice) and Firefox.
3. Set the wheel click to Next tab; it cycles tabs in Safari. Set it back to Leave alone; it opens a link in a new tab again.
4. Hold a side button and move the mouse: one back, nothing else.
5. Mouse → Remap Mouse Buttons off: Chrome still goes back (its own handling), Safari doesn't. On again: both do.
6. Turn PEA off in the Accessibility list, then on: Settings shows "Needs permission", then "Allowed" within a few seconds, without a relaunch.
7. Left and right clicks, scrolling and the thumb wheel behave exactly as with PEA quit.

## Open questions

1. Is the thumb gesture button reachable over Bluetooth LE without Logitech's software? If so, which action should it default to (Mission Control)?
2. Should "Leave alone" be per app, for games and tools that read buttons 4 and 5 themselves?
