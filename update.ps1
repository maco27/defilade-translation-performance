# defilade-translation-performance を新しい版にする。
#   新しい版が GitHub にあれば、落として展開し、このフォルダを新しい版にしてから入れ直す。
#   なければ（またはネットにつながらなければ）、今の版を入れ直す。ゲームの更新で英語に戻ったときもこれで直る。
#   update.ps1 -DryRun   落として確かめるだけで、ゲームにもこのフォルダにも何もしない（動作確認用）
#   <ゲーム>\plus\tools の写しから動かしたときは、いつも最新の版を落として、落とした版から入れる（ここには mods と proxy がない）
param([switch]$DryRun)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$repo = 'maco27/defilade-translation-performance'
$assetRe = '^defilade-translation-performance-v(\d+(\.\d+){1,3})\.zip$'
$inGame = (-not (Test-Path -LiteralPath (Join-Path $here 'mods'))) -and (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $here) 'plus.gd'))
$gameDir = if ($inGame) { Split-Path -Parent (Split-Path -Parent $here) } else { $null }

function Get-LocalVersion {
	$f = if ($inGame) { Join-Path (Split-Path -Parent $here) 'VERSION.txt' } else { Join-Path $here 'VERSION.txt' }
	if (Test-Path -LiteralPath $f) { try { return [version]((Get-Content -LiteralPath $f -Raw).Trim()) } catch {} }
	return [version]'0.0'
}

function Invoke-Install {
	if ($DryRun) { Write-Host "(DryRun) ここで install.ps1 を実行します。`n(DryRun) install.ps1 would run here."; return }
	& (Join-Path $here 'install.ps1')
	exit $LASTEXITCODE
}

if (Get-Process Defilade -ErrorAction SilentlyContinue) {
	Write-Host "Defilade が起動中です。ゲームを閉じてから、もう一度ダブルクリックしてください。`nDefilade is running. Close the game and double-click again." -ForegroundColor Yellow
	exit 1
}

$local = Get-LocalVersion
Write-Host "今の版 / Current version: $local"
try {
	[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
	$rel = $null
	try { $rel = Invoke-RestMethod -UseBasicParsing -Uri "https://api.github.com/repos/$repo/releases/latest" -Headers @{ 'User-Agent' = 'defilade-translation-performance-updater' } -TimeoutSec 20 } catch {}
	if ($rel) {
		$asset = $rel.assets | Where-Object { $_.name -match $assetRe } | Select-Object -First 1
		if (-not $asset) { throw 'no asset' }
		$latest = [version]([regex]::Match($asset.name, $assetRe).Groups[1].Value)
	} else {
		# API は同じ IP アドレスから1時間に60回まで。断られたら、ふつうの「最新版」のページがどの版へ送るかを見る
		$q = [Net.HttpWebRequest]::Create("https://github.com/$repo/releases/latest")
		$q.AllowAutoRedirect = $false; $q.Timeout = 20000; $q.UserAgent = 'defilade-translation-performance-updater'
		$a = $q.GetResponse(); $to = [string]$a.Headers['Location']; $a.Close()
		$m = [regex]::Match($to, '/releases/tag/v(\d+(\.\d+){1,3})$')
		if (-not $m.Success) { throw 'no version' }
		$latest = [version]$m.Groups[1].Value
		$n = "defilade-translation-performance-v$latest.zip"
		$asset = [pscustomobject]@{ name = $n; size = -1; browser_download_url = "https://github.com/$repo/releases/download/v$latest/$n" }
	}
} catch {
	if ($inGame) {
		Write-Host "最新の版を確かめられませんでした（ネットにつながっていない可能性があります）。ネットにつないで、もう一度実行してください。`nCould not check the latest version (you may be offline). Connect to the internet and run this again." -ForegroundColor Yellow
		exit 1
	}
	Write-Host "新しい版を確かめられませんでした（ネットにつながっていない可能性があります）。今の版を入れ直します。`nCould not check for a new version (you may be offline). Reinstalling the current version." -ForegroundColor Yellow
	Invoke-Install
	return
}
Write-Host "最新の版 / Latest version: $latest"

if ($latest -le $local -and -not $inGame) {
	Write-Host "最新の版です。入れ直します。`nYou have the latest version. Reinstalling." -ForegroundColor Green
	Invoke-Install
	return
}

# 落とす先は、このMODの GitHub のリリースだけにする
$url = [string]$asset.browser_download_url
if ($url -notlike "https://github.com/$repo/releases/download/*") { throw "想定外のダウンロード先です / Unexpected download URL: $url" }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("dtp-update-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
	Write-Host "v$latest を落としています… / Downloading v$latest..."
	$zip = Join-Path $tmp $asset.name
	Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $zip -TimeoutSec 600
	if ([long]$asset.size -ge 0 -and (Get-Item -LiteralPath $zip).Length -ne [long]$asset.size) { throw "ダウンロードが途中で切れました。もう一度試してください。`nThe download was incomplete. Please try again." }
	Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $tmp 'x') -Force
	# mods\plus\tools にも install.ps1 があるので、となりに mods がある方を選ぶ
	$new = Get-ChildItem -LiteralPath (Join-Path $tmp 'x') -Recurse -Filter install.ps1 -File | Where-Object { Test-Path -LiteralPath (Join-Path $_.DirectoryName 'mods') } | Select-Object -First 1
	if (-not $new) { throw "落とした zip の中身が想定と違います。`nThe downloaded zip is not as expected." }
	$src = $new.DirectoryName
	foreach ($need in 'proxy', 'mods') { if (-not (Test-Path -LiteralPath (Join-Path $src $need))) { throw "落とした zip に $need がありません。`nThe downloaded zip has no $need." } }
	if ($DryRun) { Write-Host "(DryRun) v$latest を落として確かめました。このフォルダは変えていません。`n(DryRun) Downloaded and checked v$latest. Nothing was changed." -ForegroundColor Green; return }

	if ($inGame) {
		# 落とした版の install.ps1 で入れる。これが <ゲーム>\plus を入れ替える（このフォルダも新しい版になる）
		Write-Host "v$latest を入れます。`nInstalling v$latest." -ForegroundColor Green
		$global:LASTEXITCODE = 0
		& (Join-Path $src 'install.ps1') -GameDir $gameDir
		$code = $LASTEXITCODE
	} else {
		# このフォルダを新しい版にする。動いている update.bat だけは書き換えない（cmd が読み続けているため）
		foreach ($d in 'mods', 'proxy') { Remove-Item -LiteralPath (Join-Path $here $d) -Recurse -Force -ErrorAction SilentlyContinue }
		# system フォルダの中から動いているとき（.bat と README.txt は1つ上にある）は、.bat は変えず、README.txt を1つ上に置く
		$inSystem = (-not (Test-Path -LiteralPath (Join-Path $here 'install.bat'))) -and (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $here) 'install.bat'))
		$skip = if ($inSystem) { @('install.bat', 'update.bat', 'uninstall.bat', 'README.txt') } else { @('update.bat') }
		Get-ChildItem -LiteralPath $src | Where-Object { $skip -notcontains $_.Name } | Copy-Item -Destination $here -Recurse -Force
		if ($inSystem) {
			$readme = @($src, (Split-Path -Parent $src)) | ForEach-Object { Join-Path $_ 'README.txt' } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
			if ($readme) { Copy-Item -LiteralPath $readme -Destination (Split-Path -Parent $here) -Force }
		}
		Write-Host "このフォルダを v$latest にしました。入れ直します。`nThis folder is now v$latest. Installing." -ForegroundColor Green
	}
} finally {
	Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
if ($inGame) { exit $code }
Invoke-Install
