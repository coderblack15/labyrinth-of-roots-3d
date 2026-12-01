extends Node
# Tap test for the 3D board (1 Dec 2026). Opens a battle, waits for your turn, then taps every gold
# square many times at random spots inside it and counts how often the board picks that square,
# with the old pick (pieces within 48 px first, then square tops) and the new forgiving one.
# Run: xvfb-run -s "-screen 0 540x1170x24" godot --path . --resolution 540x1170 tools/tap_test.tscn -- --battle=nest
var main

func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	add_child(main)
	for i in 3000:
		if i % 200 == 0:
			print("TAPWAIT ", i, " ", main.battle != null and main.battle.get("cur_unit") != null)
		await get_tree().process_frame
		var b = main.battle
		if b != null and b.cur_unit != null and b.cur_unit.side == "you" and not b.reach.is_empty() and b.overlays.size() > 0:
			break
	for i in 90:
		await get_tree().process_frame
	var b = main.battle
	var cam: Camera3D = b.world.cam
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var tot := 0
	var ok_new := 0
	var ok_old := 0
	var sq: float = b._sq_px() if b.has_method("_sq_px") else 0.0
	var spread := float(OS.get_environment("TAP_SPREAD")) if OS.get_environment("TAP_SPREAD") != "" else 0.35
	for p in b.reach.keys():
		if not (p is Vector2i) or p == b.cur_unit.pos:
			continue
		for k in 40:
			# a finger lands somewhere within the middle 70% of the square
			var off: Vector3 = Vector3(rng.randf_range(-spread, spread), 0, rng.randf_range(-spread, spread)) * b.TS
			var sp: Vector2 = cam.unproject_position(b.tile_pos(p) + off)
			tot += 1
			if b.pick(sp) == p:
				ok_new += 1
			if _old_pick(b, sp) == p:
				ok_old += 1
	print("TAPTEST square=%dpx taps=%d new=%.1f%% old=%.1f%%" % [int(sq), tot, 100.0 * ok_new / max(1, tot), 100.0 * ok_old / max(1, tot)])
	var img := get_viewport().get_texture().get_image()
	img.save_png(OS.get_environment("TAP_SHOT") if OS.get_environment("TAP_SHOT") != "" else "user://tap_test.png")
	get_tree().quit()

func _old_pick(b, sp: Vector2):
	var cam: Camera3D = b.world.cam
	var best = null
	var bd := 48.0
	for u in b.living():
		var wp: Vector3 = u.piv.global_position
		if cam.is_position_behind(wp):
			continue
		var d: float = cam.unproject_position(wp).distance_to(sp)
		if d < bd:
			bd = d
			best = u.pos
	if best != null:
		return best
	return b._pick_square(sp)
