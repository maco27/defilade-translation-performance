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
		$files = Get-ChildItem -LiteralPath $src -Filter $filter -File | Where-Object { $_.LastWriteTime -gt $since } |
			Sort-Object LastWriteTime -Descending | Select-Object -First $max
		foreach ($f in $files) { try { Copy-Item -LiteralPath $f.FullName -Destination $dst } catch {} }   # 使用中で読めないものは飛ばす
	}
	# ゲーム自身の記録（rec_*.jsonl は大きいので入れない）
	Copy-Recent 'play_logs' 'play_*.log' 12
	Copy-Recent 'logs' '*.log' 8
	Copy-Recent 'memmon' '*' 16
	Copy-Recent 'plus' 'english_left.txt' 1
	Copy-Recent 'plus' 'update.log' 1      # 自動更新の記録

	# PC の情報（メモリ・仮想メモリ・GPU・CPU）。名前やアカウントは入れない。取れなかったところまでを書く
	$info = @("collected  $stamp")
	try {
		$os = Get-CimInstance Win32_OperatingSystem
		$info += "os         $($os.Caption) $($os.Version)"
		$info += "cpu        $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)"
		$info += "ram_gb     {0:N1}" -f ((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
		$info += "commit_gb  {0:N1}" -f ($os.TotalVirtualMemorySize / 1MB)
		$info += "gpu        $((Get-CimInstance Win32_VideoController | ForEach-Object Name) -join ' / ')"
		$info += "pagefiles  $((Get-CimInstance Win32_PageFileUsage | ForEach-Object { '{0} {1}MB' -f $_.Name, $_.AllocatedBaseSize }) -join ' / ')"
	} catch { $info += "pc_info_error  $($_.Exception.Message)" }
	try {
		$game = $null
		# <ゲーム>\plus\tools の写しから動いているときは、そのゲーム
		if ((Split-Path -Leaf $here) -eq 'tools' -and (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $here) 'plus.gd'))) { $game = Split-Path -Parent (Split-Path -Parent $here) }
		$steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
		if (-not $game -and $steam) {
			$libs = @($steam) + (Select-String -LiteralPath "$steam/steamapps/libraryfolders.vdf" -ErrorAction SilentlyContinue -Pattern '"path"\s+"(.+)"' |
				ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' })
			$game = $libs | ForEach-Object { Join-Path $_ 'steamapps/common/Defilade' } | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'Defilade.exe') } | Select-Object -First 1
		}
		if ($game) {
			$info += "mods       " + ((@('plus', 'ja_mod', 'lite', 'memmon') | Where-Object { Test-Path -LiteralPath (Join-Path $game $_) }) -join ' ')
			$v = Join-Path $game 'plus\VERSION.txt'
			$info += "version    " + $(if (Test-Path -LiteralPath $v) { (Get-Content -LiteralPath $v -Raw).Trim() } else { '?' })
			$pl = Join-Path $game 'plus\proxy.log'
			if (Test-Path -LiteralPath $pl) { Copy-Item -LiteralPath $pl -Destination $work }
		}
	} catch { $info += "game_info_error  $($_.Exception.Message)" }
	Set-Content -LiteralPath (Join-Path $work 'pc_info.txt') -Value $info -Encoding UTF8

	# 記録に入っているユーザーのフォルダの場所（ユーザー名）を <user> に置き換える
	$subs = @()
	if ($env:USERPROFILE) {
		foreach ($p in @($env:USERPROFILE.Replace('\', '\\'), $env:USERPROFILE, $env:USERPROFILE.Replace('\', '/'))) { $subs += , @([regex]::Escape($p), '<user>') }
	}
	if ($env:USERNAME) { $subs += , @(('([\\/]+Users[\\/]+)' + [regex]::Escape($env:USERNAME) + '(?=[\\/"'',;:\s]|$)'), '$1<user>') }
	foreach ($f in Get-ChildItem -LiteralPath $work -Recurse -File | Where-Object { @('.log', '.txt', '.jsonl', '.json', '.csv') -contains $_.Extension.ToLower() }) {
		try {
			$r = New-Object IO.StreamReader($f.FullName, (New-Object Text.UTF8Encoding $false), $true)
			try { $t = $r.ReadToEnd(); $enc = $r.CurrentEncoding } finally { $r.Close() }
			$n = $t
			foreach ($s in $subs) { $n = [regex]::Replace($n, $s[0], $s[1], 'IgnoreCase') }
			if ($n -cne $t) { [IO.File]::WriteAllText($f.FullName, $n, $enc) }
		} catch {}
	}

	$zip = Join-Path $outDir "defilade-log_$stamp.zip"
	# Compress-Archive は置き場所の名前に [ ] があると失敗するので、.NET の zip を使う
	Add-Type -AssemblyName System.IO.Compression.FileSystem
	[IO.Compression.ZipFile]::CreateFromDirectory($work, $zip)
	Remove-Item -LiteralPath $work -Recurse -Force
	Write-Host "記録をまとめました: $zip" -ForegroundColor Green
	Write-Host "この zip を送ってください。`nThe logs are in this zip: $zip"
	Start-Process explorer.exe -ArgumentList "`"$outDir`""
}
catch {
	Write-Host $_.Exception.Message -ForegroundColor Yellow
	exit 1
}
