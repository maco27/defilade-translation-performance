extends Node
# defilade-translation-performance の読み込み役。plus_proxy.c が autoload として登録するので、ゲームの main シーンより先に動く。
#   1. 言語を足す（一覧は lang/langs.json、訳は lang/<id>.json。ゲームの言語のしくみ scripts/ui/language.gd にそのまま載せる）
#   2. <ゲーム>/lite/lite.gd（軽量化）などの追加の部品を起動する
# 起動オプション: --nopluslang 足した言語だけ止める / --noplusmods 追加の部品だけ止める

const TAG := "[plus]"
const MODS := ["lite", "memmon", "gamedump"]
const COLLECT := false          # 英語のまま出た文を user://plus/english_left.txt に集める（公開版では false）

var L: GDScript
var dir := ""
var _langs := {}               # id -> langs.json の1件
var _fonts := {}               # id -> 見つけたフォント（無ければ null）
var _texts: Array = []
var _seen := {}
var _left: FileAccess = null
var _t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	dir = (get_script() as Script).resource_path.get_base_dir()
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args() + PackedStringArray(OS.get_environment("DEFILADE_LITE_OFF").split(" ", false))
	if not args.has("--nopluslang"):
		_languages()
	if not args.has("--noplusmods"):
		for m: String in MODS:
			_mod(m)


func _mod(m: String) -> void:
	var p := dir.get_base_dir().path_join("%s/%s.gd" % [m, m])
	if not FileAccess.file_exists(p):
		return
	var s := load(p) as GDScript
	if s == null or not s.can_instantiate():
		push_warning("%s %s could not be loaded" % [TAG, p])
		return
	var n: Node = s.new()
	n.name = "Plus" + m.capitalize()
	get_tree().root.add_child.call_deferred(n)


# ---- 言語 ----

func _languages() -> void:
	var test := OS.get_environment("DEFILADE_PLUS_SELFTEST") == "1"
	if DisplayServer.get_name() == "headless" and not test:
		return                 # 対戦のサーバー役は何も描かないので、訳は要らない
	L = load("res://scripts/ui/language.gd") as GDScript
	for want: String in ["use", "_off", "_compile", "_bases", "_prefs_path", "offered"]:
		if L == null or not L.get_script_method_list().any(func(d: Dictionary) -> bool: return d["name"] == want):
			push_warning("%s languages off: the game's language code has changed (%s)" % [TAG, want])
			L = null
			return
	var list: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("lang/langs.json")))
	if not (list is Array):
		push_warning("%s lang/langs.json could not be read" % TAG)
		L = null
		return
	for d: Dictionary in list:
		if FileAccess.file_exists(_file(d["id"])):
			_langs[String(d["id"])] = d
	# 一度も言語を選んでいなければ、Windows の言語に合わせる
	var prefs := ConfigFile.new()
	prefs.load(L._prefs_path())
	var was := String(prefs.get_value("ui", L.KEY, ""))
	if was == "":
		for id: String in _langs:
			if String(_langs[id]["os"]) == OS.get_locale_language():
				was = id
	get_tree().node_added.connect(_on_node)
	if test:
		_selftest()
	elif _langs.has(was):
		_use(was)
	if COLLECT and not test:
		_collect_open()


func _file(id: String) -> String:
	return dir.path_join("lang/%s.json" % id)


# ゲームの字で足りる言語（fonts が空）は null
func _font_of(id: String) -> Font:
	if not _fonts.has(id):
		_fonts[id] = _find_font(_langs[id])
	return _fonts[id]


# ゲームの字にその言語の文字があるか（あれば見た目をそろえるため、ボタンの字を差し替えない）
func _game_has(probe: String) -> bool:
	var bases: Array = L._bases()             # 先頭がメニューの字。残りは Godot の予備の字なので見ない
	return not bases.is_empty() and (bases[0] as Font).has_char(probe.unicode_at(0))


# 足りない文字だけ補う。ゲームの字にある文字はゲームの字のまま
func _find_font(d: Dictionary) -> Font:
	if not (d["fonts"] as Array).is_empty() and _game_has(String(d["probe"])):
		return null
	var roots := [OS.get_environment("WINDIR").path_join("Fonts"), OS.get_environment("LOCALAPPDATA").path_join("Microsoft/Windows/Fonts")]
	for f: String in d["fonts"]:
		for r: String in roots:
			var p := r.path_join(f).replace("\\", "/")
			if not FileAccess.file_exists(p):
				continue
			var ff := FontFile.new()
			ff.data = FileAccess.get_file_as_bytes(p)
			if not ff.has_char(String(d["probe"]).unicode_at(0)):
				continue
			print("%s font %s" % [TAG, p])
			if not f.contains("-VF"):
				return ff
			var v := FontVariation.new()      # 太さを選べるフォントは、そのままだと一番細い
			v.base_font = ff
			v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 450}
			return v
	if not (d["fonts"] as Array).is_empty():
		push_warning("%s no font found for %s" % [TAG, d["id"]])
	return null


func _use(id: String) -> bool:
	var doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(_file(id)))
	if not (doc is Dictionary) or not ((doc as Dictionary).get("messages") is Dictionary):
		push_warning("%s %s could not be read" % [TAG, _file(id)])
		return false
	L._off()
	var map: Dictionary = (doc as Dictionary)["messages"]
	var cased := bool(_langs[id].get("case", false))
	for en: String in map.keys():             # 見出しは大文字にして引かれることがある
		var up := en.to_upper()
		if not map.has(up):
			map[up] = String(map[en]).to_upper() if cased else map[en]
	var t := LangTranslation.new()
	t.locale = id
	for k: String in map:
		t.add_message(k, map[k])
	L._tr = t
	TranslationServer.add_translation(t)
	var font := _font_of(id)
	if font != null:
		L._font = font                        # ほかの言語にするとき、ゲームの _font_off が外してくれる
		for b: Font in L._bases():
			var fb := b.fallbacks.duplicate()
			if not fb.has(font):
				fb.append(font)
				b.fallbacks = fb
	Dossier.lang = map
	L._compile(map)
	Dossier.lang_on = true
	L.current = id
	TranslationServer.set_locale(id)
	print("%s %s: %d lines" % [TAG, id, map.size()])
	return true


# ゲームは起動の途中（game.gd の language.boot() の直前）で表示言語を "en" に戻す。足した言語を載せたままなら、その場で戻す。
# 遊ぶ人が英語や中国語を選んだときは、先に L._tr が外れるのでここには来ない。
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and L != null and L._tr != null and _langs.has(String(L.current)) \
			and TranslationServer.get_locale() != String(L.current):
		TranslationServer.set_locale(String(L.current))


# 言語の行（ENGLISH / 简体中文）のとなりにボタンを足す
func _on_node(n: Node) -> void:
	if n is Button and n.has_meta("lang") and String(n.get_meta("lang")) == "zh_CN":
		_add_buttons.call_deferred(n)
	elif _left != null and (n is Label or n is Button or n is RichTextLabel):
		_texts.append(weakref(n))


func _add_buttons(zh: Button) -> void:
	if not is_instance_valid(zh) or zh.get_parent() == null:
		return
	var row := zh.get_parent()
	var all: Array = row.get_children().filter(func(c: Node) -> bool: return c is Button and c.has_meta("lang"))
	var have := all.map(func(c: Node) -> String: return String(c.get_meta("lang")))
	for id: String in _langs:
		if have.has(id):
			continue
		var b: Button = MenuStyle.item(String(_langs[id]["name"]), 0.0)
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if _font_of(id) != null and not _game_has(String(_langs[id]["probe"])):
			b.add_theme_font_override("font", _font_of(id))
		row.add_child(b)
		b.set_meta("lang", id)
		b.pressed.connect(_pick.bind(id))
		all.append(b)
	for o: Button in all:
		o.pressed.connect(func() -> void: _light.call_deferred(all))
	_light(all)


func _pick(id: String) -> void:
	if String(L.current) == id or not _use(id):
		return
	var prefs := ConfigFile.new()
	prefs.load(L._prefs_path())
	prefs.set_value("ui", L.KEY, id)
	prefs.save(L._prefs_path())
	_redraw(get_tree().root)


func _light(all: Array) -> void:
	for b: Variant in all:
		if not is_instance_valid(b):
			continue
		var on := String(b.get_meta("lang")) == String(L.current)
		b.add_theme_color_override("font_color", MenuStyle.ACCENT if on else MenuStyle.DIM)
		b.add_theme_color_override("font_hover_color", MenuStyle.ACCENT if on else MenuStyle.INK)
		b.add_theme_color_override("font_focus_color", MenuStyle.ACCENT if on else MenuStyle.INK)


func _redraw(n: Node) -> void:
	if n is CanvasItem:
		(n as CanvasItem).queue_redraw()
	for c in n.get_children():
		_redraw(c)


# ---- 英語のまま残った文を集める ----

func _collect_open() -> void:
	DirAccess.make_dir_recursive_absolute("user://plus")
	var p := "user://plus/english_left.txt"
	_left = FileAccess.open(p, FileAccess.READ_WRITE if FileAccess.file_exists(p) else FileAccess.WRITE_READ)
	if _left == null:
		return
	for line in _left.get_as_text().split("\n", false):
		_seen[line] = true
	_left.seek_end()
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	if _t < 5.0:
		return
	_t = 0.0
	if String(L.current) != "ja":             # 英語のまま、を字の種類で見分けられるのは日本語だけ
		return
	var keep: Array = []
	var looked := 0
	var wrote := false
	for w: WeakRef in _texts:
		var n: Object = w.get_ref()
		if n == null:
			continue
		keep.append(w)
		if looked >= 400 or not (n as CanvasItem).is_visible_in_tree():
			continue
		looked += 1
		var s := String(n.get("text")).replace("\n", "\\n")
		if s.length() < 3 or s.length() > 600 or _seen.has(s):
			continue
		_seen[s] = true
		var shown := String((n as Node).atr(String(n.get("text"))))
		var latin := 0
		for i in shown.length():
			var c := shown.unicode_at(i)
			if c >= 0x3040:
				latin = -1
				break
			latin += int((c >= 65 and c <= 90) or (c >= 97 and c <= 122))
		if latin >= 3:
			_left.store_line(s)
			wrote = true
	_texts = keep
	if wrote:
		_left.flush()


# 画面なしの起動テスト用。設定ファイルには書かない
func _selftest() -> void:
	for id: String in _langs:
		print("%s test: %s game font has %s: %s" % [TAG, id, _langs[id]["probe"], _game_has(String(_langs[id]["probe"]))])
		_use(id)
		TranslationServer.set_locale("en")     # ゲームの起動処理と同じことをして、戻るか見る
		await get_tree().process_frame
		for s: String in ["SINGLE PLAYER", "MULTIPLAYER", "OUT OF RANGE", "Took 4 men", "hotkeys is now a big button right at the top of options, in the main menu and in the pause menu"]:
			print("%s test: %s -> %s" % [TAG, s, tr(s)])
		for s: String in ["OUT OF RANGE", "TUTORIAL  3 / 9", "NORTH · 4 KM · 1 CITY · 2 TOWNS · 0 RIVERS"]:
			print("%s test: say %s -> %s" % [TAG, s, Dossier.say(s)])
	var row: Control = load("res://scripts/ui/language_row.gd").line(MenuStyle.heading("x"), [], func(_b: Variant) -> void: pass)
	add_child(row)
	await get_tree().process_frame
	await get_tree().process_frame
	var names := PackedStringArray()
	for b in row.find_children("*", "Button", true, false):
		names.append("%s=%s" % [b.get_meta("lang", "?"), b.text])
	print("%s test: language row: %s | current %s | locale %s" % [TAG, ", ".join(names), L.current, TranslationServer.get_locale()])
	row.queue_free()
