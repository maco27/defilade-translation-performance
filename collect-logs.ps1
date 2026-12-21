# 調査用の記録を集めて、このフォルダの「ログ」に zip で置く。ゲームを閉じてから実行する。
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$ud = Join-Path $env:APPDATA 'Godot\app_userdata\Defilade'
try {
	if (-not (Test-Path -LiteralPath $ud)) { throw "Defilade の記録フォルダが見つかりませんでした。一度ゲームを起動してから、もう一度実行してください。`nCould not find Defilade's log folder. Start the game once, then run this again." }
	if (Get-Process Defilade -ErrorAction SilentlyContinue) { throw "Defilade が起動中です。ゲームを閉じてから、もう一度ダブルクリックしてください。`nDefilade is running. Close the game and double-click again." }
	$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
	$outDir = Join-Path $here 'ログ'
	$work = Join-Path $outDir "work_$stamp"
	New-Item -ItemType Directory -Force $work | Out-Null

	$since = (Get-Date).AddDays(-3)
	function Copy-Recent($sub, $filter, $max) {
		$src = Join-Path $ud $sub
		if (-not (Test-Path -LiteralPath $src)) { return }
		$dst = Join-Path $work $sub
		New-Item -ItemType Directory -Force $dst | Out-Null
		Get-ChildItem -LiteralPath $src -Filter $filter -File | Where-Object { $_.LastWriteTime -gt $since } |
			Sort-Object LastWriteTime -Descending | Select-Object -First $max | Copy-Item -Destination $dst
	}
	# ゲーム自身の記録（rec_*.jsonl は大きいので入れない）
	Copy-Recent 'play_logs' 'play_*.log' 12
	Copy-Recent 'logs' '*.log' 8
	Copy-Recent 'memmon' '*' 16
	Copy-Recent 'plus' 'english_left.txt' 1

	# PC の情報（メモリ・仮想メモリ・GPU・CPU）。名前やアカウントは入れない
	$os = Get-CimInstance Win32_OperatingSystem
	$info = @(
		"collected  $stamp"
		"os         $($os.Caption) $($os.Version)"
		"cpu        $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)"
		"ram_gb     {0:N1}" -f ((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
		"commit_gb  {0:N1}" -f ($os.TotalVirtualMemorySize / 1MB)
		"gpu        $((Get-CimInstance Win32_VideoController | ForEach-Object Name) -join ' / ')"
		"pagefiles  $((Get-CimInstance Win32_PageFileUsage | ForEach-Object { '{0} {1}MB' -f $_.Name, $_.AllocatedBaseSize }) -join ' / ')"
	)
	$game = $null
	$steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
	if ($steam) {
		$libs = @($steam) + (Select-String -LiteralPath "$steam/steamapps/libraryfolders.vdf" -ErrorAction SilentlyContinue -Pattern '"path"\s+"(.+)"' |
			ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' })
		$game = $libs | ForEach-Object { Join-Path $_ 'steamapps/common/Defilade' } | Where-Object { Test-Path (Join-Path $_ 'Defilade.exe') } | Select-Object -First 1
	}
	if ($game) {
		$info += "mods       " + ((@('plus', 'ja_mod', 'lite', 'memmon') | Where-Object { Test-Path (Join-Path $game $_) }) -join ' ')
	}
	if ($game -and (Test-Path (Join-Path $game 'plus\proxy.log'))) { Copy-Item -LiteralPath (Join-Path $game 'plus\proxy.log') -Destination $work }
	Set-Content -LiteralPath (Join-Path $work 'pc_info.txt') -Value $info -Encoding UTF8

	$zip = Join-Path $outDir "defilade-log_$stamp.zip"
	Compress-Archive -Path (Join-Path $work '*') -DestinationPath $zip
	Remove-Item -LiteralPath $work -Recurse -Force
	Write-Host "記録をまとめました: $zip" -ForegroundColor Green
	Write-Host "この zip を送ってください。`nThe logs are in this zip: $zip"
	Start-Process explorer.exe $outDir
}
catch {
	Write-Host $_.Exception.Message -ForegroundColor Yellow
	exit 1
}
