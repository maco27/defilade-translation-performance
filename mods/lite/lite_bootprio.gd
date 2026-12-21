extends Node
# Defilade lite: run the boot (launch -> menu) at "below normal" CPU priority, so the rest of the PC
# stays responsive while Defilade loads; back to "normal" two frames after the menu is up (after the
# boot prefetch wait, game.gd:4006), long before a battle process could be started.
# Screen side only. Off with the launch option --nolitebootprio.

const TAG := "[lite-bootprio]"
const MAX_MS := 120000

var _tree: SceneTree = null
var _up_frames := 0


func _init() -> void:
	name = "LiteBootPrio"
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args() \
			+ PackedStringArray(OS.get_environment("DEFILADE_LITE_OFF").split(" ", false))
	if args.has("--nolitebootprio") or OS.get_name() != "Windows" \
			or DisplayServer.get_name() == "headless":
		return
	_tree = Engine.get_main_loop() as SceneTree
	if _tree == null:
		return
	if _set_class("BelowNormal"):
		_tree.process_frame.connect(_on_frame)
		print("%s the boot runs at below-normal priority" % TAG)


func _on_frame() -> void:
	var g := _tree.root.get_node_or_null(^"Main")
	if g != null and "tester_menu" in g and g.get("tester_menu") != null:
		_up_frames += 1
	if _up_frames < 2 and Time.get_ticks_msec() < MAX_MS:
		return
	_tree.process_frame.disconnect(_on_frame)
	_set_class("Normal")
	print("%s back to normal priority at %d ms" % [TAG, Time.get_ticks_msec()])


static func _set_class(cls: String) -> bool:
	var cmd := "(Get-Process -Id %d).PriorityClass = '%s'" % [OS.get_process_id(), cls]
	return OS.create_process("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", cmd]) > 0
