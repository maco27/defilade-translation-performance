extends Node
# 不具合レポート。plus_main.gd が起動する。
#   1. まだ聞いていなければ、最初のメニューで「送信しますか？」と1回だけ聞く
#   2. 「送信する」を選んだ人だけ、次の起動のときに、前回の記録から送る
#      ・エラーや強制終了があれば、その内容（make）
#      ・試合をしていれば、試合ごとの動作の重さのまとめ（perf_lines）
#      映像メモリの量も分かるように、遊んでいるあいだ記録に書いておく（note_video）
#   3. 前回が途中で終わっていたら、次の起動のメニューで1回だけ、「送信しない」を選んだ人に、その1回分だけ送るか聞く（after_crash）
#   4. 使っている人数を数える（count。初めて・新しい版・その月に初めてのときに、コードと版だけを全員から送る）
# 2と3で送るのは make() と perf() が作る辞書だけ。同じものを last_path にも残す（何を送ったか本人が見られるように）
# コードは、このPCで最初に作ったランダムな10文字。ずっと同じものを使う（名前や PC の情報からは作らない）。レポートには、許可した人の分だけ付ける
# 許可する前の記録は、3で本人が送ると答えた1回分のほかは送らない。起動オプション: --noplusreport 全部止める

const TAG := "[plus-report]"
const URL := "https://defilade-mod-reports.maco27.workers.dev/v1/report"      # 受付のアドレス。空なら何もしない（聞きもしない）
const WAIT_S := 40.0            # 動いているゲームは15秒ごとに記録を書くので、それより長く待ってから読む
const PER_DAY := 3
const PERF_PER_DAY := 5
const PERF_MIN_S := 120         # これより短い試合は送らない
const PERF_MATCHES := 4         # 1回に送る試合の数（新しいほうから）
const PERF_READ := 24 * 1024 * 1024
const MAX_READ := 512 * 1024    # 記録の終わりから読む大きさ
const LAYER := 95
const STEP := "res://scripts/ui/step_way.gd"      # オプションの行の矢印（v0.1.274〜）
const CANCEL := 1              # 最初に選ばれていて、Esc でも選ばれるボタン（2番目 = 送らない側）
const VIDEO_S := 15.0           # 映像メモリを見る間隔
const VIDEO_STEP := 64          # これだけ変わったら記録に書く（MB）
const CODE_CHARS := "23456789ABCDEFGHJKMNPQRSTUVWXYZ"      # 見間違えやすい 0 O 1 I L は使わない

signal _picked(i: int)

var dir := ""
var main: Node                  # plus_main.gd（Windows の言語と字を調べてもらう）
var L: GDScript                 # ゲームの language.gd と menu_style.gd（plus_main.gd から受け取る。null のこともある）
var MS: GDScript
var logs := "user://play_logs"
var cfg_path := "user://plus/report.cfg"
var last_path := "user://plus/last_report.json"
var url := URL
var test := false
var _cfg := ConfigFile.new()
var _words := {}
var _ask: CanvasLayer = null
var _btns: Array[Button] = []
var _row: Button = null
var _started := 0.0
var _own := ""                  # 今回の起動の記録のファイル名
var _on_pick: Callable
var _said_no := false           # いま断ったばかりなら、続けて聞かない
var _crash_done := false
var _video := -VIDEO_STEP


# 開いているあいだ、キーは全部ここで受け取る（後ろのメニューが動かないように）
class Veil extends Control:
	var on_key: Callable

	func _input(e: InputEvent) -> void:
		if e is InputEventKey or e is InputEventJoypadButton or e is InputEventJoypadMotion:
			get_viewport().set_input_as_handled()
			if on_key.is_valid():
				on_key.call(e)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var local := OS.get_environment("DEFILADE_PLUS_REPORT_URL")      # 試し用。このPCの中か、本物の受付だけ
	if local.begins_with("http://127.0.0.1:") or (local != "" and local == URL):
		url = local
		test = true
		cfg_path = "user://plus/report_test.cfg"
		last_path = "user://plus/last_report_test.json"
	if url == "" or (DisplayServer.get_name() == "headless" and not test):
		return
	if (OS.get_cmdline_args() + OS.get_cmdline_user_args()).has("--noplusreport"):
		return
	var w: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("report_text.json")))
	if not (w is Dictionary):
		push_warning("%s report_text.json could not be read" % TAG)
		return
	_words = w
	if test:
		return                  # 試すときは plus_main.gd の起動テストが順に呼ぶ
	_cfg.load(cfg_path)
	_started = Time.get_unix_time_from_system() - Time.get_ticks_msec() / 1000.0
	get_tree().node_added.connect(_on_node)
	var t := Timer.new()
	t.wait_time = VIDEO_S
	t.timeout.connect(note_video)
	add_child(t)
	t.start()
	await get_tree().create_timer(WAIT_S).timeout
	_own = newest(names())
	await count()
	await check()


# ---- 聞く ----

func answer() -> String:
	return String(_cfg.get_value("report", "answer", ""))        # "" まだ / "yes" / "no"


# 名前や PC の情報からは作らない
func code() -> String:
	var c := String(_cfg.get_value("report", "code", ""))
	if c == "":
		for b in Crypto.new().generate_random_bytes(10):
			c += CODE_CHARS[b % CODE_CHARS.length()]
		c = c.left(5) + "-" + c.right(5)
		_cfg.set_value("report", "code", c)
		_save()
	return c


# asked: 起動して最初の画面で聞いた答え。今回の起動の記録は、同意のあとの分なので次の起動で送る
func set_answer(yes: bool, asked := false) -> void:
	_cfg.set_value("report", "answer", "yes" if yes else "no")
	if not yes:
		_cfg.set_value("report", "seen", "")
	elif String(_cfg.get_value("report", "seen", "")) == "":
		var old := names()                                       # ここまでの記録は送らない
		if asked:
			old = old.filter(func(f: String) -> bool: return FileAccess.get_modified_time(logs.path_join(f)) <= _started)
		_cfg.set_value("report", "seen", newest(old))
	_save()
	_show_row()


func _save() -> void:
	DirAccess.make_dir_recursive_absolute(cfg_path.get_base_dir())
	_cfg.save(cfg_path)


# ゲームの表示の言語（オプションの行はこちら）
func lang() -> String:
	var id := String(L.current) if L != null else "en"
	return id if _words.has(id) else "en"


# 確認画面の言語。ゲームの表示ではなく Windows の言語で聞く。無い言語や、字が無いときは英語
func ask_lang(loc := OS.get_locale()) -> String:
	var id := String(main.os_lang(loc))
	if id == "" and loc.begins_with("zh"):
		id = "zh_TW" if loc.begins_with("zh_HK") or loc.begins_with("zh_MO") else "zh_CN"
	if not _words.has(id) or id != "zh_CN" and not main._drawable(id):
		return "en"
	return id


func _on_node(n: Node) -> void:
	var s := n.get_script() as Script
	if s != null and s.resource_path.ends_with("/ui/tester_menu.gd"):
		_menu.call_deferred(n)


func _menu(menu: Node) -> void:
	if not is_instance_valid(menu):
		return
	_add_row(menu)
	if answer() != "" and _crash_done:
		return
	await get_tree().create_timer(2.0).timeout                    # メニューが出そろってから
	if is_instance_valid(menu) and menu.is_inside_tree() and menu.get("visible") == true:
		if answer() == "" and open_ask():
			await _picked
		after_crash()


func _type(c: Control, id: String) -> void:
	c.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var f: Font = main.own_font(id)
	if f != null:
		c.add_theme_font_override("font", f)


func open_ask(id := ask_lang()) -> bool:
	var w: Dictionary = _words[id]
	return _open(id, w["title"], w["body"], [w["yes"], w["no"]], func(i: int) -> void: _done(i == 0))


func _done(yes: bool) -> void:
	_said_no = not yes
	set_answer(yes, true)
	print("%s %s" % [TAG, "on" if yes else "off"])


# 前回が途中で終わっていたときの画面。起動ごとに1回だけ調べ、同じ記録では二度と聞かない
func after_crash(id := lang()) -> void:
	if _crash_done or MS == null:
		return
	_crash_done = true
	var f := newest(names().filter(func(x: String) -> bool: return FileAccess.get_modified_time(logs.path_join(x)) <= _started))
	if f == "" or f <= String(_cfg.get_value("crash", "seen", "")):
		return
	_cfg.set_value("crash", "seen", f)
	_save()
	var r := make(_tail_of(logs.path_join(f)))
	if not r.get("kind", "") in ["crash", "unclean"]:
		return
	if answer() != "no" or _said_no or not _cfg.get_value("crash", "ask", true):
		return
	var w: Dictionary = _words[id]
	if _open(id, w["crash_title"], w["crash_body"], [w["once"], w["no"], w["never"]]):
		var i: int = await _picked
		if i == 0:
			_send(r)                                              # 待たない。届かなければあきらめる
		elif i == 2:
			_cfg.set_value("crash", "ask", false)
			_save()


func note_video() -> void:
	var now := int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)
	if absi(now - _video) < VIDEO_STEP:
		return
	_video = now
	var s := load("res://scripts/core/card_memory.gd") as GDScript if ResourceLoader.exists("res://scripts/core/card_memory.gd") else null
	var all: Variant = s.get("_mb") if s != null else null         # ゲームが起動のときに調べたグラボの量。無ければ 0
	print("[plus-video] %d of %d MB" % [now, maxi(all, 0) if all is int else 0])


func _open(id: String, title: String, body: String, names_: Array, on_pick := Callable()) -> bool:
	if MS == null or is_instance_valid(_ask):
		return false
	var layer := CanvasLayer.new()
	layer.name = "PlusReportAsk"
	layer.layer = LAYER
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var veil := Veil.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	veil.on_key = _key
	layer.add_child(veil)
	var dark := ColorRect.new()
	dark.color = Color(0, 0, 0, 0.6)
	dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(dark)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MS.panel_box(28.0) as StyleBox)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	panel.add_child(box)
	var ink: Color = MS.get("INK") if MS.get("INK") is Color else Color.WHITE
	for part: Array in [[title, 24], [body, 17]]:
		var t := Label.new()
		t.text = part[0]
		t.add_theme_font_override("font", MS.font(500, 16, 0.2) as Font)
		t.add_theme_font_size_override("font_size", part[1])
		t.add_theme_color_override("font_color", ink)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.custom_minimum_size = Vector2(680, 0)
		_type(t, id)
		box.add_child(t)
	var row := HFlowContainer.new()                               # 長い言語で入りきらなければ次の行へ
	row.add_theme_constant_override("h_separation", 16)
	row.add_theme_constant_override("v_separation", 8)
	box.add_child(row)
	_btns = []
	_on_pick = on_pick
	for i in names_.size():
		var b := MS.item(String(names_[i]), 0.0) as Button
		_type(b, id)
		b.mouse_entered.connect(b.grab_focus)
		b.pressed.connect(func() -> void: _pick(i))
		row.add_child(b)
		_btns.append(b)
	_ask = layer
	get_tree().root.add_child(layer)
	_btns[CANCEL].grab_focus.call_deferred()                           # うっかり Enter を押しても送る側にならないように
	return true


func _key(e: InputEvent) -> void:
	if not e.is_pressed() or e.is_echo() or _btns.is_empty():
		return
	var at := CANCEL
	for i in _btns.size():
		if _btns[i].has_focus():
			at = i
	for a: Array in [["ui_left", -1], ["ui_up", -1], ["ui_right", 1], ["ui_down", 1], ["ui_focus_next", 1]]:
		if e.is_action_pressed(a[0]):
			_btns[posmod(at + a[1], _btns.size())].grab_focus()
			return
	if e.is_action_pressed("ui_cancel"):
		_pick(CANCEL)
	elif e.is_action_pressed("ui_accept"):
		_pick(at)


func _pick(i: int) -> void:
	if not is_instance_valid(_ask):
		return
	_ask.queue_free()
	_ask = null
	_btns = []
	main._drop_fonts()                                            # 聞くためだけに読んだ字を手放す
	if _on_pick.is_valid():
		_on_pick.call(i)
	_picked.emit(i)


# オプションの「Reports」（ゲーム自身のレポート）の下に、mod の切り替えを足す
func _add_row(menu: Node) -> void:
	var game := menu.get("_reports_btn") as Button
	if MS == null or game == null or game.get_parent() == null:
		push_warning("%s option row off: the game's menu has changed" % TAG)
		return
	var b := MS.option_row("", "", game.custom_minimum_size.x) as Button
	b.name = "PlusReports"
	b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	(b.get_meta("value") as Label).auto_translate_mode = Node.AUTO_TRANSLATE_MODE_ALWAYS     # ON / OFF はゲームの訳
	b.pressed.connect(func() -> void: set_answer(answer() != "yes"))
	b.mouse_entered.connect(func() -> void:
		if b.focus_mode != Control.FOCUS_NONE:
			b.grab_focus())
	game.get_parent().add_child(b)
	game.get_parent().move_child(b, game.get_index() + 1)
	# W/S や矢印で動く順番は、ページを開くたびにゲームが中のボタンを数え直すので、足さなくていい
	b.focus_entered.connect(func() -> void:
		var all: Variant = menu.get("_buttons")
		if all is Array and (all as Array).has(b):
			menu.set("_focus", (all as Array).find(b)))
	# v0.1.274〜: ほかの行と同じ ‹ › を付ける。左右キーもこの行で受ける（付けないと、後ろのグラフィックの設定が動く）
	if ResourceLoader.exists(STEP):
		var step := load(STEP) as GDScript
		if step != null and step.get_script_method_list().any(func(d: Dictionary) -> bool: return d["name"] == "arrows"):
			step.call("arrows", b)
	_row = b
	_show_row()


func _show_row() -> void:
	if is_instance_valid(_row):
		_row.text = String(_words[lang()]["row"])
		MS.set_value(_row, "ON" if answer() == "yes" else "OFF")


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and not _words.is_empty():
		_show_row.call_deferred()


# ---- 前回の記録を調べて送る ----

func names() -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(logs):
		if f.begins_with("play_") and f.ends_with(".log") and not f.contains("_battle"):
			out.append(f)
	out.sort()                                                    # 名前が日時なので、古い順になる
	return out


func newest(all: Array[String]) -> String:
	return all[-1] if not all.is_empty() else ""


func check() -> void:
	if answer() != "yes":
		return
	var seen := String(_cfg.get_value("report", "seen", ""))
	var todo := names().filter(func(f: String) -> bool: return f > seen and f != _own)
	for f: String in todo:
		var p := logs.path_join(f)
		if FileAccess.get_modified_time(p) > _started:
			return                                                # もう1つのゲームがまだ書いている
		if f != todo[-1]:                                         # 送るのは直前の1回だけ
			_cfg.set_value("report", "seen", f)
			continue
		var r := make(_tail_of(p))
		if not r.is_empty() and _allowed(r) and not await _send(r):
			return                                                # つながらなかった。次の起動でもう一度
		_cfg.set_value("report", "seen", f)
		_save()
		if _perf_left() > 0:
			var w := await perf(p)
			if not w.is_empty() and await _send(w):               # こちらは届かなければあきらめる
				_cfg.set_value("report", "perf_count", PERF_PER_DAY - _perf_left() + 1)
				_cfg.set_value("report", "perf_day", Time.get_date_string_from_system())
				_save()


func _perf_left() -> int:
	if String(_cfg.get_value("report", "perf_day", "")) != Time.get_date_string_from_system():
		return PERF_PER_DAY
	return PERF_PER_DAY - int(_cfg.get_value("report", "perf_count", 0))


# ---- 試合ごとの動作の重さ ----

func perf(p: String) -> Dictionary:
	var out := {}
	var task := WorkerThreadPool.add_task(func() -> void: out["r"] = perf_lines(p), false, "plus report")
	while not WorkerThreadPool.is_task_completed(task):           # 記録は大きいことがあるので、裏で読む
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	var got: Array = out["r"]
	if (got[1] as PackedStringArray).is_empty():
		return {}
	var head: Dictionary = got[0]
	var tail := []
	for l: String in got[1]:
		tail.append(scrub(l))
	return {"v": 1, "kind": "perf", "mod": _version(), "game": scrub(head.get("build", "")), "lang": lang(),
		"machine": scrub(head.get("machine", "")), "gpu": scrub(head.get("gpu", "")), "errors": [], "tail": tail}


# [記録の頭, 送る行]。裏のスレッドで動くので、ノードには触らない
static func perf_lines(p: String) -> Array:
	var head := {}
	var games: Array[Dictionary] = []
	var g := {}
	var video := _video_of("")
	var f := FileAccess.open(p, FileAccess.READ)
	var state := RegEx.create_from_string("^m(\\d+):(\\d+)  \\|  (\\d+) fps, worst (\\d+) ms, (\\d+) slow")
	var crowd := RegEx.create_from_string(" (\\d+) men (\\d+) hulls")
	var frame := RegEx.create_from_string("^\\[perf\\] fps (\\d+) \\| process ([\\d.]+) ms, physics tick ([\\d.]+) ms x ([\\d.]+) a frame \\| draw (\\d+), prim (\\d+)k \\| men [1-9].*?(?:\\| card (\\d+)|$)")
	var ram := RegEx.create_from_string("memory ([\\d.]+) GB free")
	while f != null and not f.eof_reached() and f.get_position() < PERF_READ:
		var l := f.get_line()
		var at := l.find("  ")
		if at < 11 or l[1] != ":" and l[2] != ":":
			for k: String in ["build", "machine", "gpu"]:
				if games.is_empty() and not head.has(k) and l.begins_with(k + " "):
					head[k] = l.substr(k.length()).strip_edges()
			continue
		var tag := l.substr(at + 2, 8).strip_edges()
		var what := l.substr(at + 11)
		if tag == "MATCH" and what.begins_with("start  "):
			g = {"words": what.substr(7), "s": 0, "fps": [], "by": {}, "worst": 0, "slow": 0, "men": 0, "hulls": 0, "work": {}, "n": 0, "ms": 0.0, "view": "", "video": video, "run": [], "ram": INF}
			games.append(g)
		elif tag == "PRINT" and what.begins_with("[plus-video] "):
			video = _video_of(what)
			if not g.is_empty() and int(video[0]) > int(g["video"][0]):
				g["video"] = video
		elif g.is_empty():
			continue
		elif tag == "MATCH" and what.begins_with("over") or tag == "MENU" and what == "no match":
			g = {}
		elif tag == "STATE":
			var m := state.search(what)
			if m == null:
				continue
			var men := 0
			var hulls := 0
			for c in crowd.search_all(what):
				men += int(c.get_string(1))
				hulls += int(c.get_string(2))
			var fps := int(m.get_string(3))
			g["s"] = int(m.get_string(1)) * 60 + int(m.get_string(2))
			g["fps"].append(fps)
			var step := mini(men / 100, 5) * 100
			g["by"][step] = g["by"].get(step, []) + [fps]
			g["worst"] = maxi(g["worst"], int(m.get_string(4)))
			g["slow"] += int(m.get_string(5))
			g["men"] = maxi(g["men"], men)
			g["hulls"] = maxi(g["hulls"], hulls)
			var free := ram.search(what)
			if free != null:
				g["ram"] = minf(g["ram"], free.get_string(1).to_float())
		elif tag == "HITCH" and not what.contains("(loading)") and not what.contains("(a match starting)"):
			g["n"] += 1
			g["ms"] += what.to_float()
			var w := what.find("its work: ")
			var parts := what.substr(w + 10).split(", ") if w >= 0 else PackedStringArray()
			for i in parts.size():                                # "名前 123 ms", "名前 45"
				var one := parts[i].trim_suffix(" ms")
				var cut := one.rfind(" ")
				if cut > 0:
					var was: Array = g["work"].get(one.left(cut), [0, 0.0])
					g["work"][one.left(cut)] = [was[0] + 1, was[1] + one.substr(cut + 1).to_float()]
		elif tag == "PRINT" and what.begins_with("[perf] "):
			var v := what.find("| 3D ")
			if v >= 0:
				g["view"] = what.substr(v + 5)
			var one := frame.search(what)
			if one != null:
				g["run"].append([1, 2, 3, 4, 5, 6, 7].map(func(i: int) -> float: return one.get_string(i).to_float()))
	var out := PackedStringArray()
	games = games.filter(func(x: Dictionary) -> bool: return x["s"] >= PERF_MIN_S and not x["fps"].is_empty())
	for x: Dictionary in games.slice(-PERF_MATCHES):
		var all: Array = x["fps"]
		var sorted := all.duplicate()
		sorted.sort()
		var words := PackedStringArray(Array((x["words"] as String).split("  |  ")).filter(func(s: String) -> bool: return not s.begins_with("seed ")))
		out.append("match %d s | %s" % [x["s"], " | ".join(words)])
		out.append("fps avg %d low10 %d worst %d ms slow %d | men %d hulls %d | %s" % [_avg(all), sorted[sorted.size() / 10], x["worst"], x["slow"], x["men"], x["hulls"], x["view"]])
		var by := PackedStringArray()
		var steps: Array = x["by"].keys()
		steps.sort()
		for s: int in steps:
			by.append("%d+:%d" % [s, _avg(x["by"][s])])
		out.append("fps by men %s | video peak %s of %s MB" % [" ".join(by), x["video"][0], x["video"][1]])
		var work: Array = x["work"].keys()
		work.sort_custom(func(a: String, b: String) -> bool: return x["work"][a][1] > x["work"][b][1])
		var top := PackedStringArray()
		for w: String in work.slice(0, 8):
			top.append("%s %dx %d ms" % [w.left(28), x["work"][w][0], x["work"][w][1]])
		out.append("stutter %d total %d ms | %s" % [x["n"], x["ms"], ", ".join(top)])
		out.append(_over_time(x["run"], x["ram"]))
	return [head, out]


# 試合を4つに分けた平均。CPU（process と tick）・描く量・グラボのメモリの、どれと一緒に遅くなったかを見る
static func _over_time(run: Array, ram: float) -> String:
	var parts := PackedStringArray()
	var n := mini(4, run.size())
	for i in n:
		var some := run.slice(i * run.size() / n, (i + 1) * run.size() / n)
		var a: Array = range(7).map(func(k: int) -> float: return some.reduce(func(s: float, r: Array) -> float: return s + r[k], 0.0) / some.size())
		parts.append("%d %.1f %.1fx%.2f %d %dk %d" % a)
	return "over time (fps process tick draw prim card) %s | ram free %s GB" % [" > ".join(parts), "?" if ram == INF else "%.1f" % ram]


# "[plus-video] 7200 of 12282 MB" -> ["7200", "12282"]
static func _video_of(what: String) -> PackedStringArray:
	var w := what.split(" ")
	return PackedStringArray([w[1], w[3]]) if w.size() == 5 else PackedStringArray(["0", "0"])


static func _avg(a: Array) -> int:
	return roundi(a.reduce(func(s: float, x: int) -> float: return s + x, 0.0) / a.size())


# ---- 人数 ----

# 送るのは mod の版・コード・「初めて / 新しい版 / その月に初めて」だけ。手元の試し用（VERSION.txt が無い）では数えない
func count(ver := _version()) -> void:
	if ver == "0.0":
		return
	var month := Time.get_date_string_from_system().left(7)
	var body := {"v": 1, "mod": ver}
	var was := String(_cfg.get_value("count", "mod", ""))
	if was == "":
		body["first"] = true
	elif was != ver:
		body["update"] = true
	if String(_cfg.get_value("count", "month", "")) != month:
		body["month"] = true
	if body.size() == 2:
		return
	body["code"] = code()
	if await _post(url.replace("/v1/report", "/v1/count"), JSON.stringify(body)) == 204:
		_cfg.set_value("count", "mod", ver)
		_cfg.set_value("count", "month", month)
		_save()


func _tail_of(p: String) -> String:
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return ""
	var n := f.get_length()
	var head := f.get_buffer(mini(n, 4096)).get_string_from_utf8()
	if n <= 4096:
		return head
	f.seek(maxi(4096, n - MAX_READ))
	var rest := f.get_buffer(MAX_READ)
	return head + "\n" + rest.slice(rest.find(10) + 1).get_string_from_utf8()      # 途中から読むので、最初の半端な行は捨てる


func _sub(s: String, pat: String, to: String) -> String:
	return RegEx.create_from_string(pat).sub(s, to, true)


# 名前と番号を消す
func scrub(s: String) -> String:
	s = _sub(s, "7656119\\d{10}", "<id>")
	s = _sub(s, "(?i)([A-Z]:[\\\\/]+Users[\\\\/]+)[^\\\\/\\s\"']+", "$1<user>")
	s = _sub(s, "\\b\\d{1,3}(?:\\.\\d{1,3}){3}\\b", "x.x.x.x")
	s = _sub(s, "(key )'[^']*'( on a base object of type 'Dictionary)", "$1'?'$2")      # 辞書の見出しは、人の名前のことがある
	var who := [OS.get_environment("USERNAME"), OS.get_environment("COMPUTERNAME")]
	var link := load("res://scripts/core/steam_link.gd") as GDScript if ResourceLoader.exists("res://scripts/core/steam_link.gd") else null
	var steam: Variant = link.get("i") if link != null else null  # ゲームが動かしている SteamLink
	if is_instance_valid(steam) and steam.get("my_name") is String:
		who.append(steam.get("my_name"))
	for n: String in who:
		if n.length() >= 3:
			s = s.replacen(n, "<user>")
	return s.left(300)


# 記録から、送る中身を作る。送ることがなければ空
func make(log_text: String) -> Dictionary:
	var head := {}
	var errors := PackedStringArray()
	var tail := PackedStringArray()
	var ours := false
	var crash := false
	var closed := false
	var any := false
	var video := PackedStringArray()
	var peak := 0
	var line := RegEx.create_from_string("^\\d+:\\d\\d:\\d\\d\\.\\d{3}  (\\S+)\\s+(.*)$")
	for raw in log_text.split("\n"):
		var m := line.search(raw.strip_edges(false, true))
		if m == null:
			for k: String in ["build", "machine", "gpu"]:
				if not any and raw.begins_with(k + " "):
					head[k] = scrub(raw.substr(k.length()).strip_edges())
			continue
		any = true
		var tag := m.get_string(1)
		var what := m.get_string(2)
		if tag == "LOG" and what == "closed" or tag == "WINDOW" and what == "closed by the player":
			closed = true
		if tag == "CRASH":
			crash = true
		if tag == "PRINT" and what.begins_with("[plus-video] "):
			video = _video_of(what)
			peak = maxi(peak, int(video[0]))
			continue
		if tag in ["ERROR", "SCRIPT", "SHADER", "CRASH"]:
			var mine := what.contains("lite_") or what.contains("plus_") or what.contains("[lite") or what.contains("[plus")
			ours = ours or tag == "SCRIPT" or mine
			var e := tag + " " + scrub(what)
			if not errors.has(e):
				errors.append(e)
		# 試合のプロセスだけが落ちたとき（画面側は普通に閉じられる）。画面には何も聞かず、エラーとして送る
		if tag == "BATTLE" and what.contains(" DIED "):
			ours = true
			errors.append(tag + " " + scrub(what))
		# 直前の動作の記録は、決まった種類の行だけ（チャットや操作の行は入れない）
		if tag in ["HITCH", "HANG", "HEAP", "ERROR", "SCRIPT", "SHADER", "CRASH"] \
				or tag == "PRINT" and RegEx.create_from_string("^\\[(lite|plus|perf|card|boot|version)").search(what) != null:
			tail.append(scrub(raw.strip_edges()))
	if not any:
		return {}
	var kind := "crash" if crash else ("unclean" if not closed else ("error" if ours else ""))
	if kind == "":
		return {}
	var last := Array(tail.slice(-39)) if kind != "error" else []
	if not video.is_empty() and kind != "error":                  # 受付がとっておくのは40行まで
		last.append("video memory %s MB at the end, peak %d of %s MB" % [video[0], peak, video[1]])
	return {
		"v": 1, "kind": kind, "mod": _version(), "game": head.get("build", ""), "lang": lang(),
		"machine": head.get("machine", ""), "gpu": head.get("gpu", ""),
		"errors": Array(errors.slice(-20)), "tail": last,
	}


func _version() -> String:
	var v := FileAccess.get_file_as_string(dir.path_join("VERSION.txt")).strip_edges()
	return v if v != "" else "0.0"


func _sign(r: Dictionary) -> String:
	return (String(r["mod"]) + _sub("\n".join(PackedStringArray(r["errors"])), "\\d+", "N")).md5_text()


# 同じエラーは版ごとに1回だけ。強制終了は毎回。どちらも1日3件まで
func _allowed(r: Dictionary) -> bool:
	if r["kind"] == "error" and (_cfg.get_value("report", "sent", []) as Array).has(_sign(r)):
		return false
	return String(_cfg.get_value("report", "day", "")) != Time.get_date_string_from_system() \
			or int(_cfg.get_value("report", "count", 0)) < PER_DAY


# 受け取ってもらえたか、送り直しても無駄なら true
func _send(r: Dictionary) -> bool:
	r["code"] = code() if answer() == "yes" else ""             # 「今回だけ送る」の1回分には付けない
	var body := JSON.stringify(r)
	DirAccess.make_dir_recursive_absolute(last_path.get_base_dir())
	var f := FileAccess.open(last_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(r, "\t"))
		f.close()
	var code := await _post(url, body)
	print("%s sent a report (%s): %d" % [TAG, r["kind"], code])
	if code != 204 and (code < 400 or code == 429 or code >= 500):
		return false            # つながらない・混んでいる・受付でないものが答えた
	if code == 204 and r["kind"] != "perf":
		var today := Time.get_date_string_from_system()
		var same := String(_cfg.get_value("report", "day", "")) == today
		_cfg.set_value("report", "count", int(_cfg.get_value("report", "count", 0)) + 1 if same else 1)
		_cfg.set_value("report", "day", today)
		var sent: Array = _cfg.get_value("report", "sent", [])
		if r["kind"] == "error":
			sent.append(_sign(r))
		_cfg.set_value("report", "sent", sent.slice(-30))
	return true


# 受付の返事の番号。つながらなければ 0
func _post(to: String, body: String) -> int:
	var h := HTTPRequest.new()
	h.timeout = 15.0
	h.max_redirects = 0
	h.use_threads = true
	add_child(h)
	if h.request(to, PackedStringArray(["Content-Type: application/json", "User-Agent: defilade-mod"]), HTTPClient.METHOD_POST, body) != OK:
		h.queue_free()
		return 0
	var got: Array = await h.request_completed
	h.queue_free()
	return int(got[1]) if int(got[0]) == HTTPRequest.RESULT_SUCCESS else 0
