# defilade-translation-performance (unofficial)

[日本語](README.ja.md)

An unofficial mod for **[Defilade](https://store.steampowered.com/app/5246700/)** (Windows, Steam) that adds **9 languages** and makes the game a little lighter. It works on its own; no other mod is needed.

## Features at a glance

- **Play in 9 more languages**: Japanese, Korean, Russian, German, Spanish, Brazilian Portuguese, French, Polish and Turkish, chosen from the game's own language setting.
- **Friends join while the host is still loading**: the game normally stops the host's Steam connection while the host builds the map, so friends can only connect after that. This mod keeps it running, so friends connect and load at the same time as the host. In our test, a friend connected with no wait at all.
- **Fewer out-of-memory crashes**: the host's hidden match server loads the effect textures it never draws at half size, and explosion textures are freed after each match.
- **Smoother start-up**: other apps stay responsive while the game loads.
- **Nothing about the game itself changes**: looks, rules and balance are the same. If a game update changes the code a part relies on, that part switches itself off and the game keeps working.

## Languages

The language row in the options (ENGLISH / 简体中文) gains:

**日本語 · 한국어 · РУССКИЙ · DEUTSCH · ESPAÑOL · PORTUGUÊS (BR) · FRANÇAIS · POLSKI · TÜRKÇE**

- About 9,700 lines: menus, descriptions, the in-game wiki, patch notes, and soldiers' shouts.
- If your Windows language is one of these and you have not picked a language yet, the game starts in it.
- The translations were written with Claude (AI) and checked by a second AI pass for shifted lines and wrong meanings. **Only the Japanese has been read by a native speaker so far.** If a line reads wrong in your language, please [open an issue](../../issues) with the English text and a better translation.
- German and French lines tend to run long and may overflow some buttons.

## Performance (looks and gameplay unchanged)

- When you host online, friends can join sooner (works on the host's PC).
- The hidden "match server" process the host runs loads the effect textures it never draws at half size, which saves memory, and its frame rate is capped so it stops spinning needlessly.
- Explosion textures are freed when you return to the menu after a match, so a second match is less likely to run out of memory.
- CPU priority is lowered slightly while the game starts, so other apps stay responsive.

## Install

1. Download `defilade-translation-performance-v*.zip` from [Releases](../../releases) and extract it (right-click → Extract All; do not run it from inside the zip).
2. Close the game.
3. Double-click `install.bat`.
4. When it says it is installed, press any key.

## After a game update

Close the game and double-click `update.bat`. If there is a new version, it downloads and installs it; otherwise it reinstalls the current one (this also fixes the language switching back to English). If you are offline, it reinstalls the current version.

If an update changes the game's code, the performance parts switch themselves off; the game keeps working. Lines added by the update stay in English until a new version is out. v0.4.0 has no `update.bat`, so download the new zip once by hand.

## Uninstall

Close the game and double-click `uninstall.bat`. The game goes back to its original state.

## If something goes wrong

Add any of these to the game's Steam launch options:

| Option | Turns off |
|---|---|
| `--nolite` | all performance parts |
| `--nopluslang` | the added languages |
| `--nolitempkeep` | the faster join for friends |
| `--nolitebattle` | the match-server savings |
| `--nolitefxrelease` | freeing explosion textures in the menu |
| `--nolitebootprio` | lower priority while starting |

To report a bug, close the game and double-click `collect-logs.bat`. It makes a zip in a `ログ` (logs) folder next to it with the game's own logs from the last 3 days and your PC's CPU, GPU and memory size. The game's logs can contain your SteamID if you played online.

Antivirus software may block the DLL in `proxy`. It is the small entry point that loads the mod: it takes the place of `libgodotsteam` and keeps the real one as `libgodotsteam.orig.dll`. Its source is [`proxy/plus_proxy.c`](proxy/plus_proxy.c).

## Notes

- Tested with game version v0.1.261.
- This is an unofficial mod, not affiliated with RBGames or Valve. Use at your own risk.
- License: the program is MIT; the translations are free to use but not for sale, and the English source text belongs to RBGames. See [LICENSE.txt](LICENSE.txt).

## Credits

- [mesopie/defilade-ja](https://github.com/mesopie/defilade-ja) — for showing how to load a mod into Defilade through a proxy DLL.
