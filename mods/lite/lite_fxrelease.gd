extends Node
# Defilade lite: when the player is back in the main menu (the still MenuPicture, nothing loaded
# behind it but the empty "picture village"), let go of the last match's explosion sheets.
# Why: game.gd:5736 keeps ExplosionFX's sheets over the menu on purpose, and set_plate_style()
# (explosion_fx.gd:3919-3946) keeps the old style's sheets until the new style's are loaded. So a
# 2nd match on another ground style (grass/snow/desert) stacks both sets in video memory, which on
# this PC counts against the process commit (memory.md). Releasing them in the menu makes the next
# match load into the space they leave.
# Only the game's own states are used: release_sheets() is what the game itself calls in the menu
# when the effect tier changes (game.gd:3988-3999); _mix_set = null / _deal_keep.clear() /
# _deal_loaded = -1 are what let_go_undealt() and _load_bags() do. _deal_loaded = -1 makes the next
# set_plate_style() reload for any style (also the empty style), exactly as after a tier change.
# Screen side only (the headless battle process is restarted for every match).
# Checked against v0.1.250. Off with the launch option --nolitefxrelease.

const TAG := "[lite-fxrelease]"
const PATHS := {
	"Game": "res://scripts/core/game.gd",
	"ExplosionFX": "res://scripts/fx/explosion_fx.gd",
	"LoadSlices": "res://scripts/core/load_slices.gd",
}
const POOL := "res://scripts/fx/explosion_pool.gd"
const GAME_VARS := ["cfg", "soldiers", "_menu_backdrop", "_explosions"]
const GAME_FUNCS := ["_picture_village"]
const FX_VARS := ["plate_style", "_sets", "_xg_sets", "_partner_sets", "_mix_set", "_xg_room",
	"_deal_keep", "_deal_loaded", "_burst_age"]
const FX_FUNCS := ["release_sheets", "set_plate_style"]
const POLL_S := 0.5
const STEADY_S := 3.0       # the menu state must hold this long (no load, no PLAY in between)
const REPORT_AFTER_S := 2.0 # read the video memory again after the deferred frees

var _ls: Script = null
var _checked := false
var _dead := false
var _t := 0.0
var _steady := 0.0
var _done := false          # released once during the current menu visit
var _waited_said := false
var _report_t := -1.0
var _vid_before := 0


func _ready() -> void:
	name = "LiteFxRelease"
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args() + PackedStringArray(OS.get_environment("DEFILADE_LITE_OFF").split(" ", false))
	if args.has("--nolitefxrelease"):
		print("%s off: --nolitefxrelease" % TAG)
		set_process(false)
		return
	if DisplayServer.get_name() == "headless":
		set_process(false)  # the battle process: nothing is drawn, and it is restarted per match
		return
	set_process(true)


func _off(why: String) -> void:
	_dead = true
	set_process(false)
	print("%s off: %s" % [TAG, why])


static func _has_func(s: Script, fn: String) -> bool:
	for m: Dictionary in s.get_script_method_list():
		if String(m.get("name", "")) == fn:
			return true
	return false


# Wait until the game has loaded the scripts itself, then check their shape once.
func _try_check() -> bool:
	for k: String in PATHS:
		if not ResourceLoader.has_cached(PATHS[k]):
			return false
	var found := {}
	for d: Dictionary in ProjectSettings.get_global_class_list():
		if PATHS.has(String(d.get("class", ""))):
			found[String(d["class"])] = String(d.get("path", ""))
	for k: String in ["ExplosionFX", "LoadSlices"]:
		if found.get(k, "") != PATHS[k]:
			_off("class %s is not at %s any more" % [k, PATHS[k]])
			return false
	_ls = load(PATHS["LoadSlices"])
	if _ls == null or not ("active" in _ls):
		_off("LoadSlices.active missing")
		return false
	var fx_s: Script = load(PATHS["ExplosionFX"])
	for f: String in FX_FUNCS:
		if fx_s == null or not _has_func(fx_s, f):
			_off("ExplosionFX.%s() missing" % f)
			return false
	var game_s: Script = load(PATHS["Game"])
	for f: String in GAME_FUNCS:
		if game_s == null or not _has_func(game_s, f):
			_off("Game.%s() missing" % f)
			return false
	# v0.1.274〜: 新しい爆発（ExplosionPool）では、前の試合の画像をゲームが試合の前に手放す（game.gd の let_go_undealt）
	var pool := load(POOL) as Script if ResourceLoader.exists(POOL) else null
	if pool != null and "on" in pool and bool(pool.get("on")):
		_off("the game lets go of the last match's sheets itself")
		return false
	_checked = true
	print("%s on: the last match's explosion sheets are let go behind the menu's picture" % TAG)
	return true


func _game() -> Node:
	var g := get_tree().root.get_node_or_null(^"Main")
	if g == null or g.get_script() == null or (g.get_script() as Script).resource_path != PATHS["Game"]:
		return null
	return g


# True only in the front-end menu with the still picture up and the empty picture village behind
# it: not in a match, not in the in-match menu, not while anything is being built.
func _in_menu(g: Node) -> bool:
	if bool(_ls.get("active")):
		return false  # a match (or the village) is being built
	if g.get_node_or_null(^"MenuPicture") == null:
		return false  # no still picture: a live backdrop could be drawing explosions
	if not bool(g.get("_menu_backdrop")):
		return false  # PLAY was pressed (game.gd:4330) or a real match is up
	var cfg = g.get("cfg")
	if cfg == null or not ("backdrop" in cfg) or not bool(cfg.get("backdrop")):
		return false  # the world loaded now is not the menu's village
	if not bool(g.call("_picture_village")):
		return false
	var men = g.get("soldiers")
	if typeof(men) != TYPE_ARRAY or not (men as Array).is_empty():
		return false
	return true


func _process(delta: float) -> void:
	if _dead:
		return
	if _report_t >= 0.0:
		_report_t -= delta
		if _report_t < 0.0:
			var now := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576)
			print("%s video memory %d MB -> %d MB" % [TAG, _vid_before, now])
	_t += delta
	if _t < POLL_S:
		return
	var step := _t
	_t = 0.0
	if not _checked and not _try_check():
		return
	var g := _game()
	if g == null or not _in_menu(g):
		_steady = 0.0
		_done = false  # left the menu (or never there): the next visit may release again
		_waited_said = false
		return
	if _done:
		return
	_steady += step
	if _steady < STEADY_S:
		return
	var fx = g.get("_explosions")
	if fx == null or not is_instance_valid(fx):
		return
	for v: String in FX_VARS:
		if not (v in fx):
			_off("ExplosionFX.%s missing" % v)
			return
	if String(fx.get("plate_style")) == "" and (fx.get("_sets") as Array).is_empty():
		_done = true  # nothing loaded (e.g. the last match had no ground style): nothing to do
		return
	# A blast still playing from the match's last seconds keeps its sheet bound: wait for it.
	for a: float in (fx.get("_burst_age") as PackedFloat32Array):
		if a >= 0.0:
			if not _waited_said:
				_waited_said = true
				print("%s waiting for the last blasts to finish" % TAG)
			return
	_release(fx)
	_done = true


func _release(fx: Node) -> void:
	var style := String(fx.get("plate_style"))
	var n := _count_textures(fx)
	_vid_before = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576)
	fx.call("release_sheets")         # the game's own menu-side release (game.gd:3996)
	fx.set("_mix_set", null)          # as _load_bags():2228 / let_go_undealt():3983
	var keep = fx.get("_deal_keep")
	if typeof(keep) == TYPE_ARRAY:
		(keep as Array).clear()       # as set_plate_style():3946
	fx.set("_xg_room", null)          # every reader checks null (explosion_fx.gd:5910, 6376, 6653)
	fx.set("_deal_loaded", -1)        # as let_go_undealt():3989: the next set_plate_style() reloads
	_report_t = REPORT_AFTER_S
	print("%s the last match's explosion sheets let go behind the menu's picture (%s, about %d textures)" % [
		TAG, style if style != "" else "default", n])


static func _count_textures(fx: Node) -> int:
	var seen := {}
	var sets: Array = []
	for k: String in ["_sets", "_xg_sets", "_partner_sets"]:
		var a = fx.get(k)
		if typeof(a) == TYPE_ARRAY:
			sets.append_array(a)
	for k: String in ["_mix_set", "_xg_room", "_xg_hind", "_smoke_set", "_launch_set"]:
		if k in fx:
			sets.append(fx.get(k))
	for s in sets:
		if s == null or not (s is Object):
			continue
		for f: String in ["tex", "data", "flow", "shadow", "depth", "soft"]:
			if not (f in s):
				continue
			var arr = s.get(f)
			if typeof(arr) != TYPE_ARRAY:
				continue
			for t in arr:
				if t != null:
					seen[t] = true
	return seen.size()
