extends Node
# Defilade lite: keep the online host's Steam relay alive while the host window builds its map.
# Does nothing unless the game itself paused those nodes (LoadSlices._hold).
# v0.1.274〜（host_first）: ゲームは、ホスト自身のロードが終わってから参加者を呼ぶ。ここでは、ホストの画面が
# 対戦側のプロセスにつながってマップを作り始めたところで呼ぶ（全員が同時にロードする）。
# 全員がそろうまで戦闘を止める仕組み（_first / _said_ready / NetHold）はゲームのまま。クイックマッチには何もしない。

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
var _first := false       # v0.1.274〜 の順番（ホストが先）のゲームか
var _told := ""           # もう参加者を呼んだ試合（MpSplit.nonce）
var _told_lobby := 0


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
	_first = "host_first" in _mp and bool(_mp.get("host_first"))
	if _first and not _script_has(_mp, "_first_tick"):
		_off("function _first_tick missing")
		return false
	_checked = true
	print("%s on: the host's Steam relay keeps running while the window builds its map" % TAG)
	return true


func _on_frame() -> void:
	if _dead:
		return
	if not _checked and not _try_check():
		return
	if _told != "":
		_watch_told()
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
	if _first and not _call_them(mp as Node):
		return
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


# v0.1.274〜: 参加者を今呼ぶ。true = 中継を動かし続けてよい（呼んだ試合）
func _call_them(mp: Node) -> bool:
	for v: String in ["nonce", "_first", "_said_ready", "_on_ready", "_quick_match", "_lobby_id", "_outer"]:
		if not (v in mp):
			_off("MpSplit has no '%s'" % v)
			return false
	var n := String(mp.get("nonce"))
	if n == "" or not bool(mp.get("_first")) or bool(mp.get("_quick_match")) or mp.get("_outer") == null:
		return false
	if _told == n:
		return true
	if bool(mp.get("_said_ready")):
		return false
	var tell: Callable = mp.get("_on_ready")
	if not tell.is_valid():
		return false
	_told = n
	_told_lobby = int(mp.get("_lobby_id"))
	print("%s the players are called now: they load while this window builds its own map" % TAG)
	tell.call()
	return true


# ホストが自分のロード中にやめたとき。ゲームは state が "starting" のときだけロビーを開き直すので、代わりに開き直す
func _watch_told() -> void:
	var mp = _mp.get("i")
	if mp == null or not is_instance_valid(mp) or String(mp.get("nonce")) != _told:
		_told = ""
		return
	if bool(mp.get("_said_ready")):
		_told = ""      # ホストのロードも終わった。あとはゲームのまま
		return
	if bool(mp.get("active")):
		return
	_told = ""
	var link = _sl.get("i")
	if link == null or not is_instance_valid(link):
		return
	for lb: Node in (link as Node).get_parent().get_children():
		if "lobby" in lb and "state" in lb and lb.has_method("reopen") and lb.has_method("i_am_owner"):
			if _told_lobby != 0 and int(lb.get("lobby")) == _told_lobby and String(lb.get("state")) == "ready" and bool(lb.call("i_am_owner")):
				print("%s the match closed before the host's map was up: the lobby is open again" % TAG)
				lb.call("reopen")
			return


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
