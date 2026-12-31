<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Designs/MaccyLoop-Dark.png">
  <img src="Designs/MaccyLoop-Light.png" width="112" height="112" alt="MaccyLoop">
</picture>

# MaccyLoop

[简体中文](README.md) · English · [Build and test](MACCYLOOP.md)

MaccyLoop is an independent macOS clipboard manager based on [Maccy](https://github.com/p0deje/Maccy). Search, pin and preview clipboard history, or use ⌘V to paste, open history or cycle through recent copies.

## Getting started

1. Download the universal DMG for Apple silicon and Intel Macs from [GitHub Releases](https://github.com/FangYuan33/MaccyLoop/releases). Open it and drag `MaccyLoop.app` to Applications. The v0.2.4 preview is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. Verify the SHA-256 checksum on the release page before opening the app. To build from source, open `MaccyLoop.xcodeproj` and select the `MaccyLoop` scheme or follow the [build guide](MACCYLOOP.md#build).
2. Click the menu bar icon and press `⌘,` in the history panel to open Preferences. Holding, cycling and automatic paste require system permission. Under **System Settings → Privacy & Security**, check **Device Control & Data Access** or **Accessibility**. Verify the app path before granting access.
3. **Hold ⌘V** is the fixed opening gesture. Starting with v0.2.4, background cycling is on by default. Upgrades preserve saved preferences. To disable it, uncheck **General → Behavior → Cycle history with ⌘V**.

The deployment target is macOS 14. The build guide targets Apple silicon. Local builds are ad hoc signed and not notarized. Updates are manual. Replacing the app may require authorizing the new build.

## Using ⌘V

In **Preferences → General → Hold delay**, choose 100–800 ms in 10 ms steps. Drag left for faster access or right to avoid accidental holds. Reset restores 200 ms. Changes are saved and apply on the next press.

Hold **⌘V** to open history or click the menu bar icon. The opening gesture is fixed. Copy with ⌘C as usual. Each V press starts a new timer while Command stays down.

| Cycle history | Tap ⌘V | Hold ⌘V |
|---|---|---|
| Off | Paste once when either key is released. | Open history and release Command to paste the highlighted entry. |
| On (default) | Tap V to cycle, then release Command to paste once. | Hold any V press to open history at the current selection. |

### Try cycling

Copy A, B and C in order, letting each appear in history. Hold Command and tap V twice. The second tap selects B without a floating preview. Release Command to paste B, tap V once more and release Command to paste A, or press Esc to cancel.

Copy A, B and C again before each example. To see which entry you reached, keep Command down and hold the second V press to reveal B, or tap twice and hold the third press to reveal A. Release Command to paste once.

The cycle starts with the current clipboard, then follows copy time, newest first. Pinned items participate in that order regardless of panel sorting or search. A single tap leaves clipboard contents intact. Choosing an older entry replaces the system clipboard with its stored formats and pastes once. Cycling ignores the panel’s automatic paste and plain text preferences.

## History panel

**Hold ⌘V to open history. Release Command to paste the highlighted entry and close the panel.** Holding the first press selects the first row. Holding a later press reveals the current selection. Release V while keeping Command down, then tap V to cycle, use ↑ / ↓ or move the pointer over a row. Press Esc while holding Command to cancel.

**To search first, press F while still holding Command or click the search field before releasing Command.** Search keeps the panel open. Use ⌘V to paste text into the field. Press Esc or click empty panel space to return to the filtered list. Use ⌘V to select a match and release Command to paste. Use ↑ or ↓ and press Return to paste the highlighted match and close the panel. Clicking a match also pastes immediately.

Editing, dragging, empty results and footer actions do not commit on release. Release paste is independent of the automatic paste preference and requires a single valid history item. Changing the target application or clipboard cancels the paste.

This navigation works even with cycling off. The cycling preference controls the cycling gesture outside the panel. Opening from the menu bar focuses the search field, where ⌘V pastes text.

Choose exact, fuzzy, regular expression or mixed search in **General → Search**. The table shows the defaults. If you change automatic paste or plain text preferences, see **General → Behavior** for the current modifiers.

| Action | Default result |
|---|---|
| Click an entry | Paste and close in a hold-opened panel, otherwise copy by default |
| Return | Paste the highlighted entry and close in a hold-opened panel, otherwise copy by default |
| `⌥ Return` | Copy and paste |
| `⌥⇧ Return` | Paste without formatting where supported |
| `⌥P` / `⌥⌫` | Toggle pin / delete selection |
| `⌃ Space` | Toggle preview |
| `⌥⌘⌫` / `⇧⌥⌘⌫` | Clear unpinned items / clear all history |

## History and privacy

- The clipboard is checked every 0.5 seconds by default. Rapid copies can be missed. **Storage** controls the history size (default 20) and which types to keep, including text, images and files.
- History is stored locally in a separate database with its own app preferences.
- Option-click the menu bar icon to pause or resume recording. While recording, Option-Shift-click to skip the next clipboard change. Pausing also passes ⌘V through to the system.
- **Ignore** filters new entries by application, type or regular expression. To exclude Universal Clipboard, add `com.apple.is-remote-clipboard`. Filters do not remove existing entries.
- Plain text and HTML can be stored separately. The dots and return symbols in the list visualize spaces and newlines. Toggle **Show special symbols** in Appearance to hide them.

## FAQ

**Holding ⌘V does nothing.** Confirm recording is active and at least one storage type is enabled. Quit competing ⌘V handlers. Try a regular text editor and check system permission. After a local rebuild, you may need to remove the old entry and add the new app from Applications. See [shortcuts in secure fields](docs/keyboard-shortcut-password-fields.md).

**Return copies but does not paste.** Return pastes directly in a hold-opened panel. When opened from the menu bar, the panel defaults to copying. Use `⌥ Return` or enable **General → Behavior → Paste automatically**.

**How do I restore the footer?** Open history, press `⌘,` and enable the footer in Appearance.

**What if I cannot grant permission?** You can open history from the menu bar, copy an item and use system paste. After you dismiss the permission alert, the app retries automatically.

**How do I report an issue?** Include the version, hold delay, cycling preference, source and destination apps, and the key press and release order. Use fictional samples and omit personal clipboard history.
