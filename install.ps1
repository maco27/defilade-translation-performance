# defilade-translation-performance を入れる / 外す。ほかの日本語化MODは要らない。
#   install.ps1             入れる（もう入っていれば新しい版に入れ替える）
#   install.ps1 -Uninstall  外して、ゲームを元の状態に戻す
# しくみ: ゲームの GodotSteam の DLL の場所に入口の DLL を置き、本物は libgodotsteam.orig.dll として残す。
#         入口は本物を読み込んだあと、<ゲーム>/plus/plus.gd を起動の一覧に足すだけ。
param([switch]$Uninstall, [string]$GameDir)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$dllName = 'libgodotsteam.windows.template_release.x86_64.dll'
$mine = @('plus', 'lite', 'memmon', 'jafix')      # このMODがゲームのフォルダに置く（置いていた）もの

function Find-Game {
	if ($GameDir) { return $GameDir }
	$steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
	if (-not $steam) { $steam = 'C:/Program Files (x86)/Steam' }
	$libs = @($steam) + (Select-String -LiteralPath "$steam/steamapps/libraryfolders.vdf" -ErrorAction SilentlyContinue -Pattern '"path"\s+"(.+)"' |
		ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' })
	$libs | ForEach-Object { Join-Path $_ 'steamapps/common/Defilade' } |
		Where-Object { Test-Path (Join-Path $_ 'Defilade.exe') } | Select-Object -First 1
}
# 本物の GodotSteam は約 4 MB、入口の DLL は（ほかの日本語化MODのものも）1 MB よりずっと小さい
function Test-Real([string]$p) { (Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p).Length -ge 1MB) }

try {
	$game = Find-Game
	if (-not $game) { throw "Defilade のフォルダが見つかりませんでした。`nCould not find the Defilade folder." }
	if (Get-Process Defilade -ErrorAction SilentlyContinue) {
		throw "Defilade が起動中です。ゲームを閉じてから、もう一度ダブルクリックしてください。`nDefilade is running. Close the game and double-click again."
	}
	$dll = Join-Path $game $dllName
	$orig = Join-Path $game 'libgodotsteam.orig.dll'

	if ($Uninstall) {
		if (-not (Test-Real $dll)) {
			if (-not (Test-Real $orig)) { throw "元の DLL が見つかりません。Steam の「ゲームファイルの整合性を確認」で元に戻してください。`nThe original DLL is missing. Use Steam's 'Verify integrity of game files' to restore it." }
			Copy-Item -Force -LiteralPath $orig $dll
		}
		Remove-Item -Force -LiteralPath $orig -ErrorAction SilentlyContinue
		foreach ($m in $mine) { Remove-Item -LiteralPath (Join-Path $game $m) -Recurse -Force -ErrorAction SilentlyContinue }
		Write-Host "defilade-translation-performance を外しました。ゲームは元の状態です。`ndefilade-translation-performance was removed. The game is back to its original state." -ForegroundColor Green
		return
	}

	$proxy = Join-Path $here "proxy\$dllName"
	if (-not (Test-Path -LiteralPath $proxy)) { throw "proxy フォルダの DLL がありません。zip を全部展開してから実行してください（ウイルス対策ソフトが消した可能性もあります）。`nThe DLL in the proxy folder is missing. Extract the whole zip first (antivirus software may also have removed it)." }
	# ゲームの更新で本物に戻っていたら、新しい本物を取っておく。入口の DLL を本物と取り違えない
	if (Test-Real $dll) { Copy-Item -Force -LiteralPath $dll $orig }
	elseif (-not (Test-Real $orig)) { throw "元の DLL が見つかりません。Steam の「ゲームファイルの整合性を確認」をしてから、もう一度実行してください。`nThe original DLL is missing. Run Steam's 'Verify integrity of game files', then run this again." }

	foreach ($m in $mine) { Remove-Item -LiteralPath (Join-Path $game $m) -Recurse -Force -ErrorAction SilentlyContinue }
	foreach ($m in Get-ChildItem -LiteralPath (Join-Path $here 'mods') -Directory) {
		$dest = Join-Path $game $m.Name
		New-Item -ItemType Directory -Force $dest | Out-Null
		Copy-Item -Recurse -Force -Path (Join-Path $m.FullName '*') -Destination $dest
	}
	Copy-Item -Force -LiteralPath $proxy $dll
	Write-Host "defilade-translation-performance を入れました。言語はゲームのオプションの言語の設定で選べます。`ndefilade-translation-performance is installed. Pick your language in the game's options." -ForegroundColor Green
}
catch {
	Write-Host $_.Exception.Message -ForegroundColor Yellow
	exit 1
}
