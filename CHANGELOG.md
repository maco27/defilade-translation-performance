# Changelog / 変更履歴

## v0.4.14 (2026-12-29)
- Tidied up the files in the zip
- zip の中身を分かりやすく整理

## v0.4.13 (2026-12-28)
- Improved the updater
- 更新の仕組みを改善

## v0.4.12 (2026-12-27)
- Multiplayer: joining players now load the map at the same time as the host
- Improved some unclear translations
- マルチプレイで、参加者もホストと同時にマップを読み込めるようにした
- 分かりにくい訳を修正

## v0.4.11 (2026-12-27)
- Updated for game version v0.1.277, with its new text translated
- ゲーム v0.1.277 に対応し、新しく増えた文を翻訳

## v0.4.10 (2026-12-26)
- Fixed: pressing the left or right key on the "MOD REPORTS" row in the options could change the graphics setting
- オプションの「mod のレポート」の行で左右キーを押すと、グラフィックの設定が変わることがあったのを修正

## v0.4.9 (2026-12-25)
- Updated for game version v0.1.274, with its new text translated
- Corrected some translations, such as "tank trench"
- Other small fixes
- ゲーム v0.1.274 に対応し、新しく増えた文を翻訳
- 「戦車壕」など、いくつかの訳を修正
- その他、細かな修正

## v0.4.8 (2026-12-24)
- Auto-update and update.bat now work even when the connection to GitHub is restricted
- Updates now finish downloading on slow connections
- 自動更新と update.bat が、GitHub に接続しにくい環境でも動くようにした
- 回線が遅いときも、更新を最後までダウンロードできるようにした

## v0.4.7 (2026-12-23)
- Changed how users are counted. See the README for details
- The "MOD REPORTS" row in the options no longer shows the code
- 利用者数の数え方を変えた。詳しくは README
- オプションの「mod のレポート」の行に、コードを表示しないようにした

## v0.4.6 (2026-12-23)
- Clearer wording on the screen shown after the game ends unexpectedly
- ゲームが途中で終わったあとの確認画面の文を、分かりやすくした

## v0.4.5 (2026-12-23)
- After the game ends unexpectedly, the mod no longer asks about lowering the graphics. It only asks whether to send the record of that one session (optional)
- ゲームが途中で終わったあとに、画質を下げるか聞くのをやめた。その1回分の記録を送るか聞くだけにした（任意）

## v0.4.4 (2026-12-23)
- Translated text that was still in English: prisoner and soldier speech bubbles, post-match reports, the FRONTLINES map, the performance panel, etc. The tutorial instructor's subtitles are translated too
- Shortened button labels and headings that did not fit, and corrected some translations
- The round build menu is drawn in its intended colors again (it could turn black)
- After the game ends unexpectedly, the next start asks whether to send the record of that one session, and, if the graphics were set to EXTREME, whether to lower them to ULTRA. Both are optional
- Reports (only if you agree) now include video memory use
- Auto-update: a release made for a newer version of the game is not installed until you update the game. If the game is older than the version the mod was made for (v0.1.261 for this release), the mod stays off and the game runs as usual
- `collect-logs.bat` removed
- 英語のまま残っていた文を訳した（捕虜や兵士の吹き出し、試合後のレポート、フロントラインの地図、性能パネルなど）。チュートリアルの教官の字幕も訳で表示
- 枠に収まらないボタン名や見出しを短くし、いくつかの訳を修正
- 丸い建設メニューが本来の色で出るように修正（真っ黒になることがあった）
- ゲームが途中で終わったとき、次の起動で、その1回分の記録を送るか聞く。画質が EXTREME なら ULTRA に下げるかも聞く。どちらも任意
- レポート（許可した人だけ）に、映像メモリの使用量を追加
- 自動更新：お使いのゲームが、新しい版の対応するゲームより古いときは、ゲームを更新するまで入れない。ゲームが mod の対応する版（この版は v0.1.261）より古いと、mod は止まり、ゲームはふつうに動く
- `collect-logs.bat` を廃止

## v0.4.3 (2026-12-23)
- Translations reviewed: corrected wrong meanings and button names that did not match their descriptions, and added missing lines
- Reports to help improve the mod, sent only if you agree: the mod asks once at the main menu, and "MOD REPORTS" in the options changes it later. What is sent is listed in the README
- Counts users (first use / new version / first use this month) without recording who they are. `--noplusreport` turns off both reports and counting
- 訳を見直し。意味の間違いや、ボタン名と説明文の食い違いを修正し、抜けていた文を追加
- 改善のためのレポートを追加。許可した人だけが送る。メインメニューで一度だけ聞き、あとからオプションの「mod のレポート」で変えられる。送る内容は README に記載
- 利用者数の集計を追加（初めて使った / 新しい版にした / その月に初めて使った）。だれが送ったかは記録しない。`--noplusreport` でレポートと集計の両方を止められる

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
- 9 languages: Japanese, Korean, Russian, German, Spanish, Brazilian Portuguese, French, Polish, Turkish (written from scratch for this mod)
- Renamed from defilade-ja-plus. No longer needs defilade-ja; the mod loads itself through its own proxy DLL
- Tested with game version v0.1.261
- 9言語に対応（日本語・韓国語・ロシア語・ドイツ語・スペイン語・ブラジルポルトガル語・フランス語・ポーランド語・トルコ語）。訳はすべてこのMOD用に新しく作成
- 名前を defilade-ja-plus から変更。defilade-ja が不要に。自前の入口 DLL で読み込む

## v0.1.0 (2026-12-20)
- First release: translation fixes on top of defilade-ja v1.0.4, and performance parts (faster joins when hosting, lighter match server, freeing explosion textures in the menu, lower priority while starting)
- 最初の版。defilade-ja v1.0.4 に重ねる訳の修正と、軽量化の部品
