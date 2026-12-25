extends Node
## Defilade 軽量化: 対戦サーバー役（DEFILADE_BATTLE + headless の子プロセス）だけで働く。
## ① ホスト開始後、Engine.max_fps を 90 に抑える（75 未満は不可: game.gd:24005-24013 の
##    経路探索の予算が frame_ema > 13.3 ms で減るため）
## ② エフェクトのシートを半分の解像度にする（FxSheets.pin = 1。Game._ready の game.gd:3070 より前に必要）

const FPS_CAP := 90
const HALF_FX := true

var is_battle: bool = OS.get_environment("DEFILADE_BATTLE") != "" \
		and DisplayServer.get_name() == "headless" \
		and not OS.get_environment("DEFILADE_LITE_OFF").split(" ", false).has("--nolitebattle")
var _said_cap := false
var _mine := 0      # 自分が入れた上限
var _was := 0       # その前の値


func _init() -> void:
	name = "LiteBattle"
	if not is_battle:
		return
	# ② ここ（autoload の段階）なら Game._ready より前。--fullfx / --halffx を指定していれば従う
	if HALF_FX and not UserArgs.args.has("--fullfx") and not UserArgs.args.has("--halffx"):
		FxSheets.pin = 1
		print("[lite] battle: effect sheets pinned to half size (this process draws nothing)")
	# ③ 対空の空中炸裂の巨大な絵(最大 8628x6144 を30枚)を読まない。描かないので不要。
	#    当たり判定・破片・地面の穴は plates_on と無関係(analysis/bugs.md #1)。名前で引いて、無ければ何もしない
	var sa := load("res://scripts/fx/shell_airburst.gd") as Script
	if sa != null and "plates_on" in sa:
		sa.set("plates_on", false)
		print("[lite] battle: airburst sheets off: ", sa.get("plates_on"))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # 窓側の一時停止でツリーが止まっても動く
	process_priority = 2147483647             # そのフレームの最後に入れ直す
	set_process(is_battle)


func _process(_delta: float) -> void:
	var want := _cap()
	if want <= 0:
		# 抑えなくてよくなったら（物理が 60 Hz に戻ったなど）、自分が入れた上限だけを元に戻す
		if _mine > 0 and Engine.max_fps == _mine:
			Engine.max_fps = _was
		_mine = 0
		return
	if Engine.max_fps != want:
		if _mine == 0 or Engine.max_fps != _mine:
			_was = Engine.max_fps
		Engine.max_fps = want
		_mine = want
		if not _said_cap:
			_said_cap = true
			print("[lite] battle: frame cap %d (physics %d Hz)" % [want, Engine.physics_ticks_per_second])


func _cap() -> int:
	if LoadSlices.active or Benchmark.active:
		return 0
	var sp: SoloSplit = SoloSplit.i
	if sp == null or not is_instance_valid(sp):
		return 0
	var hosted = sp.get("_hosted_ms")
	if not (hosted is int) or int(hosted) < 0 or sp.get("_ended") == true:
		return 0
	# 刻み1回につき「刻みのないフレーム」が2回ある速さ（= 物理 Hz × 3）より下げない。
	# AI の実行（game.gd:27313-27350）とスナップショットの送信（net_game.gd:1651）は刻みのないフレームで行われ、
	# 予約フラグは1つしかないため、刻みのないフレームが刻みより少ないと AI の回数が減る。
	var want := maxi(FPS_CAP, Engine.physics_ticks_per_second * 3)
	if want >= 140:
		return 0   # 物理 60 Hz の試合（兵数上限 150 未満）では、ほぼ減らせないので触らない
	# 本人の上限（設定の FPS）がこれ以下なら、もともと軽いので触らない
	var g = sp.game
	if g != null and is_instance_valid(g) and g.quality != null:
		var user_cap := int(g.quality.fps_cap)
		if user_cap > 0 and user_cap <= want:
			return 0
	return want
