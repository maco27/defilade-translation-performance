extends Node
# 戦況マップまわりで、ゲームが訳表を引かずに英文をそのまま描いている場所を直す。
# plus_main が add_child し、var L を入れ、node_added のたびに on_node() を呼ぶ。
#
# やり方は3つ
#   1. 小さなメソッドだけを上書きした子スクリプトに差し替える（KIDS）。変数は写し、つないだシグナルや参照は残る
#   2. 静的な関数で差し替えられない印（増援・到着予定・TOLD・村や遺跡の名前）は、ゲームのマップが1回描くあいだだけ
#      その印の元を空にして、同じ場所に自分で描く。描き終わったら必ず戻す（map_begin → map_end）
#   3. ニュースの1行は、ゲームが「だれ: 本文」に切ったあとで、切る前の文の訳に置き換える
# 足した言語のときだけ働く。英語・中国語のときと、ゲームのコードが変わっていたときは、元の表示のまま

const TAG := "[plus-map]"
const UI := "res://scripts/ui/"
const LOGI := "res://scripts/logistics/"

# 木に入ったら差し替える物: スクリプト -> 呼ぶ関数
const HOOKS := {
	"res://scripts/ui/campaign_map.gd": "_on_map",
	"res://scripts/ui/campaign_descent.gd": "_on_descent",
	"res://scripts/ui/defend_front_warning.gd": "_on_warning",
	"res://scripts/ui/campaign_delivery.gd": "_on_delivery",
	"res://scripts/ui/campaign_arrivals.gd": "_on_arrivals",
	"res://scripts/ui/campaign_radio.gd": "_on_radio",
	"res://scripts/ui/front_line_bar.gd": "_on_news",
}

# 子スクリプト。文字列で持つのは、ゲームが変わって1つがコンパイルできなくても、ほかの場所を続けるため。
#   need = 元のクラスにあるはずの関数と引数の数 / vars = 使う変数
const KIDS := {
	"words": {"need": {"clear": 0, "add": 8, "draw": 1}, "vars": [], "src": "
var plus_map = null
func clear() -> void:
	super()
	if plus_text != null and plus_map != null:
		plus_text.map_begin(plus_map)
func add(at: Vector2, lines: Array, prio: int, centre := true, nudge := 40.0, font: Font = null, halo := 0.72, below := false) -> void:
	super(at, plus_text.map_lines(lines) if plus_text != null else lines, prio, centre, nudge, font, halo, below)
func draw(ci: CanvasItem) -> void:
	if plus_text != null and plus_map != null:
		plus_text.map_end(plus_map, ci)
	super(ci)
"},
	"fire": {"need": {"_reachable": 1, "_radius": 0, "draw": 1}, "vars": ["on", "said", "map", "_press", "_from"], "src": "
var plus_known := false
func _init(m) -> void:
	super(m)
func _reachable(at: Vector2) -> bool:
	return true if plus_known else super(at)
func draw(ci: Control) -> void:
	if not on or plus_text == null or not plus_text.on():
		super(ci)
		return
	var raw: String = said
	said = plus_text.say(raw)
	var at: Vector2 = _from if _press != Vector2.INF else map.to_front(ci.get_local_mouse_position())
	var word: String = plus_text.say('OUT OF RANGE')
	var ok: bool = _reachable(at)
	if not ok and word != 'OUT OF RANGE':
		var col: Color = COL
		COL = BAD
		plus_known = true
		super(ci)
		plus_known = false
		COL = col
		plus_text.fire_word(self, map, ci, at, word, BAD)
	else:
		super(ci)
	said = raw
"},
	"delivery": {"need": {"_paper": 5}, "vars": [], "src": "
func _paper(font: Font, at: Vector2, s: String, px: int, col: Color) -> void:
	super(font, at, plus_text.say(s) if plus_text != null else s, px, col)
"},
	"arrivals": {"need": {"_short": 1}, "vars": [], "src": "
func _short(g: Dictionary) -> Array:
	var w: Array = super(g)
	if plus_text != null and not w.is_empty():
		w[0] = plus_text.say(String(w[0]))
	return w
"},
	"card": {"need": {"_words": 5}, "vars": ["descent"], "src": "
func _words(f: Font, p: Vector2, s: String, px: int, col: Color) -> float:
	return super(f, p, plus_text.say(s) if plus_text != null else s, px, col)
"},
	"arrows": {"need": {"_words": 6}, "vars": [], "src": "
func _words(ci: CanvasItem, scr: Array, q: PackedVector2Array, sw: float, text: String, col: Color) -> void:
	if plus_text != null:
		plus_text.hand_font(HAND.marker())
		text = plus_text.say(text)
	super(ci, scr, q, sw, text, col)
"},
	"radar": {"need": {"_text": 4, "_text_width": 2}, "vars": [], "src": "
func _text(at: Vector2, value: String, font_size: int, col: Color) -> void:
	super(at, plus_text.say(value) if plus_text != null else value, font_size, col)
func _text_width(value: String, font_size: int) -> float:
	return super(plus_text.say(value) if plus_text != null else value, font_size)
"},
	"news": {"need": {"_say_news": 0}, "vars": ["c", "_news", "news_said"], "src": "
func _say_news() -> void:
	if _news.is_empty():
		return
	var first := String(_news[0])
	var n: int = news_said
	super()
	if news_said != n and plus_text != null:
		plus_text.news(c, first)
"},
	"radio": {"need": {"refresh": 0, "_layout": 0}, "vars": ["lines", "map"], "src": "
var plus_en: Array = []
var plus_shown: Array = []
var plus_lang := ''
func refresh() -> void:
	if plus_text == null:
		super()
		return
	if is_same(lines, plus_shown):
		lines = plus_en
	var before: Array = lines
	super()
	var id: String = plus_text.lang()
	if is_same(lines, before) and id == plus_lang:
		lines = plus_shown
		return
	plus_lang = id
	plus_en = lines
	plus_shown = plus_text.radio_lines(lines)
	lines = plus_shown
	_layout()
	queue_redraw()
"},
}

var L: GDScript                # res://scripts/ui/language.gd（plus_main が入れる）
var _own: Array[String] = []   # ゲームが元から持つ言語（en, zh_CN）
var _kids := {}                # "名前|元のスクリプト" -> 子スクリプト（作れなければ null）
var _warned := {}
var _can := {}                 # 自分で描く印のうち、使える物
var _can_ready := false
# 自分で描くときに借りるゲームの部品
var _dos: GDScript
var _ms: GDScript
var _nato: GDScript
var _glass: GDScript
var _eta: GDScript
var _map_eta: GDScript
var _rock: GDScript
var _hill: GDScript
var _terrace: GDScript
var _supply: GDScript
var _guns: GDScript
# マップが1回描くあいだだけ
var _held: Array = []          # [辞書, キー, 元の値]
var _ink := Color(0, 0, 0, 0)  # 隠しているあいだの CampaignMapRock.INK
var _ink_off := false
var _todo := {}                # map_end で描く物
# 手書きの字に足した予備の字
var _hand: Font = null
var _hand_added: Array[Font] = []


func on_node(n: Node) -> void:
	var s := n.get_script() as Script
	if s == null:
		return
	var h: Variant = HOOKS.get(s.resource_path)
	if h == null and n.name == &"ExpandedRadar":
		h = "_on_radar"
	if h != null:
		# setup() が済んでから差し替える（ほかの部品の差し替え lite_fps も先に済む）
		_later.call_deferred(String(h), n.get_instance_id())


func _later(h: String, id: int) -> void:
	var n := instance_from_id(id) as Node
	if n != null and not n.is_queued_for_deletion():
		call(h, n)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_hand_off()            # 前の言語の字を手放す。次に描くときに足し直す


# ---- 訳 ----

# 足した言語が選ばれているか（英語・簡体字中国語のときは何もしない）
func on() -> bool:
	if not Dossier.lang_on or L == null:
		return false
	if _own.is_empty():
		for d: Dictionary in L.LANGS:
			_own.append(String(d["id"]))
	return not _own.has(String(L.current))


func say(s: String) -> String:
	return Dossier.say(s) if on() else s


func lang() -> String:
	return String(L.current) if on() else ""


func _has(s: String) -> bool:
	return say(s) != s


func _upper(s: String) -> String:
	return (s.replace("i", "İ") if lang() == "tr" else s).to_upper()


# 「だれ: 本文」の訳を [だれ, 本文] に分ける。だれ = "" は「ゲームが出したまま」。訳が無ければ []
func halves(text: String, limit: int) -> Array[String]:
	var out: Array[String] = []
	var t := say(text)
	if t == text:
		return out
	out.assign(["", t])
	var k := text.find(": ")
	if k <= 0 or k > limit:
		return out
	var a := t.find(": ")
	var b := t.find("：")
	var i := a if b < 0 or (a >= 0 and a < b) else b
	if i <= 0:
		return out
	var who := t.left(i).strip_edges()
	out[0] = who if who != text.left(k) else ""
	out[1] = t.substr(i + 1).strip_edges()
	return out


# ---- 差し替え ----

func _warn(what: String, why: String) -> void:
	if not _warned.has(what):
		_warned[what] = true
		push_warning("%s %s stays in English: the game's code has changed (%s)" % [TAG, what, why])


# 元のクラスの子スクリプトを作る。inner は内側のクラスの名前
func _kid(what: String, base: GDScript, path: String, inner := "") -> GDScript:
	var key := "%s|%s" % [what, path]
	if _kids.has(key):
		return _kids[key]
	_kids[key] = null
	var k: Dictionary = KIDS[what]
	if base == null or path == "":
		_warn(what, "no script")
		return null
	var has := {}
	for m: Dictionary in base.get_script_method_list():
		if not has.has(m["name"]):
			has[m["name"]] = (m["args"] as Array).size()
	var need: Dictionary = k["need"]
	for m: String in need:
		if int(has.get(m, -1)) != int(need[m]):
			_warn(what, m)
			return null
	var s := GDScript.new()
	s.source_code = "extends \"%s\"%s\nvar plus_text = null\n%s" % [path, "." + inner if inner != "" else "", k["src"]]
	if s.reload() != OK or not s.can_instantiate():
		_warn(what, "child script")
		return null
	_kids[key] = s
	return s


func _script_vars(o: Object) -> Dictionary:
	var out := {}
	for p: Dictionary in o.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[p["name"]] = o.get(String(p["name"]))
	return out


# o のスクリプトを子に替える。set_script は変数を初期値に戻すので、写して書き戻す
func _swap(what: String, o: Object, inner := "", inner_path := "") -> bool:
	if o == null:
		_warn(what, "missing")
		return false
	if "plus_text" in o:
		return true
	var was := o.get_script() as GDScript
	var kid := _kid(what, was, inner_path if inner != "" else (was.resource_path if was != null else ""), inner)
	if kid == null:
		return false
	var keep := _script_vars(o)
	for v: String in (KIDS[what] as Dictionary)["vars"]:
		if not keep.has(v):
			_warn(what, v)
			return false
	o.set_script(kid)
	var ok := "plus_text" in o
	if not ok:
		o.set_script(was)
		_warn(what, "swap")
	for v: String in keep:
		o.set(v, keep[v])
	if ok:
		o.set("plus_text", self)
	if o is CanvasItem:
		(o as CanvasItem).queue_redraw()
	return ok


func _on_delivery(n: Node) -> void:
	_swap("delivery", n)


func _on_arrivals(n: Node) -> void:
	_swap("arrivals", n)


func _on_news(n: Node) -> void:
	_swap("news", n)


func _on_radio(n: Node) -> void:
	_swap("radio", n)


func _on_descent(n: Node) -> void:
	_swap("card", n.get("_card") as Object, "_Card", UI + "campaign_descent.gd")


func _on_warning(n: Node) -> void:
	if not "arrows" in n:
		_warn("arrows", "arrows")
	elif n.get("arrows") != null:            # 古い見た目のときは無い
		_swap("arrows", n.get("arrows") as Object)


# 大きいレーダー（小さいほうは数字だけ）。軽量化の子クラスになっていたら、その子にする
func _on_radar(n: Node) -> void:
	_swap("radar", n)


func _on_map(n: Node) -> void:
	_parts()
	if not "words" in n or not "campaign" in n:
		_warn("words", "words")
		return
	if n.get("campaign") == null:
		return
	var w := n.get("words") as Object
	if _swap("words", w):
		_check_map(n)
		w.set("plus_map", n)
	# 射撃任務の照準。元のクラスは引数つきで作るので、新しく作って中身を写す
	var f := n.get("fire") as Object
	if f == null or "plus_text" in f:
		if not "fire" in n:
			_warn("fire", "fire")
		return
	var was := f.get_script() as GDScript
	var kid := _kid("fire", was, was.resource_path if was != null else "")
	if kid == null:
		return
	if _color(was, "COL") == null or _color(was, "BAD") == null or _guns == null or _need(_guns, ["ground_ring"]) != "":
		_warn("fire", "COL")
		return
	var keep := _script_vars(f)
	for v: String in (KIDS["fire"] as Dictionary)["vars"]:
		if not keep.has(v):
			_warn("fire", v)
			return
	var g: Object = kid.new(n)
	if g == null:
		_warn("fire", "new")
		return
	for v: String in keep:
		g.set(v, keep[v])
	g.set("plus_text", self)
	n.set("fire", g)


# ---- 自分で描く印の準備 ----

func _parts() -> void:
	if _dos != null:
		return
	_dos = _load(UI + "dossier.gd")
	_ms = _load(UI + "menu_style.gd")
	_nato = _load(UI + "nato_symbol.gd")
	_glass = _load(UI + "campaign_glass.gd")
	_eta = _load(LOGI + "campaign_eta.gd")
	_map_eta = _load(UI + "campaign_map_eta.gd")
	_rock = _load(UI + "campaign_map_rock.gd")
	_supply = _load(UI + "campaign_map_supply.gd")
	_guns = _load(UI + "campaign_map_guns.gd")
	_hill = _load("res://scripts/world/hill_sites.gd")
	_terrace = _load("res://scripts/world/terrace_set.gd")


func _load(p: String) -> GDScript:
	return load(p) as GDScript if ResourceLoader.exists(p) else null


func _need(s: GDScript, names: Array) -> String:
	for want: String in names:
		if s == null or not s.get_script_method_list().any(func(d: Dictionary) -> bool: return d["name"] == want):
			return want
	return ""


# クラスの色（定数か静的変数）。無ければ null
func _color(s: GDScript, n: String) -> Variant:
	var c: Variant = s.get(n) if s != null else null
	return c if c is Color else null


func _colors(s: GDScript, names: Array) -> String:
	for n: String in names:
		if _color(s, n) == null:
			return n
	return ""


func _props(o: Object, names: Array) -> String:
	for n: String in names:
		if o == null or not n in o:
			return n
	return ""


# 使う変数・関数・色がそろっているか。欠けた印だけやめる
func _check_map(map: Object) -> void:
	if _can_ready:
		return
	_can_ready = true
	var c := map.get("campaign") as Object
	var base := _props(map, ["_zoom", "marks", "words", "counters"]) + _props(c, ["snap", "player_side", "front"]) \
			+ _need(map.get_script() as GDScript, ["to_screen", "px_per_m", "_dash"]) + _need(_dos, ["type"]) \
			+ _props_of(_dos, ["caps_font", "num_font", "INK"]) + _need(_ms, ["font"]) \
			+ _colors(_nato, ["BLUE", "RED"]) + _colors(_glass, ["PAPER", "MAP_INK"]) + _need(_eta, ["clock"])
	var n_size := "" if _nato != null and _nato.get("W") is float else "NatoSymbol.W"
	var why := {
		"reinf": _need(_load(LOGI + "campaign_reinforcements.gd"), ["draw_map"]),
		"told": n_size + _props(map.get("counters") as Object, ["old", "drawn_theirs", "drawn_scale", "drawn_frame"]),
		"eta": _need(_map_eta, ["draw", "_out"]) + _props_of(_map_eta, ["enabled", "NEAR", "FAR", "SHARE", "RING_FULL", "R"]) \
				+ _props(map, ["_snap_ms"]) + _colors(map.get_script() as GDScript, ["PENCIL"]) \
				+ _need(c.get_script() as GDScript, ["shown_pos", "war_speed"]),
		"main": _colors(_supply, ["OK"]) + _props(map, ["supply_view"]),
		"rock": _colors(_rock, ["INK"]) + _props_of(_rock, ["PLAIN_M"]) + _props_of(_hill, ["KIND_NAME"]) + _props_of(_terrace, ["STEP"]),
	}
	for k: String in why:
		var miss := base + String(why[k])
		_can[k] = miss == ""
		if miss != "":
			_warn(k, miss)


func _props_of(s: GDScript, names: Array) -> String:
	for n: String in names:
		if s == null:
			return n
		if s.get(n) == null and not s.get_script_property_list().any(func(d: Dictionary) -> bool: return d["name"] == n) \
				and not n.ends_with("_font"):      # 字は Dossier.type() を呼ぶまで null
			return n
	return ""


# ---- マップが1回描くあいだ ----

func _hold(d: Dictionary, k: Variant, v: Variant) -> void:
	_held.append([d, k, d[k]])
	d[k] = v


func _put_back() -> void:
	for i in range(_held.size() - 1, -1, -1):
		var h: Array = _held[i]
		(h[0] as Dictionary)[h[1]] = h[2]
	_held.clear()
	if _ink_off:
		_rock.INK = _ink
		_ink_off = false


# マップに置く言葉。元の配列は変えずに写しを返す
func map_lines(lines: Array) -> Array:
	if not on():
		return lines
	var out: Array = []
	for l: Array in lines:
		var c := l.duplicate()
		c[0] = Dossier.say(String(l[0]))
		if _ink_off and c.size() > 2 and c[2] is Color and (c[2] as Color) == Color(_ink, 0.0):
			c[2] = _ink            # PASS も同じ色を使うので、こちらは隠さない
		out.append(c)
	return out


# ゲームがマップを描き始めた（words.clear）。英文で描かれる印の元を隠す
func map_begin(map: Object) -> void:
	_put_back()
	_todo.clear()
	if not on():
		return
	var c := map.get("campaign") as Object
	if c == null or not c.get("snap") is Dictionary:
		return
	var snap: Dictionary = c.get("snap")
	if snap.is_empty() or snap.is_read_only():
		return
	if _can.get("reinf", false) and (_has("REINFORCEMENTS") or _has("IN 0:45")):
		var gs: Variant = snap.get("reinf")
		if gs is Array and not (gs as Array).is_empty():
			_todo["reinf"] = gs
			_hold(snap, "reinf", [])
	if _can.get("eta", false) and bool(_map_eta.enabled) and float(map.get("_zoom")) < float(_map_eta.FAR) \
			and (_has("ETA") or _has("OUT OF FUEL")):
		var es: Variant = snap.get("etas")
		if es is Dictionary and not (es as Dictionary).is_empty():
			_todo["eta"] = es
			_hold(snap, "etas", {})
	if _can.get("told", false) and _has("TOLD") and snap.get("known") is Dictionary:
		var ids: Array[int] = []
		var known: Dictionary = snap["known"]
		for id: Variant in known:
			var k: Variant = known[id]
			if k is Dictionary and bool((k as Dictionary).get("told", false)):
				ids.append(int(id))
				_hold(k, "told", false)
		if not ids.is_empty():
			_todo["told"] = ids
	if _can.get("rock", false) and float(map.call("px_per_m")) > 0.14:
		var names := _site_names(map)
		if not names.is_empty():
			_todo["rock"] = names
			_ink = _rock.INK
			_ink_off = true
			_rock.INK = Color(_ink, 0.0)


# ゲームの印が描き終わった（words.draw の直前）。元に戻して、訳した印を描く
func map_end(map: Object, ci: CanvasItem) -> void:
	_put_back()
	if not on() or not ci is Control:
		return
	var c := ci as Control
	var main := bool(_can.get("main", false)) and bool(map.get("supply_view")) and _has("MAIN")
	if _todo.is_empty() and not main:
		return
	_dos.type()
	if _todo.has("rock"):
		_draw_rock(map, c, _todo["rock"])
	if main:
		_draw_main(map, c)
	if _todo.has("told"):
		_draw_told(map, c, _todo["told"])
	if _todo.has("eta"):
		_draw_etas(map, c, _todo["eta"])
	if _todo.has("reinf"):
		_draw_reinf(map, c, _todo["reinf"])
	_todo.clear()


func _text(ci: Control, f: Font, at: Vector2, s: String, px: int, col: Color, halo := 0.0) -> float:
	if halo > 0.0:
		ci.draw_string_outline(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(_glass.PAPER, halo * col.a))
	ci.draw_string(f, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


# 増援: 二重の輪と、名前と時間の札
func _draw_reinf(map: Object, ci: Control, gs: Array) -> void:
	var caps: Font = _dos.caps_font
	var num: Font = _dos.num_font
	var side := int((map.get("campaign") as Object).get("player_side"))
	var room := ci.get_rect().grow(60.0)
	var taken: Array[Rect2] = []
	for g: Dictionary in gs:
		var s: Vector2 = map.call("to_screen", g["at"])
		if not room.has_point(s):
			continue
		var ours := int(g["side"]) == side
		var col: Color = _nato.BLUE if ours else _nato.RED
		var word := say("REINFORCEMENTS" if ours else "ENEMY REINFORCEMENTS")
		var when := say("IN %s" % String(_eta.clock(float(g["eta"]))))
		var wide := maxf(caps.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x,
				num.get_string_size(when, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x)
		var box := Rect2(s + Vector2(18.0, -16.0), Vector2(wide + 16.0, 32.0))
		for i in 8:            # ほかの札と重なるなら下へずらす
			if not taken.any(func(t: Rect2) -> bool: return t.intersects(box.grow(2.0))):
				break
			box.position.y += 36.0
		taken.append(box)
		ci.draw_arc(s, 9.0, 0.0, TAU, 28, Color(col, 0.9), 1.6, true)
		ci.draw_arc(s, 14.0, 0.0, TAU, 32, Color(col, 0.35), 1.0, true)
		ci.draw_line(s + Vector2(9.0, 0.0), box.position + Vector2(0.0, 16.0), Color(col, 0.6), 1.0, true)
		ci.draw_rect(box, Color(0.035, 0.04, 0.05, 0.8))
		ci.draw_rect(Rect2(box.position, Vector2(2.0, 32.0)), col)
		_text(ci, caps, box.position + Vector2(8.0, 13.0), word, 9, col.lightened(0.35))
		_text(ci, num, box.position + Vector2(8.0, 27.0), when, 11, _dos.INK)


# 自分の部隊の行き先に、着くまでの時間
func _draw_etas(map: Object, ci: Control, etas: Dictionary) -> void:
	var a := 1.0 - smoothstep(float(_map_eta.NEAR), float(_map_eta.FAR), float(map.get("_zoom")))
	if a <= 0.01:
		return
	var c := map.get("campaign") as Object
	var side := int(c.get("player_side"))
	var view := ci.get_rect()
	var ago := clampf(float(Time.get_ticks_msec() - int(map.get("_snap_ms"))) * 0.001, 0.0, 2.0) * float(c.call("war_speed"))
	var cn := map.get("counters") as Object
	var pieces: Dictionary = cn.get("drawn") if cn != null and cn.get("drawn") is Dictionary else {}
	var marks: Array[Dictionary] = []
	for u: Dictionary in (c.get("snap") as Dictionary).get("units", []):
		var id := int(u["id"])
		var goal: Vector2 = u["goal"]
		if int(u["side"]) != side or not etas.has(id) or goal == Vector2.INF:
			continue
		var at: Vector2 = map.call("to_screen", goal)
		if not view.grow(80.0).has_point(at):
			continue
		if not pieces.has(id):               # 駒が画面の外なら、来る向きに点線
			var from: Vector2 = map.call("to_screen", c.call("shown_pos", u))
			var t := float(_map_eta._out(at, from, view.grow(40.0)))
			if t > 0.0:
				map.call("_dash", ci, at, at.lerp(from, t), Color(_nato.BLUE, 0.55 * a), 1.1, 4.0, 4.0)
		var eta := float(etas[id]) - ago
		var same: Dictionary = {}
		for m: Dictionary in marks:
			if (m["goal"] as Vector2).distance_to(goal) < float(_map_eta.SHARE):
				same = m
				break
		if same.is_empty():
			marks.append({"goal": goal, "at": at, "eta": eta, "who": String(u["label"]).to_upper(), "more": 0})
		else:
			same["more"] = int(same["more"]) + 1
			same["eta"] = minf(float(same["eta"]), eta)
	for m: Dictionary in marks:
		_draw_eta(map, ci, m, a)


func _draw_eta(map: Object, ci: Control, m: Dictionary, a: float) -> void:
	var caps: Font = _dos.caps_font
	var at: Vector2 = m["at"]
	var eta := float(m["eta"])
	var r := float(_map_eta.R)
	var blue: Color = _nato.BLUE
	var ink: Color = _glass.MAP_INK
	ci.draw_circle(at, r + 2.8, Color(_glass.PAPER, 0.62 * a), true, -1.0, true)
	ci.draw_arc(at, r, 0.0, TAU, 36, Color(blue, 0.22 * a), 1.6, true)
	var part := clampf(eta / float(_map_eta.RING_FULL), 0.0, 1.0) if eta != INF else 0.0
	if part > 0.004:
		ci.draw_arc(at, r, -PI * 0.5, -PI * 0.5 + TAU * part, maxi(ceili(40.0 * part), 2), Color(blue, 0.95 * a), 1.9, true)
	ci.draw_circle(at, 1.9, Color(blue, 0.95 * a), true, -1.0, true)
	var x := at.x + r + 7.0
	var y := roundf(at.y + 4.0)
	var wide := 0.0
	if eta == INF:
		wide = _text(ci, caps, Vector2(x, y), say("OUT OF FUEL"), 9,
				Color(((map.get_script() as GDScript).PENCIL as Color).darkened(0.15), a), 0.72)
	else:
		wide = _text(ci, caps, Vector2(x, y - 0.5), say("ETA"), 8, Color(ink, 0.6 * a), 0.72) + 4.0
		wide += _text(ci, _dos.num_font, Vector2(x + wide, y + 0.5), String(_eta.clock(eta)), 13, Color(ink, 0.92 * a), 0.72)
	var who := String(m["who"]) if int(m["more"]) == 0 else "%s +%d" % [m["who"], m["more"]]
	wide = maxf(wide, _text(ci, caps, Vector2(x, y + 12.0), who, 8, Color(ink, 0.6 * a), 0.72))
	# 地名がこの印に重ならないように場所を取る
	(map.get("words") as Object).call("block", Rect2(at.x - r - 3.0, at.y - 13.0, r * 2.0 + 10.0 + wide, 30.0))


# 捕虜から聞いた敵の駒
func _draw_told(map: Object, ci: Control, ids: Array[int]) -> void:
	var cn := map.get("counters") as Object
	if cn == null or bool(cn.get("old")) or int(cn.get("drawn_frame")) != Engine.get_process_frames():
		return
	var spots: Dictionary = cn.get("drawn_theirs")
	var off := Vector2(float(_nato.W) * 0.5 + 3.0, -10.0) * float(cn.get("drawn_scale"))
	var f: Font = _ms.font(600, 10, 0.4)
	for id: int in ids:
		if spots.has(id):
			_text(ci, f, (spots[id] as Vector2) + off, say("TOLD"), 10, _nato.RED)


# 補給の表示の主拠点。英語の MAIN は消せないので、紙の色の太いふちでつぶしてから書く
func _draw_main(map: Object, ci: Control) -> void:
	var c := map.get("campaign") as Object
	var side := int(c.get("player_side"))
	var caps: Font = _dos.caps_font
	var word := say("MAIN")
	var half := (_ms.font(600, 11, 0.4) as Font).get_string_size("MAIN", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x * 0.5
	var mid := caps.get_string_size("MAIN", HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x * 0.5 - half
	var wide := caps.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	var paper: Color = _glass.PAPER
	for fb: Dictionary in (c.get("snap") as Dictionary).get("fobs", []):
		if int(fb["side"]) != side or int(fb["kind"]) != 0:      # 0 = 主拠点（CampaignLogistics.Kind.MAIN）
			continue
		var s: Vector2 = map.call("to_screen", fb["pos"])
		if not ci.get_rect().grow(30.0).has_point(s):
			continue
		var old := s + Vector2(-half, 22.0)
		ci.draw_string_outline(caps, old, "MAIN", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 5, paper)
		ci.draw_string(caps, old, "MAIN", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, paper)
		_text(ci, caps, s + Vector2(mid - wide * 0.5, 22.0), word, 10, (_supply.OK as Color).darkened(0.25), 0.9)


# 丘の村と遺跡の名前: [場所, 訳]。画面に無い・1つも訳が無いときは []
func _site_names(map: Object) -> Array:
	var out: Array = []
	var front := (map.get("campaign") as Object).get("front") as Object
	var ts := front.get("terraces") as Object if front != null else null
	if ts == null or not ts.get("sites") is Array or (ts.get("sites") as Array).is_empty():
		return out
	var room := (map.get("marks") as Control).get_rect().grow(40.0)
	var any := false
	var miss := _props((ts.get("sites") as Array)[0] as Object, ["village", "centre", "half", "kind"])
	if miss == "" and ts.get("terraces") is Array and not (ts.get("terraces") as Array).is_empty():
		miss = _props((ts.get("terraces") as Array)[0] as Object, ["bounds", "outline", "level"])
	if miss != "":
		_can["rock"] = false
		_warn("rock", miss)
		return out
	var k := clampf(4.0 * float(map.call("px_per_m")), 1.6, 7.0)
	for st: Object in ts.get("sites"):
		var c: Vector2 = st.get("centre")
		var at: Vector2 = map.call("to_screen", c)
		if not room.has_point(at):
			continue
		var en := "VILLAGE"
		if bool(st.get("village")):
			at += Vector2(-k * 2.0, -k * 2.4)
		else:
			en = String(_hill.KIND_NAME[int(st.get("kind"))]).to_upper()
			var half: Vector2 = st.get("half")
			var a: Vector2 = map.call("to_screen", c - half)
			at = a.min(map.call("to_screen", c + half)) + Vector2(0.0, -3.0)
		any = any or _has(en)
		out.append([at, say(en)])
	return out if any else []


# 名前と、同じ色なので一緒に隠れた高さの印（三角と標高）
func _draw_rock(map: Object, ci: Control, names: Array) -> void:
	var view := ci.get_rect().grow(20.0)
	var ts := ((map.get("campaign") as Object).get("front") as Object).get("terraces") as Object
	var f: Font = _ms.font(520, 11, 0.4)
	for t: Object in ts.get("terraces"):
		var mid := (t.get("bounds") as Rect2).get_center()
		var c: Vector2 = map.call("to_screen", mid)
		if view.has_point(c) and Geometry2D.is_point_in_polygon(mid, t.get("outline")):
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -4.5), c + Vector2(4, 2.5), c + Vector2(-4, 2.5)]), _ink)
			_text(ci, f, c + Vector2(6, 4), str(int(_rock.PLAIN_M) + roundi(float(t.get("level")) * float(_terrace.STEP))), 11, _ink)
	f = _ms.font(520, 9, 0.6)
	for n: Array in names:
		_text(ci, f, n[0], n[1], 9, _ink)


# 射撃任務の「射程外」。ゲームは半径（例 40 M）を書いているので、その右に続ける
func fire_word(fire: Object, map: Object, ci: Control, at: Vector2, word: String, col: Color) -> void:
	_dos.type()
	var caps: Font = _dos.caps_font
	var radius := float(fire.call("_radius"))
	var s: Vector2 = map.call("to_screen", at)
	var rp := radius * float(map.call("px_per_m"))
	if _guns.get("ground_rings_on") == true:
		for q: Vector2 in _guns.ground_ring(map, at, radius, 24):
			rp = maxf(rp, q.x - s.x)
	var size := caps.get_string_size("%d M  " % roundi(radius), HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	var tp := s + Vector2(rp + 10.0 + size, -rp * 0.2)
	_text(ci, caps, tp + Vector2.ONE, word, 10, Color(0.0, 0.0, 0.0, 0.6))
	_text(ci, caps, tp, word, 10, col)


# ---- 手書きの字・ニュース・無線 ----

# 手書きの字（PermanentMarker）には訳の文字が無いことがあるので、ゲームの字と選んでいる言語の字を予備に足す
func hand_font(f: Font) -> void:
	if f == null or not _hand_added.is_empty() or not on():
		return
	if _ms == null:
		_ms = _load(UI + "menu_style.gd")
	var fb := f.fallbacks.duplicate()
	for x: Font in [_ms.font(800, 14, 0.4) if _need(_ms, ["font"]) == "" else null, L._font]:
		if x != null and x != f and not fb.has(x):
			fb.append(x)
			_hand_added.append(x)
	_hand = f
	f.fallbacks = fb


func _hand_off() -> void:
	if _hand == null or _hand_added.is_empty():
		return
	var fb := _hand.fallbacks.duplicate()
	for x: Font in _hand_added:
		fb.erase(x)
	_hand_added.clear()
	_hand.fallbacks = fb


# 無線のとなりのニュース。ゲームが出した直後に、切る前の文の訳に置き換える
func news(c: Object, text: String) -> void:
	var h := halves(text, 28)
	if h.is_empty() or c == null:
		return
	var game := c.get("game") as Object
	var radio := game.get("radio") as Object if game != null else null
	var chip := radio.get("chip") as Object if radio != null else null
	if chip == null or not "who" in chip or not "said" in chip:
		_warn("news", "chip")
		return
	if h[0] != "":
		chip.set("who", _upper(h[0]))
	chip.set("said", _upper(h[1].trim_suffix(".").trim_suffix("。")))


# マップの左下の無線。key に切る前の文が入っている（"時刻|文"）
func radio_lines(lines: Array) -> Array:
	if not on():
		return lines
	var out: Array = []
	for e: Dictionary in lines:
		var key := String(e.get("key", ""))
		var h := halves(key.substr(key.find("|") + 1), 42)
		if h.is_empty():
			out.append(e)
			continue
		var d := e.duplicate()
		if h[0] != "":
			d["who"] = _upper(h[0].get_slice(",", 0).strip_edges())
		d["text"] = h[1].left(1).to_upper() + h[1].substr(1)
		out.append(d)
	return out


# ---- 起動テスト（plus_main が環境変数のあるときだけ呼ぶ） ----

class FakeCampaign extends RefCounted:
	var snap := {}
	var player_side := 0
	var front: Object = null
	var game: Object = null

	func war_speed() -> float:
		return 1.0

	func shown_pos(u: Dictionary) -> Vector2:
		return u["pos"]


class FakeFront extends RefCounted:
	var terraces: Object = null
	var sectors: Array = []

	func sector_at(_p: Vector2) -> int:
		return -1


class FakeRadio extends RefCounted:
	var radio: Object = null
	var chip: Object = null


var _log: Array[String] = []


func _test(what: String, ok: bool, note := "") -> void:
	_log.append("%s %s %s" % ["ok" if ok else "NG", what, note])


func _make(path: String) -> Object:
	var s := _load(path)
	return s.new() if s != null and s.can_instantiate() else null


# 足した言語を選んだ状態で呼ぶ。描くところは次のコマで試し、結果は自分で print する
func selftest() -> Array[String]:
	_log.clear()
	_parts()
	_test("language", on(), lang())
	if not on():
		return _log
	var story := "Staff: nothing moves until the war begins."
	var h := halves(story, 42)
	_test("halves", h.size() == 2 and h[1] != "" and not h[1].contains("："), str(h))

	var front := FakeFront.new()
	var c := FakeCampaign.new()
	c.front = front
	c.snap = {"clock": 100.0, "start": 6.0, "units": [{"id": 1, "side": 0, "goal": Vector2(120, 60), "pos": Vector2(10, 10), "label": "Rifles 3"},
			{"id": 2, "side": 0, "goal": Vector2(220, 60), "pos": Vector2(10, 10), "label": "Rifles 4"}],
		"etas": {1: 95.0, 2: INF}, "known": {7: {"told": true}, 8: {}}, "reinf": [{"side": 0, "at": Vector2(200, 160), "eta": 45.0}],
		"fobs": [{"side": 0, "kind": 0, "pos": Vector2(150, 220)}], "radio": [{"side": 0, "t": 90.0, "text": story, "pos": Vector2.INF}]}
	var map := _make(UI + "campaign_map.gd") as Node
	if map == null:
		_test("map", false, "new")
		return _log
	map.set("campaign", c)
	map.set("_zoom", 300.0)
	map.set("supply_view", true)
	var marks := Control.new()
	marks.size = Vector2(800, 600)
	map.set("marks", marks)
	map.set("counters", _make(UI + "campaign_counters.gd"))
	var ts := _make("res://scripts/world/terrace_set.gd")
	if ts != null and _hill != null and _hill.get_script_constant_map().has("Site"):
		var site_class := _hill.get_script_constant_map()["Site"] as GDScript
		var st: Object = site_class.new()
		st.set("village", true)
		st.set("centre", Vector2(300, 300))
		(ts.get("sites") as Array).append(st)
		var ruin: Object = site_class.new()
		ruin.set("centre", Vector2(400, 300))
		ruin.set("half", Vector2(20, 20))
		(ts.get("sites") as Array).append(ruin)
		front.terraces = ts
	var fire_was := load(UI + "campaign_map_fire.gd") as GDScript
	map.set("fire", fire_was.new(map))
	_on_map(map)
	var fire := map.get("fire") as Object
	_test("45 fire", fire != null and "plus_text" in fire and fire.get("map") == map)
	var words := map.get("words") as Object
	_test("47 215 words", "plus_text" in words)
	for k: String in ["reinf", "told", "eta", "main", "rock"]:
		_test("draw " + k, bool(_can.get(k, false)))
	if "plus_text" in words:
		var ink: Color = _rock.INK
		words.call("clear")
		_test("0 29 43 hidden", (c.snap["reinf"] as Array).is_empty() and (c.snap["etas"] as Dictionary).is_empty()
				and not bool(c.snap["known"][7]["told"]))
		_test("49 50 hidden", front.terraces == null or (_rock.INK as Color).a == 0.0, str(_todo.get("rock", "")))
		var line: Array = [["MAIN FOB", 9, Color.BLACK]]
		words.call("add", Vector2(50, 50), line, 1)
		var got := String(words.get("_words")[0]["lines"][0][0])
		_test("47 add", got == say("MAIN FOB") and got != "MAIN FOB" and line[0][0] == "MAIN FOB", got)
		_put_back()
		_test("0 29 43 49 back", (c.snap["reinf"] as Array).size() == 1 and (c.snap["etas"] as Dictionary).size() == 2
				and bool(c.snap["known"][7]["told"]) and ink == _rock.INK)
		Dossier.lang_on = false
		words.call("clear")
		words.call("add", Vector2(50, 50), line, 1)
		_test("47 english", is_same(words.get("_words")[0]["lines"], line) and (c.snap["reinf"] as Array).size() == 1)
		Dossier.lang_on = true

	var radio := _make(UI + "campaign_radio.gd") as Node
	if radio != null:
		radio.set("map", map)
		_on_radio(radio)
		radio.call("refresh")
		var rows: Array = radio.get("lines")
		_test("363 radio", rows.size() == 1 and String(rows[0]["text"]) == h[1].left(1).to_upper() + h[1].substr(1), str(rows[0]["who"], " / ", rows[0]["text"]) if rows.size() > 0 else "")
		radio.call("refresh")
		_test("363 radio kept", is_same(rows, radio.get("lines")))
		Dossier.lang_on = false
		radio.call("refresh")
		rows = radio.get("lines")
		_test("363 radio english", rows.size() == 1 and String(rows[0]["text"]) == "Nothing moves until the war begins.")
		Dossier.lang_on = true
		radio.free()
	else:
		_test("363 radio", false, "new")

	var bar := _make(UI + "front_line_bar.gd") as Node
	var chip := _make(UI + "radio_chip.gd") as Node
	if bar != null and chip != null:
		var r := FakeRadio.new()
		r.chip = chip
		r.radio = r                          # game.radio.chip を1つで済ませる
		c.game = r
		bar.set("c", c)
		_on_news(bar)
		bar.set("_news", [story])
		bar.call("_say_news")
		_test("300 news", String(chip.get("said")) == _upper(h[1].trim_suffix(".").trim_suffix("。")), "%s / %s" % [chip.get("who"), chip.get("said")])
		r.radio = null
		c.game = null
		bar.free()
		chip.free()
	else:
		_test("300 news", false, "new")

	var arr := _make(UI + "campaign_arrivals.gd") as Node
	if arr != null:
		_on_arrivals(arr)
		var w: Array = arr.call("_short", {"waiting": true, "dry": false, "eta": 5.0})
		_test("30 arrivals", String(w[0]) == say("WAITING") and _has("WAITING"), String(w[0]))
		arr.free()
	var radar := _make(UI + "rts_radar.gd") as Node
	if radar != null:
		_on_radar(radar)
		var f := ThemeDB.fallback_font
		radar.set("_font", f)
		_test("100 270 radar", is_equal_approx(float(radar.call("_text_width", "SUPPLY GATE", 10)),
				f.get_string_size(say("SUPPLY GATE"), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10).x) and "plus_text" in radar)
		radar.free()
	var del := _make(UI + "campaign_delivery.gd") as Node
	if del != null:
		_on_delivery(del)
		_test("39 delivery", "plus_text" in del)
		del.free()
	var ds := _load(UI + "campaign_descent.gd")
	var card_class := ds.get_script_constant_map().get("_Card") as GDScript if ds != null else null
	if card_class != null:
		var card: Object = card_class.new()
		_test("40 card", _swap("card", card, "_Card", UI + "campaign_descent.gd"))
		card.free()
	else:
		_test("40 card", false, "_Card")
	var arrows := _make(UI + "defend_front_arrows.gd")
	_test("72 arrows", arrows != null and _swap("arrows", arrows))
	var hand := _load(UI + "hand_font.gd")
	if hand != null:
		var m: Font = hand.marker()
		var n := m.fallbacks.size()
		hand_font(m)
		var word := say("WAVE %d" % 3)
		var miss := ""
		for i in word.length():
			if word.unicode_at(i) > 32 and not m.has_char(word.unicode_at(i)):
				miss += word[i]
		var more := m.fallbacks.size()
		_hand_off()
		_test("72 hand font", miss == "" and more > n and m.fallbacks.size() == n, "%s no glyph [%s]" % [word, miss])

	_test_draw(map, marks, arrows)
	return _log


# 本当に1回描いてみる（エラーがあれば記録に SCRIPT ERROR が出る）
func _test_draw(map: Node, ci: Control, arrows: Object) -> void:
	add_child(ci)
	var once := func() -> void:
		var words := map.get("words") as Object
		var cn := map.get("counters") as Object
		if cn != null:
			cn.set("drawn_theirs", {7: Vector2(80, 80)})
			cn.set("drawn_frame", Engine.get_process_frames())
		words.call("clear")
		var had := _todo.keys()
		words.call("add", Vector2(50, 50), [["MAIN FOB", 9, Color.BLACK]], 1)
		words.call("draw", ci)
		if arrows != null and "plus_text" in arrows:
			arrows.call("_words", ci, [], PackedVector2Array([Vector2(10, 10), Vector2(200, 100)]), 9.0, "WAVE 3", Color.RED)
		if map.get("fire") != null and "plus_text" in map.get("fire"):
			fire_word(map.get("fire"), map, ci, Vector2(100, 100), say("OUT OF RANGE"), Color.GRAY)
		print("%s test: ok drew %s, words shown %s, left hidden %d" % [TAG, had, words.get("shown"), _held.size()])
		_test_end.call_deferred(map, ci)
	ci.draw.connect(once, CONNECT_ONE_SHOT)
	ci.queue_redraw()


func _test_end(map: Node, ci: Control) -> void:
	_hand_off()
	var cn := map.get("counters") as Node
	map.set("fire", null)
	map.get("words").set("plus_map", null)
	map.free()
	if cn != null:
		cn.free()
	ci.queue_free()
