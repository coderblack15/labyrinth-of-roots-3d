extends Node
# Demolitions test for the 3D board (1 Dec 2026). Opens the Nest as a story fight carrying a Waspstill kit,
# then on your turn opens Demolitions, throws an Iron Wasp at a pillar and brings it down toward the foes,
# scatters caltrops and walks a foe onto them, and sets a mine. Prints what it saw and what goes back (dmu).
# Run: xvfb-run -s "-screen 0 540x1170x24" godot --path . --resolution 540x1170 tools/demo_test.tscn -- "--from2d=?d=roots&f=boss&dmr=2&dmsl=1&dm=iwasp.2,nest.1,stone.3,calf.2,rm-roots.1"
var main
var shot := 0

func _snap(n: String) -> void:
	var dir := OS.get_environment("DEMO_SHOTS")
	if dir == "":
		return
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/%d-%s.png" % [dir, shot, n])
	shot += 1

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _ready() -> void:
	main = load("res://main.tscn").instantiate()
	add_child(main)
	var b
	for i in 4000:
		await get_tree().process_frame
		b = main.battle
		if b != null and b.cur_unit != null and b.cur_unit.id == "you" and not b.over:
			break
		if b != null and b.cur_unit != null and b.cur_unit.id != "you" and b.active == b.cur_unit:
			b.picked.emit({"type": "end"})
	await _frames(30)
	var you = b.cur_unit
	print("DEMOTEST cards ", you.cards, " kit ", you.kit)
	b.picked.emit({"type": "kit"})
	await _frames(10)
	b.picked.emit({"type": "card", "card": "dm_iwasp"})
	await _frames(10)
	var pil := Vector2i(-1, -1)
	for p in b.sq_targets(you, "dm_iwasp"):
		if b.raw(p) == "P":
			pil = p
	print("DEMOTEST iwasp targets ", b.sq_targets(you, "dm_iwasp").size(), " pillar ", pil)
	await _snap("aim")
	b.picked.emit({"type": "tile", "pos": pil})
	await _frames(10)
	print("DEMOTEST info: ", b.ui.info_lbl.text.substr(0, 160))
	b.picked.emit({"type": "tile", "pos": pil})
	await _frames(150)
	await _snap("which-way")
	var foe_hp := []
	for u in b.living("foe"):
		foe_hp.append([u.name, u.pos, u.hp])
	print("DEMOTEST foes before fall ", foe_hp)
	b.picked.emit({"type": "tile", "pos": pil + Vector2i(0, -1)})
	await _frames(200)
	await _snap("fallen")
	var line := []
	for i in range(0, 4):
		var q: Vector2i = pil + Vector2i(0, -i)
		line.append([q, b.raw(q)])
	print("DEMOTEST after fall ", line, " gren_n ", b.gren_n)
	foe_hp = []
	for u in b.units:
		if u.side == "foe":
			foe_hp.append([u.name, u.pos, u.hp, u.alive])
	print("DEMOTEST foes after fall ", foe_hp)
	# caltrops, then walk a foe across them
	you.acted = false
	var ct: Array = b.sq_targets(you, "dm_calf")
	var cp: Vector2i = ct[0]
	await b.dm_use(you, "dm_calf", cp)
	var f = null
	for u in b.living("foe"):
		f = u
	var from: Vector2i = cp + Vector2i(1, 0) if b.at(cp + Vector2i(1, 0)) == null and b.tile(cp + Vector2i(1, 0)) not in ["#", "w", null] else cp + Vector2i(-1, 0)
	f.pos = from
	f.node.position = b.tile_pos(from)
	var hp0: int = f.hp
	await b.move_along(f, [from, cp, cp + (cp - from)])
	print("DEMOTEST caltrops at ", cp, ": foe hp ", hp0, " -> ", f.hp, " stopped at ", f.pos)
	# a mine beside you
	you.acted = false
	var mt: Array = b.sq_targets(you, "dm_mine")
	print("DEMOTEST mine targets ", mt.size(), " name ", b.card_name(you, "dm_mine"))
	if not mt.is_empty():
		await b.dm_use(you, "dm_mine", mt[0])
		print("DEMOTEST traps ", b.traps.keys())
	print("DEMOTEST used ", main.demo_used(), " grenade ok ", b.card_ok(you, "dm_iwasp"), " nest ok ", b.card_ok(you, "dm_nest"))
	await _snap("traps")
	get_tree().quit()
