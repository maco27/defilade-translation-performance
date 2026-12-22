extends Node
# defilade-translation-performance の入口。plus_proxy.c が autoload として登録する（ゲームの main シーンより先に動く）。
# ここは小さく保ち、なるべく変えない。
#   1. 自動更新（plus_update.gd）を、本体とは切り離して起動する。本体が壊れた版を出しても、次の版で直せるように
#   2. 本体（plus_main.gd: 言語・軽量化の部品）を起動する
# 起動オプション: --noplusupdate 自動更新を止める（ほかのオプションは plus_main.gd）

const AUTO_UPDATE := true     # 公開版では true（build.ps1 が書き換える）。手元の試し用の部品を消さないよう、ふだんは false


func _ready() -> void:
	var dir := (get_script() as Script).resource_path.get_base_dir()
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	var test := OS.get_environment("DEFILADE_PLUS_UPDATE_API") != ""
	# 対戦のサーバー役（画面なしの子のプロセス）では更新しない
	if (AUTO_UPDATE or test) and not args.has("--noplusupdate") and (DisplayServer.get_name() != "headless" or test):
		_start(dir.path_join("plus_update.gd"), "PlusUpdate")
	_start(dir.path_join("plus_main.gd"), "PlusMain")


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
