extends Node
# Defilade 軽量化MOD（defilade-lite）の入り口。同じフォルダの lite_*.gd を1つずつ部品として起動する。
# 部品は見た目と遊びを変えないものだけ。どれか1つを切るときは起動オプションに --nolite<名前>（例 --nolitempkeep）。
# 全部切るときは --nolite。

# _init で部品を作る: ja_mod の _ready の中で同期的に走るので、ゲームの main シーンより前に部品の _init が間に合う
func _init() -> void:
	name = "LiteRoot"
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	# 対戦サーバー役（子プロセス）には起動オプションが渡らない（UserArgs.sealed）。
	# 環境変数は子に引き継がれるので、--nolite* を DEFILADE_LITE_OFF に入れて子にも伝える。
	var env := OS.get_environment("DEFILADE_LITE_OFF")
	if env != "":
		for f in env.split(" ", false):
			if not args.has(f):
				args.append(f)
	else:
		var offs: PackedStringArray = []
		for f in args:
			if String(f).begins_with("--nolite"):
				offs.append(String(f))
		if not offs.is_empty():
			OS.set_environment("DEFILADE_LITE_OFF", " ".join(offs))
	if args.has("--nolite"):
		print("[lite] off: --nolite")
		return
	var dir := (get_script() as Script).resource_path.get_base_dir()
	var names: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.begins_with("lite_") and f.ends_with(".gd"):
			names.append(f)
	names.sort()
	for f in names:
		var s := load(dir.path_join(f)) as GDScript
		if s == null or not s.can_instantiate():
			push_warning("[lite] %s could not be loaded" % f)
			continue
		var n: Node = s.new()
		add_child(n)
		print("[lite] started ", f)
