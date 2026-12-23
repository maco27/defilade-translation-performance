extends Node
# defilade-translation-performance の入口。plus_proxy.c が autoload として登録する（ゲームの main シーンより先に動く）。
# ここは小さく保ち、なるべく変えない。
#   1. 自動更新（plus_update.gd）を、本体とは切り離して起動する。本体が壊れた版を出しても、次の版で直せるように
#   2. 本体（plus_main.gd: 言語・軽量化の部品）を起動する
#   このmodが要る版（GAME.txt）よりゲームが古いときは、本体を起動しない。自動更新だけ動かす
# 起動オプション: --noplusupdate 自動更新を止める（ほかのオプションは plus_main.gd）

const AUTO_UPDATE := true     # 公開版では true（build.ps1 が書き換える）。手元の試し用の部品を消さないよう、ふだんは false


func _ready() -> void:
	var dir := (get_script() as Script).resource_path.get_base_dir()
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	var test := OS.get_environment("DEFILADE_PLUS_UPDATE_API") != ""
	# 対戦のサーバー役（画面なしの子のプロセス）では更新しない
	if (AUTO_UPDATE or test) and not args.has("--noplusupdate") and (DisplayServer.get_name() != "headless" or test):
		_start(dir.path_join("plus_update.gd"), "PlusUpdate")
	var need := FileAccess.get_file_as_string(dir.path_join("GAME.txt")).strip_edges() if FileAccess.file_exists(dir.path_join("GAME.txt")) else ""
	var game := _game_version()
	if need != "" and game != "" and game.naturalnocasecmp_to(need) < 0:
		print("[plus] off: this mod needs game v%s, this is v%s" % [need, game])
		return
	_start(dir.path_join("plus_main.gd"), "PlusMain")


# ゲームの版（0.1.261 など）。分からなければ ""（そのときは今までどおり動かす）
func _game_version() -> String:
	if OS.get_environment("DEFILADE_PLUS_GAME") != "":     # 動作確認用
		return OS.get_environment("DEFILADE_PLUS_GAME")
	var p := "res://scripts/core/build_stamp.gd"
	var s := load(p) as GDScript if ResourceLoader.exists(p) else null
	var v := String(s.get_script_constant_map().get("VERSION", "")) if s != null else ""
	return v if v.get_slice_count(".") >= 3 else ""


func _start(p: String, n: String) -> Node:
	if not FileAccess.file_exists(p):
		return null
	var s := load(p) as GDScript
	if s == null or not s.can_instantiate():
		push_warning("[plus] %s could not be loaded" % p)
		return null
	var node: Node = s.new()
	node.name = n
	add_child(node)
	return node
