# No Backspace: type sloppily, press Enter

Status: v1 built. Its key handling is tested off-screen; it has not been used in real apps yet (see the test plan).

## Goal

Type a line without going back to fix anything. Enter fixes the slips and sends it, in any app. Everything happens on the Mac.

## Not in v1

- Any language but English on a QWERTY keyboard. The rules that judge a fix know which keys are neighbours there.
- Fixing while you type, or fixing text that is already in the app.
- Rewriting. It returns the line you meant, not a better one.
- A bundled or downloaded model. See [open questions](#open-questions).

## How it behaves

The line sits underlined in the app's own text field while you type. Nothing is in the app yet. Arrow keys and Backspace work in it as usual.

| Key | What it does |
|---|---|
| ↩ | fixes the line, puts it in, and passes the Enter on, so a chat sends it. Settings can make it only fix; then a second ↩ sends |
| ⇥ | fixes the line and puts it in, without sending |
| esc | puts it in exactly as typed |
| a ⌘ shortcut, or a click elsewhere | the same: as typed, and the app gets the shortcut |

It stops before sending in two cases, with a small note under the line:

- **A link, email, path or name looks mistyped** (`sam@exmaple.com`). The guess is filled in and the cursor is on the slip. ↩ takes what's shown, ⇥ swaps to what you typed, and after ⇥ you can edit the word. If you type on without looking, the word goes in as typed and the note says so.
- **It isn't sure about the fix.** ↩ takes it, ⇥ swaps to your version.

Keys pressed in the first 0.6 s after a stop count as typed without seeing it: they start the next line and never land in the link.

If the model takes longer than 1.5 s, the app gets its keyboard back. The line goes in when it's ready and isn't sent. If the model fails, you get what you typed, also not sent. You can keep typing the next line meanwhile.

## Where it stays out

- Password fields, and any time an app has secure input on.
- Terminals and code editors, until you switch them on in Settings. A password typed at a `sudo` or `ssh` prompt would show on screen, and commands shouldn't be "fixed".
- [Rex](https://www.superlogical.com/rex) can say what runs in a pane, so it works there, in Claude Code and Codex only.
- Words that start with `@`, `/`, `#`, `:` and the like at the start of a line, so the app's own pickers work.
- A Mac without Apple's model: keys pass straight through.

## Permission and privacy

None to grant. macOS gives an input method the keys only while it is the selected input source, so nothing is seen while you use your ordinary keyboard. That is also why it is off until you switch it on in Settings: no file is installed before that.

A line goes to Apple's on-device language model and nowhere else. Lines aren't saved or logged.

## How it's built

macOS only loads input methods as apps of their own, from `~/Library/Input Methods`. So this tool has a second app target, `NoBackspace`, that PEA carries in its Resources and copies there when you switch it on. It is the one exception to "one app target".

| File | Job |
|---|---|
| `Core/Sources/PEACore/TypingComposer.swift` | Every key and stop, as a state machine with no AppKit. Tested in `TypingComposerTests.swift`. |
| `Core/Sources/PEACore/TypingFix.swift` | What may go in: drops answers that aren't a fix, keeps links as typed, decides "not sure". Tested in `TypingFixTests.swift`. |
| `Core/Sources/PEACore/TypingSlips.swift` | How likely the typed keys are, given the fixed words. |
| `InputMethod/TypingController.swift` | The `IMKInputController`: key events in, underlined text and the fixed line out. |
| `InputMethod/LineFixer.swift` | Asks Apple's model, with a deadline. |
| `InputMethod/TypingPanel.swift` | The note under the line. |
| `InputMethod/Rex.swift` | What runs in the focused Rex pane, and pressing Enter there. |
| `InputMethod/TypingPrefs.swift`, `TypingModel.swift` | Settings and "is the model there". In both targets. |
| `InputMethod/Tests/` | Real key events through the controller into a real text view, off-screen. `make test-typing`. |
| `App/NoBackspace/` | The `PEATool`, its Settings tab, and the installer. |

Details that matter:

- **Its own process.** It keeps working when PEA quits. Settings live in the input method's own defaults, and PEA writes them there.
- **Updates.** At launch PEA compares the installed copy with the one it carries, replaces it when they differ, and stops the old process. macOS starts the new one at the next key.
- **The model only suggests.** `TypingFix` has the last word. Apple's model is asked at temperature 0, with a fresh session for every line, and the relaxed guardrails meant for rewriting someone's own text.
- **The main thread waits** up to 1.5 s for a fix, on purpose: the fixed line and the Enter have to reach the app in that order.
- **Rex.** Which session is in front comes from Rex's own saved settings, which aren't documented. So Enter is only pressed once the line is seen in that pane. If it isn't, nothing is sent and a note says so.

The input method setup follows [enput-plus](https://github.com/c0rychu/enput-plus) (MIT). Its licence is in `InputMethod/LICENSE-enput-plus` and ships inside the input method.

## Test plan (on a Mac)

1. Settings → No Backspace: switch it on. It shows "On, and in use now", and the input menu has **PEA No Backspace**. Your ordinary keyboard is still in the list.
2. Notes: type `teh meeting is at noon tomorow` and press ↩. The line is fixed and a new line starts.
3. Messages, to yourself: the same. One ↩ fixes and sends.
4. Slack or another Electron app, and a text box in Safari and in Chrome: the same, with the underline showing and nothing doubled.
5. `sned it to sam@exmaple.com please`: it stops on the address. ⇥ and ↩ keep it as typed.
6. A password field: no underline, and the password goes in as typed.
7. Terminal: no underline. Switch Terminal on in Settings: underline.
8. Switch back with ⌃Space or 🌐. PEA quit, it still works. Switch it off in Settings: it's gone from the input menu. **Remove** deletes the copy.
9. Install a newer PEA over it: the input method follows without logging out.

## Open questions

1. Is Apple's model good enough? On a set of badly mistyped lines it gets about half exactly right, against about six in ten for a 9-billion-parameter model that needs a separate download and several GB of memory. A small model trained for this one job could replace it: `LineFixer.answer` is the only place that would change.
2. Should it fix at spaces, so Enter has nothing to wait for?
