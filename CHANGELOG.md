# Changelog / 変更履歴

## v0.4.2 (2026-12-22)
- 4 more languages, 13 in all: Italian, Traditional Chinese, Ukrainian, Thai added
- Language choice is now one button next to "Language" in Options (shows the current language and ▼); it opens a vertical list of all 15 languages. The old row of buttons no longer fit
- Auto-update: when the game starts (at most once an hour), checks GitHub for a new version, downloads it in the background and swaps it in; the new version is used from the next start. Turn off with the launch option `--noplusupdate`. Log: `plus/update.log` in the game's user data, included by `collect-logs.bat`
- Fixed: Traditional Chinese characters could fail to show after switching from Japanese; several mistranslations (train / draw-call labels)
- 4言語を追加して13言語に（イタリア語・繁体字中国語・ウクライナ語・タイ語）
- 言語の選び方を変更。オプションの言語の欄のボタン（今の言語と ▼）を押すと、全15言語が縦に並んだ一覧が出る。横一列のボタンでは入りきらなくなったため
- 自動更新を追加。ゲームの起動時（1時間に1回まで）に GitHub で新しい版を確認し、裏でダウンロードして入れ替える。次の起動から新しい版になる。起動オプション `--noplusupdate` で止められる。記録はユーザーデータの `plus/update.log`（`collect-logs.bat` で集まる）
- 修正：日本語から切り替えたときに繁体字中国語の文字が出ないことがあった。いくつかの誤訳（train・draw call の表示）

## v0.4.1 (2026-12-22)
- Added `update.bat`: checks GitHub for a new version, downloads and installs it; otherwise reinstalls the current one
- `update.bat` を追加。新しい版があれば GitHub から落として入れ直し、なければ今の版を入れ直す

## v0.4.0 (2026-12-22)
- 9 languages: Japanese, Korean, Russian, German, Spanish, Brazilian Portuguese, French, Polish, Turkish (about 9,700 lines each, written from scratch for this mod)
- Renamed from defilade-ja-plus. No longer needs defilade-ja; the mod loads itself through its own proxy DLL
- Tested with game version v0.1.261
- 9言語に対応（日本語・韓国語・ロシア語・ドイツ語・スペイン語・ブラジルポルトガル語・フランス語・ポーランド語・トルコ語）。訳はすべてこのMOD用に新しく作成
- 名前を defilade-ja-plus から変更。defilade-ja が不要に。自前の入口 DLL で読み込む

## v0.1.0 (2026-12-20)
- First release: about 350 fixes on top of defilade-ja v1.0.4, and performance parts (faster joins when hosting, lighter match server, freeing explosion textures in the menu, lower priority while starting)
- 最初の版。defilade-ja v1.0.4 に重ねる訳の修正 約350か所と、軽量化の部品
