# PEA – Personal Everything App

Small, private Mac tools in one menu bar app. No analytics, no accounts, no in-app purchases and no third-party dependencies.

- **[Clipboard](#clipboard)**: searchable history, a copy/paste **stack**, and sync through **your own iCloud**.
- **[Windows](#windows)**: Magnet's shortcuts for snapping the focused window to halves, quarters and thirds, or drag a window to a screen edge.
- **[Text Actions](#text-actions)**: select text and a small PopClip-style strip appears above it: search, cut, copy, paste, open a link, push to the paste stack, change case, count words.
- **[Dictation](#dictation)**: hold a shortcut, talk, let go, and the text is typed where the cursor is. Speech is turned into text on your Mac.
- **[Adrenaline](#adrenaline)**: keep the Mac awake for a timer. The time left shows on the paperclip.
- **[Mouse](#mouse)**: the back and forward side buttons work in every app, not just Chrome, without Logitech's (or anyone's) mouse software.
- **[No Backspace](#no-backspace)**: type a line without going back to fix anything; Enter fixes the slips and sends it, on your Mac.

What's next per tool is in the [roadmap](docs/ROADMAP.md).

## Clipboard

| Shortcut | What it does |
|---|---|
| copy (⌘C anywhere) | pushes onto the stack and into history |
| **⇧⌘C** | show history: type to search, ↑↓ to move, ↩ or **⌘1…⌘9** to paste, ⌥↩ to paste with style, ⌘P to pin, ⌘⌫ to delete, esc to close |
| **⇧⌘V** | paste the next item from the stack and pop it: copy, copy, copy → paste, paste, paste |
| **⌥⇧⌘V** | same, but keep links and styling when the clip has any |

⇧⌘C and ⇧⌘V are the defaults. Change them in Settings. Settings → Clipboard can switch the clipboard shortcuts off. Show History, Paste Next, and Paste Next with Style stay in the menu and hide their key equivalents while that switch is off. Pause recording is a different switch. The menu bar paperclip shows how many items are waiting, and its tooltip names the one ⇧⌘V will paste. While Adrenaline is on, the time left is added after that count.

### Features

- **Stack paste.** ⇧⌘V pastes in copy order (copy A B C → paste A B C); Settings can switch it to newest-first (C B A). Popping removes an item from the stack, not from history. Copying after a 15-minute pause starts a fresh stack, so ⇧⌘V never digs up something you copied hours ago. History numbers the stack in paste order. ⌥⌘↑↓ moves the selected item, ⌥⌫ takes it off the stack without deleting it, and picking one item pastes that item only.
- **Pinned clips.** ⌘P in history pins the selected clip (again to unpin). Pins sit at the top in the order you pinned them, so ⌘1… reach them. History still opens on your newest copy, so ↩ pastes what you copied last. Pins don't count toward the history limit, "forget after" skips them, and Clear History keeps them; ⌘⌫ deletes one. Pins sync like the rest of history. Password-like clips can't be pinned.
- **History**: up to 1000 items by default, deduplicated (copying the same text again moves it to the top), searchable (every word must match, case- and accent-insensitive). You can also have items forgotten after a day, week, 30 or 90 days.
- **Password handling**:
  - Copies that password managers mark as concealed (`org.nspasteboard.ConcealedType` & friends) are **never recorded**. 1Password, Bitwarden, KeePassXC, Apple Passwords and Keychain Access do this.
  - Copies made while an app on the ignore list is frontmost are never recorded. The list is editable.
  - Text that *looks* like a password or API token (random mixed-case/digit/symbol strings, `ghp_…`, `sk-…`, `AKIA…`, JWTs, private keys) is kept **in memory only** for 60 s so ⇧⌘V still works. It is never written to disk and never synced. You can also choose "never store".
- **iCloud sync** across your Macs using the private CloudKit database. Clip text and timestamps are stored in CloudKit's `encryptedValues`, which are **end-to-end encrypted** with keys in your iCloud Keychain, so Apple can't read them. The stack is per-Mac; history is shared.
- **Links and styled text.** When a copy includes HTML or RTF, PEA keeps it. ⇧⌘V still pastes plain text. ⌥⇧⌘V, or ⌥↩ in history, pastes the formatting too. Images and files are still ignored.
- **Light on resources.** It checks the pasteboard's change counter twice a second (an integer read) and only reads contents when something changed. Global shortcuts use Carbon `RegisterEventHotKey`, which is stable, needs no permission and doesn't install a keyboard tap.
- **Few moving parts.** Only public, long-stable APIs: `NSPasteboard`, Carbon hot keys, `CGEvent`, and `CKSyncEngine`. History is a JSON file written atomically (`~/Library/Application Support/PEA/history.json`, mode 600, directory mode 700).

## Windows

Magnet's default shortcuts. They act on the focused window of the frontmost app.

| Shortcut | Puts the window |
|---|---|
| **⌃⌥← → ↑ ↓** | in the left, right, top or bottom half |
| **⌃⌥U I J K** | in the top-left, top-right, bottom-left or bottom-right quarter |
| **⌃⌥D F G** | in the left, center or right third |
| **⌃⌥E T** | in the left or right two thirds |
| **⌃⌥↩** | over the whole screen (not macOS full screen) |
| **⌃⌥C** | in the center, same size |
| **⌃⌥⌫** | back where it was before the first snap |
| **⌃⌥⌘← →** | on the previous or next display; a half stays a half |

**Drag to snap.** Drag a window by its title bar to the left or right edge for a half, the top edge to fill the screen, a corner for a quarter, or the bottom edge for a third (left, center or right, by where you let go). A translucent preview shows where it will land; move away from the edge to cancel. ⌃⌥⌫ puts it back. Settings → Windows switches this off. macOS 15+ has its own edge tiling (System Settings → Desktop & Dock → "Drag windows to screen edges to tile"); turn that off, or both act on the same drag. Settings → Windows warns when it's on.

The same actions are in the menu bar under **Move Window**, which works even with the shortcuts switched off in Settings → Windows. Layouts leave the menu bar and Dock uncovered, and halves and thirds meet without gaps. A window that can't shrink far enough (System Settings, for one) stays as close as it can without leaving the screen.

Moving another app's windows needs the **Accessibility** permission. PEA asks the first time you use a window shortcut. Settings → Windows shows whether it's allowed. The full behavior is in the [spec](docs/specs/windows.md).

## Text Actions

Select text with the mouse (drag, double-click or shift-click) and a small dark strip appears right above it:

| Segment | What it does |
|---|---|
| 🔍 | searches the web for it (DuckDuckGo by default; Settings has Google, Kagi, Bing, Ecosia) |
| Cut · Copy · Paste | what you'd expect; Copy is recorded in history as usual |
| ↗ | opens it, when it's a web or email address |
| Stack | pushes it onto the paste stack, as if you'd copied it |
| Aa | UPPERCASE, lowercase or Title Case; ⌘Z undoes it |
| # | shows the word and character counts |

With nothing selected, click where the cursor already is (like tapping it on iOS): a strip with **Paste** and **Select All** appears, handy for pasting on a new line. Cut, Paste and Aa only show up in text you can edit. The strip doesn't take keyboard focus, so you can keep typing; typing, clicking elsewhere or scrolling hides it.

It appears on its own in apps that share their text through **Accessibility**: native Mac apps, and Safari and Mail through WebKit's text markers. Chrome-based browsers and Electron apps (VS Code, Slack) only share it when asked, so PEA asks the way screen readers do (a setting, on by default; it costs those apps a little CPU). Where it still doesn't appear, press **⌃⌥A**: PEA does a quick ⌘C, puts your clipboard back right after, and that copy never shows up in history. ⌃⌥A also gives the strip keyboard focus: letters run actions (S, X, C, V, O, A, U, L, T), ← → and ↩ pick one, Esc closes it. The same actions are in the menu bar under **Text Actions**. Settings → Text Actions switches showing on selection and the shortcut on or off, changes the shortcut, and picks the search engine. The full behavior is in the [spec](docs/specs/text-actions.md).

## Dictation

Hold **⌃⌥S**, say something, and let go. If a shortcut is awkward to hold, Settings → Dictation can make it one key instead: Right ⌥, Right ⌘, Right ⌃ or Fn, held on its own. The text is typed where the cursor is, in any app. A small panel at the bottom of the screen shows the words as they are recognized. **Esc** cancels. A quick tap does nothing.

- **On your Mac.** Apple's on-device speech model does the listening. No audio or text leaves the Mac, and dictated text isn't kept in clipboard history. It needs macOS 26 or later and the microphone permission.
- **Cleanup.** "Um" and "uh" are removed. A vocabulary list in Settings fixes names and jargon the recognizer gets wrong ("pool request" → "pull request"). Optionally, Apple Intelligence fixes punctuation and spelling, also on the Mac; its version is only used when it kept every word, number and "not".
- **Switching apps.** If a different app is in front when the text is ready, it goes on the paste stack instead of into the wrong window; ⇧⌘V pastes it.
- **From the menu.** Dictation ▸ Start Dictation records until Stop Dictation, and works with the shortcut switched off. Paste Last Dictation pastes the last text again.

Settings → Dictation changes the shortcut, switches the cleanup steps, holds the vocabulary, and shows the state of the speech model and the permissions. The full behavior is in the [spec](docs/specs/dictation.md).

## Adrenaline

**⌃⌥W** starts a 2 hour session, or ends the one that's running. Settings → Adrenaline changes that default duration. Every choice is in the menu bar under **Adrenaline**: 15 minutes, 30 minutes, 1 hour, 2 hours, a custom length up to 24 hours, or until you turn it off. The menu works with the shortcut switched off.

The paperclip keeps the paste-stack count and adds the time left (`42m`, or `On` when the session has no end). "Keep the screen on" is the default. Turn it off and the display can sleep while the Mac stays awake. Settings can also end a session at 20% battery, or when the power adapter unplugs. Unplug only counts when a session is already running and power goes from the adapter to the battery. Quitting PEA ends the session, and opening it again does not bring the session back.

No extra permission. The full behavior is in the [spec](docs/specs/adrenaline.md).

## Mouse

macOS handles the scroll wheel, the sideways thumb wheel and the wheel click on its own, but only some apps (Chrome, Firefox) read the side buttons. PEA turns them into keystrokes every app understands:

| Button | Default |
|---|---|
| Back (rear side button) | Back, ⌘[ |
| Forward (front side button) | Forward, ⌘] |
| Wheel click | left alone |

Settings → Mouse sets each button to Back, Forward, Previous tab (⌃⇧⇥), Next tab (⌃⇥) or Leave alone. A remapped click is swallowed whole, so Chrome doesn't go back twice. **Mouse → Remap Mouse Buttons** in the menu bar switches it off, for a game that wants the raw buttons.

PEA catches only those three buttons, never the keyboard, left or right clicks, or scrolling. That needs the **Accessibility** permission, the same switch Windows uses. While it's missing PEA checks again every few seconds, so remapping starts as soon as you allow it. The full behavior is in the [spec](docs/specs/mouse.md).

## No Backspace

Switch it on in Settings → No Backspace, then type without looking back. The line sits underlined while you type:

| Key | What it does |
|---|---|
| **↩** | fixes the slips and sends the line |
| **⇥** | fixes without sending |
| **esc** | keeps the line as typed |

When a link or email looks mistyped, or it isn't sure, it stops first: ↩ takes what's shown, ⇥ swaps back to what you typed. ⌃Space or 🌐 switches between it and your ordinary keyboard, and so does **No Backspace** in the menu bar.

- **On your Mac.** Apple's on-device language model does the fixing. No text leaves the Mac, and none is saved. It needs macOS 26 and Apple Intelligence.
- **It's a keyboard, so it sees what you type** while it's the one in use, and only then. It stays out of password fields. It's off until you switch it on.
- **Terminals and code editors start off**, because commands shouldn't be "fixed" and a password typed at a prompt would show. In the Rex terminal it works in Claude Code and Codex. Settings has a switch per app.

It has not been used in real apps yet. The full behavior is in the [spec](docs/specs/no-backspace.md).

## Build & install

Requirements: Xcode 26+ to build (Dictation compiles against the macOS 26 SDK), macOS 14+ to run (Dictation and No Backspace need macOS 26), [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

On a new Mac, check that the build tools point at Xcode: `xcode-select -p` should print a path inside `Xcode.app`. Installing Homebrew points them at the Command Line Tools instead, and then `make install` stops with "xcodebuild requires Xcode". Fix it once with:

```sh
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer && sudo xcodebuild -runFirstLaunch
```

The second command accepts the Xcode license and installs Xcode's extra components, which you otherwise get by opening Xcode once.

iCloud sync needs a **paid** Apple Developer Program membership. A free Apple ID cannot create an iCloud container. Its Personal Team profiles also expire after 7 days, and every re-sign asks for the paste permission again. For one Mac and no sync, use `make install`.

### Without iCloud

```sh
make install
```

That builds a Release app with the CloudKit entitlement left out, signs it with a certificate named **PEA Local**, and copies it to `~/Applications/PEA.app`. The first build creates the certificate in `~/Library/Keychains/pea-signing.keychain-db`. It is not an Apple certificate, so Gatekeeper will not accept it, and the first install asks for the paste permission. Later installs signed with the same certificate do not ask again. Pass `PREFIX=/Applications` if that directory is writable. If PEA is running, `make install` quits it first (PEA saves its history on the way out), replaces it, and opens the new copy. Pass `OPEN=0` to skip the launch. Turn on **Launch at login** in its Settings only after it lives in that folder. The registration points at that path.

History is `~/Library/Application Support/PEA/history.json`. The path does not include the bundle id, so a later signed build reads the same clips. Preferences follow the bundle id. This build uses the placeholder id `com.example.pea` until you set one in `Config/Local.xcconfig`.

Deleting the PEA Local certificate, or signing with a different one, makes macOS ask for the paste permission again. That permission is in the same Privacy & Security list as Accessibility. On macOS 27 the list is named Device Control and Data Access. If paste keeps asking, remove the old PEA row and allow the current app. Run one copy. A second copy writes the same file, and the last save wins.

### GitHub release

```sh
make release NOTES="What changed."
```

That builds the same signed app, zips it, and publishes `PEA-<version>.zip` as a GitHub release. The version comes from `MARKETING_VERSION` in `project.yml`. The zip is signed with your PEA Local certificate, so it is not notarized. The release notes should say how to open it the first time: on macOS 15 or later, open PEA, click Done when macOS refuses, then click **Open Anyway** in System Settings → Privacy & Security. On macOS 14, Control-click PEA in Finder and choose Open. People who install a later release signed with that same certificate keep the paste permission.

The installed app checks that release when it opens. Settings → General can turn the check off. **Check for Updates…** in the menu becomes **Update to x.y.z** when a newer zip is up. Choosing it replaces this copy and opens the new one. The new app has to be signed with the same certificate as the one that is running. If it is not, PEA leaves the old copy in place, so the paste and Accessibility permissions stay. A copy inside `DerivedData` or `build`, or a folder PEA cannot write, opens the release page instead of replacing itself.

### iCloud sync

```sh
cp Config/Local.xcconfig.example Config/Local.xcconfig   # set your Team ID + a unique bundle id
make open                                                # generates PEA.xcodeproj and opens it
```

In Xcode, select the **PEA** target, then **Signing & Capabilities**. Check that your team is set and that the iCloud container `iCloud.<your bundle id>` exists and is ticked (Xcode offers to create it). Then run.

On first launch:

1. **Paste keystrokes.** macOS asks to let PEA control this Mac and access your data. PEA needs that to send ⌘V into the app you're in. Without it, the text is still put on the clipboard and you press ⌘V yourself. The switch lives under Privacy & Security, in the same list as Accessibility (named Device Control and Data Access on macOS 27). A new signature can reset it. If pasting stops, remove the old PEA row and allow the current app.
2. If macOS asks whether PEA may read the clipboard, choose **Allow**. Reading the clipboard is what PEA does.
3. **Accessibility**, the first time you use a window shortcut. Window snapping needs it to move other apps' windows, and Mouse needs it to catch the side buttons. It's a separate switch from paste keystrokes, in the same list.
4. **Microphone**, the first time you hold the dictation shortcut.
5. Optional: enable **Launch at login** in Settings → General.

### Putting it on your other Macs

Use **Product → Archive → Distribute App → Direct Distribution**. This gives you a notarized, Developer ID–signed `PEA.app` that you copy to each Mac.

Release builds talk to the CloudKit **production** environment. Before using one, run a Debug build once and copy something so the `Clip` record type gets created. Then open [CloudKit Console](https://icloud.developer.apple.com) → your container → **Deploy Schema Changes**. You only need to do this once.

## Development

```sh
make test       # unit tests for the core logic (runs on macOS and Linux)
make test-typing  # No Backspace's key handling, off-screen (macOS)
make build      # signed Release build (needs Config/Local.xcconfig and a paid team)
make install    # Release app in ~/Applications, signed with PEA Local, no iCloud
make release NOTES="…"  # zip that app and publish a GitHub release
```

How the menu-bar shell fits together is in the [architecture](docs/architecture.md).

Layout:

```
Core/           PEACore Swift package: history, stack, dedupe/merge, secret detection, search,
                persistence, window layout geometry, text actions, dictation rules, keep-awake sessions,
                release check, mouse button routing, typing fixes (pure Foundation, tested)
App/            menu bar, hot keys, settings window, update check
App/Shell/      tool protocol, host, General settings
App/Clipboard/  pasteboard monitor, paste injection, history panel, CloudKit sync
App/Windows/    Accessibility window mover, window shortcuts, Windows settings tab
App/TextActions/ selection watcher and reader, action bar, Text Actions settings tab
App/Dictation/  microphone capture, speech engine, cleanup model, panel, Dictation settings tab
App/Adrenaline/ keep-awake assertion, power-source monitor, Adrenaline settings tab
App/Mouse/      mouse button tap, Mouse settings tab
App/NoBackspace/ input method installer, No Backspace settings tab
InputMethod/    the No Backspace input method, an app of its own inside PEA
Config/         Info.plist, entitlements, signing xcconfig
docs/           roadmap, architecture, and per-tool specs
```

How sync converges: each clip is a CloudKit record with a random UUID. If two Macs record the same text independently, both keep the record with the smaller UUID and delete the other, so they end up identical without coordinating. For timestamps, the newest one wins. Deletions and the history limit propagate to every device, so the smallest limit you set on any Mac applies to all of them.

## Known limits

Clipboard:

- Images and files aren't recorded. Styled text is kept and pasted only when you ask (⌥⇧⌘V or ⌥↩).
- Clips over 512 KB are skipped. Formatting larger than that is dropped, and the plain text is kept.
- Universal Clipboard (Handoff) arrivals aren't recorded, because reading them blocks while they download. Copies made on your other PEA Macs arrive through iCloud instead.
- The default shortcuts are ⇧⌘C and ⇧⌘V, which override "Paste and Match Style" and similar shortcuts in other apps. Change them in Settings.

Windows:

- The shortcuts are fixed for now; you can only switch them all off. They take ⌃⌥ + those keys from every app.
- Windows in macOS full screen are left alone. An edge shared by two displays doesn't snap on drag: the pointer crosses to the other screen.
- PEA's own windows (Settings) can't be snapped.

Text Actions:

- The strip appears on its own only in apps that answer Accessibility. If one doesn't, `log stream --predicate 'subsystem == "PEA" AND category == "textActions"' --level debug` shows what it reported; ⌃⌥A works there anyway.
- With ⌃⌥A in those apps, the strip opens at the pointer rather than at the selection, and an app that copies the whole line when nothing is selected (VS Code) hands over that line.
- There's no per-app off switch yet; showing on selection is on or off everywhere.
- If the clipboard holds a Universal Clipboard item from another device, reading a selection through ⌘C replaces it.

Dictation:

- It needs macOS 26 or later, and the speech model follows the Mac's language (US English when there's no model for it).
- A hold key that is also used in a shortcut (Right ⌥ + E) shows the panel for a moment before the shortcut wins.
- It checks which app is in front before pasting, not which text field.
- The recognizer has no custom vocabulary. The vocabulary list replaces words after they've been heard wrong.
- `log stream --predicate 'subsystem == "PEA" AND category == "dictation"' --level info` shows timings and failures, never what was said.

Adrenaline:

- A session ends when PEA quits, including an update installed over a running copy. It does not resume.
- Closing the lid can still sleep the Mac. There is no closed-display mode.
- The 20% and unplug stops are off until you turn them on in Settings → Adrenaline.

Mouse:

- The thumb gesture button on Logitech MX mice isn't supported. It needs Logitech's own protocol.
- No scroll settings yet (smooth scrolling, a mouse-only scroll direction).
- No per-app rules; remapping is on or off everywhere.

No Backspace:

- English on a QWERTY keyboard only.
- Apple's model gets about two in three lines with a slip or two exactly right, and far fewer when most words are off.
- Fixing takes a few tenths of a second after Enter. After 1.5 s it lets go, and the line goes in without being sent.
- Deleting PEA leaves the input method behind. Use Remove in Settings → No Backspace first, or delete it from `~/Library/Input Methods`.

## Roadmap

Per tool, in [docs/ROADMAP.md](docs/ROADMAP.md). Specs for each tool are in [docs/specs](docs/specs).

## License

[MIT](LICENSE)
