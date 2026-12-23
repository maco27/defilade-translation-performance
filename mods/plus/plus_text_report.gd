extends Node
# 試合後レポート（ui/after_action.gd と、中の地図 aar_map.gd・付箋の板 aar_board.gd）の、訳を引かずに描かれる文を訳す。
# 画面が作られるとき（node_added = _ready の前）に、小さなメソッドだけを上書きした子スクリプトへ差し替える。
# 子スクリプトは下の PARTS から、レポートを初めて開いたときに組み立てる。ゲームの更新で合わなくなった部品だけを外せるように、文字列で持つ。
# 元のデータ（AfterAction._story。ホストが参加者へ送る）は英語のまま触らない。表示用の写しと、描くときの文だけを変える。

const TAG := "[plus_text_report]"
const SHEET := "res://scripts/ui/after_action.gd"
const MAP := "res://scripts/ui/aar_map.gd"
const BOARD := "res://scripts/ui/aar_board.gd"
const HAND := "res://scripts/ui/hand_font.gd"
const MENU := "res://scripts/ui/menu_style.gd"
const DOT := "   ·   "
const FULL_STOPS := "。！？"
# 文を細かく分けて訳したときの、つなぎの記号（書いていない言語は英語と同じ）
const MARKS := {
	"ja": {"; ": "；", ": ": "：", ", ": "、", ".": "。", "!": "！", "?": "？"},
	"zh_TW": {"; ": "；", ": ": "：", ", ": "，", ".": "。", "!": "！", "?": "？"},
}

const HEADS := {
	SHEET: """
var _plus = null
var _plus_raw := false
var _plus_mute := false
var _plus_w := 0.0
var _plus_n := 5
""",
	MAP: """
var _plus = null
""",
	BOARD: """
var _plus = null
var _plus_notes := {}
""",
}

# 見出しと本文。_arrive は文の長さで次へ進む時間を決めるので、そこでは英文のまま渡す
const TEXTS := """
func _head(b: Dictionary) -> String:
	return _plus.head(super(b))


func _line(b: Dictionary) -> String:
	var s: String = super(b)
	if _plus_raw:
		return s
	s = _plus.line(s)
	return s if _plus_w <= 0.0 else _plus.trim(s, MenuStyle.font(450, 17, 0.0), 17, _plus_w, _plus_n)


func _arrive(i: int) -> void:
	_plus_raw = true
	super(i)
	_plus_raw = false
"""

# 地図の名前、階級、あだ名は、表示用の写しに入れる
const DATA := """
var _plus_en := {}


func _set_data(d: Dictionary) -> void:
	_plus_en = d
	super(_plus.report(d))


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and not _plus_en.is_empty():
		_plus_relang.call_deferred()


func _plus_relang() -> void:
	var now: Dictionary = _plus.report(_plus_en)
	data["map"] = now.get("map", "")
	data["men"] = now.get("men", {})
	_face.queue_redraw()
	_over.queue_redraw()
	_map.refresh()
"""

const FACTS := """
func _facts() -> String:
	return _plus.facts(super())
"""

const UNITS := """
func _squad_of(m: Dictionary) -> String:
	var s: String = super(m)
	return s if _plus_raw else _plus.say(s)


func _unit_words(m: Dictionary) -> String:
	_plus_raw = true
	var s: String = super(m)
	_plus_raw = false
	return _plus.parts(s)
"""

# 右の列。「だれの将軍か」と「その時の主攻」はコードに直に書かれているので、元の描画では出ないようにして、同じ場所に描く
const COLUMN := """
func _effort_at(i: int) -> String:
	return "" if _plus_mute else super(i)


func _draw_column(c: Control) -> void:
	if not _plus.on():
		super(c)
		return
	var col: Rect2 = _r.get("col", Rect2())
	var photo: bool = _card_photo != null and _card_photo.visible
	var w: float = col.size.x - (PHOTO.x + 34.0 if photo else 8.0)
	var beats: Array = _beats()
	var b: Dictionary = {}
	if page == 2 and _beat >= 0 and _beat < beats.size():
		b = beats[_beat]
	var team := int(b.get("team", -1))
	if team >= 0:
		b["team"] = -1
	_plus_mute = true
	_plus_w = w
	_plus_n = 4 if page == 2 else 5
	super(c)
	_plus_mute = false
	_plus_w = 0.0
	if team >= 0:
		b["team"] = team
	if b.is_empty():
		return
	var k := clampf(_beat_k * 1.8, 0.0, 1.0)
	var kick: Font = MenuStyle.font(700, 14, 3.0)
	if team >= 0:
		var g: Dictionary = (data.get("generals", {}) as Dictionary).get(team, {})
		var sides: Array = data.get("sides", [])
		var f := int((sides[team] as Dictionary).get("f", 0)) if team < sides.size() else team
		var who: String = _plus.who(String(SIDE_WORD[clampi(f, 0, 2)]), bool(g.get("analyst", false)), String(g.get("doctrine", "")))
		c.draw_string(kick, col.position + Vector2(108, 23), _plus.fit(who, kick, 12, col.size.x - 110.0), HORIZONTAL_ALIGNMENT_LEFT,
			-1, 12, Color(BOARD.MARKER_OURS if team == me else BOARD.MARKER_THEIRS, 0.85 * k))
	if String(b.get("k", "")) != "gen":
		return
	var eff: String = _effort_at(int(b.get("note", -1)))
	if eff != "":
		var small: Font = MenuStyle.font(560, 14, 0.0)
		c.draw_string(kick, col.position + Vector2(0, 214), _plus.say("HIS MAIN EFFORT THEN"), HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
			Color(INK.INK, 0.5 * k))
		c.draw_string(small, col.position + Vector2(0, 232), _plus.fit(_plus.line(eff), small, 14, w), HORIZONTAL_ALIGNMENT_LEFT, -1, 14,
			Color(INK.INK, 0.75 * k))
"""

# THE MEN のページ。写真の下の文は描く関数の中で作られるので、写真の一覧を空にして元の描画に飛ばさせ、ここで描く。
# 戦死者の一覧は元の描画のまま。「and 5 more」が出るほど多いときだけ、元の一覧を画面の外へやって描き直す
const MEN := """
func _draw_men(c: Control) -> void:
	if not _plus.on():
		super(c)
		return
	var r: Rect2 = _r.get("men", Rect2())
	var top := r.position.y + 30.0 + PHOTO_MEN.y
	var low := _plus_under_photos(c, top)
	var had: Variant = _r.get("roll_y")
	var y0 := maxf(float(_r.get("roll_y", r.position.y + 380.0)), low + 34.0)
	var fallen: Array = data.get("fallen", [])
	var roll: Array = fallen[me] if me < fallen.size() else []
	var rows := maxi(1, int((r.end.y - y0 - 22.0) / 19.0))
	var over := roll.size() > rows * 4
	var photos: Array = _men_photos
	_men_photos = []
	_r["roll_y"] = 100000.0 if over else y0
	super(c)
	_men_photos = photos
	if had == null:
		_r.erase("roll_y")
	else:
		_r["roll_y"] = had
	var tx := float(_r.get("theirs_x", r.end.x))
	if tx < r.end.x and low > top:
		c.draw_line(Vector2(tx - 22.0, top + 6.0), Vector2(tx - 22.0, low + 6.0), Color(INK.INK, 0.2), 1.0)
	if over:
		_plus_roll(c, r, y0, rows, roll)


func _plus_put(c: Control, f: Font, at: Vector2, s: String, w: float, px: int, most: int, col: Color) -> float:
	s = _plus.fold(s, f, px, w, most)
	c.draw_multiline_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, w, px, most, col)
	return f.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, w, px, most).y


func _plus_under_photos(c: Control, top: float) -> float:
	var ink: Color = INK.INK
	var name_f: Font = MenuStyle.font(700, 16, 0.0)
	var unit_f: Font = MenuStyle.font(640, 14, 1.5)
	var body_f: Font = MenuStyle.font(450, 14, 0.0)
	var men: Dictionary = data.get("men", {})
	var w := PHOTO_MEN.x + 26.0
	var low := top
	for p: Control in _men_photos:
		if not p.visible:
			continue
		var rid := int(p.get("rid"))
		var m: Dictionary = men.get(rid, {})
		var team := int(m.get("team", 0))
		var at := p.position + Vector2(-4.0, PHOTO_MEN.y + 26.0)
		var words := PackedStringArray([m.get("rank_s", ""), String(m.get("first", "")).get_slice(" ", 0).capitalize(),
			String(m.get("last", "")).capitalize()])
		at.y += maxf(_plus_put(c, name_f, at, " ".join(words).strip_edges(), w, 15, 2, ink if team == me else INK.RED) - 2.0, 18.0)
		if String(m.get("nick", "")) != "":
			_plus_put(c, body_f, at, _plus.quoted(String(m["nick"])), w, 13, 1, Color(ink, 0.7))
			at.y += 17.0
		var grade := int(m.get("grade", 0))
		var iw: float = INK.insignia(c, at + Vector2(8.0, -4.0), int(m.get("f", 0)), int(m.get("trade", 0)), grade,
			Color(ink, 0.82), 16.0, rid)
		var in_x := iw + 10.0 if iw > 0.0 else 0.0
		var full: String = _plus.say(String(STORY.rank_words(m, grade)).to_upper())
		c.draw_string(unit_f, at + Vector2(in_x, 0), _plus.fit(full, unit_f, 10, w - in_x), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(ink, 0.78))
		at.y += 21.0
		c.draw_string(unit_f, at, _plus.fit(_unit_words(m), unit_f, 10, w), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(ink, 0.6))
		at.y += 19.0
		for l: String in STORY.promo_lines(m, me, data, Callable(_map, &"grid_ref")):
			at.y += maxf(_plus_put(c, body_f, at, _plus.trim(_plus.line(l), body_f, 13, w, 3), w, 13, 3, Color(_side_ink(team), 0.95)) + 1.0, 17.0)
		for l: String in STORY.lines_of(m):
			at.y += maxf(_plus_put(c, body_f, at, _plus.trim(_plus.line(l), body_f, 13, w, 2), w, 13, 2, Color(ink, 0.88)) + 1.0, 17.0)
		low = maxf(low, at.y)
	return low


func _plus_roll(c: Control, r: Rect2, y0: float, rows: int, roll: Array) -> void:
	var ink: Color = INK.INK
	var body_f: Font = MenuStyle.font(450, 14, 0.0)
	var unit_f: Font = MenuStyle.font(640, 14, 1.5)
	var men: Dictionary = data.get("men", {})
	var theirs := 0
	for i in (data.get("fallen", []) as Array).size():
		theirs += (data["fallen"][i] as Array).size() if i != me else 0
	c.draw_line(Vector2(r.position.x, y0 - 22.0), Vector2(r.end.x, y0 - 22.0), Color(ink, 0.22), 1.0)
	c.draw_string(MenuStyle.font(700, 14, 3.0), Vector2(r.position.x, y0),
		_plus.say("THE FALLEN   ·   %d OF OURS   ·   %d OF THEIRS" % [roll.size(), theirs]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(ink, 0.62))
	var w := r.size.x / 4.0
	var last := rows * 4 - 1
	for i in rows * 4:
		var at := Vector2(r.position.x + w * floorf(float(i) / float(rows)), y0 + 28.0 + 19.0 * float(i % rows))
		if i == last:
			c.draw_string(body_f, at, _plus.say("and %d more" % (roll.size() - last)), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(ink, 0.6))
			return
		var m: Dictionary = men.get(int(roll[i]), {})
		c.draw_string(body_f, at, String(m.get("short", "")), HORIZONTAL_ALIGNMENT_LEFT, w * 0.55, 13, Color(ink, 0.9))
		var tail := _squad_of(m)
		if float(m.get("died", -1.0)) >= 0.0:
			tail += ("   " if tail != "" else "") + String(STORY.clock(float(m["died"])))
		c.draw_string(unit_f, at + Vector2(w * 0.56, 0), tail, HORIZONTAL_ALIGNMENT_LEFT, w * 0.42, 10, Color(ink, 0.55))
"""

# 地図の右下の印の説明（FELL / PROMOTED）。字は消せないので、紙の色の札をのせて書き直す
const KEY := """
func _furniture(c: Control) -> void:
	super(c)
	var fell: String = _plus.say("FELL")
	var up: String = _plus.say("PROMOTED")
	if fell == "FELL" and up == "PROMOTED":
		return
	var ink: Color = INK.INK
	var f: Font = MenuStyle.font(600, 14, 1.0)
	var second := maxf(62.0, 27.0 + f.get_string_size(fell, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x)
	var need := second + 10.0 + f.get_string_size(up, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var at := Vector2(minf(size.x - 150.0, size.x - 14.0 - need), size.y - 18.0)
	var plate := Rect2(at.x - 6.0, size.y - 32.0, size.x - 8.0 - (at.x - 6.0), 23.0)
	c.draw_rect(plate, INK.PAPER, true)
	c.draw_rect(plate, Color(ink, 0.45), false, 0.7)
	INK.cross(c, at + Vector2(4.0, -4.0), 3.6, Color(ink, 0.8), 1.3)
	c.draw_string(f, at + Vector2(13.0, 0.0), fell, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(ink, 0.75))
	chevron(c, at + Vector2(second, -5.0), 4.6, Color(ink, 0.8))
	c.draw_string(f, at + Vector2(second + 10.0, 0.0), up, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(ink, 0.75))
"""

# 付箋とカード。訳した写しを1度作って使い回す
const NOTES := """
func _sticky(n: Dictionary, i: int, tl: Vector2, age: float, fade: float, on: bool) -> void:
	super(_plus_note(n, i), i, tl, age, fade, on)


func _plus_note(n: Dictionary, i: int) -> Dictionary:
	if not _plus.on():
		return n
	var id: String = _plus.tag()
	var was: Array = _plus_notes.get(i, [])
	if was.size() == 3 and is_same(was[0], n) and String(was[1]) == id:
		return was[2]
	var out := n.duplicate()
	var top: String = _plus.caps(String(n.get("head", "")))
	if bool(n.get("analyst", false)):
		top = _plus.fit(top, HAND.hand(700), CARD_HEAD_PX, NOTE.x - 52.0)
	out["head"] = top
	out["body"] = _plus.line(String(n.get("body", "")))
	_plus_notes[i] = [n, id, out]
	return out
"""

# 元の _fit は「. 」と空白でしか切れず、空白の無い言語では「…」だけになる
const FIT := """
func _fit(text: String, f: Font, w: float, sz: int, room: float) -> String:
	var out: String = super(text, f, w, sz, room)
	if out == text or not _plus.on():
		return out
	return _plus.cut(text, out, "%d|%d" % [sz, int(room)], func(t: String) -> bool: return _fits(t, f, w, sz, room))
"""

# 差し替えるスクリプト -> 部品（名前, 上書きする関数と引数の数, 使う変数, 使う定数, コード）
const PARTS := {
	SHEET: [
		["text", {"_head": 1, "_line": 1, "_arrive": 1}, [], [], TEXTS],
		["map name and ranks", {"_set_data": 1}, ["data", "_face", "_over", "_map"], [], DATA],
		["facts", {"_facts": 0}, [], [], FACTS],
		["units", {"_squad_of": 1, "_unit_words": 1}, [], [], UNITS],
		["column", {"_draw_column": 1, "_effort_at": 1, "_beats": 0}, ["_r", "page", "me", "data", "_beat", "_beat_k", "_card_photo"],
			["SIDE_WORD", "PHOTO", "INK", "BOARD"], COLUMN],
		["the men", {"_draw_men": 1, "_unit_words": 1, "_squad_of": 1, "_side_ink": 1}, ["_r", "me", "data", "_men_photos", "_map"],
			["PHOTO_MEN", "INK", "STORY"], MEN],
	],
	MAP: [["map key", {"_furniture": 1, "chevron": 4}, [], ["INK"], KEY]],
	BOARD: [
		["notes", {"_sticky": 6}, [], ["HAND", "NOTE", "CARD_HEAD_PX"], NOTES],
		["note length", {"_fit": 5, "_fits": 5}, [], [], FIT],
	],
}

var L: GDScript
var _made := {}                    # 元のスクリプト -> 組み立てた子スクリプト（作れなければ null）
var _in := {}                      # 元のスクリプト -> 入った部品の名前
var _own: Array[String] = []       # ゲームに元からある言語（ここでは何もしない）
var _tag := ""
var _lines := {}                   # 英文 -> 訳した文（言語が変わったら捨てる）
var _cuts := {}
var _hands: Array[Font] = []       # 手書き風の字
var _added: Array[Font] = []       # そこへ足した字
var _cjk := RegEx.create_from_string("[\\x{3000}-\\x{9fff}\\x{ff00}-\\x{ffef}]")
var _date := RegEx.create_from_string("(\\d+)(日|일) (\\d+)(月|월) (\\d+)(年|년)")
var _jitter := RegEx.create_from_string("~\\d+(\\.\\d+)?")
# 名前の前の階級（文の中では訳表が引けない）
var _ranks := RegEx.create_from_string("\\b(?:(?:JR |SR )?SGT|(?:SR )?LT|PVT|PFC|CPL|SSG|EFR|2LT|1LT|CPT|KPT|MAJ|LTC|Recruit|Fighter|Hardened|Veteran|Chief) (?=[A-Z])")
var _force := false                # selftest のあいだだけ


func on_node(n: Node) -> void:
	var s := n.get_script() as Script
	if s == null or not PARTS.has(s.resource_path) or n.is_node_ready() or not on():
		return
	var path := s.resource_path
	if not _made.has(path):
		_made[path] = _build(path, s as GDScript)
	var made: GDScript = _made[path]
	if made == null:
		return
	# set_script は変数を初期値に戻す（板は add_child の前に map を入れられている）ので、控えて戻す
	var keep := {}
	for p: Dictionary in n.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			keep[p["name"]] = n.get(p["name"])
	n.set_script(made)
	for k: String in keep:
		n.set(k, keep[k])
	n.set("_plus", self)
	if path == BOARD:
		_fonts()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_relang.call_deferred()


func _relang() -> void:
	_lines.clear()
	_cuts.clear()
	if not _hands.is_empty():
		_fonts()


# ---- 子スクリプトを組み立てる ----

func _build(path: String, base: GDScript) -> GDScript:
	var use: Array = []
	for p: Array in PARTS[path]:
		var miss := _lacks(base, p[1], p[2], p[3])
		if miss == "":
			use.append(p)
		else:
			_warn(p[0], miss)
	var s := _compile(path, use)
	if s == null and use.size() > 1:           # 1つずつ確かめて、だめな部品だけ外す
		var good: Array = []
		for p: Array in use:
			if _compile(path, [p]) != null:
				good.append(p)
			else:
				_warn(p[0], "does not compile")
		use = good
		s = _compile(path, use)
	elif s == null and not use.is_empty():
		_warn(use[0][0], "does not compile")
	_in[path] = use.map(func(p: Array) -> String: return p[0]) if s != null else []
	return s


func _warn(part: String, why: String) -> void:
	push_warning("%s %s stays in English: the game's code has changed (%s)" % [TAG, part, why])


func _compile(path: String, use: Array) -> GDScript:
	if use.is_empty():
		return null
	var code := "extends \"%s\"\n" % path + String(HEADS[path])
	for p: Array in use:
		code += "\n" + String(p[4])
	# 1回目はゲームのクラス（AfterAction）がまだ読み終わっておらず、必ず1度失敗する。2回目で通るので、1回目のエラーだけ記録に出さない
	var said := Engine.print_error_messages
	Engine.print_error_messages = false
	var s := GDScript.new()
	s.source_code = code
	var ok := s.reload() == OK and s.can_instantiate()
	Engine.print_error_messages = said
	if ok:
		return s
	s = GDScript.new()
	s.source_code = code
	return s if s.reload() == OK and s.can_instantiate() else null


func _lacks(base: GDScript, funcs: Dictionary, vars: Array, consts: Array) -> String:
	var got := {}
	for d: Dictionary in base.get_script_method_list():
		got[String(d["name"])] = (d["args"] as Array).size()
	for f: String in funcs:
		if int(got.get(f, -1)) != int(funcs[f]):
			return f
	var props := {}
	for d: Dictionary in base.get_script_property_list():
		props[String(d["name"])] = true
	for v: String in vars:
		if not props.has(v):
			return v
	var known := base.get_script_constant_map()
	for c: String in consts:
		if not known.has(c):
			return c
	return ""


# 手書き風の字（英字しか無い）に、メニューの字と、その言語の字を足す。言語が変わったら入れ替える
func _fonts() -> void:
	if _hands.is_empty():
		var hand := load(HAND) as GDScript if ResourceLoader.exists(HAND) else null
		var known := hand.get_script_constant_map() if hand != null else {}
		for k: String in ["HAND_PATH", "MARKER_PATH"]:
			var p := String(known.get(k, ""))
			var f := load(p) as Font if p != "" and ResourceLoader.exists(p) else null
			if f != null:
				_hands.append(f)
	var want: Array[Font] = []
	if on():
		var menu := load(MENU) as GDScript if ResourceLoader.exists(MENU) else null
		var mf: Variant = menu.call("font", 600) if menu != null and _lacks_func(menu, "font") == "" else null
		if mf is Font:
			want.append(mf)
		var lf: Variant = L.get("_font")
		if lf is Font:
			want.append(lf)
	for f: Font in _hands:
		var fb: Array[Font] = f.fallbacks.duplicate()
		for x: Font in _added:
			fb.erase(x)
		for x: Font in want:
			if not fb.has(x):
				fb.append(x)
		if fb != f.fallbacks:
			f.fallbacks = fb
	_added = want


func _lacks_func(s: GDScript, want: String) -> String:
	return "" if s.get_script_method_list().any(func(d: Dictionary) -> bool: return d["name"] == want) else want


# ---- 訳す（子スクリプトから呼ばれる） ----

# 足した言語で遊んでいるか
func on() -> bool:
	if _force:
		return true
	if L == null or not Dossier.lang_on:
		return false
	if _own.is_empty():
		_own.append("en")
		for d: Dictionary in L.get_script_constant_map().get("LANGS", []):
			_own.append(String(d.get("id", "")))
	return not _own.has(String(L.get("current")))


func tag() -> String:
	return String(L.get("current")) if on() else ""


func say(s: String) -> String:
	return Dossier.say(s) if s != "" and on() else s


# 「   ·   」でつないだ語を1つずつ
func parts(s: String) -> String:
	var out := PackedStringArray()
	for p: String in s.split(DOT):
		out.append(say(p))
	return DOT.join(out)


# 名前の下の1行（モード · 日付 · 長さ · WEST v EAST）
func facts(s: String) -> String:
	var out := PackedStringArray()
	for p: String in s.split(DOT):
		var t := say(p)
		if t == p and p.contains(" v "):
			t = " v ".join(PackedStringArray(Array(p.split(" v ")).map(say)))
		out.append(_date.sub(t, "$5$6 $3$4 $1$2" if t.contains("년") else "$5$6$3$4$1$2"))   # 日本語と韓国語は年が先
	return DOT.join(out)


# 「WEST'S GENERAL   ·   CREATIVE~0.05」（~ の後ろはゲームが付ける数なので残す）
func who(side: String, analyst: bool, doctrine: String) -> String:
	var out := say("%s'S %s" % [side, "MOVES" if analyst else "GENERAL"])
	if doctrine != "":
		var at := doctrine.find("~")
		var word := doctrine.left(at) if at >= 0 else doctrine
		out += DOT + say(word.to_upper()) + doctrine.substr(word.length())
	return out


# 大文字の見出し（付箋）
func caps(s: String) -> String:
	var t := say(s)
	return s if t != s and _left(s.to_lower(), t.to_lower()) * 2 > _words(s.to_lower()).size() else t


# 見出し。将軍の見出しはゲームが小文字に直しているので、無ければ大文字の形でも引く
func head(s: String) -> String:
	if s == "" or not on():
		return s
	var t := Dossier.say(s)
	if t == s or _left(s, t) > 0:
		var up := s.to_upper()
		var u := caps(up)
		t = u if u != up else _pick(s, [t])
	return s if t == s else _named(t)


# 本文。全文で引き、残る英語があれば文ごと、それでも残れば「: 」「, 」ごとに引いて、英語が一番残らない物を使う
func line(s: String) -> String:
	if s == "" or not on():
		return s
	if _tag != tag() or _lines.size() > 2000:
		_tag = tag()
		_lines.clear()
		_cuts.clear()
	if _lines.has(s):
		return _lines[s]
	var q := s.length() > 2 and s.begins_with("“") and s.ends_with("”")
	var en := _jitter.sub(s.substr(1, s.length() - 2) if q else s, "", true)
	var t := Dossier.say(en)
	if _left(en, t) > 0:
		var ones := _sentences(en)
		if ones.size() <= 1:
			t = _sentence(en)
		else:
			var j := ""
			for one: String in ones:
				j += (" " if j != "" and not FULL_STOPS.contains(j.right(1)) else "") + _sentence(one)
			t = _pick(en, [t, j])
	var out := s
	if t != en:
		t = _named(t)
		out = "“" + t + "”" if q else t
	_lines[s] = out
	return out


func _sentence(en: String) -> String:
	var t := Dossier.say(en)
	return t if _left(en, t) == 0 else _pick(en, [t, _pieces(en)])


func _pieces(en: String) -> String:
	var marks: Dictionary = MARKS.get(tag(), {})
	var end := en.right(1) if ".!?".contains(en.right(1)) else ""
	var core := en.left(en.length() - end.length())
	for sep: String in ["; ", ": ", ", "]:
		if core.contains(sep):
			var out := PackedStringArray()
			for p: String in core.split(sep):
				out.append(_sentence(p))
			return String(marks.get(sep, sep)).join(out) + String(marks.get(end, end))
	return en


# 英語が一番残らない案。半分より多く英語が残るなら、混ざった文より英文のまま
func _pick(en: String, tries: Array) -> String:
	var best := en
	var least := 1 << 30
	for t: String in tries:
		var n := _left(en, t)
		if t != en and n < least:
			best = t
			least = n
	return best if least * 2 <= _words(en).size() else en


# 訳した文に残っている英語の量（英文の3字以上の小文字の語が、そのまま残っている数）
func _left(en: String, t: String) -> int:
	if t == en:
		return 1 << 20 if en.to_upper() != en.to_lower() else 0
	var there := _words(t)
	var n := 0
	for w: String in _words(en):
		n += int(there.has(w))
	return n


# 小文字だけの、3字以上の英語の語。アクセントつきの字は語の一部、漢字やかなは語の切れ目とみなす
static func _words(s: String) -> PackedStringArray:
	var out := PackedStringArray()
	var from := -1
	var plain := true
	for i in s.length() + 1:
		var c := s.unicode_at(i) if i < s.length() else 32
		var small := c >= 97 and c <= 122
		if small or (c >= 65 and c <= 90) or (c >= 192 and c < 8192):
			if from < 0:
				from = i
				plain = true
			plain = plain and small
		elif from >= 0:
			if plain and i - from >= 3:
				out.append(s.substr(from, i - from))
			from = -1
	return out


static func _sentences(en: String) -> PackedStringArray:
	var out := PackedStringArray()
	var from := 0
	for i in en.length():
		if ".!?".contains(en[i]) and i + 1 < en.length() and en[i + 1] == " ":
			out.append(en.substr(from, i + 1 - from).strip_edges())
			from = i + 1
	if en.substr(from).strip_edges() != "":
		out.append(en.substr(from).strip_edges())
	return out


# あだ名
func quoted(nick: String) -> String:
	return "“" + (nick if nick.to_upper() == nick.to_lower() else nick.capitalize()) + "”"


func _rank(s: String) -> String:
	var t := say(s.to_upper())
	if t == s.to_upper():
		return s
	# Recruit のように語で書く階級は、訳も頭だけ大文字
	return t if s == s.to_upper() else t.left(1) + t.substr(1).to_lower()


# 訳した文に残った「SGT Miller」の階級
func _named(t: String) -> String:
	var out := ""
	var at := 0
	for m: RegExMatch in _ranks.search_all(t):
		out += t.substr(at, m.get_start() - at) + _rank(m.get_string().strip_edges()) + " "
		at = m.get_end()
	return out + t.substr(at)


# 「SGT Hayes」の頭の階級だけ訳す
func _ranked(s: String) -> String:
	var words := s.split(" ")
	for n: int in [2, 1]:
		if words.size() > n:
			var r := " ".join(words.slice(0, n))
			if Dossier.lang.has(r.to_upper()):
				return _rank(r) + s.substr(r.length())
	return s


# 表示用の写し。元の d は変えない
func report(d: Dictionary) -> Dictionary:
	var out := d.duplicate()
	if not on():
		return out
	out["map"] = say(String(d.get("map", "")))
	var men := {}
	var from: Dictionary = d.get("men", {})
	for rid: Variant in from:
		var m := (from[rid] as Dictionary).duplicate()
		m["short"] = _ranked(String(m.get("short", "")))
		m["rank_s"] = _rank(String(m.get("rank_s", "")))
		m["nick"] = say(String(m.get("nick", "")))
		men[rid] = m
	out["men"] = men
	return out


# ---- 枠に収める（s は訳したあとの文） ----

func fit(s: String, f: Font, px: int, w: float) -> String:
	return _longest(s, func(t: String) -> bool: return f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= w)


# 全角の「、」「（」を含む文は、Godot の折り返しだと続きが描かれないことがある。日本語や中国語の文は自分で折って改行を入れる
func fold(s: String, f: Font, px: int, w: float, most: int) -> String:
	if s.contains("\n") or _cjk.search(s) == null or f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= w:
		return s
	var out := PackedStringArray()
	var from := 0
	var good := 0
	var i := 1
	while i < s.length():
		if (_cjk.search(s[i]) != null or _cjk.search(s[i - 1]) != null or s[i - 1] == " ") \
				and not "、。，．）」』”！？：；ー・ ".contains(s[i]) and not "（「『“".contains(s[i - 1]):
			good = i
		if f.get_string_size(s.substr(from, i + 1 - from).strip_edges(), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w:
			var cut_at := good if good > from else i
			if most > 0 and out.size() == most - 1:
				break
			out.append(s.substr(from, cut_at - from).strip_edges())
			from = cut_at
			i = maxi(i, from + 1)
			continue
		i += 1
	var tail := s.substr(from).strip_edges()
	if i < s.length():                        # 行が足りない
		while tail.length() > 1 and f.get_string_size(tail + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > w:
			tail = tail.left(tail.length() - 1)
		tail += "…"
	out.append(tail)
	return "\n".join(out)


func trim(s: String, f: Font, px: int, w: float, most: int) -> String:
	if not on():
		return s
	var key := "%s|%d|%d|%d" % [s, px, int(w), most]
	if not _cuts.has(key):
		_cuts[key] = _longest(s, func(t: String) -> bool:
			return f.get_multiline_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, w, px).y \
					<= f.get_multiline_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, w, px, most).y + 0.5)
	return _cuts[key]


# 付箋の本文。out はゲームの切り方の答え
func cut(s: String, out: String, room: String, fits: Callable) -> String:
	var spaced := not (Dossier.is_cjk(s) or out.strip_edges() == "…")
	if spaced:
		return out
	var key := s + "|" + room
	if not _cuts.has(key):
		var whole := ""                    # 入るだけの文を丸ごと。1つも入らなければ途中で切る
		for i in s.length():
			if FULL_STOPS.contains(s[i]):
				if not fits.call(s.left(i + 1)):
					break
				whole = s.left(i + 1)
		_cuts[key] = whole if whole != "" else _longest(s, fits)
	return _cuts[key]


static func _longest(s: String, fits: Callable) -> String:
	if fits.call(s):
		return s
	var lo := 0
	var hi := s.length()
	while hi - lo > 1:
		var mid := floori(float(lo + hi) * 0.5)
		if fits.call(s.left(mid).strip_edges() + "…"):
			lo = mid
		else:
			hi = mid
	return s.left(lo).strip_edges() + "…"


# ---- 起動テスト（画面なし） ----

# 本物のレポートに作り物の試合を入れ、作り物の訳で確かめる。描く所は次のフレームになるので、結果は _selftest_draw が自分で print する
func selftest() -> Array[String]:
	print("[plus_text_report] wrap: ", _selftest_wrap(), " date ", _date.sub("23日 12月 2026年", "$5$6$3$4$1$2"))
	var out: Array[String] = []
	var check := func(what: String, ok: bool, got: Variant = "") -> void:
		out.append(("ok " if ok else "NG ") + what + ("" if ok else " [%s]" % str(got)))
	var was := [Dossier.lang, Dossier.lang_on, L.get("current")]
	_force = true
	L.set("current", "ja")
	Dossier.lang = _test_words()
	Dossier.lang_on = true
	L.call("_compile", Dossier.lang)
	_relang()
	var tree := get_tree()
	var mine := not tree.node_added.is_connected(on_node)
	if mine:
		tree.node_added.connect(on_node)        # plus_main からも呼ばれるが、2度目は何もしない
	var a := (load(SHEET) as GDScript).new() as Node
	add_child(a)
	a.set_process(false)                        # 試合が無いと自分で消えるので止める
	for path: String in PARTS:
		var all: Array = (PARTS[path] as Array).map(func(p: Array) -> String: return p[0])
		check.call("%s parts" % path.get_file(), _in.get(path, []) == all, _in.get(path, "not swapped"))
	if a.get("_plus") != null:
		var d := _test_story()
		var before := var_to_str(d)
		a.call("_set_data", d)
		var gen: Array = a.get("_gen_beats")
		var beat: Dictionary = (d["beats"] as Array)[0]
		check.call("source data unchanged", var_to_str(d) == before)
		check.call("map name", a.get("data")["map"] == "田舎", a.get("data")["map"])
		check.call("rank and name", a.get("data")["men"][1]["short"] == "軍曹 Hayes", a.get("data")["men"][1]["short"])
		check.call("nickname", quoted(a.get("data")["men"][1]["nick"]) == "“狼”", a.get("data")["men"][1]["nick"])
		check.call("facts", a.call("_facts") == "模擬戦   ·   2026年12月23日   ·   18分42秒   ·   西 対 東", a.call("_facts"))
		check.call("unit", a.call("_unit_words", a.get("data")["men"][1]) == "第3分隊   ·   小銃兵", a.call("_unit_words", a.get("data")["men"][1]))
		check.call("headline", a.call("_head", beat) == "戦闘開始", a.call("_head", beat))
		check.call("paragraph by sentence", a.call("_line", beat) == "味方は全滅。誰も来なかった。", a.call("_line", beat))
		check.call("general's headline", a.call("_head", gen[1]) == "主攻", a.call("_head", gen[1]))
		check.call("general's quote by piece", a.call("_line", gen[1]) == "“基地への襲撃：2個分隊、12名。”", a.call("_line", gen[1]))
		check.call("side line", who("WEST", false, "creative~0.05") == "西の将軍   ·   独創型~0.05", who("WEST", false, "creative~0.05"))
		var note: Dictionary = (a.get("_board") as Object).call("_plus_note", d["plans"][0], 0)
		check.call("sticky note", note["head"] == "主攻" and note["body"] == "誰も来なかった。", note)
		check.call("board keeps its map", a.get("_board").get("map") == a.get("_map"))
		check.call("handwriting fonts", _hands.size() == 2 and not _hands[0].fallbacks.is_empty(), _hands.size())
		_force = false
		Dossier.lang_on = false
		check.call("back in English", a.call("_head", beat) == "The start" and a.call("_facts").contains("WEST v EAST"), a.call("_head", beat))
		_force = true
	else:
		check.call("report script swapped", false, _in)
	if mine:
		tree.node_added.disconnect(on_node)
	_force = false
	Dossier.lang = was[0]
	Dossier.lang_on = was[1]
	L.set("current", was[2])
	L.call("_compile", Dossier.lang)
	_relang()
	_selftest_draw(a)
	return out


# 描く関数が途中で止まらないか。止まれば、一時的に変えた変数が戻らないので分かる
func _selftest_wrap() -> String:
	var f: Font = ThemeDB.fallback_font
	var long := "伍長に昇進（06:31、地点Aの近く、2人目を倒した功）。Sgt Miller が続いた。"
	var a := fold(long, f, 13, 120.0, 0)
	var ok := a.replace("\n", "").replace(" ", "") == long.replace(" ", "") and a.contains("\n")
	for l: String in a.split("\n"):
		ok = ok and f.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x <= 120.5
	var b := fold(long, f, 13, 120.0, 2)
	return "%s [%s] [%s]" % ["ok" if ok and b.split("\n").size() == 2 and b.ends_with("…") else "NG", a.replace("\n", "/"), b.replace("\n", "/")]


func _selftest_draw(a: Node) -> void:
	if a.get("_plus") == null:
		a.free()
		return
	for p: int in [0, 2, 1]:
		_force = true
		a.call("_page", p)
		if p == 2:
			a.call("_arrive", 2)
		(a.get("_face") as CanvasItem).queue_redraw()
		var drawn := [false]
		(a.get("_face") as CanvasItem).draw.connect(func() -> void: drawn[0] = true, CONNECT_ONE_SHOT)
		await get_tree().process_frame
		await get_tree().process_frame
		var gen: Array = a.get("_gen_beats")
		var ok: bool = drawn[0] and not a.get("_plus_mute") and a.get("_plus_w") == 0.0 and int(gen[2]["team"]) == 0 \
				and (a.get("_men_photos") as Array).is_empty() != (p == 1) and float((a.get("_r") as Dictionary).get("roll_y", 0.0)) < 90000.0
		print("%s %s page %d drawn %s" % [TAG, "ok" if ok else "NG", p, drawn[0]])
	_force = false
	a.queue_free()


static func _test_words() -> Dictionary:
	return {"COUNTRYSIDE": "田舎", "SGT": "軍曹", "SERGEANT": "軍曹", "THE WOLF": "狼", "SKIRMISH RTS": "模擬戦", "23 DEC 2026": "2026年12月23日", "%d MIN %02d": "%d分%d秒", "WEST v EAST": "西 対 東", "SQUAD %d": "第%d分隊", "Squad %d": "第%d分隊",
		"RIFLEMAN": "小銃兵", "The start": "戦闘開始", "We lost everybody.": "味方は全滅。", "Nobody came.": "誰も来なかった。", "MAIN EFFORT": "主攻",
		"A raid on their base": "基地への襲撃", "%d sections": "%d個分隊", "%d men": "%d名", "WEST'S GENERAL": "西の将軍", "CREATIVE": "独創型",
		"FELL": "戦死", "PROMOTED": "昇進", "HIS MAIN EFFORT THEN": "その時の主攻", "and %d more": "ほか%d名"}


static func _test_story() -> Dictionary:
	var men := {}
	var dead: Array = []
	for i in 200:                               # 一覧に入りきらない数
		men[i + 1] = {"id": i + 1, "team": 0, "f": 0, "first": "MARCUS", "last": "HAYES", "nick": "THE WOLF", "grade": 3, "trade": 0, "role": 0,
			"short": "SGT Hayes", "rank_s": "SGT", "sq": 3, "died": 60.0, "st": 0, "downs": 6, "longest": 182.0, "kills": [[492.0, 0]], "hulls": 1,
			"promos": [[391.0, 2, 10.0, 10.0, "for his second man down"]], "promo": true}
		dead.append(i + 1)
	return {"v": 1, "map": "COUNTRYSIDE", "mode": "SKIRMISH RTS", "date": "23 DEC 2026", "dur": 1122.0, "teams": 2, "winner": 0, "half": 500.0,
		"sides": [{"f": 0}, {"f": 1}], "men": men, "honours": [[1, 2], []], "fallen": [dead, []], "points": [["A", 0.0, 0.0]], "bases": [],
		"squads": [], "hulls": [], "generals": {0: {"doctrine": "creative~0.05"}},
		"beats": [{"t": 0.0, "k": "start", "team": -1, "hd": ["The start", "The start"], "at": [], "from": [], "men": [1], "sq": -1,
			"txt": ["We lost everybody. Nobody came.", "We lost everybody. Nobody came."]}],
		"plans": [{"t": 5.0, "team": 0, "k": "effort", "head": "MAIN EFFORT", "body": "Nobody came.",
			"say": "A raid on their base: 2 sections, 12 men.", "at": [10.0, 10.0], "from": [], "via": [], "arrow": "go", "gid": -1, "tries": 1, "w": 1},
			{"t": 9.0, "team": 0, "k": "go", "head": "MAIN EFFORT", "body": "Nobody came.", "say": "Nobody came.", "at": [], "from": [], "via": [],
			"arrow": "none", "gid": -1, "tries": 1, "w": 1}]}
