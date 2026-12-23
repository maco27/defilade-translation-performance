# Defilade translation + performance mod (defilade-translation-performance)

[日本語](README.ja.md)

A mod that translates **[Defilade](https://store.steampowered.com/app/5246700/)** into 13 more languages and makes it a little lighter.

## Features

- **Translation**: menus, descriptions, the in-game wiki, patch notes, soldiers' shouts and more — nearly everything — in 13 more languages.

- **Simultaneous loading in multiplayer**: if the host has this mod, players who join load the map at the same time as the host.

- **Steadier FPS in matches**: in solo RTS matches and when hosting, the CPU use of the match server running in the background is held down, leaving more for drawing the screen.

- **Crash prevention**: the match server uses less memory, and explosion textures are freed after each match, reducing out-of-memory crashes.

- **Lighter start-up**: CPU priority is lowered only while the game loads, so other apps are less affected.

- **Auto-update**: when the game starts, the mod checks for a new version, downloads it in the background and swaps it in. The new version is used from the next game start. If your game is older than the version a release was made for, that release is not installed until you update the game. If you start a game older than the mod's version was made for, the mod stays off and the game runs as usual.

Looks, rules and balance are unchanged. The game's files (pck) are not modified.

## Languages

- Japanese (日本語)
- Korean (한국어)
- Russian (Русский)
- German (Deutsch)
- Spanish (Español)
- Brazilian Portuguese (Português do Brasil)
- French (Français)
- Polish (Polski)
- Turkish (Türkçe)
- Italian (Italiano)
- Traditional Chinese (繁體中文)
- Ukrainian (Українська)
- Thai (ไทย)

In the game's options, press the button next to Language (it shows the current language and ▼) to open a list of all languages, including ENGLISH and 简体中文. If Windows is set to one of these and you haven't picked a language yet, the game starts in it.

## Download and install

1. From [Releases](../../releases), download **defilade-translation-performance-v\*.zip** under "Assets" (not "Source code").
2. **Extract** the zip. Do not run anything from inside the zip.
3. Close the game and double-click **install.bat** in the extracted folder.
4. Start the game and pick your language in the options.

**It cannot be used together with other translation mods.** If one is installed, this mod replaces it.

## After a game update

New versions of the mod install themselves when the game starts (checked at most once an hour; the new version is used from the next start). **You don't need to download the zip again.**

If the language has switched back to English, close the game and double-click **update.bat** in the extracted folder.

- If there is a new version of the mod, it is downloaded and installed automatically.
- If there is none, or you are offline, the current version is reinstalled.
- Lines added by the game update stay in English until a new version of the mod is out.
- Some performance parts may switch themselves off, but the game keeps working.

**Steam's "Verify integrity of game files" removes the mod.** If you use it, double-click **update.bat** once; it fetches the latest version and installs it. update.bat is also in the game folder under `plus\tools`. Normal game updates usually leave the mod in place.

v0.4.0 has no update.bat, so download the new zip once by hand. On v0.4.1, run update.bat once and later versions will install themselves.

## Uninstall

Close the game and double-click **uninstall.bat**.

If the game does not go back to normal, in Steam:

Right-click Defilade → "Properties" → "Installed Files" → "Verify integrity of game files"

## Notes

- **Windows only.**
- This is an unofficial mod, not affiliated with RBGames. Use at your own risk.
- Before reporting a bug to the developers, please check whether it still happens without the mod.
- The DLL is self-made and unsigned, so antivirus software may block it. The source is public ([`proxy/plus_proxy.c`](proxy/plus_proxy.c)).
- Tested with game version v0.1.261.

## What is sent

**Reports (only if you agree)**

The first time the menu opens with the mod installed, it asks once whether it may send reports that help improve the mod. Only people who choose SEND take part. You can change it at any time with "MOD REPORTS" in the options. Everything works even if you don't send.

- **When**: shortly after the game starts, the records of your previous session are sent automatically.
- **If the game ended unexpectedly**: people who chose DON'T SEND are also asked, at the next start, whether to send that one session. Nothing is sent unless you choose to, and you can pick DON'T ASK AGAIN. That one report carries no code.
- **Sent**: error and crash records, match performance (FPS, stutter, number of men and vehicles, video memory use) and match settings, CPU, GPU, memory size and Windows version, game and mod version, language, and a random code.
- **Not sent**: your name, Steam ID, chat, or what you did in the game. Names and Steam IDs are removed from the records before sending. Another player's name may rarely remain inside an error message.
- **The code**: the 10 characters shown at "MOD REPORTS" in the options. It is not made from your name or PC. Turning reports off erases it; turning them on again makes a new one.
- **Storage**: reports are deleted after 90 days. IP addresses are not stored. To have yours deleted, tell us your code in an Issue.
- **See for yourself**: the last report sent is in `%APPDATA%\Godot\app_userdata\Defilade\plus\last_report.json`.

**Counting users (everyone)**

To know how many people use the mod, it sends only "first use", "new version" or "first use this month", together with the mod version. Only daily totals are kept, with no record of who sent them.

To turn off both, add `--noplusreport` to the game's Steam launch options.

## Reporting problems

Please report wrong or missing translations and bugs in [Issues](../../issues). For a translation, the English text and a better line help a lot.

To turn off only some parts, add these to the game's Steam launch options:

| Option | Turns off |
|---|---|
| `--nolite` | all performance parts |
| `--nopluslang` | the added languages |
| `--nolitempkeep` | simultaneous loading in multiplayer |
| `--nolitebattle` | the match-server savings |
| `--nolitefxrelease` | freeing explosion textures after a match |
| `--nolitebootprio` | lighter start-up |
| `--noplusupdate` | auto-update |
| `--noplusreport` | reports and counting users |

## License

The program is MIT; the translations are free to use but not for sale, and the English source text belongs to RBGames. See [LICENSE.txt](LICENSE.txt).

## Credits

- [mesopie/defilade-ja](https://github.com/mesopie/defilade-ja) — for showing how to load a mod into Defilade through a proxy DLL.
