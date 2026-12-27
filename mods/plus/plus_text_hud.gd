extends Node
# 訳表を引かずに英語を直接描いている画面のうち、戦闘中の表示とメニューの小物を直す。plus_main が起動し、node_added のたびに on_node を呼ぶ。
#   狙撃スコープ / FPVドローン / 丸い建設メニュー / チャット / 補給の数字 / 昇進の文字 / 操作ガイドのカード / 録画の共有 /
#   キー設定の質問 / PERFORMANCE の説明文 / ホスト画面の状態 / 壊れたファイルの知らせ
# 直すのは表示だけ。元の英文はゲームの変数に残し、描くときに訳すので、言語を変えても前の言語の訳は残らない。

const TAG := "[plus]"
const RING := "res://scripts/ui/build_ring.gd"
const SCOPE := "res://scripts/weapons/scope_view.gd"
const FPV := "res://scripts/weapons/fpv_pilot.gd"
const CHAT := "res://scripts/ui/chat_box.gd"
const TALLY := "res://scripts/ui/delivery_tally.gd"
const DOSSIER := "res://scripts/ui/dossier.gd"
const GUIDE := "res://scripts/ui/ui_guide.gd"
const CLIP := "res://scripts/ui/clip_share_panel.gd"
const PERF := "res://scripts/ui/perf_lab_panel.gd"
const MENU := "res://scripts/ui/tester_menu.gd"
const PAUSE := "res://scripts/ui/pause_menu.gd"
const RECORD := "res://scripts/units/service_record.gd"
const DAMAGED := "res://scripts/core/damaged_files.gd"
const KEYS := "res://scripts/core/hotkeys.gd"
const KEYS_PAGE := "res://scripts/ui/hotkeys_page.gd"
const NOTES := "res://scripts/core/patch_notes.gd"
# 更新履歴の見出し。大文字にすると、別の場所の同じ綴り（SAVES = 節約、NEW = 新しい配置）の訳を引いてしまうので、言い換える
const HEADS := {"Saves": "Saved games", "New": "New features"}

const KEY_TAKEN := "%s is the key of %s. Put %s on it?"
const LOADS_FOOT := ["Type how many, then ADD: they go down where you are looking. Each row reads the frame once the work has settled. Loads stack, so several down at once is a combination.",
	"Type how many, then ADD: they go down over the whole map. Each row reads the frame once the work has settled. Loads stack, so several down at once is a combination."]
const MAP_FOOT := "Pick a map and LOAD it to run LOADS, SWITCHES and CHECK MY PC on it. TAKE AWAY takes a part out of the picture and reads the frame either side. The men still see and hit what is taken away."

# 小さなメソッドだけを上書きする子スクリプト。ゲームの側が変わっていたら読み込みに失敗し、その場所だけ英語のまま
const RING_CODE := """extends "res://scripts/ui/build_ring.gd"
var plus: Node = null


func _rebuild(replay_animation := true) -> void:
	super(replay_animation)
	if is_instance_valid(plus) and bool(plus.call(&"on")):
		for s: Dictionary in _slices:
			s["label"] = Dossier.say(String(s["label"]))


func _centred(font: Font, at: Vector2, s: String, size: int, col: Color) -> void:
	if font != null and is_instance_valid(plus) and bool(plus.call(&"on")):
		s = Dossier.say(s)
		size = int(plus.call(&"ring_size", font, s, size, at.distance_to(_centre) < 40.0))
	super(font, at, s, size, col)
"""
const RECORD_CODE := """extends "res://scripts/units/service_record.gd"
var said := ""


func title(_short := true) -> String:
	return said
"""
const PAGE_CODE := """extends "%s"
var plus: Node = null


func draw(c: Control, lab: PerfLab, rects: Dictionary, hot: String) -> void:
	if is_instance_valid(plus) and bool(plus.call(&"perf_draw", self, c, lab, rects, hot)):
		return
	super(c, lab, rects, hot)


func plain_draw(c: Control, lab: PerfLab, rects: Dictionary, hot: String) -> void:
	super.draw(c, lab, rects, hot)
"""
# SWITCHES / CHECK / BATTLES / MIND の説明文。訳が英語より長くて増えた分だけ、板も高くする
const BODY_CODE := """extends "res://scripts/ui/perf_lab_panel.gd"._Body
var plus: Node = null
var _plus_more := 0.0
var _plus_tab := -1


func height(room: float) -> float:
	var more := 0.0
	if int(panel.tab) == _plus_tab and is_instance_valid(plus) and bool(plus.call(&"on")):
		more = _plus_more
	return super(room - more) + more


func _draw() -> void:
	_plus_more = 0.0
	_plus_tab = int(panel.tab)
	super()


func _para(text: String, at: Vector2, px: int, col: Color, width: float, lead := 14.0) -> float:
	var got: Array = plus.call(&"perf_para", text, px, width, lead) if is_instance_valid(plus) else []
	if got.is_empty():
		return super(text, at, px, col, width, lead)
	var y := at.y
	for l: String in got[0]:
		draw_string(Dossier.body_font, Vector2(at.x, y), l, HORIZONTAL_ALIGNMENT_LEFT, -1, int(got[1]), col)
		y += float(got[2])
	_plus_more += maxf(y - at.y - float(got[3]), 0.0)
	return y - at.y
"""

var L: GDScript
var mute := false                 # selftest 用: true の間は訳していない言語と同じにふるまう

var _hooks := {}                  # スクリプトの場所 -> つなぐ関数
var _refs: Array = []             # [WeakRef, 言語が変わったときに呼ぶ関数]
var _warned := {}
var _due := false
var _on_id := "?"
var _on_ok := false
var _kids := {}                   # 子スクリプト（作れなかったら null）
var _fed := {}                    # Label の id -> [その Label のために訳表へ足した文, 訳]
var _scope_fonts := {}            # ScopeView の id -> 預かっているフォント
var _guide_done: Dictionary = {}
var _names: PackedStringArray = []     # ServiceRecord の変数名
var _para := ["", ""]             # [英文, 訳文]（PERFORMANCE の説明文。同じ文を毎回探さない）
var _log: Logger = null
var _damaged_mine := false


# 「ゲームのファイルが壊れている」のエンジンのエラーを待つ。ほかのスレッドからも呼ばれる
class FileLog extends Logger:
	var hit: Callable

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool,
			_error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var what := rationale if rationale != "" else code
		if what.contains("File corrupt") and hit.is_valid():
			hit.call_deferred(what)


func _init() -> void:
	_hooks = {RING: _ring_hook, SCOPE: _scope_hook, FPV: _fpv_hook,
		CHAT: _when_ready.bind(_chat_hook), TALLY: _when_ready.bind(_tally_hook), DOSSIER: _when_ready.bind(_flash_hook),
		GUIDE: _when_ready.bind(_guide_hook), CLIP: _when_ready.bind(_clip_hook), PERF: _when_ready.bind(_perf_hook),
		MENU: _when_ready.bind(_menu_hook), PAUSE: _when_ready.bind(_pause_hook), KEYS_PAGE: _when_ready.bind(_keys_hook)}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_relang()


func _exit_tree() -> void:
	if _log != null:
		OS.remove_logger(_log)
		_log = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and not _due and is_node_ready():
		_due = true
		_relang.call_deferred()


func on_node(n: Node) -> void:
	if L == null:
		return
	var s := n.get_script() as Script
	if s == null:
		return
	var h: Variant = _hooks.get(s.resource_path)
	if h is Callable:
		(h as Callable).call(n)


# ---- 共通 ----

# 足した言語で表示しているか（英語とゲームの中国語では何もしない）
func on() -> bool:
	if mute or L == null or not Dossier.lang_on:
		return false
	var id := String(L.get("current"))
	if id != _on_id:
		_on_id = id
		_on_ok = true
		var own: Variant = L.get_script_constant_map().get("LANGS", [])
		if own is Array:
			for d: Variant in own as Array:
				if d is Dictionary and String((d as Dictionary).get("id", "")) == id:
					_on_ok = false
	return _on_ok


# 言語が変わったあと
func _relang() -> void:
	_due = false
	_para = ["", ""]
	for id: int in _fed.keys():
		_unfeed(id)
	_hotkeys_patch()
	_damaged_patch()
	_heads_patch()
	var keep: Array = []
	for r: Array in _refs:
		var n: Variant = (r[0] as WeakRef).get_ref()
		if n is Node:
			keep.append(r)
			(r[1] as Callable).call(n)
	_refs = keep


func _track(n: Node, cb: Callable) -> void:
	var keep: Array = [[weakref(n), cb]]
	for r: Array in _refs:
		if (r[0] as WeakRef).get_ref() != null:
			keep.append(r)
	_refs = keep


func _when_ready(n: Node, cb: Callable) -> void:
	if n.is_node_ready():
		cb.call(n)
	else:
		n.ready.connect(cb.bind(n), CONNECT_ONE_SHOT)


func _warn(what: String, why: String) -> void:
	if not _warned.has(what):
		_warned[what] = true
		push_warning("%s %s stays in English: the game's code has changed (%s)" % [TAG, what, why])


# 使う変数と関数がそろっているか。足りなければ1回だけ知らせて false
func _has(o: Object, what: String, vars: Array, funcs: Array) -> bool:
	var miss := ""
	if o == null:
		miss = "missing"
	else:
		for v: String in vars:
			if not v in o:
				miss = v
		for f: String in funcs:
			if not o.has_method(f):
				miss = f
	if miss == "":
		return true
	_warn(what, miss)
	return false


func _const(o: Object, n: String, fb: Variant) -> Variant:
	var s := o.get_script() as Script
	while s != null:
		var m := s.get_script_constant_map()
		if m.has(n):
			return m[n]
		s = s.get_base_script()
	return fb


func _script(path: String) -> GDScript:
	return load(path) as GDScript if ResourceLoader.exists(path) else null


# 親のスクリプトの場所と、読み込んだスクリプトを文字列から作る
func _kid(id: String, code: String, want: Array, base: String) -> GDScript:
	if _kids.has(id):
		return _kids[id] as GDScript
	_kids[id] = null
	var b := _script(base)
	var have := PackedStringArray()
	if b != null:
		for d: Dictionary in b.get_script_method_list() + b.get_script_property_list():
			have.append(String(d["name"]))
	for w: String in want:
		if not have.has(w):
			_warn(id, w)
			return null
	var g := GDScript.new()
	g.source_code = code
	if g.reload() != OK or not g.can_instantiate():
		_warn(id, "script")
		return null
	_kids[id] = g
	return g


# 子スクリプトに差し替える。set_script は変数を初期値に戻すので、写しておいて書き戻す
func _swap(n: Node, g: GDScript) -> void:
	var keep := {}
	for p: Dictionary in n.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			keep[String(p["name"])] = n.get(String(p["name"]))
	n.set_script(g)
	for k: String in keep:
		n.set(k, keep[k])
	n.set("plus", self)


# draw の合図で、ゲームの描画の前（と後）に自分の関数をはさむ
func _around(c: Control, theirs: Callable, before: Callable, after := Callable()) -> bool:
	if not c.draw.is_connected(theirs):
		return false
	c.draw.disconnect(theirs)
	c.draw.connect(before)
	c.draw.connect(theirs)
	if after.is_valid():
		c.draw.connect(after)
	return true


func _wide(f: Font, s: String, px: int) -> float:
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x


# どの言語でも切れる折り返し（語の切れ目、だめなら字の切れ目）
func _lines(f: Font, s: String, px: int, w: float) -> PackedStringArray:
	var p := TextParagraph.new()
	p.set("break_flags", TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE)
	p.width = w
	p.add_string(s, f, px)
	var out := PackedStringArray()
	for i in p.get_line_count():
		var r := p.get_line_range(i)
		out.append(s.substr(r.x, r.y - r.x).strip_edges())
	return out


# Label の英文はそのままにして、訳表の側にその文の訳を足す（ゲームがつなげて作った文なので、訳表の型では引けない物）
func _feed(l: Label, make: Callable) -> void:
	if not on():
		return
	var t := l.text
	if t == "" or Dossier.lang.has(t):
		return
	var said := String(make.call(t))
	if said == t:
		return
	var id := l.get_instance_id()
	_unfeed(id)                            # 秒数などで変わる文がたまらないように、前の1つは消す
	_fed[id] = [t, said]
	Dossier.lang[t] = said
	l.call_deferred(&"notification", NOTIFICATION_TRANSLATION_CHANGED)     # 描いている途中では変えられない


# 足した文を訳表から消す（言語が変わって別の訳表になっていれば、そのまま）
func _unfeed(id: int) -> void:
	if _fed.has(id):
		var was := _fed[id] as Array
		if String(Dossier.lang.get(was[0], "")) == String(was[1]):
			Dossier.lang.erase(was[0])
		_fed.erase(id)


# ---- 丸い建設メニュー（id 28） ----

# ゲームの不具合: 輪の色の表は、もとになる色（HudLook と Dossier）が用意される前に作られ、11色が真っ黒のままになる。
# 黒くなっている所だけ、ゲームが意図した色に戻す
func _ring_colours() -> void:
	var s := _script(RING)
	var h := _script("res://scripts/ui/hud_look.gd")
	if s == null or h == null or not s.get("_look_cols") is Dictionary or not h.get("GOLD") is Color or not h.get("SMOKE") is Color:
		return
	var gold: Color = h.get("GOLD")
	var want := {"COL_BACK": h.get("SMOKE"), "COL_EDGE_HOT": Color(gold, 0.95), "COL_TEXT": Dossier.INK, "COL_TEXT_DIM": Dossier.DIM,
		"COL_TEXT_POOR": Dossier.MUTE, "COL_COST": gold, "COL_COST_POOR": Dossier.WARN, "COL_NOTE": Dossier.DIM,
		"COL_CURRENT": Color(gold, 0.85), "COL_TRAIN": gold, "COL_TRAIN_HELD": Dossier.MUTE}
	var cols: Dictionary = s.get("_look_cols")
	for k: String in want:
		var key: Variant = s.get(k)
		if cols.get(key) is Color and (cols[key] as Color).r + (cols[key] as Color).g + (cols[key] as Color).b == 0.0:
			cols[key] = want[k]


func _ring_hook(n: Node) -> void:
	_ring_colours()
	var g := _kid("build ring", RING_CODE, ["_rebuild", "_centred", "_slices", "_centre"], RING)
	if g == null:
		return
	if g.resource_path == "":
		# ゲームのセーブは res://scripts/ui/ のノードを書かない。差し替えた後も同じ扱いになるように、場所の名前を付けておく
		g.resource_path = "res://scripts/ui/plus_build_ring.gd"
	_swap(n, g)


# 訳が長いときの字の大きさ。まんなかの丸と、分類の名前の幅に収める
func ring_size(f: Font, s: String, px: int, hub: bool) -> int:
	var room := 140.0 if hub else (120.0 if px >= 17 else INF)
	while px > 9 and _wide(f, s, maxi(roundi(float(px) * 0.8), 9)) > room:
		px -= 1
	return px


# ---- 狙撃スコープ（id 122〜125, 426〜428） ----

func _scope_hook(n: Node) -> void:
	_scope_setup.call_deferred(n.get_instance_id())       # 画面はノードを足したあとに作られる


func _scope_setup(id: int) -> void:
	var v := instance_from_id(id) as Node
	if v == null or v.is_queued_for_deletion():
		return
	if not _has(v, "sniper scope", ["_osd", "_font", "_wind_call", "_call", "_call_t", "_t", "_mag_i", "_zero", "_lased",
			"_breath", "_holding", "_rl_p", "sniper"], ["_draw_mag"]):
		return
	var osd := v.get("_osd") as Control
	var bal := _const(v, "BALLISTICS", null) as GDScript
	if osd == null:
		return
	if bal == null or not bal.has_method("hold_mils") or not _const(v, "MAGS", null) is Array:
		_warn("sniper scope", "BALLISTICS")
		return
	var mag := Control.new()               # RELOADING の英語を切り落とすための枠
	mag.name = "PlusMag"
	mag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mag.clip_contents = true
	mag.visible = false
	osd.add_child(mag)
	mag.draw.connect(_scope_rounds.bind(mag, v))
	osd.draw.connect(_scope_paint.bind(v, mag))
	_track(v, _scope_apply)
	_scope_apply(v)


# フォントを預かると、ゲームは線だけ描いて文字の前でやめる（_draw_osd）。英語に戻ったら返す
func _scope_apply(v: Node) -> void:
	var id := v.get_instance_id()
	if on():
		if v.get("_font") != null:
			_scope_fonts.clear()
			_scope_fonts[id] = v.get("_font")
			v.set("_font", null)
	elif _scope_fonts.has(id):
		v.set("_font", _scope_fonts[id])
		_scope_fonts.erase(id)


func _scope_px(h: float) -> int:
	return int(clampf(h / 64.0, 11.0, 18.0))


const SCOPE_INK := Color(0.92, 0.92, 0.9, 0.62)


func _mid(c: Control, f: Font, y: float, s: String, px: int, col: Color) -> void:
	while px > 8 and _wide(f, s, px) > c.size.x * 0.92:
		px -= 1
	c.draw_string(f, Vector2(0.0, y), s, HORIZONTAL_ALIGNMENT_CENTER, c.size.x, px, col)


func _scope_paint(v: Node, mag: Control) -> void:
	var f := _scope_fonts.get(v.get_instance_id()) as Font
	var c := v.get("_osd") as Control
	if f == null or c == null or v.get("_font") != null:
		mag.visible = false
		return
	var h := c.size.y
	var px := _scope_px(h)
	var ink := SCOPE_INK
	var top := h * 0.075
	var wind := String(v.get("_wind_call"))
	if wind != "":
		_mid(c, f, top, Dossier.say(wind), px, Color(ink, 0.5))
	var called := String(v.get("_call"))
	var left := float(_const(v, "CALL_HOLD", 4.5)) - (float(v.get("_t")) - float(v.get("_call_t")))
	if called != "" and left > 0.0:
		var hit := called == "HIT"
		_mid(c, f, top + float(px) * 1.9, Dossier.say(called), px + 2,
			Color(Color(1.0, 0.86, 0.8) if hit else ink, ink.a * clampf(left / 0.6, 0.0, 1.0) * (1.4 if hit else 1.0)))
	var y := h - h * 0.085
	_mid(c, f, y, _scope_state(v), px, ink)
	var breath := float(v.get("_breath")) / float(_const(v, "BREATH", 4.0))
	if bool(v.get("_holding")) or breath < 0.98:
		var a := Vector2(c.size.x * 0.5 - h * 0.06, y + 8.0)
		c.draw_line(a, a + Vector2(h * 0.12, 0.0), Color(ink, 0.18), 2.0)
		c.draw_line(a, a + Vector2(h * 0.12 * clampf(breath, 0.0, 1.0), 0.0), Color(ink, 0.55), 2.0)
	# 弾の絵はゲームに描かせ、その上の英語だけを枠で切り落として訳を描く
	var man: Variant = v.get("sniper")
	if not is_instance_valid(man):
		mag.visible = false
		return
	var p := float(v.get("_rl_p"))
	var word := "RELOADING" if p >= 0.0 else ("NO AMMO" if bool((man as Object).call("dry")) else "")
	var small := maxi(px - 2, 9)
	var base := y + float(px) * 0.22 - h * 0.04
	mag.position = Vector2(0.0, base - float(small) * 0.5 if word != "" else 0.0)
	mag.size = Vector2(c.size.x, h - mag.position.y)
	mag.visible = true
	mag.queue_redraw()
	if word == "":
		return
	word = Dossier.say(word)
	var shown := clampf(p / 0.1, 0.0, 1.0) * (1.0 - smoothstep(0.92, 1.0, p)) if p >= 0.0 else 1.0
	var right := minf(c.size.x * 0.5 + h * 0.66, c.size.x - h * 0.07)
	c.draw_string(f, Vector2(right - _wide(f, word, small), base - float(small) * 0.6),
		word.substr(0, ceili(shown * float(word.length()))), HORIZONTAL_ALIGNMENT_LEFT, -1, small, Color(ink, 0.62 * shown))


# 下の1行。部品ごとに訳してつなぐ
func _scope_state(v: Node) -> String:
	var mags := _const(v, "MAGS", [8.0]) as Array
	var zero := float(v.get("_zero"))
	var lased := float(v.get("_lased"))
	var out := PackedStringArray(["%dx" % int(mags[clampi(int(v.get("_mag_i")), 0, mags.size() - 1)]), Dossier.say("ZERO %d" % roundi(zero))])
	if lased > 0.0:
		out.append(Dossier.say("%d M" % roundi(lased)))
		var hold := float((_const(v, "BALLISTICS", null) as GDScript).call("hold_mils", lased, zero))
		if absf(hold) >= 0.1:
			out.append(Dossier.say("HOLD %.1f %s" % [absf(hold), "OVER" if hold > 0.0 else "UNDER"]))
	else:
		out.append(Dossier.say("R  LASE"))
	return "     ".join(out)


func _scope_rounds(mag: Control, v: Node) -> void:
	var f := _scope_fonts.get(v.get_instance_id()) as Font
	var c := v.get("_osd") as Control
	if f == null or c == null or not is_instance_valid(v.get("sniper")):
		return
	var h := c.size.y
	mag.draw_set_transform(-mag.position)
	v.set("_font", f)
	v.call("_draw_mag", mag, c.size, h - h * 0.085, _scope_px(h), SCOPE_INK)
	v.set("_font", null)


# ---- FPVドローンの画面（id 120, 429） ----
# LQ・ALT・500MW は本物のドローンの表示をまねた記号なので、そのまま

func _fpv_hook(n: Node) -> void:
	n.child_entered_tree.connect(func(c: Node) -> void:
		if c.name == &"FpvOsd":
			_fpv_setup.call_deferred(n.get_instance_id()))


func _fpv_setup(id: int) -> void:
	var n := instance_from_id(id) as Node
	if n == null or not _has(n, "drone view", ["_osd", "_font", "_raster", "_t", "phase", "quality", "drone"], ["_draw_osd", "_text"]):
		return
	var osd := n.get("_osd") as Control
	var theirs := Callable(n, &"_draw_osd")
	if osd == null or osd.has_node("PlusTop"):
		return
	if not osd.draw.is_connected(theirs):
		_warn("drone view", "_draw_osd")
		return
	var parts: Array[Control] = []         # 英語の出る帯をはさんだ上と下。帯は自分で描く
	for k: String in ["PlusTop", "PlusBottom"]:
		var c := Control.new()
		c.name = k
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.clip_contents = true
		c.visible = false
		osd.add_child(c)
		c.draw.connect(_fpv_part.bind(c, osd, n))
		parts.append(c)
	osd.draw.disconnect(theirs)
	osd.draw.connect(_fpv_paint.bind(osd, n, parts))


func _fpv_paint(osd: Control, n: Node, parts: Array[Control]) -> void:
	var size := Vector2(n.get("_raster") as Vector2i)
	var line := size.y * 0.62
	var mine := on() and size.y >= 330.0 and n.get("_font") is Font
	for i in 2:
		var c := parts[i]
		c.visible = mine
		if mine:
			c.position = Vector2(0.0, 0.0 if i == 0 else line + 8.0)
			c.size = Vector2(size.x, line - 20.0 if i == 0 else size.y - line - 8.0)
			c.queue_redraw()
	if not mine:
		n.call("_draw_osd")
		return
	_lend_font(n.get("_font") as Font)
	_fpv_word(osd, n, Vector2(40.0, line), "ACTIVE", -1)
	if fmod(float(n.get("_t")), 0.8) < 0.5:
		var warn := _fpv_warning(n)
		if warn != "":
			_fpv_word(osd, n, Vector2(size.x * 0.5, line), warn, 0)


func _fpv_warning(n: Node) -> String:
	var phases: Variant = _const(n, "Phase", {})
	if phases is Dictionary and int(n.get("phase")) == int((phases as Dictionary).get("LOST", -1)):
		return "FAILSAFE"
	var d: Variant = n.get("drone")
	if is_instance_valid(d) and "_life" in (d as Object) \
			and float((d as Object).get("_life")) / float(_const(d as Object, "ENDURANCE", INF)) > 0.85:
		return "LOW BATTERY"
	return "RSSI LOW" if float(n.get("quality")) < 0.35 else ""


func _fpv_word(c: Control, n: Node, at: Vector2, en: String, align: int) -> void:
	var s := Dossier.say(en)
	var px := 18
	while px > 11 and _wide(n.get("_font") as Font, s, px) > (400.0 if align == 0 else 170.0):
		px -= 1
	n.call("_text", c, at, s, align, px)


func _fpv_part(c: Control, osd: Control, n: Node) -> void:
	if n.get("_osd") != osd:
		return
	c.draw_set_transform(-c.position)
	n.set("_osd", c)                       # ゲームの _draw_osd は _osd に描く
	n.call("_draw_osd")
	n.set("_osd", osd)


# ドローンの画面だけの別のフォントに、いまの言語の字を貸す
func _lend_font(f: Font) -> void:
	var want: Variant = L.get("_font")
	var fb: Array[Font] = []
	if want is Font:
		fb.append(want as Font)
	if f.fallbacks != fb:
		f.fallbacks = fb


# ---- チャット（id 51, 53, 230, 329） ----

func _chat_hook(n: Node) -> void:
	if not _has(n, "chat", ["_list", "_rows", "_lines", "_open", "_scroll", "_open_most", "_idle_most", "_dirty", "_hint"], []):
		return
	var list := n.get("_list") as Node
	if list == null:
		return
	list.child_entered_tree.connect(_chat_row.bind(n))     # 行は、文を入れ終わってから足される
	_track(n, func(c: Node) -> void: c.set("_dirty", true))
	var hint := n.get("_hint") as Label
	if hint != null:
		hint.draw.connect(_feed.bind(hint, _chat_to))


# 入力欄の下の「to Anna, Boris」
func _chat_to(t: String) -> String:
	var s := Dossier.say(t)
	var form := String(Dossier.lang.get("{CHAT}=to %s", ""))
	return form.replace("%s", t.substr(3)) if s == t and form != "" and t.begins_with("to ") else s


func _chat_say(t: String) -> String:
	var s := Dossier.say(t)
	if s == t and t.ends_with(" left"):
		var full := t + " the match"
		s = Dossier.say(full)
		if s == full:
			return t
	return s


# いま足された行が、どの発言の行かを探して、ゲームの言葉だけ訳して書き直す。人の書いた文は変えない
func _chat_row(row: Node, chat: Node) -> void:
	var r := row as RichTextLabel
	if r == null or not on():
		return
	var lines := chat.get("_lines") as Array
	var opened := bool(chat.get("_open"))
	var last := maxi(lines.size() - (int(chat.get("_scroll")) if opened else 0), 0)
	var first := maxi(last - int(chat.get("_open_most") if opened else chat.get("_idle_most")), 0)
	var got := r.get_parsed_text()
	var team_tag := String(_const(chat, "TEAM_TAG", "\n"))
	var mark_tag := String(_const(chat, "MARK_TAG", "\n"))
	for i in range(first + (chat.get("_rows") as Array).size(), last):
		var l := lines[i] as Array
		var text := str(l[4])
		if int(l[1]) == 0:
			if not got.ends_with(text):
				continue
			var said := _chat_say(text)
			if said != text:
				_chat_head(r, got, text, chat)
				r.push_color(_static_col(chat, "HINT_COLOUR"))
				r.add_text(said)
				r.pop()
			return
		var team := text.begins_with(team_tag)
		text = text.trim_prefix(team_tag)
		var mark := text.begins_with(mark_tag)
		var who := str(l[2]) + ": "
		var tail := ("(team) " if team else "") + who + ("marked a spot  LOOK" if mark else text)
		if not got.ends_with(tail):
			continue
		var col: Variant = _name_colour(chat, int(l[3]))
		if not (team or mark) or not col is Color:
			return
		_chat_head(r, got, tail, chat)
		r.push_color(col as Color)
		r.add_text((Dossier.say("(team) ") if team else "") + who)
		r.pop()
		if mark:
			var xz := text.trim_prefix(mark_tag).split(" ")
			r.push_color(_static_col(chat, "TEXT_COLOUR"))
			r.add_text(Dossier.say("marked a spot  "))
			r.pop()
			r.push_meta("%s,%s" % [xz[0], xz[1] if xz.size() > 1 else "0"])
			r.push_color(Color(0.83, 0.68, 0.36))
			r.add_text(Dossier.say("LOOK"))
			r.pop()
			r.pop()
		else:
			r.push_color(_static_col(chat, "TEXT_COLOUR"))
			r.add_text(text)
			r.pop()
		return


# 行を空にして、先頭の時刻だけ書き直す
func _chat_head(r: RichTextLabel, got: String, tail: String, chat: Node) -> void:
	r.clear()
	var head := got.left(got.length() - tail.length())
	if head != "":
		r.push_color(Color(_static_col(chat, "HINT_COLOUR"), 0.7))
		r.add_text(head)
		r.pop()


func _static_col(o: Object, n: String) -> Color:
	var c: Variant = (o.get_script() as Script).get(n)
	return c if c is Color else Color(0.94, 0.95, 0.96)


# 名前の色（ゲームの _redraw と同じ決め方）。決められなければ null
func _name_colour(chat: Node, bits: int) -> Variant:
	var game := _script("res://scripts/core/game.gd")
	var hunt := _script("res://scripts/modes/hunt.gd")
	var mine := _script("res://scripts/core/player_colour.gd")
	if game == null or hunt == null or mine == null or not mine.has_method("of"):
		return null
	if bits >> 4 > 0 or bool(hunt.get("on")):
		var own: Variant = mine.call("of", bits & 15, bits >> 4)
		return (own as Color).lerp(Color.WHITE, 0.3) if own is Color else null
	var three := bool(game.get("three_sides"))
	var cols: Variant = game.get("TEAM_ACCENT") if three else (chat.get_script() as Script).get("TEAM_COLOUR")
	if not cols is Array or (cols as Array).is_empty():
		return null
	var c: Variant = (cols as Array)[clampi(bits & 15, 0, (cols as Array).size() - 1 if three else 1)]
	if three and c is Color:
		return (c as Color).lerp(Color.WHITE, 0.3)
	return c


# ---- 補給の数字の場所に出る HOME / CREW（id 77） ----
# 描く間だけ訳した写しに入れ替える（元の行は音の回数にも使われる）

func _tally_hook(n: Node) -> void:
	if not _has(n, "delivery tally", ["_live", "_surface"], ["_draw_all"]):
		return
	var c := n.get("_surface") as Control
	if c == null or not _around(c, Callable(n, &"_draw_all"), _tally_before.bind(n), _tally_after.bind(n)):
		_warn("delivery tally", "_draw_all")


func _tally_before(n: Node) -> void:
	if not on():
		return
	for e: Dictionary in n.get("_live") as Array:
		var rows := e["rows"] as Array
		for r in rows.size():
			var en := String((rows[r] as Array)[0])
			if en != "HOME" and en != "CREW":
				continue
			# 訳表の HOME はキーボードのキーの名前なので、「帰還」は別のキーで引く
			var said := String(Dossier.lang.get("{TALLY}=HOME", en)) if en == "HOME" else Dossier.say(en)
			if said == en:
				continue
			if not e.has("plus_rows"):
				e["plus_rows"] = rows
				e["rows"] = rows.duplicate(true)
			((e["rows"] as Array)[r] as Array)[0] = said


func _tally_after(n: Node) -> void:
	for e: Dictionary in n.get("_live") as Array:
		if e.has("plus_rows"):
			e["rows"] = e["plus_rows"]
			e.erase("plus_rows")


# ---- 昇進した兵士の上に出る階級（id 80） ----

func _flash_hook(n: Node) -> void:
	if not _has(n, "rank flash", ["_fx", "game"], ["draw_flashes"]):
		return
	var fx := n.get("_fx") as Control
	if fx == null:
		return
	if not "d" in fx or _kid("rank flash", RECORD_CODE, ["title", "grade", "faction", "trade"], RECORD) == null:
		_warn("rank flash", "_fx")
		return
	fx.draw.connect(_flash_paint.bind(fx, n))
	_track(n, _flash_apply)
	_flash_apply(n)


# _fx.d が空だと、ゲームは自分では描かない
func _flash_apply(n: Node) -> void:
	var fx := n.get("_fx") as Control
	if fx != null:
		fx.set("d", null if on() else n)


# 階級の名前だけ訳を返す記録に一瞬差し替えて、ゲームに描かせる
func _flash_paint(fx: Control, n: Node) -> void:
	if fx.get("d") != null:
		return
	var g := _kids.get("rank flash") as GDScript
	var vets := _script("res://scripts/units/veterancy.gd")
	var book: Variant = vets.call("book", n.get("game")) if vets != null and vets.has_method("book") else null
	var back: Array = []
	if book is Object and is_instance_valid(book) and "flashes" in (book as Object) and "bodies" in (book as Object):
		var bodies := (book as Object).get("bodies") as Dictionary
		for f: Dictionary in (book as Object).get("flashes") as Array:
			var s: Variant = bodies.get(int(f["id"]))
			if not is_instance_valid(s) or not "record" in (s as Object):
				continue
			var rec: Variant = (s as Object).get("record")
			if not rec is Object or (rec as Object).get_script() == g:
				continue
			back.append([s, rec])
			(s as Object).set("record", _said_record(rec as Object, g))
	n.call("draw_flashes", fx)
	for b: Array in back:
		(b[0] as Object).set("record", b[1])


func _said_record(rec: Object, g: GDScript) -> Object:
	if _names.is_empty():
		for p: Dictionary in rec.get_property_list():
			if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				_names.append(String(p["name"]))
	var out: Object = g.new()
	for k: String in _names:
		out.set(k, rec.get(k))
	out.set("said", Dossier.say(String(rec.call("title", false))))
	return out


# ---- 操作ガイドのカードの OFF / ALL / ON / RED（id 118） ----

func _guide_hook(n: Node) -> void:
	if not _has(n, "guide card", ["_card", "_layout"], ["_draw_card", "_verb_width"]):
		return
	var c := n.get("_card") as Control
	if c == null or not _around(c, Callable(n, &"_draw_card"), _guide_before.bind(n)):
		_warn("guide card", "_draw_card")
		return
	_track(n, func(g: Node) -> void: g.set("_layout", {}))       # 次のフレームで組み直される


func _guide_before(n: Node) -> void:
	var lay := n.get("_layout") as Dictionary
	if not on() or is_same(lay, _guide_done):
		return
	_guide_done = lay
	if not lay.get("rows") is Array or not lay.has("verb_w"):
		return
	var most := float(lay["verb_w"])
	var room := most + 8.0                 # 説明の文はもう折り返してあるので、右の余白の分だけ
	for row: Array in lay["rows"] as Array:
		if String(row[0]) in ["OFF", "ALL", "ON", "RED"]:
			row[0] = Dossier.say(String(row[0]))
			most = maxf(most, float(n.call("_verb_width", row[0])))
	lay["verb_w"] = minf(most, room)


# ---- 録画を選ぶ Windows の窓（id 232） ----

func _clip_hook(n: Node) -> void:
	if not _has(n, "clip file window", ["_col"], ["_choose", "_chosen"]):
		return
	var col := n.get("_col") as Node
	if col == null:
		return
	for b in col.get_children():
		_clip_button(b, n)
	col.child_entered_tree.connect(_clip_button.bind(n))


func _clip_button(b: Node, n: Node) -> void:
	var theirs := Callable(n, &"_choose")
	if b is Button and (b as Button).pressed.is_connected(theirs):
		(b as Button).pressed.disconnect(theirs)
		(b as Button).pressed.connect(_clip_choose.bind(n))


func _clip_choose(n: Node) -> void:
	var title := Dossier.say("Choose a recording")
	var clip := _script("res://scripts/core/clip_share.gd")
	var ext: Variant = clip.get("EXTS") if clip != null else null
	if not on() or title == "Choose a recording" or not ext is Array:
		n.call("_choose")
		return
	var stars := PackedStringArray()
	for x: Variant in ext as Array:
		stars.append("*." + str(x))
	DisplayServer.file_dialog_show(title, OS.get_system_dir(OS.SYSTEM_DIR_MOVIES), "", false, DisplayServer.FILE_DIALOG_MODE_OPEN_FILE,
		PackedStringArray([",".join(stars) + ";" + Dossier.say("Videos").replace(";", " ")]), Callable(n, &"_chosen"))


# ---- キー設定の「もう使われている」の質問（id 244） ----
# ゲームは型を先に訳してから英語の名前を入れるので、名前が訳されない。型を英語のまま返せば、
# 入れ終わった文をもう一度引くとき（_wrap）に、型と名前がいっしょに訳される

func _hotkeys_patch() -> void:
	if on() and Dossier.lang.has(KEY_TAKEN):
		if not Dossier.lang.has("{PLUS}=" + KEY_TAKEN):
			Dossier.lang["{PLUS}=" + KEY_TAKEN] = Dossier.lang[KEY_TAKEN]
		Dossier.lang[KEY_TAKEN] = KEY_TAKEN
	elif Dossier.lang.has("{PLUS}=" + KEY_TAKEN):
		Dossier.lang[KEY_TAKEN] = Dossier.lang["{PLUS}=" + KEY_TAKEN]
		Dossier.lang.erase("{PLUS}=" + KEY_TAKEN)


# ---- キー設定の図のキー（id 92） ----
# ゲームは幅に入らない言葉を英語のまま2行に分け、1語ずつ引く（WHOLE / BLOCK が「異常なし / 建物」になる）。
# 図だけが使う "short" を、訳し終わって切れ目を入れた言葉に替えた写しを渡す

var _spaced := RegEx.create_from_string("^[\\x{0020}-\\x{052f}\\x{1e00}-\\x{1eff}\\x{2060}]+$")
var _names_kept := {}
var _keys_en := {}      # id -> ゲームの元の行

func _keys_hook(n: Node) -> void:
	_track(n, _keys_words)
	_keys_words(n)
	for c: Variant in [n, n.get("_list")]:    # 一覧と右の説明
		if c is Control:
			(c as Control).draw.connect(_key_names)


# キーの名前（DOWN など）は、図のキーと同じ英語のまま出す。訳すと「撃たれて倒れた」の DOWN などと同じ言葉になってしまう。
# draw の合図はゲームの描画の直前に来るので、その間だけ訳を外し、描き終わったら戻す
func _key_names() -> void:
	if not on() or not _names_kept.is_empty():
		return
	for k: String in ["UP", "DOWN", "LEFT", "RIGHT", "DELETE", "INSERT", "HOME", "END", "SPACE", "ENTER", "PAGE UP", "PAGE DOWN"]:
		if Dossier.lang.has(k):
			_names_kept[k] = Dossier.lang[k]
			Dossier.lang[k] = k
	# 一覧の見出しの COMMAND は「命令」。HUD の COMMAND（指揮）とは別の言葉にする
	if Dossier.lang.has("COMMAND (KEY LIST)") and Dossier.lang.has("COMMAND"):
		_names_kept["COMMAND"] = Dossier.lang["COMMAND"]
		Dossier.lang["COMMAND"] = Dossier.lang["COMMAND (KEY LIST)"]
	_names_back.call_deferred(Dossier.lang)


func _names_back(map: Dictionary) -> void:
	for k: String in _names_kept:
		map[k] = _names_kept[k]
	_names_kept.clear()


func _keys_words(_n: Node = null) -> void:
	var h := _script(KEYS)
	if h == null:
		return
	h.call("row", &"")
	var by: Variant = h.get("_by_id")
	if not by is Dictionary:
		_warn("keys", "_by_id")
		return
	var rows := by as Dictionary
	for id: Variant in _keys_en:
		if rows.has(id):
			rows[id] = _keys_en[id]
	_keys_en.clear()
	if not on():
		return
	var f: Font = Dossier.font(620, 14, 0.0)
	for id: Variant in rows.keys():
		var r: Dictionary = rows[id]
		var en := String(r.get("short", r.get("name", "")))
		var said := Dossier.say(en)
		if en == "" or said == en:
			continue
		var mine := r.duplicate()
		mine["short"] = key_word(f, said)
		if mine["short"] != said and not Dossier.lang.has(mine["short"]):
			Dossier.lang[mine["short"]] = said    # 広いキーで1行に入るときは、切れ目の無い元の言葉を描かせる
		_keys_en[id] = r
		rows[id] = mine


# 2行に分かれるよう、空白の無い長い言葉に切れ目を入れる
func key_word(f: Font, s: String) -> String:
	var room := 42.0
	# 空白で語を分ける言葉は、語の途中で折らない（狭いキーでは「…」で切れる）
	if s.contains(" ") or _wide(f, s, 8) <= room or _spaced.search(s) != null:
		return s
	for px: int in [8, 7]:
		var l := _lines(f, s, px, room)
		if l.size() == 2:
			return " ".join(l)
	return s


# ---- PERFORMANCE の LOADS / MAP / ZOOM の下の説明文（id 271） ----
# ゲームは英語を折り返してから1行ずつ訳表を引くので、2行以上の文は訳されない。
# 高さ0の板にページを描かせると、下の説明文だけが描かれない（_para の bottom）。そこへ訳を折り返して描く

const PAGES := [["_loads_page", "res://scripts/ui/perf_loads_page.gd", 46.0, 14.0], ["_map_page", "res://scripts/ui/perf_map_page.gd", 41.0, 13.0],
	["_zoom_page", "res://scripts/ui/perf_zoom_page.gd", 41.0, 13.0]]


func _perf_hook(n: Node) -> void:
	var body := n.get("_body") as Control if "_body" in n else null
	if body == null or not _has(body, "PERFORMANCE notes", ["_loads_page", "_map_page", "_zoom_page"], []) \
			or not _has(n, "PERFORMANCE notes", ["tab", "lab"], []):
		return
	if _has(body, "PERFORMANCE texts", ["panel", "_rects", "_hot"], ["_para", "height", "_draw"]):
		var kid := _kid("PERFORMANCE texts", BODY_CODE, [], PERF)
		if kid != null and body.get_script() != kid:
			_swap(body, kid)
	var board := Control.new()
	board.name = "PlusBoard"
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.visible = false
	body.add_child(board)
	body.move_child(board, 0)              # 数字の入力欄より後ろ
	board.draw.connect(_perf_paint.bind(board, body))
	body.draw.connect(func() -> void: board.visible = false)      # 使うページが、このあとの描画で出す
	for i in PAGES.size():
		var at := String(PAGES[i][0])
		var g := _kid(at, PAGE_CODE % String(PAGES[i][1]), ["draw", "height", "_line", "_row_h"], String(PAGES[i][1]))
		if g == null:
			continue
		var page: Object = g.new()
		var old: Variant = body.get(at)
		if old is Object:
			for p: Dictionary in (old as Object).get_property_list():
				if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
					page.set(String(p["name"]), (old as Object).get(String(p["name"])))
			page.set_meta("plus_old", old)      # 入力欄の合図が古いページにつながっていても困らないように
		page.set("plus", self)
		page.set_meta("plus_kind", i)
		body.set(at, page)


# ほかのタブの説明文（_Body._para から）。[行, 字の大きさ, 行の間, 英語のときの高さ]。空なら、ゲームがそのまま描く
# （日本語と中国語は、ゲームが全文を訳してから折り返すので、そのままでよい）
func perf_para(text: String, px: int, width: float, lead: float) -> Array:
	if not on():
		return []
	var said := Dossier.say(text)
	if said == text or Dossier.is_cjk(said):
		return []
	var f: Font = Dossier.body_font
	var high := lead * float(_lines(f, text, px, width).size())
	var out := _lines(f, said, px, width)
	if lead * float(out.size()) > high:        # 1段だけ小さくしてみる
		lead *= float(px - 1) / float(px)
		px -= 1
		out = _lines(f, said, px, width)
	return [out, px, lead, high]


# ページの draw から呼ばれる。false なら、ゲームがそのまま描く
func perf_draw(page: Object, c: Control, lab: Node, rects: Dictionary, hot: String) -> bool:
	var board := c.get_node_or_null("PlusBoard") as Control
	if not on() or board == null:
		return false
	board.set_meta("plus_job", [page, lab, rects, hot])
	board.size = Vector2(c.size.x, 0.0)
	board.visible = true
	board.queue_redraw()
	return true


func _perf_paint(board: Control, body: Control) -> void:
	var job := board.get_meta("plus_job", []) as Array
	if job.size() != 4 or not is_instance_valid(job[1]):
		return
	var page := job[0] as Object
	var kind := int(page.get_meta("plus_kind"))
	page.call("plain_draw", board, job[1], job[2], job[3])
	var text := _perf_text(page, kind, job[1] as Node)
	if text == "":
		return
	var said := _say_para(text)
	var f: Font = Dossier.body_font
	var pad := float(_const(body.get("panel") as Object, "PAD", 16.0)) if "panel" in body else 16.0
	var top := _perf_foot(page, job[1] as Node) + float(PAGES[kind][2])
	var low := body.size.y - 4.0
	var px := 10
	var lead := float(PAGES[kind][3])
	var out := _lines(f, said, px, body.size.x - pad * 2.0)
	while px > 8 and said != text and top + lead * float(out.size() - 1) > low:
		px -= 1
		lead = float(PAGES[kind][3]) * float(px) / 10.0
		out = _lines(f, said, px, body.size.x - pad * 2.0)
	for i in out.size():
		if top + lead * float(i) > low:
			break
		board.draw_string(f, Vector2(pad, top + lead * float(i)), out[i], HORIZONTAL_ALIGNMENT_LEFT, -1, px, Dossier.DIM)


# 表の下の端。行の高さは画面の高さで変わるので、いまの行の高さでのページの高さから出す
func _perf_foot(page: Object, lab: Node) -> float:
	var rh := float(page.get("_row_h"))
	var lo := float(_const(page, "ROW_H_MIN", 0.0))
	var hi := float(_const(page, "ROW_H_MAX", 1.0))
	var more: Array = [lab.get("game")] if int(page.get_meta("plus_kind")) == 1 else []
	var a := float(page.callv("height", [0.0] + more))
	var b := float(page.callv("height", [100000.0] + more))
	page.set("_row_h", rh)
	return a + (b - a) * (rh - lo) / maxf(hi - lo, 0.01) - float(_const(page, "FOOT", 0.0))


# いま下に出る英文。中に小文字で入る地図や行の名前は、大文字の形で訳してから入れておく
func _perf_text(page: Object, kind: int, lab: Node) -> String:
	var line := String(page.get("_line"))
	var low := {}
	if kind == 0:
		if line != "":
			return line
		var loads := _script("res://scripts/core/perf_loads.gd")
		var ld: Variant = loads.call("of", lab) if loads != null and loads.has_method("of") else null
		return String(LOADS_FOOT[1 if ld is Object and bool((ld as Object).get("whole_map")) else 0])
	if kind == 1:
		if line == "":
			return MAP_FOOT
		var pick := _const(page, "PICK", null) as GDScript
		if pick != null and pick.has_method("words") and pick.has_method("size_words"):
			if line.begins_with("Builds "):
				low[String(pick.call("words", lab.get("game")))] = true
			elif line.begins_with("Size: "):
				for w: Variant in pick.call("size_words", lab.get("game")) as Array:
					low[str(w)] = true
	else:
		var zoom := _const(page, "ZOOM", null) as GDScript
		if zoom == null or not page.has_method("_foot_words"):
			return line
		var z: Variant = zoom.call("of", lab)
		if line == "" and z is Object:
			line = String(page.call("_foot_words", z, lab, not ((z as Object).get("check") as Dictionary).is_empty()))
		if line.begins_with("Timing "):
			for r: Variant in zoom.get_script_constant_map().get("ROWS", []) as Array:
				low[str((r as Array)[1])] = true
	for w: String in low:
		var said := Dossier.say(w)
		if said != w and w != "":
			line = line.replace(w.to_lower(), said)
	return line


# 文をつないだ説明文。まるごと → つながった文の長い順に引く
func _say_para(text: String) -> String:
	if _para[0] == text:
		return _para[1]
	var parts := text.split(". ", false)
	for i in parts.size() - 1:
		parts[i] = parts[i].strip_edges() + "."
	parts[parts.size() - 1] = parts[parts.size() - 1].strip_edges()
	var out := PackedStringArray()
	var from := 0
	while from < parts.size():
		for to in range(parts.size(), from, -1):
			var en := " ".join(parts.slice(from, to))
			var said := Dossier.say(en)
			if said != en or to == from + 1:
				out.append(said)
				from = to
				break
	var s := " ".join(out)
	if String(L.get("current")) in ["ja", "zh_TW"]:
		s = "".join(out)
	_para = [text, s]
	return s


# ---- ホスト画面の状態（id 296） ----

func _menu_hook(n: Node) -> void:
	if n.has_method("_refresh_res"):          # 解像度の行は、訳し終わった文字を覚えたままになる
		_track(n, func(m: Node) -> void: m.call("_refresh_res"))
	if not _has(n, "host page", ["_host_status"], []):
		return
	var l := n.get("_host_status") as Label
	if l != null:
		l.draw.connect(_feed.bind(l, _each_line))


func _pause_hook(n: Node) -> void:
	if n.has_method("_refresh_res"):
		_track(n, func(m: Node) -> void: m.call("_refresh_res"))


func _each_line(t: String) -> String:
	var out := PackedStringArray()
	for s in t.split("\n"):
		out.append(Dossier.say(s))
	return "\n".join(out)


# ---- 更新履歴の見出し ----

func _heads_patch() -> void:
	var g := _script(NOTES)
	if g == null or not g.has_method("updates"):
		_warn("patch notes headings", "patch_notes.gd")
		return
	var can := on()
	for e: Variant in g.call("updates"):
		for b: Variant in ((e as Dictionary).get("blocks", []) if e is Dictionary else []):
			if not b is Dictionary or (b as Dictionary).get("k") != "label":
				continue
			for was: String in HEADS:
				if (b as Dictionary)["t"] == (was if can else HEADS[was]):
					(b as Dictionary)["t"] = HEADS[was] if can else was
					break


# ---- 壊れたファイルの知らせ（id 327） ----

func _damaged_patch() -> void:
	var g := _script(DAMAGED)
	if g == null or not g.has_method("words") or not g.has_method("damaged_line") or not "on" in g:
		_warn("damaged files notice", "damaged_files.gd")
		return
	var can := on() and _damaged_words(g) != String(g.call("words"))
	if can and not _damaged_mine and bool(g.get("on")):
		if _log == null:
			var l := FileLog.new()
			l.hit = _damaged_said
			_log = l
			OS.add_logger(_log)
		_damaged_mine = true
		g.set("on", false)
	elif not can and _damaged_mine:
		_damaged_mine = false
		g.set("on", true)


func _damaged_words(g: GDScript) -> String:
	return _each_line(String(g.call("words")))


func _damaged_said(message: String) -> void:
	var g := _script(DAMAGED)
	if not _damaged_mine or g == null or not bool(g.call("damaged_line", message)):
		return
	_damaged_mine = false                  # 1回だけ
	var gfx := g.get_script_constant_map().get("GFX_FALLBACK") as GDScript
	if gfx != null and bool(gfx.get("match_begun")) or "--damagedquiet" in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		return
	OS.alert(_damaged_words(g), "Defilade")
	get_tree().quit()


# ---- 起動テスト ----

func selftest() -> Array[String]:
	var out: Array[String] = []
	var test := func(what: String, ok: bool, got: Variant = "") -> void:
		out.append(("ok " if ok else "NG ") + what + ("" if ok else " [%s]" % str(got)))
	var was: Dictionary = Dossier.lang
	var words := was.duplicate()
	words.merge({"FREE": "試F", "RELOADING": "試R", "ZERO %d": "試Z %d", "R  LASE": "試L", "you are the host": "試H", "%s left the match": "%s 試X",
		"(team) ": "試T ", "marked a spot  ": "試M ", "LOOK": "試K", "{TALLY}=HOME": "試HOME", "CREW": "試CREW", "OFF": "試OFF",
		"{CHAT}=to %s": "%s 試宛", "Setting up.": "Kurz gesagt wird hier noch alles aufgebaut und eingerichtet.", "The battles are off.": "戦闘は切ってある。", "LINE ONE.": "試1。", "LINE TWO %d.": "試2 %d。", KEY_TAKEN: "%s は %s のキー。%s？"}, true)
	Dossier.lang = words
	L.call("_compile", words)
	mute = false
	_relang()
	test.call("language", on(), L.get("current"))
	if not on():
		return out

	# 使う変数と関数がゲームに残っているか
	for w: Array in [[SCOPE, ["_osd", "_font", "_wind_call", "_call", "_call_t", "_t", "_mag_i", "_zero", "_lased", "_breath", "_holding", "_rl_p", "sniper", "_draw_mag", "_draw_osd"]],
			[FPV, ["_osd", "_osd_vp", "_font", "_raster", "_t", "phase", "quality", "drone", "_draw_osd", "_text"]],
			[CHAT, ["_list", "_rows", "_lines", "_open", "_scroll", "_open_most", "_idle_most", "_dirty", "_hint", "_redraw"]],
			[TALLY, ["_live", "_surface", "_draw_all"]], [DOSSIER, ["_fx", "game", "draw_flashes"]],
			[GUIDE, ["_card", "_layout", "_draw_card", "_verb_width"]], [CLIP, ["_col", "_choose", "_chosen"]],
			[PERF, ["_body", "tab", "lab"]], [MENU, ["_host_status"]], [DAMAGED, ["words", "damaged_line"]]]:
		var s := _script(String(w[0]))
		var have := PackedStringArray()
		if s != null:
			for d: Dictionary in s.get_script_method_list() + s.get_script_property_list():
				have.append(String(d["name"]))
		var miss := (w[1] as Array).filter(func(x: String) -> bool: return not have.has(x))
		test.call("parts " + String(w[0]).get_file(), miss.is_empty(), miss)

	# 丸い建設メニュー
	var ring := _script(RING).new() as Control
	add_child(ring)
	if (ring.get_script() as Script).resource_path == RING:
		_ring_hook(ring)
	test.call("ring colours", ((_script(RING).get("_look_cols") as Dictionary).values() as Array).all(func(x: Color) -> bool: return x.r + x.g + x.b > 0.0))
	test.call("ring swapped", ring.get("plus") == self, (ring.get_script() as Script).resource_path)
	ring.set("_cats", [0])
	ring.call("_rebuild", false)
	var cat := String((_const(ring, "CAT_NAME", ["?"]) as Array)[0])
	test.call("ring label", String(((ring.get("_slices") as Array)[0] as Dictionary)["label"]) == Dossier.say(cat), ring.get("_slices"))
	# ゲームの関数の中から呼ばれても、こちらの関数が使われるか（v0.1.274〜 の変換済みコードがじかに呼ばないか）
	ring.set("_slices", [])
	ring.set("_cats", [0, 1])
	ring.set("_cat", 0)
	ring.call("_cancel")
	var inner := ring.get("_slices") as Array
	test.call("ring via the game's own call", not inner.is_empty() and String((inner[0] as Dictionary)["label"]) == Dossier.say(cat), inner)
	ring.set("_cats", [0])
	mute = true
	ring.call("_rebuild", false)
	test.call("ring in English", String(((ring.get("_slices") as Array)[0] as Dictionary)["label"]) == cat, ring.get("_slices"))
	mute = false
	ring.free()

	# スコープの下の行
	var scope := _script(SCOPE).new() as Node
	scope.set("_zero", 300.0)
	var state := _scope_state(scope)
	test.call("scope line", state.contains("試Z 300") and state.contains("試L"), state)
	scope.free()

	# チャット
	var chat := _script(CHAT).new() as Node
	add_child(chat)
	chat.set_process(false)
	if not (chat.get("_list") as Node).child_entered_tree.is_connected(_chat_row):
		_chat_hook(chat)
	var now := Time.get_ticks_msec()
	chat.set("_lines", [[now, 0, "", 0, "you are the host"], [now, 0, "", 0, "Anna left"], [now, 2, "Anna", 0, "LOOK"], [now, 2, "Anna", 0, "§t hello"], [now, 2, "Anna", 0, "§m 10 20"]])
	var want := ["試H", "Anna 試X", "Anna: LOOK", "試T Anna: hello", "Anna: 試M 試K"]
	for opened: bool in [false, true]:
		chat.set("_open", opened)
		chat.set("_dirty", true)
		chat.call("_redraw")
		var got := (chat.get("_rows") as Array).map(func(x: RichTextLabel) -> String: return x.get_parsed_text())
		var ok := got.size() == want.size()
		for i in mini(got.size(), want.size()):
			ok = ok and String(got[i]).ends_with(String(want[i])) and (opened or got[i] == want[i])
		test.call("chat rows, open %s" % opened, ok, got)
	mute = true
	chat.set("_dirty", true)
	chat.call("_redraw")
	test.call("chat in English", ((chat.get("_rows") as Array)[0] as RichTextLabel).get_parsed_text().ends_with("you are the host"))
	mute = false
	test.call("chat: to", _chat_to("to Anna, Boris") == "Anna, Boris 試宛", _chat_to("to Anna, Boris"))
	chat.free()

	# 補給の数字
	var tally := _script(TALLY).new() as Node
	add_child(tally)
	if not (tally.get("_surface") as Control).draw.is_connected(_tally_before):
		_tally_hook(tally)
	test.call("tally hooked", (tally.get("_surface") as Control).draw.is_connected(_tally_before))
	var rows := [["HOME", "A"], ["CREW", "B"], ["+3", "C"]]
	(tally.get("_live") as Array).append({"rows": rows})
	_tally_before(tally)
	var shown: Array = ((tally.get("_live") as Array)[0] as Dictionary)["rows"]
	test.call("tally words", shown[0][0] == "試HOME" and shown[1][0] == "試CREW" and shown[2][0] == "+3", shown)
	_tally_after(tally)
	test.call("tally restored", is_same(((tally.get("_live") as Array)[0] as Dictionary)["rows"], rows) and rows[0][0] == "HOME", rows)
	(tally.get("_live") as Array).clear()
	tally.free()

	# 階級の名前
	var kid := _kid("rank flash", RECORD_CODE, ["title", "grade", "faction", "trade"], RECORD)
	test.call("rank record", kid != null)
	if kid != null:
		var rec: Object = _script(RECORD).new()
		rec.set("grade", 2)
		var said := _said_record(rec, kid)
		test.call("rank name", int(said.get("grade")) == 2 and String(said.call("title", false)) == Dossier.say(String(rec.call("title", false))), said.call("title", false))

	# 更新履歴の見出し
	var heads := func() -> Array:
		var found := []
		for e: Dictionary in _script(NOTES).call("updates"):
			for b: Dictionary in e["blocks"]:
				if b["k"] == "label" and (HEADS.has(b["t"]) or HEADS.values().has(b["t"])):
					found.append(b["t"])
		return found
	_heads_patch()
	test.call("patch headings", (heads.call() as Array).all(func(x: String) -> bool: return HEADS.values().has(x)), heads.call())
	mute = true
	_heads_patch()
	test.call("patch headings in English", (heads.call() as Array).all(func(x: String) -> bool: return HEADS.has(x)), heads.call())
	mute = false
	_heads_patch()

	# 操作ガイドのカード
	Dossier.type()
	var guide := _script(GUIDE).new() as Node
	guide.set("_layout", {"rows": [["OFF", PackedStringArray()], ["WHEEL", PackedStringArray()]], "verb_w": 34.0})
	_guide_before(guide)
	test.call("guide card", String(((guide.get("_layout") as Dictionary)["rows"] as Array)[0][0]) == "試OFF", guide.get("_layout"))
	guide.free()

	# PERFORMANCE の説明文
	for p: Array in PAGES:
		test.call("notes " + String(p[1]).get_file(), _kid(String(p[0]), PAGE_CODE % String(p[1]), ["draw", "height", "_line", "_row_h"], String(p[1])) != null)
	test.call("notes, by sentence", _say_para("LINE ONE. LINE TWO 5. Left as it is.").begins_with("試1。"), _say_para("LINE ONE. LINE TWO 5. Left as it is."))
	test.call("wrap", _lines(Dossier.body_font, "ทดสอบการตัดบรรทัดภาษาไทยที่ไม่มีช่องว่างเลยแม้แต่ช่องเดียว", 10, 80.0).size() > 1)

	# PERFORMANCE のほかのタブ
	var para := perf_para("Setting up.", 10, 120.0, 14.0)
	test.call("panel text wraps", para.size() == 4 and (para[0] as PackedStringArray).size() > 1 and int(para[1]) == 9 and float(para[3]) == 14.0, para)
	test.call("panel text left to the game", perf_para("The battles are off.", 10, 120.0, 14.0).is_empty() and perf_para("Not in the table.", 10, 120.0, 14.0).is_empty())
	mute = true
	test.call("panel text in English", perf_para("Setting up.", 10, 120.0, 14.0).is_empty())
	mute = false
	var panel := _script(PERF).new() as Node
	add_child(panel)
	var body := panel.get("_body") as Control
	if not body.has_node("PlusBoard"):
		_perf_hook(panel)
	test.call("panel swapped", body.get("plus") == self and body.get("panel") == panel and body.get_script() == _kids.get("PERFORMANCE texts"), body.get_script())
	for q: Array in PAGES:
		var page: Variant = body.get(String(q[0]))
		test.call("panel page " + String(q[0]), page is Object and (page as Object).get("plus") == self, page)
	var tall := float(body.call("height", 700.0))
	body.set("_plus_tab", panel.get("tab"))
	body.set("_plus_more", 28.0)
	test.call("panel grows", is_equal_approx(float(body.call("height", 700.0)), tall + 28.0), [tall, body.call("height", 700.0)])
	panel.free()

	# つなげた文の Label と、キー設定の質問
	var l := Label.new()
	add_child(l)
	l.text = "LINE ONE.\nLINE TWO 7."
	_feed(l, _each_line)
	test.call("host page lines", l.tr(l.text) == "試1。\n試2 7。" and l.text.begins_with("LINE"), l.tr(l.text))
	mute = true
	_relang()
	test.call("host page in English", not Dossier.lang.has(l.text) and Dossier.lang[KEY_TAKEN] != KEY_TAKEN)
	mute = false
	_relang()
	l.free()
	var ask := Dossier.say(Dossier.say(KEY_TAKEN) % ["X", "OFF", "RELOADING"])
	test.call("hotkey question", ask == "X は 試OFF のキー。試R？", ask)

	# 図のキー
	Dossier.lang["WHOLE BLOCK"] = "建物全体を戻す"
	Dossier.lang["FRAME RATE"] = "フレームレート"
	L.call("_compile", Dossier.lang)
	_keys_words()
	var book := _script(KEYS)
	var kw := func(id: StringName) -> String: return String((book.call("row", id) as Dictionary).get("short", ""))
	var two: PackedStringArray = _script("res://scripts/ui/hotkey_board.gd").call("two_lines", kw.call(&"floor_whole"), Dossier.font(620, 14, 0.0), 8, 42.0)
	test.call("drawn key", two.size() == 2 and "".join(two) == "建物全体を戻す", two)
	mute = true
	_keys_words()
	test.call("drawn key in English", kw.call(&"floor_whole") == "WHOLE BLOCK", kw.call(&"floor_whole"))
	mute = false

	Dossier.lang = was
	L.call("_compile", was)
	_relang()
	return out
