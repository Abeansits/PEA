# Dictation: hold a key and talk

Status: v1 built. The speech and cleanup code is tested against recorded speech, and the rules are unit-tested. It works on one Mac with a real microphone, with the shortcut and with a hold key. The [test plan](#test-plan-on-a-mac) has not been gone through step by step.

## Goal

Hold a shortcut, say something, let go, and the text is typed where the cursor is, in any app. Everything runs on the Mac, so a new Mac doesn't need Wispr Flow or MacParakeet.

## Not in v1

- Languages picked in Settings. The speech model follows the Mac's language, and falls back to US English.
- Spoken commands ("new line", "delete that").
- Rewriting: changing tone, formatting lists, answering what was said.
- A history of dictations. Only the last one is kept, in memory.
- Any speech engine that isn't Apple's. `Transcriber` is the seam for one.

## Using it

1. **Hold ⌃⌥S** and speak. A small dark panel at the bottom of the screen shows a level meter and the words as they are recognized. It takes no focus and no clicks.
2. **Let go.** About 0.2 s more audio is taken (people release on the last word), the text is finished and cleaned, and it is pasted into the app. It ends with a space unless that is switched off.
3. **Esc** cancels: nothing is inserted. It works while the shortcut is still held.

A press shorter than 0.25 s does nothing. A recording stops on its own after 5 minutes and inserts what was said. Sleep and locking the screen cancel it.

The shortcut can be changed or switched off; Settings beeps at keys another PEA shortcut holds. On shared keys Clipboard wins, then Windows, then Text Actions, then Dictation.

### One key instead of a shortcut

**Hold to dictate** in Settings → Dictation also takes one key in place of the shortcut: click it, then press Right ⌥, Right ⌘, Right ⌃ or Fn on its own and let go. Typing a shortcut there goes back to a shortcut. Hold that key on its own and speak; everything above works the same. The left modifiers and ⇧ can't be used: Settings beeps.

The key still works in shortcuts:

- If another modifier is already down when it is pressed, nothing starts.
- If another key goes down while it is held (⌥E), the recording is thrown away and nothing is inserted. The panel and the microphone light show for a moment.

For Fn, System Settings → Keyboard → "Press 🌐 key to" should be Do Nothing; otherwise macOS acts on the key as well.

## Menu

**Dictation ▸ Start Dictation** records until **Stop Dictation**, or until the shortcut is pressed. It works with the shortcut switched off. **Paste Last Dictation** pastes the last text again.

## Where the text goes

The text is pasted the way Text Actions changes case: clipboard recording is suspended, the text is written to the pasteboard and marked transient, ⌘V is posted, and 0.5 s later the old clipboard is put back unless something else wrote to it. Dictated text never lands in clipboard history. Pastes from Text Actions and Dictation run one at a time.

The app in front when recording started is remembered. If a different app is in front when the text is ready, pasting would put it in the wrong place. It goes on the paste stack instead, and the panel says so; ⇧⌘V pastes it.

This checks the app, not the text field. Clicking into another field of the same app while the text is being finished pastes it there.

## Speech to text

Apple's `SpeechAnalyzer` with `SpeechTranscriber`, preset `progressiveTranscription`, on macOS 26 and later. It needs the microphone permission and nothing else: speech-recognition authorization is only for the older `SFSpeechRecognizer`.

Why this engine, measured on an M3 Pro with synthetic speech:

| | Finishing after the audio ends | Notes |
|---|---|---|
| `SpeechTranscriber` | 0.04–0.17 s | punctuation and capitals; "Kubernates", "pool request" |
| `DictationTranscriber` | 0.03–0.33 s | no punctuation; "the dictation to", "Brielle", "Cuban needs" |

`AnalysisContext.contextualStrings` changes what `DictationTranscriber` hears and does nothing for `SpeechTranscriber`. The better engine has no vocabulary, so names and jargon are fixed after the fact.

Published numbers, all from vendors: on earnings calls Apple scores 14.0 WER and Parakeet v2 11.7; on LibriSpeech clean Apple scores 2.12 and Whisper Small 3.74. Parakeet is somewhat more accurate and needs a third-party package and a model download from Hugging Face. If Apple's accuracy isn't good enough in daily use, that is the engine to add.

The speech model is a system asset. When macOS already has it, PEA asks for it at launch, which downloads nothing. When it doesn't, Settings → Dictation has a Download button; PEA never starts that download on its own.

Two things the code works around:

- An analyzer that is finished without having been given any audio never returns. `AppleTranscriber.finish()` cancels instead.
- Finishing is given 5 s. After that the text heard so far is used.

## Cleanup

Always, in `PEACore.TranscriptCleaner`:

- "um", "umm", "uh", "uhh", "uhm", "er" and "erm" are removed (a switch, on by default), along with the commas around them. A sentence that started with one still starts with a capital.
- The vocabulary list is applied: whole words or phrases, in any capitalization.
- Spacing is tidied.

"You know", "like", "ah" and repeated words stay. People say those on purpose too, and nobody reads the text before it is pasted.

Optionally (a switch, off by default), Apple's on-device language model then fixes punctuation, capitals and spelling. It adds 0.3–1.1 s. It gets 3 s; past that, and for text over 150 words, the text goes in without it.

The model's version is only used when `PEACore.CleanupGuard` accepts it:

- It has between 60% and 110% as many words.
- The numbers are the same.
- The count of negations ("not", "no", "never", "-n't" …) is the same.
- Every word was in the original, or is within two letters of one that was (a fixed spelling).

That rejects an answer to a dictated question, a dropped "not", "15" turned into "50", and a swapped word. It cannot tell that two words changed places. The model is not shown the vocabulary list: when it was, it wrote "Kubernetes" where "Xcode" had been said.

## Permissions

| Permission | For | Asked |
|---|---|---|
| Microphone | recording | the first time the shortcut is held |
| Paste keystrokes | ⌘V into the app | at launch, as for Clipboard |

Recording doesn't start without both; the panel says which is missing. Settings → Dictation shows both and the speech model's state.

`NSMicrophoneUsageDescription` is in `Config/Info.plist`. `com.apple.security.device.audio-input` is in `Config/PEA.entitlements` for the hardened Xcode build; `make install` signs without the hardened runtime and doesn't need it.

## How it's built

- `Core/Sources/PEACore/Dictation.swift`: `DictationFlow` (when it records, when it stops), `TranscriptAssembler`, `TranscriptCleaner`, `VocabularyEntry`, `CleanupGuard`, and `HoldKey` with `HoldKeyTracker` (a key held alone, or part of a shortcut). Pure Foundation, tested on macOS and Linux.
- `App/Dictation/DictationTool.swift`: the `PEATool`. Feeds key and menu events to `DictationFlow` and does what it says.
- `App/Dictation/HoldKeyMonitor.swift`: modifier keys going down and coming up, for a hold key.
- `App/Dictation/Transcriber.swift`: the `Transcriber` protocol and `AppleTranscriber`.
- `App/Dictation/AudioCapture.swift`: `AVAudioEngine` input, converted to the engine's format (16 kHz). When the input changes mid-recording (AirPods switching to their microphone mode), it restarts on the new input.
- `App/Dictation/LanguageCleanup.swift`: the language model pass.
- `App/Dictation/Deadline.swift`: `withDeadline`, for work that may not stop when cancelled.
- `App/Dictation/DictationHUD.swift`: the panel.
- `App/Dictation/DictationSettingsView.swift`.

A hold key is not a hot key Carbon can register. `HoldKeyMonitor` watches modifier changes (`NSEvent` monitors for `flagsChanged`, one global and one for PEA's own windows) and `PEACore.HoldKeyTracker` decides what they mean: pressed alone, released, or interrupted by another key. Other modifiers arrive as the same events. Letters don't, and watching them would need the Input Monitoring permission. So while a held recording runs, the 20-times-a-second check also reads the count of key presses since login (`CGEventSource.counterForEventType`), and a change means a letter was typed.

`HotKeyCenter` gained a release callback (`kEventHotKeyReleased`) and temporary shortcuts, used for Esc. Carbon doesn't promise the release when ⌃ or ⌥ is let go before the letter, and the host re-registers every shortcut whenever a preference changes. So while a held recording runs, the tool also reads the key's state 20 times a second (`CGEventSource.keyState`, no permission needed) and treats "up" as the release.

Every recording has a number. A cancel raises it, and work that finishes for an older number is dropped.

The same check notices a hold key whose release event went missing. It only believes "up" once it has seen that press down (`PEACore.HoldKeyPoll`): when it can't see a key the events report, it must not end the recording.

## When a recording ends on its own

The log says what started and ended each recording, and never what was said. It is a file, because only an admin can read the system log:

```sh
tail -20 ~/Library/Logs/PEA/dictation.log
```

It starts over at 256 KB. `discard` lines are recordings that were thrown away. The end of the line is the reason: an event, the poll, another key, Escape, or the message the panel showed.

## Test plan (on a Mac)

Not gone through step by step yet.

1. Hold ⌃⌥S in TextEdit, say a sentence, let go: the text appears, with a trailing space, and the first and last words are there.
2. Let go of ⌃⌥ before S, and S before ⌃⌥: both end the recording.
3. Tap ⌃⌥S: nothing is inserted.
4. Esc while holding, and Esc during "Finishing…": nothing is inserted, and the next recording works.
5. Copy something, dictate, then ⌘V: the copy is still on the clipboard, and the dictation isn't in history.
6. Dictate, and switch apps before letting go: the text is on the paste stack, and the panel says so.
7. Notes, Mail, Safari, a Chromium browser, Slack, VS Code, Terminal.
8. AirPods as the microphone, and unplugging a microphone mid-recording.
9. Menu ▸ Start Dictation, speak, Stop Dictation. Then start from the menu and stop with the shortcut.
10. Apple Intelligence cleanup on: a normal sentence, a question, a sentence with "not" and a number.
11. A vocabulary entry: "pool request" → "pull request".
12. A fresh install: the microphone prompt appears on the first hold, and the next hold records.
13. Sleep the Mac mid-recording.

14. Click Hold to dictate, press Right ⌥ and let go: the field says Right ⌥. Then hold it alone and speak, then let go. Then Right ⌥ + E, U (ü): the letter is typed and nothing is inserted.
15. The same with PEA's Accessibility permission switched off.

## Open questions

- Does macOS deliver modifier changes to PEA without the Accessibility permission? It was only tried from a process that had it. If it doesn't, a hold key needs that permission and Settings should say so.

- Is Apple's accuracy good enough on real speech with names and jargon? If not: Parakeet through the `Transcriber` protocol, which breaks the no-packages rule.
- Does the first word survive? The microphone takes a moment to start, and nothing marks when it is live except the panel appearing.
- Should a long dictation show more than two lines?

## Later

- Starting a hold key's recording a moment late, so a shortcut that uses the key never shows the panel.
- Checking the text field, not only the app, before pasting.
- The text near the cursor as context for the language model, so names are spelled the way they are on screen.
- A language picker.
