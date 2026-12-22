# defilade-translation-performance を入れる / 外す。ほかの日本語化MODは要らない。
#   install.ps1             入れる（もう入っていれば新しい版に入れ替える）
#   install.ps1 -Uninstall  外して、ゲームを元の状態に戻す
# しくみ: ゲームの GodotSteam の DLL の場所に入口の DLL を置き、本物は libgodotsteam.orig.dll として残す。
#         入口は本物を読み込んだあと、<ゲーム>/plus/plus.gd を起動の一覧に足すだけ。
#   install.ps1 -GameDir <フォルダ>  ゲームのフォルダを指定する（ふだんは Steam の設定から自動で探す）
param([switch]$Uninstall, [string]$GameDir)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$dllName = 'libgodotsteam.windows.template_release.x86_64.dll'
$mine = @('plus', 'lite', 'memmon', 'jafix', '.dtp_old', '.dtp_new')      # このMODがゲームのフォルダに置く（置いていた）もの。.dtp_* は自動更新の途中のもの
# <ゲーム>\plus\tools の写しから動いているか（ここには mods と proxy がない）
$inGame = (-not (Test-Path -LiteralPath (Join-Path $here 'mods'))) -and (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $here) 'plus.gd'))
if ($inGame -and -not $GameDir) { $GameDir = Split-Path -Parent (Split-Path -Parent $here) }

function Find-Game {
	if ($GameDir) { return $GameDir }
	$steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
	if (-not $steam) { $steam = 'C:/Program Files (x86)/Steam' }
	$libs = @($steam) + (Select-String -LiteralPath "$steam/steamapps/libraryfolders.vdf" -ErrorAction SilentlyContinue -Pattern '"path"\s+"(.+)"' |
		ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' })
	$libs | ForEach-Object { Join-Path $_ 'steamapps/common/Defilade' } |
		Where-Object { Test-Path -LiteralPath (Join-Path $_ 'Defilade.exe') } | Select-Object -First 1
}
# 本物の GodotSteam は約 4 MB、入口の DLL は（ほかの日本語化MODのものも）1 MB よりずっと小さい
function Test-Real([string]$p) { (Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p).Length -ge 1MB) }
# このMODのものを消す。消せないもの（開いているウィンドウが使っているフォルダなど）は残る
function Remove-Mine([string]$game, [switch]$KeepTools) {
	foreach ($m in $mine) {
		$p = Join-Path $game $m
		# plus\tools から外すときは、動いている uninstall.bat を消さない（cmd がまだ読むため）。あとでまとめて消す
		if ($KeepTools -and $m -eq 'plus' -and (Test-Path -LiteralPath $p)) {
			Get-ChildItem -LiteralPath $p -Force | Where-Object { $_.Name -ne 'tools' } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
			continue
		}
		Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue
	}
	Get-ChildItem -LiteralPath $game -Force -Filter '.dtp_bad*' -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

try {
	if ($inGame -and -not $Uninstall) {
		throw "ここからは入れ直せません。同じフォルダの update.bat をダブルクリックしてください（最新の版を取ってきて入れ直します）。`nThis copy cannot reinstall by itself. Double-click update.bat in this folder instead (it fetches the latest version and installs it)."
	}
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
		Remove-Item -Force -LiteralPath $orig, "$dll.old", "$dll.new" -ErrorAction SilentlyContinue
		Remove-Mine $game -KeepTools:$inGame
		Write-Host "defilade-translation-performance を外しました。ゲームは元の状態です。`ndefilade-translation-performance was removed. The game is back to its original state." -ForegroundColor Green
		# plus\tools から動かしたときは、このウィンドウがそのフォルダを使っていて消せない。閉じたあとに消す
		$left = Join-Path $game 'plus'
		if (Test-Path -LiteralPath $left) {
			$q = $left.Replace("'", "''")
			$cmd = "for (`$i = 0; `$i -lt 900; `$i++) { Start-Sleep -Seconds 2; Remove-Item -LiteralPath '$q' -Recurse -Force -ErrorAction SilentlyContinue; if (-not (Test-Path -LiteralPath '$q')) { break } }"
			try {
				# 消す役のほうは plus の外（Windows のフォルダ）で動かす。-WorkingDirectory は [ ] を特別な文字として読むので、[ ] のない場所にする
				Start-Process powershell.exe -WindowStyle Hidden -WorkingDirectory $env:SystemRoot -ArgumentList "-NoProfile -Command `"$cmd`""
				Write-Host "このウィンドウを閉じると、残りの plus フォルダも消えます。`nThe rest of the plus folder is removed after you close this window."
			} catch {}
		}
		return
	}

	$proxy = Join-Path $here "proxy\$dllName"
	if (-not (Test-Path -LiteralPath $proxy)) { throw "proxy フォルダの DLL がありません。zip を全部展開してから実行してください（ウイルス対策ソフトが消した可能性もあります）。`nThe DLL in the proxy folder is missing. Extract the whole zip first (antivirus software may also have removed it)." }
	# ゲームの更新で本物に戻っていたら、新しい本物を取っておく。入口の DLL を本物と取り違えない
	if (Test-Real $dll) { Copy-Item -Force -LiteralPath $dll $orig }
	elseif (-not (Test-Real $orig)) { throw "元の DLL が見つかりません。Steam の「ゲームファイルの整合性を確認」をしてから、もう一度実行してください。`nThe original DLL is missing. Run Steam's 'Verify integrity of game files', then run this again." }

	Remove-Mine $game
	foreach ($m in Get-ChildItem -LiteralPath (Join-Path $here 'mods') -Directory) {
		$dest = Join-Path $game $m.Name
		New-Item -ItemType Directory -Force -Path $dest | Out-Null
		# -Path は [ ] を特別な文字として読むので、フォルダの名前に [ ] があっても写せるように -LiteralPath で渡す
		Get-ChildItem -LiteralPath $m.FullName -Force | Copy-Item -Recurse -Force -Destination $dest
	}
	# mod のファイルが置けていないのに入口の DLL だけ入れ替えないようにする
	if (-not (Test-Path -LiteralPath (Join-Path $game 'plus\plus.gd'))) {
		throw "mod のファイルをゲームのフォルダに写せませんでした。ゲームの DLL は入れ替えていません。zip をデスクトップなどに展開し直して、もう一度実行してください。`nCould not copy the mod files into the game folder. The game's DLL was not replaced. Extract the zip again (for example to the Desktop) and run this again."
	}
	Copy-Item -Force -LiteralPath $proxy $dll
	Remove-Item -Force -LiteralPath "$dll.old", "$dll.new" -ErrorAction SilentlyContinue   # 自動更新が残した古い入口
	Write-Host "defilade-translation-performance を入れました。言語はゲームのオプションの言語の設定で選べます。`ndefilade-translation-performance is installed. Pick your language in the game's options." -ForegroundColor Green
}
catch {
	Write-Host $_.Exception.Message -ForegroundColor Yellow
	exit 1
}
