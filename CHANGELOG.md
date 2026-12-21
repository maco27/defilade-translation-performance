# Changelog / 変更履歴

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
