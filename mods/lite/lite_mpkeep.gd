extends Node
# Defilade lite: keep the online host's Steam relay alive while the host window builds its map.
# Checked against v0.1.250. Does nothing unless the game itself paused those nodes (LoadSlices._hold).

const TAG := "[lite-mpkeep]"
const PATHS := {
	"LoadSlices": "res://scripts/core/load_slices.gd",
	"MpSplit": "res://scripts/core/mp_split.gd",
	"SteamLink": "res://scripts/core/steam_link.gd",
}

var _ls: Script = null
var _mp: Script = null
var _sl: Script = null
var _checked := false
var _dead := false
var _frames := 0          # frames kept running during the current load
var _was_active := false


func _ready() -> void:
	name = "LiteMpKeep"
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args() + PackedStringArray(OS.get_environment("DEFILADE_LITE_OFF").split(" ", false))
	if args.has("--nolitempkeep"):
		print("%s off: --nolitempkeep" % TAG)
		return
	if DisplayServer.get_name() == "headless":
		return  # the battle process: no relay, no Steam here
	get_tree().process_frame.connect(_on_frame)


func _exit_tree() -> void:
	if get_tree() != null and get_tree().process_frame.is_connected(_on_frame):
		get_tree().process_frame.disconnect(_on_frame)


func _off(why: String) -> void:
	_dead = true
	print("%s off: %s" % [TAG, why])
	if get_tree().process_frame.is_connected(_on_frame):
		get_tree().process_frame.disconnect(_on_frame)


# Wait until the game has loaded the three scripts itself, then check their shape once.
func _try_check() -> bool:
	for k: String in PATHS:
		if not ResourceLoader.has_cached(PATHS[k]):
			return false  # not loaded by the game yet: look again next frame
	var found := {}
	for d: Dictionary in ProjectSettings.get_global_class_list():
		if PATHS.has(String(d.get("class", ""))):
			found[String(d["class"])] = String(d.get("path", ""))
	for k: String in PATHS:
		if found.get(k, "") != PATHS[k]:
			_off("class %s is not at %s any more" % [k, PATHS[k]])
			return false
	_ls = load(PATHS["LoadSlices"])
	_mp = load(PATHS["MpSplit"])
	_sl = load(PATHS["SteamLink"])
	for need: Array in [[_ls, "active"], [_ls, "_held"], [_mp, "i"], [_sl, "i"]]:
		if not (String(need[1]) in need[0]):
			_off("static %s missing" % need[1])
			return false
	for f: Array in [[_ls, "_hold"], [_ls, "_let_go"], [_mp, "_pump"]]:
		if not _script_has(f[0] as Script, String(f[1])):
			_off("function %s missing" % f[1])
			return false
	# v0.1.274〜: ゲームは、ホスト自身のロードが終わってから参加者に知らせる（host_first）。つなぐ相手がまだいないので出番がない
	if "host_first" in _mp and bool(_mp.get("host_first")):
		_off("the game tells the joiners after the host's own load")
		return false
	_checked = true
	print("%s on: the host's Steam relay keeps running while the window builds its map" % TAG)
	return true


func _on_frame() -> void:
	if _dead:
		return
	if not _checked and not _try_check():
		return
	var loading := bool(_ls.get("active"))
	if not loading:
		if _was_active and _frames > 0:
			print("%s kept MpSplit/SteamLink running through %d frames of the host's load" % [TAG, _frames])
		_was_active = false
		_frames = 0
		return
	_was_active = true
	var mp = _mp.get("i")
	if mp == null or not is_instance_valid(mp) or not (mp as Node).is_inside_tree():
		return
	if not ("active" in mp):
		_off("MpSplit has no 'active'")
		return
	if not bool(mp.get("active")):
		return  # not hosting an online split match: leave everything alone
	var held = _ls.get("_held")
	if typeof(held) != TYPE_ARRAY:
		_off("LoadSlices._held is not an Array")
		return
	var kept := _keep(mp as Node, held)
	var sl = _sl.get("i")
	if sl != null and is_instance_valid(sl) and (sl as Node).is_inside_tree():
		if not ("api" in sl) or not ("on" in sl):
			_off("SteamLink has no 'api'/'on'")
			return
		if bool(sl.get("on")):
			kept = _keep(sl as Node, held) or kept
	if kept:
		_frames += 1


# Turn the node back to ALWAYS only if the game's own _hold() put it on the list with ALWAYS saved.
func _keep(n: Node, held: Array) -> bool:
	if n.process_mode == Node.PROCESS_MODE_ALWAYS:
		return true  # already running (set by us earlier this load)
	if n.process_mode != Node.PROCESS_MODE_PAUSABLE:
		return false
	for e in held:
		if typeof(e) != TYPE_ARRAY or (e as Array).size() != 2:
			_off("LoadSlices._held entries changed shape")
			return false
		if e[0] == n:
			if int(e[1]) != Node.PROCESS_MODE_ALWAYS:
				return false
			n.process_mode = Node.PROCESS_MODE_ALWAYS
			return true
	return false


# Script.has_method は、インスタンスの関数（static でないもの）を見つけられない。関数の一覧から探す
func _script_has(sc: Script, fn: String) -> bool:
	if sc.has_method(fn):
		return true
	for m: Dictionary in sc.get_script_method_list():
		if String(m.get("name", "")) == fn:
			return true
	return false
