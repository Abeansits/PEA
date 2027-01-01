# Key map: every action, one key each

Status: v1 built. Not tried on a Mac yet.

## Goal

Run anything in the PEA menu from the keyboard without remembering its shortcut and without walking down a menu. One global shortcut opens a panel that shows the keys; one more key runs the action or opens a tool.

## Not in v1

- Search by typing. Letters are keys here.
- Changing the letters in Settings.
- Quit. One stray letter shouldn't be able to do that.

## How it behaves

**⌃⌥P** opens the map at the bottom of the screen with the focused window, and closes it again. It doesn't activate PEA, so the app you were in stays in front and gets the paste or the window move.

| Key | What it does |
|---|---|
| a tile's key | runs it, or opens that tool's page |
| ← → ↑ ↓ | move the highlight |
| ↩ | runs the highlighted tile |
| esc, ⌫ | back to the first page, then close |

First page: **V** Paste Next, **S** Paste Next with Style (when there is some), **K** Clear Stack, **H** Show History, **R** Pause Recording, **L** Clear History, **M** Move Window, **T** Text Actions, **D** Dictation, **A** Adrenaline, **O** Remap Mouse Buttons, **,** Settings, **U** Check for Updates.

- A tool with one action, like Mouse, runs it from the first page.
- Window layouts use the letters they have with ⌃⌥ (U I J K, D F G, E T, C). Halves are 1 to 4, **M** is Maximize, **R** Restore, **P** and **N** the other displays. The highlighted layout is previewed on screen.
- **D D** starts or stops dictation.
- A menu item the table doesn't know gets a free letter from its name.
- An action that isn't available is dimmed and beeps. A check mark shows what is on.
- Clicking elsewhere closes the map.
- ⌃ and ⌥ may stay down after ⌃⌥P. PEA's other shortcuts are off while the map is open, so ⌃⌥P then D is Dictation and not Left Third.

Settings → General changes the shortcut or switches it off.

## Permissions

None of its own. Window moves and their preview need Accessibility, like the window shortcuts.

## Test plan

1. In TextEdit, copy two lines, then ⌃⌥P V: the first one is pasted.
2. ⌃⌥P H opens history with the search field focused.
3. ⌃⌥P M, arrow through the layouts: the preview follows. ↩ moves the window there. ⌃⌥P M R puts it back.
4. Hold ⌃⌥ the whole time and press P, then D: the Dictation page opens and no window moves.
5. Close the map, then ⌃⌥← still works.
6. ⌃⌥P D D records; do it again and the text is typed.
7. Select a word, ⌃⌥P T U: it turns uppercase.
8. ⌃⌥P A 1 shows `15m` by the paperclip. ⌃⌥P A X ends it.
9. With two displays, the map opens on the one with the focused window.
10. Settings → General: record another shortcut, then switch it off. Each takes effect right away.
