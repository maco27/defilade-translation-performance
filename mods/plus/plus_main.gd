extends Node
# defilade-translation-performance の本体。入口の plus.gd が起動する（ゲームの main シーンより先に動く）。
#   1. 言語を足す（一覧は lang/langs.json、訳は lang/<id>.json。ゲームの言語のしくみ scripts/ui/language.gd にそのまま載せる）
#   2. <ゲーム>/lite/lite.gd（軽量化）などの追加の部品を起動する
# 起動オプション: --nopluslang 足した言語だけ止める / --noplusmods 追加の部品だけ止める

const TAG := "[plus]"
const MODS := ["lite", "memmon", "gamedump"]
# 訳表を引かずに描いている場所を直す部品（1つ壊れていても、ほかは動く）
const TEXTS := ["plus_text_report", "plus_text_map", "plus_text_hud"]
const COLLECT := false          # 英語のまま出た文を user://plus/english_left.txt に集める（公開版では false）
# 字が無くて名前をその言語の字で出せないときの、英語の名前（langs.json に "en" があればそちらを使う）
const EN_NAMES := {"ja": "JAPANESE", "ko": "KOREAN", "ru": "RUSSIAN", "de": "GERMAN", "es": "SPANISH",
	"pt_BR": "PORTUGUESE (BR)", "fr": "FRENCH", "pl": "POLISH", "tr": "TURKISH", "it": "ITALIAN",
	"zh_TW": "CHINESE (TRADITIONAL)", "uk": "UKRAINIAN", "th": "THAI"}
const LIST_MARGIN := 12.0      # 一覧と画面の端のすきま

var L: GDScript
var MS: GDScript               # ゲームの scripts/ui/menu_style.gd。名前で直接呼ばないのは、ゲームの更新で消えても本体ごと止まらないように
var dir := ""
var _langs := {}               # id -> langs.json の1件
var _fonts := {}               # id -> 見つけたフォント（無ければ null）。字を持つのは選んでいる言語だけ（_drop_fonts）
var _native := {}              # id -> ゲームの字だけでその言語の文字が出るか（ほかの言語の字を足す前に調べる）
var _texts: Array = []
var _parts: Array[Node] = []   # TEXTS のうち読み込めた物
var _seen := {}
var _left: FileAccess = null
var _t := 0.0
var _list: Control = null      # 開いている言語の一覧（閉じていれば null）
var _list_items: Array[Button] = []
var _list_picker: Button = null
var _stick := 0                # ゲームパッドのスティックを倒している向き（倒しっぱなしで何度も動かないように）


# 一覧の外側の幕。一覧が開いているあいだ、キーはここで全部受け取る。
# ゲームのメニューに渡すと、W/S や矢印で一覧の後ろの項目が動き、A/D/←/→ で画質の設定が黙って変わり、Esc で一覧だけ残る。
# 幕はメニューと同じ層のいちばん後ろに置くので、ゲームのたいていの _input より先に受け取れる
class ListVeil extends Control:
	var on_key: Callable

	func _input(e: InputEvent) -> void:
		if not (e is InputEventKey or e is InputEventJoypadButton or e is InputEventJoypadMotion):
			return             # マウスはそのまま（一覧の外のクリックで閉じる、ホイールで送る）
		get_viewport().set_input_as_handled()
		if on_key.is_valid():
			on_key.call(e)


# チュートリアルの教官の字幕。ゲームは英語の文を1語ずつに切って出すので、訳が引かれない。
# 新しいセリフが始まったら、同じフレームのうちに（ゲームの処理のあと、描く前に）訳した字幕に入れ替える
class Captions extends Node:
	const VOICE := "res://scripts/fx/coach_voice.gd"
	const LINES := "res://scripts/modes/first_battle_lines.gd"
	const NO_SPACES := ["ja", "zh_TW", "th"]     # 語のあいだを空けない言語は、1行をひとかたまりで出す
	const PER_CHAR := {"ja": 0.14, "zh_TW": 0.14, "th": 0.07}   # 1字を読む秒数（英語は 0.07。漢字とかなは1字の幅が倍）
	var voice: Node
	var lines: GDScript
	var L: GDScript
	var _done: Array = []          # 入れ替えたあとの words。これと同じものなら、もう済んでいる

	func _process(_delta: float) -> void:
		if not is_instance_valid(voice):
			queue_free()
			return
		var words: Array = voice.get("words")
		if words.is_empty() or is_same(words, _done):
			return
		_done = words
		var e := translated(words, String(L.current))
		if e.is_empty():
			return
		_done = e["words"]
		voice.set("words", e["words"])
		voice.set("chunks", e["chunks"])
		voice.set("duration", float(e["duration"]))
		voice.set("_script", e.get("script", PackedFloat64Array()))   # 空なら、画面の印は時間の割合で進む
		voice.set("_script_len", float(e.get("script_len", 0.0)))
		var p := voice.get_parent()
		var coach: Variant = p.get("coach") if p != null else null
		if coach is Node and (coach as Node).has_method("set_caption") and (coach as Node).has_method("_place_caption"):
			coach.set_caption(e["words"], e["chunks"], float(coach.get("cap_t")))
			coach._place_caption()

	# 英語の語の並びから、訳した字幕を作る。訳がなければ {}
	func translated(words: Array, id: String) -> Dictionary:
		var en := " ".join(PackedStringArray(words.map(func(w: Dictionary) -> String: return String(w.get("w", "")))))
		var s := Dossier.say(en)
		if s == en or s == "":
			return {}
		if not NO_SPACES.has(id):
			return lines.reading(lines.placeholder_text(s))
		var out: Array = []
		var chunks: Array = []
		var at := 0.0
		for l: String in split(s, id):
			chunks.append([out.size()])
			out.append({"w": l, "t": at, "d": 0.07})
			at += 1.0 + float(PER_CHAR[id]) * float(l.length())
		return {"words": out, "chunks": chunks, "duration": at + 0.55}

	# 1行に入る長さに切る。文の終わり、読点（タイ語は空白）、それでも長ければ途中の順
	func split(s: String, id: String) -> PackedStringArray:
		var f: Font = lines.cap_font()
		var k := lines.get_script_constant_map()
		var px := int(k.get("CAP_PX", 21))
		var most := float(k.get("CAP_W_MAX", 720.0)) - 1.0
		var wide := func(t: String) -> float: return f.get_string_size(t.strip_edges(), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var out := PackedStringArray()
		for sentence: String in _after(s, "。！？!?"):
			if wide.call(sentence) <= most:
				out.append(sentence)
				continue
			var line := ""
			for part: String in _after(sentence, " " if id == "th" else "、，；"):
				if line != "" and wide.call(line + part) > most:
					out.append(line)
					line = ""
				line += part
				if wide.call(line) > most:
					var n := ceili(float(wide.call(line)) / most)
					var w := float(wide.call(line)) / float(n)
					var cut := Dossier.wrap_cjk(f, line, px, w)
					while cut.size() > n and w < most:      # 最後の行だけ短くならないように、同じくらいの長さで切る
						w = minf(w + float(px) * 0.5, most)
						cut = Dossier.wrap_cjk(f, line, px, w)
					for i in cut.size() - 1:
						out.append(cut[i])
					line = cut[cut.size() - 1]
			if line != "":
				out.append(line)
		# 短すぎる行は、となりとつなぐ
		var joined := PackedStringArray()
		for l: String in out:
			var last := joined.size() - 1
			if last >= 0 and wide.call(joined[last] + l) <= most and minf(wide.call(joined[last]), wide.call(l)) < most * 0.3:
				joined[last] += l
			else:
				joined.append(l)
		for i in joined.size():
			joined[i] = joined[i].strip_edges()
		return joined

	static func _after(s: String, marks: String) -> PackedStringArray:
		var out := PackedStringArray()
		var cur := ""
		for i in s.length():
			cur += s[i]
			if marks.contains(s[i]) and i + 1 < s.length() and not (marks + "」）").contains(s[i + 1]):
				out.append(cur)
				cur = ""
		if cur.strip_edges() != "":
			out.append(cur)
		return out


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
	_report()


# 不具合レポート（許可した人だけ）。言語が使えないときは聞く画面も出せないので起動しない
func _report() -> Node:
	var s := load(dir.path_join("plus_report.gd")) as GDScript if FileAccess.file_exists(dir.path_join("plus_report.gd")) else null
	if s == null or not s.can_instantiate() or L == null:
		return null
	var n: Node = s.new()
	n.name = "PlusReport"
	n.set("dir", dir)
	n.set("main", self)
	n.set("L", L)
	n.set("MS", MS)
	add_child(n)
	return n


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

func _has_funcs(s: GDScript, names: Array) -> String:
	for want: String in names:
		if s == null or not s.get_script_method_list().any(func(d: Dictionary) -> bool: return d["name"] == want):
			return want
	return ""


func _languages() -> void:
	var test := OS.get_environment("DEFILADE_PLUS_SELFTEST") == "1"
	if DisplayServer.get_name() == "headless" and not test:
		return                 # 対戦のサーバー役は何も描かないので、訳は要らない
	L = load("res://scripts/ui/language.gd") as GDScript
	var miss := _has_funcs(L, ["use", "_off", "_compile", "_bases", "_prefs_path", "offered"])
	if miss != "":
		push_warning("%s languages off: the game's language code has changed (%s)" % [TAG, miss])
		L = null
		return
	# 言語のボタンの見た目はゲームの部品を借りる。変わっていたら、ゲームのボタン（ENGLISH / 简体中文）をそのまま残す
	MS = load("res://scripts/ui/menu_style.gd") as GDScript
	miss = _has_funcs(MS, ["item", "panel_box"])
	if miss != "":
		push_warning("%s language list off: the game's menu style has changed (%s)" % [TAG, miss])
		MS = null
	var list: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("lang/langs.json")))
	if not (list is Array):
		push_warning("%s lang/langs.json could not be read" % TAG)
		L = null
		return
	for d: Dictionary in list:
		if FileAccess.file_exists(_file(d["id"])):
			_langs[String(d["id"])] = d
			# 足した字（日本語の字など）も has_char に数えられるので、何も足していない今のうちに調べる
			_native[String(d["id"])] = _game_has(String(d["probe"]))
	# 一度も言語を選んでいなければ、Windows の言語に合わせる（その言語の字が出せるときだけ）
	var prefs := ConfigFile.new()
	prefs.load(L._prefs_path())
	var was := String(prefs.get_value("ui", L.KEY, ""))
	if was == "" and not test:
		var id := os_lang(OS.get_locale())
		if id != "" and _drawable(id):
			was = id
	_load_parts()
	get_tree().node_added.connect(_on_node)
	if test:
		_selftest()
	elif _langs.has(was):
		_use(was)
	if COLLECT and not test:
		_collect_open()


# Windows の言語（"pt_BR" や "zh_TW" のような形）に合う、足した言語。無ければ ""
func os_lang(loc: String) -> String:
	for id: String in _langs:
		var o := String(_langs[id]["os"])         # "zh_TW" のように地域つきなら、Windows の地域まで合うときだけ
		var hit := loc.begins_with(o) if o.contains("_") else o == loc.get_slice("_", 0)
		if hit and id.contains("_") and not o.contains("_"):
			hit = loc.begins_with(id)              # pt_BR はブラジルのときだけ（ポルトガルの pt_PT では選ばない）
		if hit:
			return id
	return ""


# ゲームの表示とは別の言語で文を出すための字（plus_report.gd の確認画面）。ゲームの字で足りるなら null
func own_font(id: String) -> Font:
	if _langs.has(id):
		return _font_of(id)
	for d: Dictionary in L.LANGS:
		if d["id"] == id and d.has("font") and ResourceLoader.exists(d["font"]):
			var v := FontVariation.new()           # 太さを選べるフォントは、そのままだと一番細い
			v.base_font = load(d["font"]) as Font
			v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 450}
			return v
	return null


func _file(id: String) -> String:
	return dir.path_join("lang/%s.json" % id)


# ゲームの字で足りる言語（fonts が空）は null
func _font_of(id: String) -> Font:
	if not _fonts.has(id):
		_fonts[id] = _find_font(_langs[id])
	return _fonts[id]


# その言語の文字を画面に出せるか（ゲームの字にある、または Windows に字がある）
func _drawable(id: String) -> bool:
	if bool(_native.get(id, false)) or (_langs[id]["fonts"] as Array).is_empty():
		return true
	return _font_of(id) != null


# 選んでいない言語の字は手放す（日本語の字だけで 10MB ほど）。ゲームの文字がまだ使っている字（L._font）は残す
func _drop_fonts() -> void:
	var cur := String(L.current)
	for id: String in _fonts.keys():
		var f: Font = _fonts[id]
		if f != null and id != cur and f != L._font:
			_fonts.erase(id)


# ゲームの字にその言語の文字があるか（あれば見た目をそろえるため、ボタンの字を差し替えない）
func _game_has(probe: String) -> bool:
	var bases: Array = L._bases()             # 先頭がメニューの字。残りは Godot の予備の字なので見ない
	if bases.is_empty():
		return false
	var f := bases[0] as Font
	var fb := f.fallbacks                     # has_char は足した字も数えるので、ゲームの字だけで調べる
	f.fallbacks = []
	var has := f.has_char(probe.unicode_at(0))
	f.fallbacks = fb
	return has


# 足りない文字だけ補う。ゲームの字にある文字はゲームの字のまま
func _find_font(d: Dictionary) -> Font:
	if not (d["fonts"] as Array).is_empty() and bool(_native.get(String(d["id"]), false)):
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
			var v := String(map[en])
			if id == "tr":
				v = v.replace("i", "İ")          # トルコ語の i の大文字は İ
			map[up] = v.to_upper() if cased else map[en]
	_typeset_keys(map)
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
	_same_words(map)
	Dossier.lang = map
	L._compile(map)
	_short_forms(map)
	_cut_forms(map)
	_acts_forms(map)
	_numbers_first()
	Dossier.lang_on = true
	L.current = id
	TranslationServer.set_locale(id)
	_drop_fonts()
	print("%s %s: %d lines" % [TAG, id, map.size()])
	return true


# 仲間がやられたときの「MILLER! NO!」。英字が2つしかない型はゲームが捨てるので、自分で足す
func _short_forms(map: Dictionary) -> void:
	const NO := "{NAME}! NO!"
	var tpl: Variant = L.get("_tpl")
	if not (tpl is Array) or (tpl as Array).is_empty() or not ((tpl as Array)[0] is Array) or ((tpl as Array)[0] as Array).size() != 6:
		return
	# 空白だけでつなぐ型（"%s   %s"）は、手がかりの文字が空なので一度も使われない（contains("") は false）。空白を手がかりにする
	for t: Array in tpl:
		if t[5] == true and String(t[3]) == "":
			t[3] = "  "
	if map.has(NO):
		(tpl as Array).append([RegEx.create_from_string("^([^!]+?)! NO!$"), String(map[NO]), ["{NAME}"], "! NO!", 5, false])
	# 少尉・中尉の札（"2LT MILLER"）。英字が2字しかない型はゲームが捨てるので足す
	for lt: String in ["2LT", "1LT", "LT"]:
		if map.has(lt + " %s"):
			(tpl as Array).append([RegEx.create_from_string("^%s ([^,]+)$" % lt), String(map[lt + " %s"]), ["%s"], lt + " ", 2, false])


# 性能パネルの説明は、英文を後ろの単語から削って「…」を付け、その形で訳の幅を測る。削った形にも、同じ割合で切った訳を用意する
func _cut_forms(map: Dictionary) -> void:
	var texts := PackedStringArray()
	var loads := load("res://scripts/core/perf_loads.gd") as GDScript if ResourceLoader.exists("res://scripts/core/perf_loads.gd") else null
	if loads != null:
		for r: Variant in loads.get_script_constant_map().get("ROWS", []):
			if r is Array and (r as Array).size() > 6:
				texts.append(str((r as Array)[6]))
	for k: String in map:
		if k.begins_with("the CPU: ") or k.begins_with("the GPU") or k.begins_with("the ground: %d") or k == "%s on the map":
			texts.append(k)
	var marks := RegEx.create_from_string("%[ds]")
	var tpl: Array = L.get("_tpl")
	map["the…"] = "…"
	for en: String in texts:
		if not map.has(en):
			continue
		var said := String(map[en])
		var words := en.split(" ", false)
		for n in range(words.size() - 1, 1, -1):
			var short := " ".join(words.slice(0, n)) + "…"
			var many := marks.search_all(short).size()
			var at := float(n) / words.size()
			var found := marks.search_all(said)
			if many > 0 and found.size() >= many:                  # 英文に残った数だけ、訳にも数字を残す
				at = maxf(at, float(found[many - 1].get_end()) / said.length())
				if found.size() > many:
					at = minf(at, float(found[many].get_start()) / said.length())
			var cut := _cut(said, at)
			if many != marks.search_all(cut).size():
				cut = said.left(roundi(said.length() * at)).rstrip(" ") + "…"
			if map.has(short) or many != marks.search_all(cut).size():
				continue
			if many == 0:
				map[short] = cut
			elif tpl.is_empty() or (tpl[0] is Array and (tpl[0] as Array).size() == 6):
				var pat := "^"
				var one := marks.search(short).get_string()
				var parts := short.split(one)
				for i in parts.size():
					pat += ("([\\d,]+)" if i > 0 else "") + _plain(parts[i])
				var ms: Array = []
				ms.resize(many)
				ms.fill(one)
				var hint := ""                         # 手がかりが空の型は一度も試されない
				for part: String in parts:
					hint = part if part.length() > hint.length() else hint
				tpl.append([RegEx.create_from_string(pat + "$"), cut, ms, hint, short.length(), false])


func _plain(s: String) -> String:
	return RegEx.create_from_string("([.^$*+?()\\[\\]{}|\\\\])").sub(s, "\\$1", true)


# 訳を前から k の割合だけ残す。空白で分ける言葉は語の切れ目で、タイ語は母音や声調の記号の前では切らない
func _cut(s: String, k: float) -> String:
	var at := clampi(floori(s.length() * k), 1, s.length())
	var gap := s.rfind(" ", at)
	if gap > at * 0.6:
		at = gap
	while at < s.length() and "ัาำิีึืฺุู็่้๊๋์ํ๎".contains(s[at]):
		at += 1
	if at > 0 and at < s.length() and s[at - 1] == "%":
		at -= 1
	return s.left(at).rstrip(" 、。,.:;：（(·%") + "…"


# 「by what they do: in cover 0.1 · moving 0.1 · before it 0.3」は、3つ以上つながると中まで訳が届かない。つながる数ごとの型を足す
func _acts_forms(map: Dictionary) -> void:
	const HEAD := "by what they do: "
	var tpl: Array = L.get("_tpl")
	if not map.has(HEAD + "%s") or tpl.is_empty() or not (tpl[0] is Array) or (tpl[0] as Array).size() != 6:
		return
	for n in range(2, 9):                     # 多い順に試すよう、後から足した物を前に置く
		var pat := PackedStringArray()
		var out := PackedStringArray()
		for i in n:
			pat.append("([^·]+?)")
			out.append("%s")
		tpl.push_front([RegEx.create_from_string("^" + HEAD + " · ".join(pat) + "$"), String(map[HEAD + "%s"]).replace("%s", " · ".join(out)),
			Array(out), HEAD, HEAD.length() + 3 * n, false])


# 距離や時間のように毎フレーム変わる文字は、覚えておけないので毎回すべての型を試される。数だけの型（%d や %.1f）を先頭に、
# 短い順に並べる。数だけの型に合う文は、ほかの型には数以外の字がより長く合うことが無いので、選ばれる訳は変わらない。
# 型の中に決まった数字がある物（"MEDIUM 50 %d" など）は、先に試さないと負けるので一番前に置く
func _numbers_first() -> void:
	var tpl: Variant = L.get("_tpl")
	if not (tpl is Array) or (tpl as Array).is_empty() or not ((tpl as Array)[0] is Array) or ((tpl as Array)[0] as Array).size() != 6:
		return
	var digit := RegEx.create_from_string("\\d")
	var fixed: Array = []
	var numbers: Array = []
	var rest: Array = []
	for t: Array in tpl:
		var only := not bool(t[5])
		for mk: String in t[2]:
			only = only and mk.begins_with("%") and "difeEgG".contains(mk.right(1))
		if not only:
			rest.append(t)
		elif digit.search(String(t[3])) != null:
			fixed.append(t)
		else:
			numbers.append(t)
	numbers.reverse()                         # もとは長い順
	# 左上の「v0.1.261  build ...  60 FPS」は毎秒変わり、訳す所が無い。そのまま返す型を先頭に置いて、全部の型を試させない
	var build: Array = [[RegEx.create_from_string("^(v\\d\\S*  build .*)$"), "%d", ["%d"], "  build ", 8, false]]
	(tpl as Array).assign(build + fixed + numbers + rest)


# ゲームは札などを描く直前に「--」を「—」に、2つ以上の空白を「 · 」に変えてから訳を引く。その形でも引けるようにする
func _typeset_keys(map: Dictionary) -> void:
	for en: String in map.keys():
		var bare := en.strip_edges()          # 前の文に続ける文（" A river ..."）は、文ごとに分けて引くと前の空白が無い
		if bare != en and bare.length() > 12 and not map.has(bare):
			map[bare] = String(map[en]).strip_edges()
		var dash := en.contains("--")
		if not dash and not en.contains("  ") or en.begins_with("{") and en.contains("}="):
			continue
		if dash:
			var d := _dashes(en)
			if not map.has(d):
				map[d] = _dashes(String(map[en]))
		var p := _plate(en)
		if p != en and not map.has(p):
			map[p] = _plate(String(map[en]))


# 「 · 」などでつないだ札は、訳が英語と同じつづりの語（ドイツ語の WINTER など）が1つでもあると、ゲームが訳せなかったとみて
# 丸ごと英語のままにする。目に見えず幅も無い字（U+2060）を付けて、訳した語だと分かるようにする
func _same_words(map: Dictionary) -> void:
	var word := RegEx.create_from_string("(?<![A-Za-z%.\\d])[A-Za-z]{2,}")
	for en: String in map:
		if map[en] == en and not en.begins_with("{") and word.search(en) != null:
			map[en] = en + "\u2060"


func _dashes(s: String) -> String:
	return s.replace(" -- ", " — ").replace("--", "—")


func _plate(s: String) -> String:
	var o := _dashes(s.strip_edges())
	while o.contains("   "):
		o = o.replace("   ", "  ")
	return o.replace("  ", " · ")


# ゲームは起動の途中（game.gd の language.boot() の直前）で表示言語を "en" に戻す。足した言語を載せたままなら、その場で戻す。
# 遊ぶ人が英語や中国語を選んだときは、先に L._tr が外れるのでここには来ない。
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and L != null and L._tr != null and _langs.has(String(L.current)) \
			and TranslationServer.get_locale() != String(L.current):
		TranslationServer.set_locale(String(L.current))


# 言語の行（ENGLISH / 简体中文）のとなりにボタンを足す
func _on_node(n: Node) -> void:
	for part in _parts:
		part.call(&"on_node", n)
	if n.name == &"Voice" and n.get_script() is Script and (n.get_script() as Script).resource_path == Captions.VOICE:
		_captions(n)
	elif n is Button and n.has_meta("lang") and String(n.get_meta("lang")) == "zh_CN":
		_add_buttons.call_deferred(n)
	elif _left != null and (n is Label or n is Button or n is RichTextLabel):
		_texts.append(weakref(n))


func _load_parts() -> void:
	for f: String in TEXTS:
		var p := dir.path_join(f + ".gd")
		if not FileAccess.file_exists(p):
			continue
		var s := load(p) as GDScript
		if s == null or not s.can_instantiate():
			push_warning("%s %s could not be loaded" % [TAG, p])
			continue
		var n: Node = s.new()
		n.name = f.to_pascal_case()
		n.set("L", L)
		add_child(n)
		_parts.append(n)


func _captions(voice: Node) -> Captions:
	var lines := load(Captions.LINES) as GDScript
	var miss := _has_funcs(lines, ["placeholder_text", "reading", "cap_font"])
	for v: String in ["words", "chunks", "duration", "_script", "_script_len"]:
		if not v in voice:
			miss = v
	if miss != "":
		push_warning("%s tutorial captions stay in English: the game's code has changed (%s)" % [TAG, miss])
		return null
	var c := Captions.new()
	c.name = "PlusCaptions"
	c.process_priority = 1           # ゲームの処理（0）のあと
	c.voice = voice
	c.lines = lines
	c.L = L
	add_child(c)
	return c


# ---- 言語を選ぶボタンと一覧 ----

# ゲームの見た目の色。ゲームの更新で消えていたら、いまの色を使う
func _col(n: String, fb: Color) -> Color:
	var c: Variant = MS.get(n) if MS != null else null
	return c if c is Color else fb


# ゲームのメニューの項目（MenuStyle.item）。作れなければ null
func _item(text: String) -> Button:
	if MS == null:
		return null
	var b: Variant = MS.item(text, 0.0)
	return b if b is Button else null


# 言語のボタンを横に並べると、13言語では画面の幅を大きく超える。
# ゲームのボタン（ENGLISH / 简体中文）は隠して残し、「今の言語 ▼」1つにまとめる。押すと縦の一覧が出る。
# 先に「今の言語 ▼」を作って置き、うまくいってからゲームのボタンを隠す（途中で失敗したら、ゲームのボタンが残る）
func _add_buttons(zh: Button) -> void:
	if not is_instance_valid(zh) or zh.get_parent() == null:
		return
	var row := zh.get_parent()
	if row.has_node("PlusLanguage"):
		return
	var game: Array = row.get_children().filter(func(c: Node) -> bool: return c is Button and c.has_meta("lang"))
	var p := _make_picker(game)
	if p == null:
		push_warning("%s language picker off: the game's menu buttons have changed" % TAG)
		return
	row.add_child(p)
	row.move_child(p, zh.get_index())
	for b: Button in game:
		b.visible = false
		b.pressed.connect(func() -> void: _show_current.call_deferred())   # ゲームの言語を選んだあとも表示を合わせる
	_show_current()


func _make_picker(game: Array) -> Button:
	if MS == null or not (MS.panel_box(6.0, _col("HAIRLINE", Color(1.0, 1.0, 1.0, 0.1))) is StyleBox):
		return null                                # 一覧の枠が作れないなら、ボタンも作らない
	var p := _item("")
	if p == null:
		return null
	for st: String in ["normal", "hover", "focus", "pressed"]:
		var was := p.get_theme_stylebox(st)
		var sb: StyleBox = was.duplicate() as StyleBox if was != null else null
		if sb == null:
			p.free()
			return null
		sb.content_margin_right = 34.0             # 右に ▼ を描く場所
		p.add_theme_stylebox_override(st, sb)
	var plain := p.get_theme_font("font")
	if plain == null:
		p.free()
		return null
	p.name = "PlusLanguage"
	p.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.set_meta("menu_font", plain)
	p.set_meta("game", game)
	p.mouse_entered.connect(func() -> void:
		if p.focus_mode != Control.FOCUS_NONE and p.is_visible_in_tree():
			p.grab_focus())
	p.draw.connect(_draw_arrow.bind(p))
	p.pressed.connect(_open_list.bind(p))
	# 設定の画面を閉じたり作り直したりしたら、一覧も閉じる（一覧だけ画面に残らないように）
	p.visibility_changed.connect(func() -> void:
		if _list_picker == p and not p.is_visible_in_tree():
			_close_list(false))
	p.tree_exiting.connect(func() -> void:
		if _list_picker == p:
			_close_list(false))
	return p


func _picker() -> Button:
	for n in get_tree().root.find_children("PlusLanguage", "Button", true, false):
		return n
	return null


# その字で文字が全部出せるか（字に足した予備の字も数える。Windows まかせの予備は数えない）
func _can_draw(f: Font, s: String) -> bool:
	if f == null:
		return false
	for i in s.length():
		var c := s.unicode_at(i)
		if c > 0x20 and not f.has_char(c):
			return false
	return true


# その言語の名前と字: [名前, 字]
# いまの字で出せればその言語の字で（選んでいる言語は、その字がゲームの字に足してあるので出る）。
# 出せないとき、load なら Windows の字を読んで出す（一覧を開いている間だけ。閉じたら _drop_fonts で手放す。
# 日本語・韓国語・中国語の字は 1つ 10〜20MB ある）。それでも出せなければ英語の名前
func _label_of(id: String, game: Array, plain: Font, load := false) -> Array:
	for g in game:
		if is_instance_valid(g) and String((g as Button).get_meta("lang", "")) == id:
			var b := g as Button                    # ゲームの言語は、ゲームが付けた名前と字のまま
			return [b.text, b.get_theme_font("font") if b.has_theme_font_override("font") else plain]
	if not _langs.has(id):
		return [id, plain]
	var own := String(_langs[id]["name"])
	if _can_draw(plain, own):
		return [own, plain]
	if load:
		var f := _font_of(id)
		if _can_draw(f, own):
			return [own, f]
	return [String(_langs[id].get("en", EN_NAMES.get(id, id.to_upper()))), plain]


func _show_current() -> void:
	var p := _picker()
	if p == null or L == null:
		return
	_drop_fonts()
	var game: Array = p.get_meta("game", [])
	var lab := _label_of(String(L.current), game, p.get_meta("menu_font", null) as Font)
	p.text = String(lab[0])
	var f := lab[1] as Font
	if f != null:
		p.add_theme_font_override("font", f)
	else:
		p.remove_theme_font_override("font")
	p.add_theme_color_override("font_color", _col("ACCENT", Color(0.87, 0.73, 0.44)))
	p.queue_redraw()


func _draw_arrow(p: Button) -> void:
	var c := Vector2(p.size.x - 18.0, p.size.y * 0.5)
	var col := _col("ACCENT", Color(0.87, 0.73, 0.44)) if p.has_focus() or p.is_hovered() else _col("DIM", Color(0.74, 0.77, 0.8))
	p.draw_colored_polygon(PackedVector2Array([c + Vector2(-5, -2.5), c + Vector2(5, -2.5), c + Vector2(0, 3.5)]), col)


# 一覧はゲームのメニューと同じ層に置く（別ウインドウにすると、画面の大きさの設定がずれる）
func _open_list(p: Button) -> void:
	_close_list(false)
	if not is_instance_valid(p) or not p.is_visible_in_tree() or MS == null:
		return
	var frame: Variant = MS.panel_box(6.0, _col("HAIRLINE", Color(1.0, 1.0, 1.0, 0.1)))
	if not (frame is StyleBox):
		return
	var layer: Node = p
	while layer != null and not (layer is CanvasLayer):
		layer = layer.get_parent()
	if layer == null:
		layer = get_tree().root
	var veil := ListVeil.new()                # 一覧の外をクリックすると閉じる
	veil.name = "PlusLanguageList"
	veil.process_mode = Node.PROCESS_MODE_ALWAYS   # 一時停止の画面でもキーを受け取る
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	veil.z_index = 100
	veil.on_key = _list_key
	layer.add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_list = veil
	_list_picker = p
	veil.gui_input.connect(func(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_close_list(true))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", frame as StyleBox)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP      # 一覧のふちのクリックで閉じないように
	veil.add_child(panel)
	var scroll := ScrollContainer.new()       # 画面に入りきらないときは縦に送る
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	scroll.add_child(box)
	var game: Array = p.get_meta("game", [])
	var ids: Array[String] = []
	for g in game:
		if is_instance_valid(g):
			ids.append(String((g as Button).get_meta("lang", "")))
	for id: String in _langs:
		if not ids.has(id):
			ids.append(id)
	var accent := _col("ACCENT", Color(0.87, 0.73, 0.44))
	var dim := _col("DIM", Color(0.74, 0.77, 0.8))
	var ink := _col("INK", Color(0.94, 0.95, 0.96))
	var first: Button = null
	for id: String in ids:
		var b := _item("")
		if b == null:
			_close_list(false)
			return
		var lab := _label_of(id, game, b.get_theme_font("font"), true)
		b.text = String(lab[0])
		if lab[1] != null:
			b.add_theme_font_override("font", lab[1] as Font)
		b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		b.mouse_filter = Control.MOUSE_FILTER_PASS       # ホイールを一覧の送りに渡す
		var on := id == String(L.current)
		b.add_theme_color_override("font_color", accent if on else dim)
		b.add_theme_color_override("font_hover_color", accent if on else ink)
		b.add_theme_color_override("font_focus_color", accent if on else ink)
		b.mouse_entered.connect(b.grab_focus)
		b.pressed.connect(func() -> void:
			_close_list(true)
			_choose(id, game))
		box.add_child(b)
		_list_items.append(b)
		if on or first == null:
			first = b
	if first == null:
		_close_list(false)
		return
	# 高さは画面に入るまで。入らなければ送れるようにする
	var view := veil.get_rect()
	var s := p.get_global_transform().get_scale()
	panel.scale = s
	var pad := (frame as StyleBox).get_minimum_size()
	var inner := box.get_combined_minimum_size()
	var max_h := maxf((view.size.y - LIST_MARGIN * 2.0) / s.y - pad.y, 40.0)
	var bar := 0.0
	if inner.y > max_h:
		bar = maxf(scroll.get_v_scroll_bar().get_combined_minimum_size().x, 8.0)
	scroll.custom_minimum_size = Vector2(inner.x + bar, minf(inner.y, max_h))
	panel.reset_size()
	var sz := panel.get_combined_minimum_size() * s
	# ボタンの下に出す。画面の下にはみ出すなら上に、どちらも入らなければ画面に収まる所に。横も画面からはみ出さない
	var at := p.get_global_transform().origin
	var top := view.position.y + LIST_MARGIN
	var bottom := view.end.y - LIST_MARGIN
	var below := at.y + p.size.y * s.y
	var y := below
	if below + sz.y > bottom:
		y = at.y - sz.y if at.y - sz.y >= top else clampf(below, top, maxf(bottom - sz.y, top))
	var x := clampf(at.x, view.position.x + LIST_MARGIN, maxf(view.end.x - LIST_MARGIN - sz.x, view.position.x + LIST_MARGIN))
	panel.global_position = Vector2(x, y)
	first.grab_focus.call_deferred()


func _close_list(refocus := true) -> void:
	var p := _list_picker
	if is_instance_valid(_list):
		_list.queue_free()
	_list = null
	_list_items = []
	_list_picker = null
	_stick = 0
	if L != null:
		_drop_fonts()                         # 一覧の名前のために読んだ字を手放す
	if refocus and is_instance_valid(p) and p.is_visible_in_tree():
		p.grab_focus()


func _act(e: InputEvent, action: String) -> bool:
	return InputMap.has_action(action) and e.is_action(action)


# 一覧が開いているあいだのキー（幕 ListVeil が受け取って、ゲームには渡さない）
#   W/S・↑/↓ で上下（端で反対側へ回る）、Enter/Space で選ぶ、Esc で閉じる。ほかのキーは何もしない
func _list_key(e: InputEvent) -> void:
	if not is_instance_valid(_list) or _list_items.is_empty():
		return
	if e is InputEventJoypadMotion:
		var d := 0
		if InputMap.has_action("ui_up") and e.is_action_pressed("ui_up"):
			d = -1
		elif InputMap.has_action("ui_down") and e.is_action_pressed("ui_down"):
			d = 1
		if d != _stick:
			_stick = d
			if d != 0:
				_list_step(d)
		return
	if not e.is_pressed():
		return
	var k := e as InputEventKey
	var code: Key = k.keycode if k != null else KEY_NONE
	if _act(e, "ui_up") or code == KEY_W:
		_list_step(-1)
	elif _act(e, "ui_down") or code == KEY_S:
		_list_step(1)
	elif k != null and k.echo:
		return
	elif _act(e, "ui_cancel") or code == KEY_ESCAPE:
		_close_list(true)
	elif _act(e, "ui_accept") or code in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		var b := _list_items[_list_at()]
		if is_instance_valid(b):
			b.pressed.emit()


# いま選んでいる（フォーカスのある）一覧の項目の番号
func _list_at() -> int:
	var f := _list.get_viewport().gui_get_focus_owner()
	var i := _list_items.find(f) if f is Button else -1
	if i >= 0:
		return i
	for j in _list_items.size():
		if _list_items[j].has_focus():
			return j
	return 0


func _list_step(d: int) -> void:
	var b := _list_items[wrapi(_list_at() + d, 0, _list_items.size())]
	if is_instance_valid(b):
		b.grab_focus()


func _choose(id: String, game: Array) -> void:
	for g in game:
		if is_instance_valid(g) and String((g as Button).get_meta("lang", "")) == id:
			(g as Button).pressed.emit()          # ゲームの言語は、ゲームのボタンの仕事をそのまま使う
			return
	_pick(id)


func _pick(id: String) -> void:
	if String(L.current) == id or not _use(id):
		return
	var prefs := ConfigFile.new()
	prefs.load(L._prefs_path())
	prefs.set_value("ui", L.KEY, id)
	prefs.save(L._prefs_path())
	_redraw(get_tree().root)
	_show_current()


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
	# 消えた文の片づけは、どの言語でも毎回する（日本語以外のときに _texts がふくらみ続けないように）
	var ja := String(L.current) == "ja"      # 英語のまま、を字の種類で見分けられるのは日本語だけ
	var keep: Array = []
	var looked := 0
	var wrote := false
	for w: WeakRef in _texts:
		var n: Object = w.get_ref()
		if n == null:
			continue
		keep.append(w)
		if not ja or looked >= 400 or not (n as CanvasItem).is_visible_in_tree():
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
		print("%s test: %s game font has %s: %s" % [TAG, id, _langs[id]["probe"], _native.get(id)])
		_use(id)
		TranslationServer.set_locale("en")     # ゲームの起動処理と同じことをして、戻るか見る
		await get_tree().process_frame
		for s: String in ["SINGLE PLAYER", "MULTIPLAYER", "OUT OF RANGE", "Took 4 men", "hotkeys is now a big button right at the top of options, in the main menu and in the pause menu", "West", "Tickets", "75 EACH", "FPV  MOVING TO POST",
				"Winter · 1.5 km · 1 city · 4 towns · 1 river.", "Desert · 2.8 km · 2 cities · 1 industrial town · 5 towns · no river", "3 of our men were taken at SOSYNKA."]:
			print("%s test: %s -> %s" % [TAG, s, tr(s)])
		for s: String in ["OUT OF RANGE", "TUTORIAL  3 / 9", "NORTH · 4 KM · 1 CITY · 2 TOWNS · 0 RIVERS"]:
			print("%s test: say %s -> %s" % [TAG, s, Dossier.say(s)])
		print("%s test: fonts kept after %s: %s" % [TAG, id, ", ".join(PackedStringArray(_fonts.keys().filter(func(k: String) -> bool: return _fonts[k] != null)))])
	if MS == null:
		print("%s test: menu style MISSING, picker off" % TAG)
		return
	var row: Control = load("res://scripts/ui/language_row.gd").line(MS.heading("Options"), [], func(_b: Variant) -> void: pass)
	add_child(row)
	await get_tree().process_frame
	await get_tree().process_frame
	var p := row.get_node_or_null("PlusLanguage") as Button
	var widths := PackedStringArray()
	for c in row.get_children():
		if (c as Control).visible:
			widths.append("%s:%d" % [c.name, (c as Control).get_combined_minimum_size().x])
	print("%s test: language row width %d | %s | picker %s" % [TAG, row.get_combined_minimum_size().x, " ".join(widths), p.text if p != null else "MISSING"])
	if p != null:
		_open_list(p)
		await get_tree().process_frame
		var names := PackedStringArray()
		for b in _list_items:
			names.append(b.text)
		print("%s test: language list (%d): %s" % [TAG, names.size(), ", ".join(names)])
		if _list != null:
			var r := (_list.get_child(0) as Control).get_global_rect()
			print("%s test: list rect %s in %s" % [TAG, r, _list.get_rect()])
		# キーが一覧で止まり、ゲームのメニューに漏れないか（上下は端で回る、Esc で閉じる）
		var steps := PackedStringArray()
		for key: Key in [KEY_S, KEY_DOWN, KEY_W, KEY_UP, KEY_UP, KEY_A]:
			_press(key)
			await get_tree().process_frame
			var f := get_viewport().gui_get_focus_owner()
			steps.append("%s>%s" % [OS.get_keycode_string(key), (f as Button).text if f is Button else "?"])
		_press(KEY_ESCAPE)
		await get_tree().process_frame
		print("%s test: list keys %s | closed by Esc: %s | focus back on picker: %s" % [TAG, " ".join(steps), _list == null, p.has_focus()])
		var keep := FileAccess.get_file_as_string(L._prefs_path())   # 選ぶと設定に書かれるので、あとで元に戻す
		for id: String in ["en", "ja", "zh_CN", "th"]:      # ゲームの言語と足した言語を行き来する
			_choose(id, p.get_meta("game"))
			await get_tree().process_frame
			print("%s test: chose %s -> current %s, picker %s, fonts kept %s" % [TAG, id, L.current, p.text,
					", ".join(PackedStringArray(_fonts.keys().filter(func(k: String) -> bool: return _fonts[k] != null)))])
		_open_list(p)
		await get_tree().process_frame
		p.visible = false                       # 設定の画面を閉じたときと同じ
		await get_tree().process_frame
		print("%s test: list closed when picker hidden: %s" % [TAG, _list == null])
		if keep != "":
			var f := FileAccess.open(L._prefs_path(), FileAccess.WRITE)
			f.store_string(keep)
			f.close()
	row.queue_free()
	_selftest_captions()
	for part in _parts:
		_use("ja")
		var got: Array = await part.call(&"selftest")
		for line: Variant in got:
			print("%s test: %s: %s" % [TAG, part.name, line])
	_selftest_lines()
	if OS.get_environment("DEFILADE_PLUS_REPORT_URL") != "":
		await _selftest_report()
	for i in 40:
		await get_tree().process_frame
	print("%s test: done" % TAG)


# DEFILADE_PLUS_LINES=<JSON の配列> の文を本物の引き方で訳し、user://plus/lines_<言語>.json に書く
func _selftest_lines() -> void:
	var p := OS.get_environment("DEFILADE_PLUS_LINES")
	if p == "":
		return
	var lines: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if not (lines is Array):
		print("%s test: lines could not be read" % TAG)
		return
	for id: String in _langs:
		_use(id)
		var out := {}
		for s: String in lines:
			out[s] = Dossier.say(s)
		var f := FileAccess.open("user://plus/lines_%s.json" % id, FileAccess.WRITE)
		f.store_string(JSON.stringify(out))
		f.close()
		for part: Variant in _parts:
			if part is Object and (part as Object).has_method("facts"):      # レポートの部品を通した形
				for s: String in lines:
					out[s] = part.call("line", s)
				f = FileAccess.open("user://plus/lines_%s_report.json" % id, FileAccess.WRITE)
				f.store_string(JSON.stringify(out))
				f.close()
	print("%s test: %d lines in %d languages written" % [TAG, (lines as Array).size(), _langs.size()])


# 教官の字幕: 全部のセリフとヒントが、どの言語でも訳になり、1行に入り、字が出せるか
func _selftest_captions() -> void:
	var v: Node = load(Captions.VOICE).new()
	v.name = "Voice"
	add_child(v)                     # ここで _on_node が Captions を足す
	var c := get_node_or_null("PlusCaptions") as Captions
	if c == null:
		print("%s test: captions MISSING" % TAG)
		return
	var say := {}
	var all: Dictionary = c.lines.get_script_constant_map()["LINES"]
	for k: String in all:
		say[k] = all[k]
	for tp: Array in load("res://scripts/ui/loading_tips.gd").get_script_constant_map()["TIPS"]:
		say["TIP%d" % say.size()] = tp[0]
	for id: String in _langs:
		_use(id)
		var f: Font = c.lines.cap_font()
		var bad := PackedStringArray()
		var widest := 0.0
		var longest := 0.0
		var most_lines := 0
		for k: String in say:
			v.play_text(k, String(say[k]))
			c._process(0.0)
			var ws: Array = v.words
			var got := "".join(PackedStringArray(ws.map(func(w: Dictionary) -> String: return String(w["w"]))))
			if got.replace(" ", "") != Dossier.say(String(say[k])).replace(" ", "") or got.replace(" ", "") == String(say[k]).replace(" ", ""):
				bad.append(k)
			if not _can_draw(f, got):
				bad.append(k + ":glyph")
			longest = maxf(longest, float(v.duration))
			most_lines = maxi(most_lines, (v.chunks as Array).size())
			for ch: Array in v.chunks:
				var t := " ".join(PackedStringArray(ch.map(func(i: int) -> String: return String(ws[i]["w"]))))
				var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
				widest = maxf(widest, w)
				if w > 720.0:
					bad.append("%s:%d" % [k, w])
		print("%s test: captions %s %d lines, widest %d px, longest %.1f s in %d parts, bad: %s" % [TAG, id, say.size(), widest, longest, most_lines, ", ".join(bad) if not bad.is_empty() else "none"])
		for k: String in ["T02", "K02"]:
			v.play_text(k, String(say[k]))
			c._process(0.0)
			print("%s test: captions %s %s = %s" % [TAG, id, k, " / ".join(PackedStringArray((v.chunks as Array).map(func(ch: Array) -> String: return " ".join(PackedStringArray(ch.map(func(i: int) -> String: return String(v.words[i]["w"])))))))])
	c.free()
	v.free()


# 確認画面・切り替え・記録の読み取りの起動テスト（DEFILADE_PLUS_REPORT_URL と DEFILADE_PLUS_REPORT_LOGS を渡したとき）
func _selftest_report() -> void:
	var r := get_node_or_null("PlusReport")
	if r == null or r.get("_words").is_empty():
		print("%s test: report MISSING" % TAG)
		return
	r.set("logs", OS.get_environment("DEFILADE_PLUS_REPORT_LOGS"))
	r.set("_started", INF)
	var view := get_viewport().get_visible_rect().size
	print("%s test: report asks in [%s], Windows is %s" % [TAG, r.ask_lang(), OS.get_locale()])
	var locs := PackedStringArray()
	for loc: String in ["ja_JP", "en_US", "zh_CN", "zh_SG", "zh_TW", "zh_HK", "pt_BR", "pt_PT", "de_AT", "uk_UA", "nl_NL"]:
		locs.append("%s>%s" % [loc, r.ask_lang(loc)])
	print("%s test: report ask languages %s" % [TAG, " ".join(locs)])
	L.use("zh_CN")                          # ゲームの表示が別の言語のまま、それぞれの言語で聞く
	var zh := own_font("zh_CN") as FontVariation
	print("%s test: report zh_CN weights %s" % [TAG, zh.base_font.get_supported_variation_list() if zh != null else "none"])
	for id: String in ["en", "zh_CN"] + _langs.keys():
		if not r.open_ask(id):
			print("%s test: report %s ask FAILED" % [TAG, id])
			continue
		await get_tree().process_frame
		await get_tree().process_frame
		var panel := (r.get("_ask") as Node).find_children("*", "PanelContainer", true, false)[0] as Control
		var labs := (r.get("_ask") as Node).find_children("*", "Label", true, false)
		var miss := ""
		for l: Label in labs:
			var f := l.get_theme_font("font")
			for c in l.text:
				if c != "\n" and not f.has_char(c.unicode_at(0)) and not miss.contains(c):
					miss += c
		var opt := MS.option_row(String(r.get("_words")[id]["row"]) + "  WWWWW-WWWWW", "OFF", 400.0) as Button
		add_child(opt)
		print("%s test: report %s panel %s in %s fits %s | row %d of 400 | no glyph [%s] | focus on no: %s" % [TAG, id, panel.size, view,
				panel.size.x <= view.x and panel.size.y <= view.y, opt.get_minimum_size().x, miss, r.get("_btns")[1].has_focus()])
		opt.queue_free()
		_press(KEY_ESCAPE)
		await get_tree().process_frame
		print("%s test: report %s closed %s answer [%s]" % [TAG, id, r.get("_ask") == null, r.answer()])
	await r.check()                         # 断ったまま: 何も送らないはず
	print("%s test: report checked while off" % TAG)
	r.set("_started", FileAccess.get_modified_time(String(r.get("logs")).path_join(r.newest(r.names()))) - 1.0)      # いちばん新しい記録を、今回の起動の分とみなす
	r.open_ask()
	await get_tree().process_frame
	await get_tree().process_frame
	_press(KEY_LEFT)
	_press(KEY_ENTER)
	print("%s test: report left+enter answer [%s] seen [%s]" % [TAG, r.answer(), r.get("_cfg").get_value("report", "seen", "")])
	r.set("_started", INF)
	var c1: String = r.code()
	r.set_answer(false)
	var c2: String = r.code()
	r.set_answer(true)
	var c3: String = r.code()
	print("%s test: report turned on in options seen [%s]" % [TAG, r.get("_cfg").get_value("report", "seen", "")])
	print("%s test: report code [%s] off [%s] new [%s] kept %s" % [TAG, c1, c2, c3, c3 == r.code() and c3 != c1])
	for f: String in r.names():             # 記録を1つずつ「前回の起動」にして調べる
		r.get("_cfg").set_value("report", "seen", f.left(-5))
		r.set("_own", "")
		r.set("logs", OS.get_environment("DEFILADE_PLUS_REPORT_LOGS").path_join(f.get_basename()))
		print("%s test: report -- %s" % [TAG, f])
		await r.check()
		print("%s test: report seen [%s] count %s" % [TAG, r.get("_cfg").get_value("report", "seen", ""), r.get("_cfg").get_value("report", "count", 0)])
	# 数えない / 初めて / もう数えた / 新しい版。本物の受付では、うその人数が入るので試さない
	for v: String in (["0.0", "9.9.8", "9.9.8", "9.9.9"] if String(r.get("url")).begins_with("http://127.0.0.1:") else ["0.0"]):
		await r.count(v)
		print("%s test: report count %s -> [%s]" % [TAG, v, r.get("_cfg").get_value("count", "mod", "")])
	var link := load("res://scripts/core/steam_link.gd") as GDScript
	var was: Variant = link.get("i")
	var fake: Node = link.new()
	fake.set("my_name", "Y・ω・Y")
	link.set("i", fake)
	print("%s test: report scrub [%s]" % [TAG, r.scrub("ERROR Y・ω・Y and y・Ω・y left")])
	link.set("i", was)
	fake.free()
	# つながらないときは次の起動でもう一度、断られたら送り直さない
	for u: String in ["http://127.0.0.1:9/v1/report", OS.get_environment("DEFILADE_PLUS_REPORT_URL") + "/none"]:
		r.set("url", u)
		r.get("_cfg").set_value("report", "count", 0)
		r.get("_cfg").set_value("report", "seen", "play_2026-01-06")
		r.set("logs", OS.get_environment("DEFILADE_PLUS_REPORT_LOGS").path_join("play_2026-01-06_crash"))
		await r.check()
		print("%s test: report to %s seen [%s] count %s" % [TAG, u, r.get("_cfg").get_value("report", "seen", ""), r.get("_cfg").get_value("report", "count", 0)])
	await _selftest_crash(r, view)
	# 本物のメニューに切り替えの行を足す
	var menu: Node = null
	for i in 600:
		for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
			var s := n.get_script() as Script
			if s != null and s.resource_path.ends_with("/ui/tester_menu.gd") and n.get("_reports_btn") != null:
				menu = n
		if menu != null:
			break
		await get_tree().process_frame
	if menu == null:
		print("%s test: report row: no menu in this run" % TAG)
	else:
		_use("ja")
		r._add_row(menu)
		var row: Button = r.get("_row")
		var all: Array = menu.call("_collect_buttons", menu.get("_options_page"))
		var game: Button = menu.get("_reports_btn")
		print("%s test: report row [%s] [%s] below game's: %s, next in keys: %s, width %d / %d" % [TAG, row.text, (row.get_meta("value") as Label).text,
				row.get_index() == game.get_index() + 1, all.find(row) == all.find(game) + 1, row.get_combined_minimum_size().x, game.get_combined_minimum_size().x])
		row.pressed.emit()
		print("%s test: report row pressed -> %s [%s]" % [TAG, r.answer(), (row.get_meta("value") as Label).text])
		_use("ru")
		await get_tree().process_frame
		await get_tree().process_frame
		print("%s test: report row after ru [%s]" % [TAG, row.text])
	print("%s test: report done" % TAG)
	get_tree().quit()


func _press(key: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = key
		e.physical_keycode = key
		e.pressed = down
		get_viewport().push_input(e)


class FakeMenu extends Node:
	signal graphics_changed(p: int)
	var graphics_preset := 7
	func set_graphics_preset(p: int) -> void:
		graphics_preset = p


# 前回が途中で終わっていたときの画面
func _selftest_crash(r: Node, view: Vector2) -> void:
	var c: ConfigFile = r.get("_cfg")
	var logs := OS.get_environment("DEFILADE_PLUS_REPORT_LOGS")
	r.set("url", OS.get_environment("DEFILADE_PLUS_REPORT_URL"))
	for id: String in ["en", "zh_CN"] + _langs.keys():
		var w: Dictionary = r.get("_words")[id]
		for kind: Array in [["crash", ["once", "no", "never"]], ["tip", ["lower", "keep"]]]:
			r._open(id, w[kind[0] + "_title"], w[kind[0] + "_body"], (kind[1] as Array).map(func(k: String) -> String: return w[k]))
			await get_tree().process_frame
			await get_tree().process_frame
			var panel := (r.get("_ask") as Node).find_children("*", "PanelContainer", true, false)[0] as Control
			var miss := ""
			for l: Control in (r.get("_ask") as Node).find_children("*", "Label", true, false) + r.get("_btns"):
				for ch in String(l.get("text")):
					if ch != "\n" and not l.get_theme_font("font").has_char(ch.unicode_at(0)):
						miss += ch
			var btns: Array = r.get("_btns")
			print("%s test: crash %s %s panel %s fits %s | rows %d | no glyph [%s] | focus on 2nd: %s" % [TAG, id, kind[0], panel.size,
					panel.size.x <= view.x and panel.size.y <= view.y, 1 if btns[0].position.y == btns[-1].position.y else 2, miss, btns[1].has_focus()])
			_press(KEY_ESCAPE)
			await get_tree().process_frame
	# [名前, 答え, 記録, EXTREME か, 押すキー（画面ごと）, _crash_done を戻すか]
	var cases := [
		["off + crash: send once, then lower", "no", "play_2026-01-06_crash", 7, [[KEY_LEFT, KEY_ENTER], [KEY_LEFT, KEY_ENTER]]],
		["same record again", "", "play_2026-01-06_crash", 7, []],
		["off + unclean: don't send, keep", "no", "play_2026-01-05_unclean", 7, [[KEY_ENTER], [KEY_ENTER]]],
		["off + unclean, tip off", "", "play_2026-01-05_unclean", 7, [[KEY_ESCAPE]]],
		["off + never ask", "", "play_2026-01-06_crash", 4, [[KEY_RIGHT, KEY_ENTER]]],
		["off + after never ask", "", "play_2026-01-05_unclean", 4, []],
		["on + crash, HIGH", "yes", "play_2026-01-06_crash", 4, []],
		["on + crash, EXTREME", "yes", "play_2026-01-06_crash", 7, [[KEY_LEFT, KEY_ENTER]]],
		["off + clean", "no", "play_2026-01-01_clean", 7, []],
	]
	for k: Array in cases:
		if k[1] != "":
			c.clear()
			c.set_value("report", "answer", k[1])
		if k[0] != "same record again":
			c.set_value("crash", "seen", "")
		r.set("_crash_done", false)
		r.set("_said_no", false)
		r.set("_started", INF)
		r.set("logs", logs.path_join(k[2]))
		var m := FakeMenu.new()
		m.graphics_preset = k[3]
		add_child(m)
		var got: Array[int] = []
		m.graphics_changed.connect(func(p: int) -> void: got.append(p))
		r.after_crash(m, "ja")
		var shown := PackedStringArray()
		for keys: Array in k[4] + [[]]:
			await get_tree().process_frame
			await get_tree().process_frame
			if not is_instance_valid(r.get("_ask")):
				break
			shown.append(((r.get("_ask") as Node).find_children("*", "Label", true, false)[0] as Label).text)
			for key: Key in keys:
				_press(key)
		await get_tree().create_timer(0.5).timeout
		print("%s test: crash case (%s) screens %d of %d %s | emitted %s | ask %s tip %s | open %s" % [TAG, k[0], shown.size(), (k[4] as Array).size(), shown, got,
				c.get_value("crash", "ask", true), c.get_value("crash", "tip", true), is_instance_valid(r.get("_ask"))])
		m.queue_free()
	r.set("_video", -64)
	r.note_video()
	print("%s test: crash presets EXTREME %d ULTRA %d, method %s" % [TAG, r._preset("EXTREME"), r._preset("ULTRA"), RenderingServer.get_current_rendering_method()])
	c.clear()
	c.set_value("report", "answer", "yes")
