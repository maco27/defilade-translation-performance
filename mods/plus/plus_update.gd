extends Node
# defilade-translation-performance の自動更新。plus.gd が公開版でだけ起動する（--noplusupdate で止まる）。
#   1. 起動して少したったら、GitHub の最新のリリースを1回だけ見る（1時間に1回まで。前の起動が60秒もたずに終わったか、ゲームの版が変わっていたらすぐ見る）
#   2. 新しい版があれば、裏で zip を落として中身を確かめ、入口と更新の部品が今のゲームで読めるかも確かめてから、
#      zip の mods/ にあるフォルダ（plus, lite など）を入れ替える。古いのは .dtp_old に置き、次の起動で消す
#   3. 入口の DLL は入れ替えない（変わっていたら update.cfg の dll_outdated を true にして、記録に書くだけ）
#   zip の plus/GAME.txt に、その版が要るゲームの版が書いてある。ゲームがそれより古ければ入れず、今の版のままにする
#   新しい版が効くのは次の起動から。途中で失敗したら、元に戻して今の版のまま。記録は user://plus/update.log
# 更新できなくなると直す手段がなくなるので、ここは小さく保ち、本体（plus_main.gd）が何をしているかには頼らない。

const TAG := "[plus] update:"
const API := "https://api.github.com/repos/maco27/defilade-translation-performance/releases/latest"
const PAGE := "https://github.com/maco27/defilade-translation-performance/releases/latest"   # API に断られたとき用
const DL_PREFIX := "https://github.com/maco27/defilade-translation-performance/releases/download/"
const ASSET := "^defilade-translation-performance-v(\\d+(?:\\.\\d+){1,3})\\.zip$"
const DLL := "libgodotsteam.windows.template_release.x86_64.dll"
const NAME := "^[a-z][a-z0-9_]*$"        # 入れ替えてよいフォルダの名前（このMODのフォルダは英小文字だけ）
const SYSTEM := "system"
const NEED := ["plus/plus.gd", "plus/plus_update.gd", "plus/plus_main.gd", "plus/VERSION.txt"]
const CHECK := ["plus/plus.gd", "plus/plus_update.gd"]   # 入れる前に、今のゲームで読めるか確かめる部品
const EVERY := 3600                       # 秒。GitHub に聞くのはこの間隔より空いたときだけ
const WAIT := 20.0                        # 起動してから聞くまで（起動の重い間は避ける）
const ALIVE := 60.0                       # これだけ動けたら alive=true（前の起動が落ちたかの目印）
const DL_LIMIT := 600.0                   # 秒。遅い回線でも zip を最後まで落とせるように
const LOCK_AGE := 900                     # 秒。これより新しい鍵があれば、ほかのゲームが更新中とみなす
const CFG := "user://plus/update.cfg"
const LOCK := "user://plus/update.lock"
const LOG := "user://plus/update.log"

var root := OS.get_executable_path().get_base_dir()   # ゲームのフォルダ（Defilade.exe のあるところ）
var _api := API
var _page := PAGE
var _dl := DL_PREFIX
var _prefix := DL_PREFIX
var _test := false
var _cfg := CFG
var _task := -1                           # 動いている裏の仕事
var _has_lock := false


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # 一時停止中も止まらない


func _ready() -> void:
	# 動作確認用: 手元の偽のサーバー（127.0.0.1 だけ）と、別のフォルダを相手にする
	var api := OS.get_environment("DEFILADE_PLUS_UPDATE_API")
	if api.begins_with("http://127.0.0.1:") or api == API:   # 本物の GitHub に聞くのも、試すときは別のフォルダを相手にする
		_api = api
		if api != API:
			_page = api.get_base_dir() + "/latest"
			_dl = api.get_base_dir() + "/download/"
		_prefix = "http://127.0.0.1:"
		_test = true
		_cfg = "user://plus/update_test.cfg"
		# 試すときは、必ず別のフォルダを相手にする（ゲームのフォルダには書かない）
		var r := OS.get_environment("DEFILADE_PLUS_UPDATE_ROOT")
		if r == "" or r.simplify_path().to_lower() == root.simplify_path().to_lower():
			print("%s test needs DEFILADE_PLUS_UPDATE_ROOT outside the game folder" % TAG)
			get_tree().quit()
			return
		root = r
	# 前の起動が60秒たたずに終わった（壊れた版で落ちたかも）なら、制限も待ちもなしですぐ見る。そのとき残った鍵も無視する
	var died := not bool(_cfg_get("alive", true))
	if not died and _locked():
		_log("another copy of the game is updating, skipped")
		_end()
		return
	_lock()
	_clean()
	_cfg_put("alive", false)
	get_tree().create_timer(ALIVE).timeout.connect(_cfg_put.bind("alive", true))
	_check_dll()
	if not _test or OS.get_environment("DEFILADE_PLUS_UPDATE_EVERY") == "1":    # 間隔も試すとき
		if died:
			_log("the last run ended within %d s, checking now" % int(ALIVE))
		else:
			var last := int(_cfg_get("checked", 0))
			var now := int(Time.get_unix_time_from_system())
			if now - last < EVERY and now >= last and String(_cfg_get("game", "")) == _game_version():
				_end()
				return
			await get_tree().create_timer(WAIT).timeout
	await _run()
	_end()


func _exit_tree() -> void:
	if _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	_unlock()


func _end() -> void:
	_unlock()
	if _test:
		get_tree().quit()


# 前の更新の残りを消す。今の起動では使っていない
func _clean() -> void:
	# plus.gd が無いときは .dtp_old を残す（入口の DLL がそこから戻す）
	if FileAccess.file_exists(root.path_join("plus/plus.gd")):
		_rmtree(root.path_join(".dtp_old"))
	for d: String in [".dtp_new", ".dtp_bad"]:
		_rmtree(root.path_join(d))
	for s: String in [".old", ".new"]:        # 前の版の自動更新が DLL を入れ替えたときの残り
		if FileAccess.file_exists(root.path_join(DLL + s)):
			DirAccess.remove_absolute(root.path_join(DLL + s))


# 前に入れた版の DLL と、今の DLL が同じかを update.cfg に書く（違えば update.bat で入れ直してもらう）
func _check_dll() -> void:
	var want := String(_cfg_get("dll_md5", ""))
	if want != "":
		_cfg_put("dll_outdated", FileAccess.get_md5(root.path_join(DLL)) != want)


func _run() -> void:
	var local := _read_version(root.path_join("plus/VERSION.txt"))
	var bad: String = await _update(local)
	if bad == "":
		_cfg_put("fails", 0)
		return
	var n := int(_cfg_get("fails", 0)) + 1
	_cfg_put("fails", n)
	_log("%s, keeping v%s (%d failures in a row)" % [bad, local, n])


# 成功か、すでに最新なら ""。失敗ならそのわけ
func _update(local: String) -> String:
	var found: Variant = await _latest()
	if not (found is Array):
		return str(found)
	var latest := String(found[0])
	var url := String(found[1])
	var size := int(found[2])
	_cfg_put("checked", int(Time.get_unix_time_from_system()))   # 分かったときだけ（分からなければ次の起動でまた聞く）
	_cfg_put("game", _game_version())
	if not _newer(latest, local):
		_log("v%s is the latest" % local)
		return ""
	var game := _game_version()
	if _cfg_get("held", "") == "%s for %s" % [latest, game]:    # このゲームには新しすぎると分かっている版は、もう落とさない
		return ""
	if not url.begins_with(DL_PREFIX) and not (_test and url.begins_with(_prefix)):   # 試すときは手元の配布元も通す
		return "unexpected download address %s" % url
	_log("v%s -> v%s: downloading" % [local, latest])
	_cfg_put("checked", 0)                    # 落としている途中でゲームを閉じたら、次の起動でまた落とす
	var dl: Array = await _fetch(url, DL_LIMIT)
	_cfg_put("checked", int(Time.get_unix_time_from_system()))
	var zip: PackedByteArray = dl[1]
	if int(dl[0]) != 200 or size >= 0 and zip.size() != size:
		return "the download was incomplete (HTTP %d, %d of %d bytes)" % [int(dl[0]), zip.size(), size]
	var tmp := "user://plus/update/new.zip"
	DirAccess.make_dir_recursive_absolute(tmp.get_base_dir())
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return "could not save the download"
	f.store_buffer(zip)
	f.close()
	var got: Variant = await _bg(_read_zip.bind(ProjectSettings.globalize_path(tmp), latest))
	DirAccess.remove_absolute(tmp)
	if not (got is Dictionary):
		return str(got)
	var files: Dictionary = (got as Dictionary)["files"]
	var need := (files.get("plus/GAME.txt", PackedByteArray()) as PackedByteArray).get_string_from_utf8().strip_edges()
	if need != "" and game != "" and _newer(need, game):
		_cfg_put("held", "%s for %s" % [latest, game])
		_log("v%s needs game v%s, this is v%s: keeping v%s" % [latest, need, game, local])
		return ""
	# 入口と更新の部品が今のゲームで読めるか、ここ（メインのスレッド）で確かめる。読めない版を入れると、次から更新できなくなる
	for k: String in CHECK:
		var g := GDScript.new()
		g.source_code = (files[k] as PackedByteArray).get_string_from_utf8()
		if g.reload() != OK:
			return "%s in the zip does not compile" % k
	var err: Variant = await _bg(_swap.bind(root, got))
	if str(err) != "":
		return str(err)
	var md5 := String((got as Dictionary)["dll_md5"])
	_cfg_put("dll_md5", md5)
	var changed := FileAccess.get_md5(root.path_join(DLL)) != md5
	_cfg_put("dll_outdated", changed)
	if changed:
		_log("the entry DLL changed: run update.bat")
	_log("updated to v%s. It is used from the next start of the game." % latest)
	return ""


# 最新の版を調べる。[版, zip の場所, 大きさ（分からなければ -1）] か、失敗のわけ
func _latest() -> Variant:
	var res: Array = await _fetch(_api)
	var rel: Variant = JSON.parse_string((res[1] as PackedByteArray).get_string_from_utf8()) if int(res[0]) == 200 else null
	if rel is Dictionary and (rel as Dictionary).get("assets") is Array:
		var re := RegEx.create_from_string(ASSET)
		for a: Variant in (rel as Dictionary)["assets"]:
			var m := re.search(String(a.get("name", ""))) if a is Dictionary else null
			if m != null:
				return [m.get_string(1), String(a.get("browser_download_url", "")), int(a.get("size", -1))]
		return "no zip in the latest release"
	# API は同じ IP アドレスから1時間に60回まで。VPN などでほかの人と同じアドレスだと、403 で断られる。
	# そのときは、ふつうの「最新版」のページがどの版へ送るかを見る（中身が本物かは、あとで _read_zip が確かめる）
	var page: Array = await _fetch(_page, 60.0, 0)
	var tag := RegEx.create_from_string("(?i)^location:.*/releases/tag/v(\\d+(?:\\.\\d+){1,3})\\s*$")
	for line: String in page[2]:
		var m := tag.search(line)
		if m != null:
			var v := m.get_string(1)
			return [v, "%sv%s/defilade-translation-performance-v%s.zip" % [_dl, v, v], -1]
	if int(res[0]) == 0 and int(page[0]) == 0:
		return "could not reach GitHub (offline?)"
	return "unexpected answer from GitHub (HTTP %d, page %d)" % [int(res[0]), int(page[0])]


# [HTTP の番号（答えがなければ 0）, 中身, 見出し]。hops = 転送を追う回数（0 なら追わずに、転送の答えをそのまま返す）
func _fetch(url: String, limit := 60.0, hops := 8) -> Array:
	var h := HTTPRequest.new()
	h.timeout = limit
	h.max_redirects = hops
	h.use_threads = true
	add_child(h)
	var err := h.request(url, PackedStringArray(["User-Agent: defilade-translation-performance-updater", "Accept: application/vnd.github+json, application/octet-stream"]))
	if err != OK:
		h.queue_free()
		return [0, PackedByteArray(), PackedStringArray()]
	var r: Array = await h.request_completed
	h.queue_free()
	if int(r[0]) != HTTPRequest.RESULT_SUCCESS and not (hops == 0 and int(r[0]) == HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED):
		return [0, PackedByteArray(), PackedStringArray()]
	return [int(r[1]), r[3], r[2]]


# f を裏のスレッドで動かして、終わるまで待つ（メニューが止まらないように）。f は self に触らない static 関数
func _bg(f: Callable) -> Variant:
	var out := []
	_task = WorkerThreadPool.add_task(func() -> void: out.append(f.call()))
	while not WorkerThreadPool.is_task_completed(_task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	return out[0] if not out.is_empty() else "the background work stopped"


# ---- 裏のスレッドの仕事（static: self に触らない）。ゲームのフォルダに書くのは _swap だけ ----

# zip を読んで確かめる。{files: 行き先 -> 中身, dirs, dll_md5} か、失敗のわけ
static func _read_zip(zip_path: String, latest: String) -> Variant:
	var z := ZIPReader.new()
	if z.open(zip_path) != OK:
		return "the download is not a zip"
	var top := ""
	var files := {}                       # ゲームのフォルダからの行き先 -> 中身
	var dirs: Array[String] = []
	var dll := PackedByteArray()
	var name_re := RegEx.create_from_string(NAME)
	# zip の並びは2通り: <名前>/mods/…（v0.4.13 まで）と、system/mods/… の外に .bat と README.txt だけがある形
	for raw: String in z.get_files():
		if raw.replace("\\", "/").begins_with(SYSTEM + "/mods/"):
			top = SYSTEM
			break
	for raw: String in z.get_files():
		var n := raw.replace("\\", "/")
		if n.ends_with("/"):
			continue
		var parts := n.split("/")
		if top == SYSTEM and parts.size() == 1 and not n.contains(":"):
			continue
		if top == "":
			top = parts[0]
		if parts[0] != top or parts.has("..") or parts.has("") or n.contains(":"):
			z.close()
			return "unexpected path in the zip: %s" % n
		if parts.size() >= 4 and parts[1] == "mods" and name_re.search(parts[2]) != null:
			files["/".join(parts.slice(2))] = z.read_file(raw)
			if not dirs.has(parts[2]):
				dirs.append(parts[2])
		elif parts.size() == 3 and parts[1] == "proxy" and parts[2] == DLL:
			dll = z.read_file(raw)
	z.close()
	# 中身が本物の版か確かめる（DLL は入れ替えないが、zip が正しいかの目安に見る）
	for k: String in NEED:
		if not files.has(k) or (files[k] as PackedByteArray).is_empty():
			return "the zip has no %s" % k
	if (files["plus/VERSION.txt"] as PackedByteArray).get_string_from_utf8().strip_edges() != latest:
		return "the version inside the zip does not match"
	if dll.size() < 4096 or dll.size() >= 1024 * 1024 or dll[0] != 0x4D or dll[1] != 0x5A:
		return "the entry DLL in the zip is missing or not as expected"
	var h := HashingContext.new()
	h.start(HashingContext.HASH_MD5)
	h.update(dll)
	return {"files": files, "dirs": dirs, "dll_md5": h.finish().hex_encode()}


# 新しい版を .dtp_new に全部書いてから、フォルダごと入れ替える。成功なら ""
static func _swap(game: String, got: Dictionary) -> String:
	var files: Dictionary = got["files"]
	var stage := game.path_join(".dtp_new")
	var old := game.path_join(".dtp_old")
	var bad := game.path_join(".dtp_bad")
	_rmtree(stage)
	for rel: String in files:
		var p := stage.path_join(rel)
		DirAccess.make_dir_recursive_absolute(p.get_base_dir())
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f == null:
			_rmtree(stage)
			return "could not write %s" % p
		f.store_buffer(files[rel])
		f.close()
	var moved: Array[String] = []
	var placed: Array[String] = []
	var err := ""
	for d: String in got["dirs"]:
		var cur := game.path_join(d)
		# 古いのをよけたら、すぐ新しいのを入れる（間をあけない）
		if DirAccess.dir_exists_absolute(cur):
			if DirAccess.dir_exists_absolute(old.path_join(d)):
				_move(old.path_join(d), bad.path_join("%s-%d" % [d, Time.get_ticks_usec()]))
			if not _move(cur, old.path_join(d)):
				err = "could not move the old %s folder" % d
				break
			moved.append(d)
		if not _move(stage.path_join(d), cur):
			err = "could not put the new %s folder in place" % d
			break
		placed.append(d)
	if err != "":
		# 元に戻す。入れた新しいのは .dtp_bad へよけ（できなければ消し）、古いのを戻す
		for d: String in placed:
			var cur := game.path_join(d)
			if not _move(cur, bad.path_join("%s-%d" % [d, Time.get_ticks_usec()])):
				_rmtree(cur)
		for d: String in moved:
			_move(old.path_join(d), game.path_join(d))
	_rmtree(stage)
	return err


# 名前を変える。ウイルス対策ソフトがつかんでいると失敗するので、少し待って何度か試す
static func _move(from: String, to: String) -> bool:
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	for _i in 8:
		if DirAccess.rename_absolute(from, to) == OK:
			return true
		OS.delay_msec(250)
	return false


static func _rmtree(p: String) -> void:
	if not DirAccess.dir_exists_absolute(p):
		return
	var d := DirAccess.open(p)
	if d == null:
		return
	d.include_hidden = true
	for f: String in d.get_files():
		DirAccess.remove_absolute(p.path_join(f))
	for s: String in d.get_directories():
		_rmtree(p.path_join(s))
	DirAccess.remove_absolute(p)


# ---- 小物 ----

# 同じゲームを2つ起動したとき、片方だけが更新する。鍵（書いた時刻）が新しければ、ほかのが更新中
func _locked() -> bool:
	if not FileAccess.file_exists(LOCK):
		return false
	var t := int(FileAccess.get_file_as_string(LOCK))
	var now := int(Time.get_unix_time_from_system())
	return now - t < LOCK_AGE and now >= t


func _lock() -> void:
	DirAccess.make_dir_recursive_absolute(LOCK.get_base_dir())
	var f := FileAccess.open(LOCK, FileAccess.WRITE)
	if f != null:
		f.store_string(str(int(Time.get_unix_time_from_system())))
		f.close()
		_has_lock = true


func _unlock() -> void:
	if _has_lock:
		_has_lock = false
		DirAccess.remove_absolute(LOCK)


func _cfg_get(k: String, def: Variant) -> Variant:
	var c := ConfigFile.new()
	c.load(_cfg)
	return c.get_value("update", k, def)


func _cfg_put(k: String, v: Variant) -> void:
	var c := ConfigFile.new()
	c.load(_cfg)
	c.set_value("update", k, v)
	DirAccess.make_dir_recursive_absolute(_cfg.get_base_dir())
	c.save(_cfg)


# ゲームの版（0.1.261 など）。分からなければ ""（そのときは今までどおり更新する）
func _game_version() -> String:
	if _test and OS.get_environment("DEFILADE_PLUS_GAME") != "":
		return OS.get_environment("DEFILADE_PLUS_GAME")
	var p := "res://scripts/core/build_stamp.gd"
	var s := load(p) as GDScript if ResourceLoader.exists(p) else null
	var v := String(s.get_script_constant_map().get("VERSION", "")) if s != null else ""
	return v if v.get_slice_count(".") >= 3 else ""


func _read_version(p: String) -> String:
	var s := FileAccess.get_file_as_string(p).strip_edges() if FileAccess.file_exists(p) else ""
	return s if s != "" else "0"


func _newer(a: String, b: String) -> bool:
	var x := a.split(".")
	var y := b.split(".")
	for i in maxi(x.size(), y.size()):
		var p := int(x[i]) if i < x.size() else 0
		var q := int(y[i]) if i < y.size() else 0
		if p != q:
			return p > q
	return false


func _log(s: String) -> void:
	print("%s %s" % [TAG, s])
	DirAccess.make_dir_recursive_absolute(LOG.get_base_dir())
	var f := FileAccess.open(LOG, FileAccess.READ_WRITE if FileAccess.file_exists(LOG) else FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line("%s  %s" % [Time.get_datetime_string_from_system(), s])
	f.close()
