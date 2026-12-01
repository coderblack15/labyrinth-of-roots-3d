# The tactics battle on a 3D board, played by the 2D game's Tactical Advantage rules:
# a speed bar sets the turn order; each unit moves and plays one card, either order,
# then faces a way. d20 + hit against AC; from the side +2, from behind +4. The ground
# counts (scripts/tactics/maps.gd, GROUND). ◆ Resonance grows 1 a turn, 3 at most, and
# pays for the big cards. Drop the captain and the rest break.
# The pieces are chess pieces crowned with the 2D game's painted emblems.
# Created by: Adrian Blackshire and Claude.
extends Node3D

signal picked(ev)

const M = preload("res://scripts/models.gd")
const LOOK = preload("res://scripts/look.gd")
const MAPS = preload("res://scripts/tactics/maps.gd")
const DG = preload("res://scripts/explore/dungeons.gd")
const TOKEN = preload("res://shaders/token.gdshader")
const TS := 1.5       # one square (was 1.2; widened 1 Dec 2026 so squares are easy to tap)
const TS0 := 1.2      # the old square, which the overview camera distance was tuned for
const LV := 0.45      # one level of height (the boards rise in steps)
const SINK := 0.12    # how far sinking ground sits down
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var main
var world
var ui
var rng := RandomNumberGenerator.new()
var board := {}
var W := 0
var H := 0
var G := []            # [y][x] ground char (as drawn: P pillar, p broken pillar, = steps)
var L := []            # [y][x] level, 0 to 3
var tile_nodes := {}
var overlays := {}
var ov_mats := {}
var tmat := {}           # the board's stone, frame and dressing materials (see _make_tile)
var units := []
var active = null
var auto := false
var fast := false
var turns := 0
var over := false
var result := ""
var root: Node3D
var log_lines := []

# camera
var cam_turn := 0
var cam_yaw := 0.0
var cam_zoom := 1.0
var cam_spin := 0.0          # fx: the boss sweep turns the camera once round the table
var shake_off := Vector3.ZERO # fx: the table jolts on a heavy blow
var fx                         # scripts/tactics/fx.gd: weather, sound, weighty pieces, the cinematic camera
var last_from := Vector2i.ZERO # where the last blow came from, so a piece rocks and falls away from it
var cam_pan := Vector3.ZERO
var cam_focus := Vector3.ZERO
var drag_from := Vector2.ZERO
var piece_drag := false     # dragging your own piece to a square (see _drag_show)
var drag_to = null          # the square it would go to
var drag_path: Node3D = null
var dragging := false
var press := false
var fingers := {}
var pinch_d := 0.0

# the player's turn
var reach := {}
var sel_card := ""
var pend = null
var undo_to = null

func setup(key: String) -> void:
	board = MAPS.board(key)
	G = []
	for row in board.grid:
		var r := []
		for ch in row:
			r.append(ch)
		G.append(r)
	H = G.size()
	W = G[0].size()
	L = []
	var hs: Array = board.get("heights", [])
	for y in H:
		var r := []
		for x in W:
			r.append(int(hs[y][x]) if y < hs.size() and hs[y][x] != "#" else 0)
		L.append(r)

# ---------------------------------------------------------------- the board
const COVER := {"roots": "roots", "heart": "roots", "sand": "rocks", "hesk": "rocks", "east": "rocks", "noon": "rocks",
	"mere": "crates", "well": "crates", "siege": "crates", "tithe": "crates", "vell": "crates", "rime": "ice", "melt": "ice",
	"glass": "crystal", "ink": "crystal", "fen": "reeds", "jungle": "reeds", "welling": "reeds", "lead": "reeds", "moon": "reeds"}

func build() -> void:
	th = DG.THEMES.get(board.get("theme", "roots"), DG.THEMES.roots)
	cover = "eggs" if board.get("dress", "") == "nest" else COVER.get(board.get("theme", "roots"), "roots")
	if board.stage == "void":
		_void_stage()
	else:
		world.build(board.stage)
	for k in ["grid", "ryytaa", "sp_a", "sp_b", "sp_c", "sp_d"]:
		if world.props.has(k):
			world.props[k].visible = false
	for e in world.props.get("eggs", []):
		e.queue_free()
	for wb in world.props.get("webs", []):
		wb.visible = false
	world.props.eggs = []
	world.set_light("torch", 0.01)
	world.torch_light.visible = false
	world.player.visible = false
	world.player.process_mode = Node.PROCESS_MODE_DISABLED
	world.set_physics_process(false)
	world.set_process_unhandled_input(false)
	world.joy.visible = false
	world.cam_fixed = true
	# lift the lid off the cave: the board is seen from above, like a table in a diorama
	for n in world.stage.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var bb := mi.global_transform * mi.get_aabb()
		var sh := mi.material_override as ShaderMaterial
		if sh and sh.shader and sh.shader.resource_path.contains("shaft"):
			mi.visible = false
		if bb.position.y > 4.5 or mi.name in ["Cave", "Silk"] or (mi.get_parent() and mi.get_parent().name in ["Cave", "Silk"]):
			mi.visible = false
	root = Node3D.new()
	root.name = "Board"
	world.stage.add_child(root)
	_make_ov_mats()
	var floor_m := _stone(th.floor[0], (th.floor[1] as Color).lightened(0.06), 0.3)
	var side_m := _stone(th.wall[0], th.wall[1], 0.35)
	var high_m := _stone(th.wall[0], (th.wall[1] as Color).lightened(0.18), 0.3)
	var root_m := _stone(th.trim[0], th.trim[1], 0.6)
	var egg_m := LOOK.egg_mats()
	var lines := StandardMaterial3D.new()
	lines.albedo_texture = _frame_tex()
	lines.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lines.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# the board's own slab, so the grid reads as a board laid in the cave
	var slab := M.part(root, M.box(W * TS + 0.5, 0.3, H * TS + 0.5), side_m, Vector3(0, -0.16, 0))
	slab.name = "Slab"
	tmat = {"floor": floor_m, "side": side_m, "high": high_m, "root": root_m, "egg": egg_m, "lines": lines}
	for y in H:
		for x in W:
			_make_tile(Vector2i(x, y))
	for y in H:
		for x in W:
			if G[y][x] in ["P", "#"]:
				_pillar_growth(tile_nodes[Vector2i(x, y)], Vector2i(x, y))
	_rim()
	var story_foes: Dictionary = main.get("foes") if main.get("foes") is Dictionary else {}
	if story_foes.is_empty():
		for u in board.units:
			spawn(u[0], Vector2i(u[1], u[2]))
	else:
		# a story fight from the 2D game: its own foe takes the dungeon foes' squares (a captain's first)
		var slots := []
		var caps0: Array = board.get("captains", [])
		for u in board.units:
			if MAPS.unit(u[0]).side == "foe":
				if u[0] in caps0:
					slots.push_front(Vector2i(u[1], u[2]))
				else:
					slots.append(Vector2i(u[1], u[2]))
			else:
				spawn(u[0], Vector2i(u[1], u[2]))
		for i in min(int(story_foes.count), slots.size()):
			spawn("story_foe", slots[i], story_foes.unit.duplicate())
	# the Kithcaller's beast and your company, sent over from the 2D game, take the squares beside you
	var extra := []
	if main.get("kith") is Dictionary and not main.kith.is_empty():
		extra.append(["kith", main.kith])
	if main.get("company") is Array:
		for i in main.company.size():
			extra.append(["co%d" % i, main.company[i]])
	var you = me()
	if you != null:
		for e in extra:
			var near := []
			for r in [1, 2]:
				for dy in range(-r, r + 1):
					for dx in range(-r, r + 1):
						if max(abs(dx), abs(dy)) == r:
							near.append(you.pos + Vector2i(dx, dy))
			for q in near:
				var tq = tile(q)
				if tq != null and tq != "#" and tq != "w" and tq != "~" and at(q) == null and abs(level(q) - level(you.pos)) <= 1:
					spawn(e[0], q, e[1])
					break
	# a warm lamp over the table and a cool fill, so the board and its pieces read
	var key := SpotLight3D.new()
	key.light_color = Color("ffd8a0")
	key.light_energy = 3.0
	key.spot_range = 30.0
	key.spot_angle = 48.0
	key.spot_attenuation = 0.6
	key.shadow_enabled = true
	key.position = Vector3(-3, 12, 6)
	root.add_child(key)
	key.look_at(Vector3(0, 0, 0), Vector3.UP)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("8aa0c8")
	fill.light_energy = 0.35
	fill.rotation_degrees = Vector3(-60, 150, 0)
	root.add_child(fill)
	fx = preload("res://scripts/tactics/fx.gd").new()
	root.add_child(fx)
	fx.setup(self)
	cam_focus = Vector3.ZERO
	if closeup != "":
		_focus_on(Vector2i.ZERO)
	_place_cam(true)

# One square of the board: its stone, grid frame, dressing and growth, and its highlight.
# Called again for a square the demolitions change (a cleared bush, a fallen pillar).
func _make_tile(p: Vector2i) -> void:
	var floor_m: Material = tmat.floor
	var side_m: Material = tmat.side
	var high_m: Material = tmat.high
	var root_m: Material = tmat.root
	var egg_m: Array = tmat.egg
	var lines: Material = tmat.lines
	var k: String = G[p.y][p.x]
	var top := top_y(p)
	var c := tile_pos(p)
	var t := Node3D.new()
	t.position = Vector3(c.x, 0, c.z)
	root.add_child(t)
	tile_nodes[p] = t
	if k == "#" or k == "P":
		var hi: float = _tall(t, p) if k == "#" else level(p) * LV + 0.34
		if k == "P":
			_pillar(t, p)
		# a highlight for the demolitions to aim at: round the pillar's foot, on top of the rock
		var ov0 := MeshInstance3D.new()
		var om0 := PlaneMesh.new()
		om0.size = Vector2(TS * 0.98, TS * 0.98)
		ov0.mesh = om0
		ov0.position = Vector3(0, hi + 0.04, 0)
		ov0.visible = false
		t.add_child(ov0)
		overlays[p] = ov0
		return
	if level(p) > 0:
		# a raised block of stone, its sides showing the climb
		var hh := top + 0.3
		M.part(t, M.box(TS * 0.99, hh, TS * 0.99), high_m, Vector3(0, top - hh * 0.5 - 0.005, 0))
	if k == "=":
		_steps(t, p, side_m)
	var fm: Material = floor_m
	if k == "~":
		fm = M.mat(Color("2a2620"), 0.4)
	elif k == "w":
		fm = M.mat(Color("1a3a48"), 0.05, Color("2a6a88"), 0.3, 0.85, 0.2)
	elif k == "i":
		fm = M.mat(Color("1a2028"), 0.05, Color("3a5a7a"), 0.2, 1.0, 0.3)
	elif k == "o":
		fm = M.mat(Color("8a5a3a"), 0.8, Color("ff7a3a"), 0.4)
	M.part(t, M.box(TS * 0.96, 0.04, TS * 0.96), fm, Vector3(0, top - 0.02, 0))
	# the grid: a frame round every square, tinted for its ground
	var gq := PlaneMesh.new()
	gq.size = Vector2(TS, TS)
	var lm := lines.duplicate() as StandardMaterial3D
	lm.albedo_color = _kind_col(k if not (k == "." and level(p) > 0) else "h")
	M.part(t, gq, lm, Vector3(0, top + 0.012, 0))
	_dress(t, k, top, root_m, egg_m)
	_greenery(t, p, k, top)
	var ov := MeshInstance3D.new()
	var om := PlaneMesh.new()
	om.size = Vector2(TS * 0.86, TS * 0.86)  # leave a dark seam so each square reads on its own
	ov.mesh = om
	ov.position = Vector3(0, top + 0.035, 0)
	ov.visible = false
	t.add_child(ov)
	overlays[p] = ov

func _kind_col(k: String) -> Color:
	match k:
		"p":
			return Color(0.55, 0.75, 1.0, 0.85)
		"=":
			return Color(1.0, 0.85, 0.4, 0.95)
		"c":
			return Color(0.55, 0.75, 1.0, 0.85)
		"r":
			return Color(0.95, 0.6, 0.3, 0.85)
		"h":
			return Color(1.0, 0.85, 0.4, 0.95)
		"~":
			return Color(0.45, 0.95, 0.75, 0.85)
		"i":
			return Color(0.7, 0.9, 1.0, 0.85)
		"o":
			return Color(1.0, 0.55, 0.3, 0.85)
		"w":
			return Color(0.4, 0.7, 1.0, 0.85)
	return Color(1.0, 0.92, 0.75, 0.42)

func _frame_tex() -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for i in n:
		for w in 2:
			for q in [[i, w], [i, n - 1 - w], [w, i], [n - 1 - w, i]]:
				img.set_pixel(q[0], q[1], Color(1, 1, 1, 1.0 if w == 0 else 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _stone(tex: String, c: Color, scale: float) -> ShaderMaterial:
	var m := LOOK.rock(c, 0.0, 0.0, 0.2, 0.9)
	var path := "res://art/tex_%s.webp" % tex
	if ResourceLoader.exists(path):
		m.set_shader_parameter("tex", load(path))
		m.set_shader_parameter("use_tex", 0.85)
		m.set_shader_parameter("tex_scale", scale)
	return m

# A standing stone pillar, carved: tall cover, blocks shots.
func _pillar(t: Node3D, p: Vector2i) -> void:
	var m := _stone("gatestone", Color("8a8274"), 0.35)
	var b := level(p) * LV
	M.part(t, M.box(TS * 0.98, b + 0.32, TS * 0.98), _stone("caverock", Color("5a524a"), 0.35), Vector3(0, b - 0.14, 0))
	M.part(t, M.box(TS * 0.8, 0.22, TS * 0.8), m, Vector3(0, b + 0.11, 0))
	var hgt := 2.8
	M.part(t, M.cyl(0.32, 0.36, hgt, 14), m, Vector3(0, b + 0.22 + hgt * 0.5, 0))
	for i in 3:
		M.part(t, M.torus_mesh(0.36, 0.035), m, Vector3(0, b + 0.6 + i * 0.9, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
	M.part(t, M.box(TS * 0.78, 0.2, TS * 0.78), m, Vector3(0, b + 0.22 + hgt + 0.1, 0), Vector3(0, rng.randf_range(-6, 6), 0))

# A broken pillar: a stump and a fallen drum. Low cover.
func _stump(t: Node3D, top: float) -> void:
	var m := _stone("gatestone", Color("8a8274"), 0.35)
	M.part(t, M.cyl(0.3, 0.34, 0.75, 12), m, Vector3(-0.15, top + 0.37, -0.1), Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6)))
	M.part(t, M.cyl(0.28, 0.28, 0.6, 12), m, Vector3(0.25, top + 0.26, 0.25), Vector3(0, rng.randf_range(0, 180), 90))

# Steps cut in the stone, up toward the higher neighbour.
func _steps(t: Node3D, p: Vector2i, m: Material) -> void:
	var hi := Vector2i.ZERO
	var best := level(p)
	for d in DIRS:
		var n: Vector2i = p + d
		if tile(n) != null and tile(n) != "#" and level(n) > best:
			best = level(n)
			hi = d
	if hi == Vector2i.ZERO:
		return
	var top := top_y(p)
	for i in 3:
		var f := (i + 1) / 4.0
		var piv := Node3D.new()
		piv.rotation.y = atan2(-float(hi.x), -float(hi.y))
		t.add_child(piv)
		M.part(piv, M.box(TS * 0.9, LV * f, TS * 0.22), m, Vector3(0, top + LV * f * 0.5, -TS * (0.06 + i * 0.16)))

func _tall(t: Node3D, p: Vector2i) -> float:
	var m := _stone("caverock", Color("5a524a"), 0.35)
	var hgt := 2.4 + rng.randf() * 1.2
	M.part(t, M.box(TS * 0.98, hgt, TS * 0.98), m, Vector3(0, hgt * 0.5, 0), Vector3(0, rng.randf_range(-5, 5), 0))
	M.part(t, M.sph(TS * 0.55, 8), m, Vector3(rng.randf_range(-0.1, 0.1), hgt, 0), Vector3.ZERO, Vector3(1, 0.5, 1))
	return hgt + TS * 0.27

# What grows on the board: kept low, so it never hides a piece or the ground's colour.
var plant_m := {}
var glows_left := 6

func _plants() -> Dictionary:
	if plant_m.is_empty():
		var pl: Dictionary = th.plants
		plant_m = {
			"fern": M.mat(pl.fern, 0.8), "moss": M.mat((pl.moss as Color).darkened(0.15), 1.0),
			"stalk": M.mat((pl.fungus as Color).darkened(0.2), 0.7), "cap": M.mat(pl.fungus, 0.5, pl.glow, 0.6),
			"root": _stone(th.trim[0], th.trim[1], 0.6),
			"crystal": M.mat((pl.fungus as Color), 0.1, pl.glow, 0.5, 0.75, 0.4),
		}
	return plant_m

func _greenery(t: Node3D, p: Vector2i, k: String, top: float) -> void:
	if not k in [".", "c", "r", "="]:
		return
	# more growth by the walls and the edges, where the damp sits
	var near := 0
	for d in DIRS:
		var n: Vector2i = p + d
		if tile(n) == null or tile(n) == "#":
			near += 1
	var chance := 0.12 + near * 0.18
	if rng.randf() > chance:
		return
	var pm := _plants()
	var corner := Vector3(rng.randf_range(-0.38, 0.38), 0, rng.randf_range(-0.38, 0.38))
	corner = corner.normalized() * 0.4 if corner.length() > 0.01 else Vector3(0.4, 0, 0.4)
	var flora: String = th.get("flora", "cave")
	if flora in ["ice", "glass"]:
		_crystals(t, Vector3(corner.x, top, corner.z), 0.5)
		return
	for i in rng.randi_range(1, 3):
		var o := corner + Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12))
		var m := M.part(t, M.sph(rng.randf_range(0.12, 0.22), 7), pm.moss, Vector3(o.x, top + 0.02, o.z), Vector3.ZERO, Vector3(1, 0.22, 1))
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if flora == "dry":
		_tuft(t, Vector3(corner.x, top, corner.z), 0.6)
	elif flora in ["reed", "jungle"] and rng.randf() < 0.5:
		_reeds(t, Vector3(corner.x, top, corner.z), 0.6)
	elif rng.randf() < 0.35:
		_cap_cluster(t, Vector3(corner.x, top, corner.z) * Vector3(0.9, 1, 0.9))

# Crystals or ice: a few leaning shards with a faint light in them.
func _crystals(t: Node3D, o: Vector3, s: float) -> void:
	var pm := _plants()
	for i in rng.randi_range(2, 4):
		var h := rng.randf_range(0.15, 0.4) * s * 2.0
		var q := o + Vector3(rng.randf_range(-0.1, 0.1), 0, rng.randf_range(-0.1, 0.1))
		M.part(t, M.cyl(0.0, rng.randf_range(0.04, 0.08) * s * 2.0, h, 5), pm.crystal, q + Vector3(0, h * 0.5, 0),
			Vector3(rng.randf_range(-20, 20), rng.randf() * 90, rng.randf_range(-20, 20)))

# A dry tuft: thin stalks fanned out.
func _tuft(t: Node3D, o: Vector3, s: float) -> void:
	var pm := _plants()
	for i in rng.randi_range(5, 8):
		var h := rng.randf_range(0.15, 0.3) * s * 2.0
		var a := rng.randf() * TAU
		var m := M.part(t, M.cyl(0.004, 0.012, h, 4), pm.fern, o + Vector3(cos(a) * 0.04, h * 0.45, sin(a) * 0.04),
			Vector3(cos(a) * 25, 0, sin(a) * 25))
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# Reeds: tall, thin, a few with a seed head.
func _reeds(t: Node3D, o: Vector3, s: float) -> void:
	var pm := _plants()
	for i in rng.randi_range(4, 7):
		var h := rng.randf_range(0.35, 0.7) * s * 2.0
		var q := o + Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12))
		var m := M.part(t, M.cyl(0.008, 0.018, h, 4), pm.fern, q + Vector3(0, h * 0.5, 0), Vector3(rng.randf_range(-10, 10), 0, rng.randf_range(-10, 10)))
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if rng.randf() < 0.4:
			M.part(t, M.cyl(0.025, 0.025, 0.1, 6), pm.stalk, q + Vector3(0, h, 0))

func _cap_cluster(t: Node3D, o: Vector3) -> void:
	var pm := _plants()
	for i in rng.randi_range(2, 3):
		var q := o + Vector3(rng.randf_range(-0.1, 0.1), 0, rng.randf_range(-0.1, 0.1))
		var h := rng.randf_range(0.08, 0.2)
		M.part(t, M.cyl(0.015, 0.022, h, 6), pm.stalk, q + Vector3(0, h * 0.5, 0))
		M.part(t, M.sph(rng.randf_range(0.04, 0.08), 7), pm.cap, q + Vector3(0, h, 0), Vector3.ZERO, Vector3(1, 0.45, 1))
	if glows_left > 0 and rng.randf() < 0.5:
		glows_left -= 1
		var l := OmniLight3D.new()
		l.light_color = Color("9fe0a0")
		l.light_energy = 0.35
		l.omni_range = 1.6
		l.position = o + Vector3(0, 0.3, 0)
		t.add_child(l)

func _fern(parent: Node3D, at: Vector3, s: float) -> void:
	var pm := _plants()
	var k := rng.randi_range(5, 8)
	for i in k:
		var a := TAU * i / k + rng.randf() * 0.4
		var leaf := M.part(parent, M.sph(0.12, 6), pm.fern, at + Vector3(cos(a), 0.0, sin(a)) * 0.28 * s + Vector3(0, 0.22 * s, 0),
			Vector3(0, -rad_to_deg(a), 35), Vector3(3.2 * s, 0.25, 0.9 * s))
		leaf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# Moss up the foot of a pillar or rock, and a root or two hanging off its top.
func _pillar_growth(t: Node3D, p: Vector2i) -> void:
	var pm := _plants()
	var b := level(p) * LV
	for i in rng.randi_range(2, 4):
		var a := rng.randf() * TAU
		M.part(t, M.sph(rng.randf_range(0.14, 0.24), 7), pm.moss, Vector3(cos(a) * 0.38, b + 0.25 + rng.randf() * 0.4, sin(a) * 0.38), Vector3.ZERO, Vector3(1, 1.6, 0.5))
	if rng.randf() < 0.6:
		for i in rng.randi_range(1, 2):
			var a2 := rng.randf() * TAU
			var len := rng.randf_range(0.8, 1.6)
			M.part(t, M.cyl(0.035, 0.05, len, 6), pm.root, Vector3(cos(a2) * 0.4, b + 3.0 - len * 0.5, sin(a2) * 0.4), Vector3(rng.randf_range(-8, 8), 0, rng.randf_range(-8, 8)))

# A ring of ferns and roots round the board's edge, off the playing squares.
func _rim() -> void:
	var pm := _plants()
	var hx := W * TS * 0.5 + 0.45
	var hz := H * TS * 0.5 + 0.45
	var n := (W + H) * 2
	for i in n:
		var f := float(i) / n
		var at: Vector3
		var per := 2.0 * (hx + hz)
		var d := f * per
		if d < 2 * hx:
			at = Vector3(-hx + d, 0, -hz)
		elif d < 2 * hx + 2 * hz:
			at = Vector3(hx, 0, -hz + d - 2 * hx)
		elif d < 4 * hx + 2 * hz:
			at = Vector3(hx - (d - 2 * hx - 2 * hz), 0, hz)
		else:
			at = Vector3(-hx, 0, hz - (d - 4 * hx - 2 * hz))
		at += Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
		var r := rng.randf()
		var flora: String = th.get("flora", "cave")
		if flora in ["ice", "glass"] and r < 0.6:
			_crystals(root, at, rng.randf_range(0.8, 1.4))
		elif flora == "dry" and r < 0.6:
			_tuft(root, at, rng.randf_range(0.8, 1.3))
		elif flora in ["reed", "jungle"] and r < 0.4:
			_reeds(root, at, rng.randf_range(0.9, 1.4))
		elif r < 0.55:
			_fern(root, at, rng.randf_range(0.7, 1.2))
		elif r < 0.85:
			M.part(root, M.sph(rng.randf_range(0.3, 0.5), 8), pm.moss, at, Vector3.ZERO, Vector3(1, 0.3, 1))
		else:
			_cap_cluster(root, at)

func _dress(t: Node3D, k: String, top: float, root_m: Material, egg_m: Array) -> void:
	var nest: bool = board.get("dress", "") == "nest"
	match k:
		"p":
			_stump(t, top)
		"c":
			if nest:
				# a clutch of egg sacs, waist-high: cover
				for i in 3:
					var e := M.egg_sac()
					var a := TAU * i / 3.0 + rng.randf()
					e.position = Vector3(cos(a) * 0.28, top, sin(a) * 0.28 - 0.1)
					var s := rng.randf_range(0.62, 0.78)
					e.scale = Vector3(s, s * rng.randf_range(0.95, 1.15), s)
					e.rotation.y = rng.randf() * TAU
					LOOK.paint_egg(e, egg_m)
					t.add_child(e)
			else:
				_low_cover(t, top, root_m)
		"r":
			if nest:
				var wm := M.web_mat(int(t.position.x * 7 + t.position.z * 13))
				var wp := PlaneMesh.new()
				wp.size = Vector2(TS * 1.05, TS * 1.05)
				M.part(t, wp, wm, Vector3(0, top + 0.05, 0), Vector3(0, rng.randf() * 90, 0))
				var wv := QuadMesh.new()
				wv.size = Vector2(TS * 0.8, 0.5)
				M.part(t, wv, wm, Vector3(0, top + 0.25, rng.randf_range(-0.3, 0.3)), Vector3(-20, rng.randf_range(-40, 40), 0))
			var pc: Color = (th.wall[1] as Color).lightened(0.1)
			for i in 5:
				M.part(t, M.sph(rng.randf_range(0.05, 0.11), 6), M.mat(pc, 0.95),
					Vector3(rng.randf_range(-0.45, 0.45), top + 0.02, rng.randf_range(-0.45, 0.45)), Vector3.ZERO, Vector3(1, 0.6, 1))
		"~":
			# sinking ground: silk-mire, sand, peat or ink, by the dungeon
			var mc: Color = {"sand": Color("a08058"), "noon": Color("8a7a5a"), "east": Color("4a4436"), "ink": Color("101018"),
				"welling": Color("1e3a34"), "jungle": Color("3a3420"), "fen": Color("2a2a1c")}.get(board.get("theme", ""), Color("3a3a2c"))
			var sm := M.mat(mc, 0.1 if board.get("theme", "") != "sand" else 0.9, mc.lightened(0.25), 0.15, 0.8, 0.3)
			var q := PlaneMesh.new()
			q.size = Vector2(TS * 0.92, TS * 0.92)
			M.part(t, q, sm, Vector3(0, top + 0.03, 0))
			if nest:
				var wm2 := M.web_mat(int(t.position.x * 3 + t.position.z * 5) + 9)
				var wp2 := PlaneMesh.new()
				wp2.size = Vector2(TS * 0.8, TS * 0.8)
				M.part(t, wp2, wm2, Vector3(0, top + 0.05, 0), Vector3(0, rng.randf() * 90, 0))
		"o":
			var l := OmniLight3D.new()
			l.light_color = Color("ff8a3a")
			l.light_energy = 0.6
			l.omni_range = 2.0
			l.position = Vector3(0, top + 0.4, 0)
			t.add_child(l)

# Low cover, as the dungeon has it: roots, a rock pile, crates, ice, crystal or a reed bank.
func _low_cover(t: Node3D, top: float, root_m: Material) -> void:
	match cover:
		"rocks":
			var m := _stone(th.wall[0], (th.wall[1] as Color).lightened(0.08), 0.35)
			for i in 3:
				var r := rng.randf_range(0.18, 0.3)
				M.part(t, M.sph(r, 7), m, Vector3(rng.randf_range(-0.25, 0.25), top + r * 0.5, rng.randf_range(-0.25, 0.15)), Vector3(rng.randf() * 40, rng.randf() * 90, 0), Vector3(1.2, 0.8, 1))
		"crates":
			var wood := M.mat(Color("6a4a2c"), 0.85)
			var band := M.mat(Color("3a3a3a"), 0.4, Color(0, 0, 0, 0), 1.0, 1.0, 0.6)
			M.part(t, M.box(0.55, 0.5, 0.55), wood, Vector3(-0.15, top + 0.25, -0.1), Vector3(0, rng.randf_range(-15, 15), 0))
			M.part(t, M.box(0.57, 0.06, 0.57), band, Vector3(-0.15, top + 0.4, -0.1), Vector3(0, rng.randf_range(-15, 15), 0))
			M.part(t, M.cyl(0.18, 0.2, 0.45, 12), wood, Vector3(0.28, top + 0.22, 0.22))
		"ice":
			var im := M.mat(Color("c8e4f4"), 0.05, Color("80b8e0"), 0.3, 0.8, 0.3)
			for i in 3:
				var h := rng.randf_range(0.3, 0.6)
				M.part(t, M.cyl(0.0, rng.randf_range(0.12, 0.2), h, 6), im, Vector3(rng.randf_range(-0.25, 0.25), top + h * 0.5, rng.randf_range(-0.25, 0.15)), Vector3(rng.randf_range(-15, 15), 0, rng.randf_range(-15, 15)))
		"crystal":
			_crystals(t, Vector3(0, top, 0), 1.2)
			M.part(t, M.box(0.7, 0.35, 0.25), _stone(th.trim[0], th.trim[1], 0.4), Vector3(0, top + 0.17, -0.2))
		"reeds":
			M.part(t, M.sph(0.3, 8), _stone(th.wall[0], th.wall[1], 0.35), Vector3(-0.1, top + 0.1, -0.05), Vector3.ZERO, Vector3(1.3, 0.6, 1))
			_reeds(t, Vector3(0.15, top, 0.1), 0.8)
			_reeds(t, Vector3(-0.25, top, 0.2), 0.7)
		_:
			for i in 2:
				M.part(t, M.torus_mesh(0.4, 0.09), root_m, Vector3(rng.randf_range(-0.2, 0.2), top - 0.05, rng.randf_range(-0.25, 0.1)), Vector3(90, rng.randf_range(-40, 40) + i * 90, 0), Vector3(1, 1, 0.9))

# A dark room for the board to stand in: the dungeon's own light and a floor far below.
func _void_stage() -> void:
	world.clear_stage()
	world.stage_name = "void"
	world.set_light("torch", 0.01)
	world.env.ambient_light_color = th.amb
	world.env.ambient_light_energy = 0.7
	world.env.fog_light_color = (th.amb as Color).darkened(0.6)
	world.env.fog_density = 0.015
	var base := M.mat((th.wall[1] as Color).darkened(0.7), 1.0)
	M.part(world.stage, M.box(60, 0.2, 60), base, Vector3(0, -1.6, 0))
	# a ring of rough stone round the table's edge, far enough off to frame it
	var rk := _stone(th.wall[0], (th.wall[1] as Color).darkened(0.25), 0.3)
	for i in 18:
		var a := TAU * i / 18.0 + rng.randf() * 0.2
		var r := rng.randf_range(13.0, 16.0)
		var h := rng.randf_range(2.0, 6.0)
		M.part(world.stage, M.sph(rng.randf_range(1.6, 2.8), 8), rk, Vector3(cos(a) * r, -1.5 + h * 0.3, sin(a) * r), Vector3(0, rng.randf() * 90, 0), Vector3(1, h / 2.5, 1))
	var glow := OmniLight3D.new()
	glow.light_color = th.light
	glow.light_energy = 1.2
	glow.omni_range = 18.0
	glow.position = Vector3(0, 6, -4)
	world.stage.add_child(glow)

func _make_ov_mats() -> void:
	var cols := {"move": Color(0.95, 0.78, 0.3, 0.5), "target": Color(1.0, 0.3, 0.25, 0.55), "ally": Color(0.4, 0.9, 0.5, 0.5),
		"focus": Color(1.0, 0.95, 0.7, 0.6), "face": Color(0.5, 0.8, 1.0, 0.6), "pend": Color(1.0, 0.1, 0.05, 0.8),
		"blast": Color(1.0, 0.55, 0.15, 0.6), "place": Color(0.45, 0.85, 0.8, 0.55)}
	for k in cols:
		var m := StandardMaterial3D.new()
		m.albedo_color = cols[k]
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ov_mats[k] = m

func tile(p: Vector2i):
	if p.x < 0 or p.y < 0 or p.x >= W or p.y >= H:
		return null
	var k: String = G[p.y][p.x]
	return {"P": "#", "p": "c", "=": "."}.get(k, k)

func raw(p: Vector2i) -> String:
	return G[p.y][p.x]

func level(p: Vector2i) -> int:
	if p.x < 0 or p.y < 0 or p.x >= W or p.y >= H:
		return 0
	return L[p.y][p.x]

func top_y(p: Vector2i) -> float:
	var k = tile(p)
	var base := 0.02 + level(p) * LV
	if k == "~" or k == "w":
		return base - SINK
	return base

func tile_pos(p: Vector2i) -> Vector3:
	return Vector3((p.x - (W - 1) * 0.5) * TS, top_y(p), (p.y - (H - 1) * 0.5) * TS)

# ---------------------------------------------------------------- the pieces
func spawn(id: String, p: Vector2i, given := {}) -> Dictionary:
	var d: Dictionary = given if not given.is_empty() else MAPS.unit(id)
	var u := {"id": id, "name": d.name, "side": d.side, "kind": d.kind, "hp": d.hp, "max": d.get("max", d.hp), "hit": d.hit, "ac": d.ac,
		"die": d.die, "spd": d.spd, "mv": d.mv, "cards": d.cards.duplicate(), "pos": p,
		"face": Vector2i(0, 1) if d.side == "foe" else Vector2i(0, -1), "ct": float(rng.randi_range(1, 30)),
		"res": 0, "used": {}, "stun": 0, "climb": d.get("climb", false) or d.get("fly", false),
		"wade": d.get("wade", false) or d.get("fly", false), "caster": d.get("caster", false), "named": d.get("named", d.get("kind", "") == "cap"), "alive": true, "moved": false, "acted": false, "mv0": []}
	if tier > 0 and id in ["you", "burr"]:
		# a dungeon further on: you've grown, as the 2D hero does with levels
		u.max += tier * (2 if id == "you" else 1)
		u.hp = u.max
		u.hit += tier / 5
		u.die = [u.die[0], u.die[1], u.die[2] + tier / 4]
	if id == "you" and start_hp > 0:
		u.hp = min(start_hp, u.max)
	if id == "you":
		var nm: String = main.story.S.get("name", "")
		u.name = nm if nm != "" else "You"
		var v = main.get("voice")
		if v is Dictionary and not v.is_empty():
			# a Rootsinger from the 2D game: Thorn Shot in place of the sling, and the songs they know
			u.br = v.br
			u.brmax = v.brmax
			var cs: Array = u.cards.duplicate()
			var i := cs.find("sling")
			if i >= 0:
				cs[i] = "thorn"
			else:
				cs.append("thorn")
			for k in [["lash", "briar"], ["hum", "hum"]]:
				if k[0] in v.sp:
					cs.append(k[1])
			u.cards = cs
			u.card_die = {"thorn": [v.tsd[0], v.tsd[1], 2 + v.pow], "briar": [2, 4, v.pow], "hum": [2, 4, v.pow]}
			u.card_hit = {"thorn": v.tsatk}
		_kit_give(u)
	var n := Node3D.new()
	n.position = tile_pos(p)
	root.add_child(n)
	u.node = n
	var big: bool = d.get("big", false)
	var small: bool = d.get("small", false)
	var r := 0.46 if big else (0.36 if small else 0.4)
	# a turned chess piece (ivory for your side, ebony for theirs), crowned with the 2D emblem
	var brass := M.mat(Color("8a6d3e"), 0.35, Color(0, 0, 0, 0), 1.0, 1.0, 0.7)
	var top := M.chess_body(n, r, u.side == "you", 1.15 if big else (0.8 if small else 1.0))
	# a facing arrow on the base: gold for yours, red for theirs (the 2D map's pointer)
	var arrow := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.22, 0.16, 0.03)
	arrow.mesh = pm
	arrow.material_override = M.glow(Color("f3d27a") if u.side == "you" else Color("e0573f"), 1.6)
	arrow.rotation_degrees = Vector3(-90, 0, 0)
	arrow.position = Vector3(0, 0.075, -(r + 0.01))
	n.add_child(arrow)
	var piv := Node3D.new()
	var disc := (1.5 if big else (1.05 if small else 1.2))
	piv.position = Vector3(0, top + disc * 0.5 - 0.06, 0)
	n.add_child(piv)
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(disc, disc)
	q.mesh = qm
	var sm := ShaderMaterial.new()
	sm.shader = TOKEN
	var art: String = d.get("art", "")
	if art == "hero":
		art = "res://art/pieces/tok_hero_%s.webp" % main.story.S.get("pr", "they")
	sm.set_shader_parameter("art", d.tex if d.get("tex") != null else load(art))
	sm.set_shader_parameter("medal", 1.0 if d.get("medal", false) else 0.0)
	# a caster's ring is violet, so you can tell at a glance which foe throws spells
	sm.set_shader_parameter("ring_col", Color("6fd08c") if u.side == "you" else (Color("a070e0") if u.caster else Color("e0573f")))
	sm.set_shader_parameter("rim_col", Color("cfa850") if u.kind != "cap" else Color("f3d27a"))
	q.material_override = sm
	q.layers = 3
	var card := Node3D.new()
	piv.add_child(card)
	card.add_child(q)
	# a backing, so the piece reads as a thick painted disc from the side
	var back := MeshInstance3D.new()
	back.mesh = M.cyl(disc * 0.5, disc * 0.5, 0.035, 28)
	back.material_override = brass
	back.rotation_degrees = Vector3(90, 0, 0)
	back.position = Vector3(0, 0, -0.02)
	card.add_child(back)
	if u.caster:
		# a violet spell-light hangs over a caster's piece and bobs as it breathes
		var orb := MeshInstance3D.new()
		orb.mesh = M.sph(0.15, 10)
		orb.material_override = M.glow(Color("b08cff"), 2.4)
		orb.position = Vector3(0, disc * 0.62, 0)
		piv.add_child(orb)
		var bob := orb.create_tween().set_loops()
		bob.tween_property(orb, "position:y", disc * 0.62 + 0.08, 0.9).set_trans(Tween.TRANS_SINE)
		bob.tween_property(orb, "position:y", disc * 0.62, 0.9).set_trans(Tween.TRANS_SINE)
	u.piv = piv
	u.card = card
	u.mat = sm
	u.arrow = arrow
	units.append(u)
	_face(u, u.face)
	return u

func _hp_show(u: Dictionary) -> void:
	u.mat.set_shader_parameter("hp", clamp(float(u.hp) / float(u.max), 0.0, 1.0))

func _face(u: Dictionary, d: Vector2i) -> void:
	if d == Vector2i.ZERO:
		return
	u.face = d
	var r: float = u.arrow.position.length()
	u.arrow.position = Vector3(d.x * r, 0.09, d.y * r)
	u.arrow.rotation = Vector3(-PI * 0.5, atan2(-float(d.x), -float(d.y)), 0)

func at(p: Vector2i):
	for u in units:
		if u.alive and u.pos == p:
			return u
	return null

func living(side := "") -> Array:
	var out := []
	for u in units:
		if u.alive and (side == "" or u.side == side):
			out.append(u)
	return out

func me():
	for u in units:
		if u.id == "you":
			return u
	return null

# ---------------------------------------------------------------- the rules (2D Tactical Advantage)
# Steps a move costs. Climbing a level costs 2 (the 2D high ground rule), or 1 on cut steps;
# two levels at once can't be climbed, and a drop of three can't be taken. Spiders climb anything.
func cost(from: Vector2i, to: Vector2i, u = null) -> int:
	var t = tile(to)
	if t == null or t == "#":
		return 999
	if t == "w":
		# deep water: only swimmers and fliers go in it
		if u == null or not u.get("wade", false):
			return 999
		return 1 if u.get("climb", false) else 2
	var dl := level(to) - level(from)
	var climber: bool = u != null and u.get("climb", false)
	if not climber:
		if dl >= 2 or dl <= -3:
			return 999
	var c := 1
	if tile(from) == "~":
		c = 2
	if t == "r":
		c = 2
	if dl == 1 and not climber and raw(to) != "=" and raw(from) != "=":
		c = max(c, 2)
	return c

# ice: keep sliding until something stops you
func slide_end(p: Vector2i, d: Vector2i, mover) -> Vector2i:
	while tile(p) == "i":
		var n := p + d
		var t = tile(n)
		if t == null or t in ["#", "c", "w"] or level(n) != level(p):
			break
		var o = at(n)
		if o != null and o != mover:
			break
		p = n
	return p

func reachable(u: Dictionary) -> Dictionary:
	var out := {u.pos: [0, u.pos, Vector2i.ZERO]}
	if u.moved:
		return {u.pos: out[u.pos], "_all": out}
	var open := [u.pos]
	while not open.is_empty():
		var bi := 0
		for i in open.size():
			if out[open[i]][0] < out[open[bi]][0]:
				bi = i
		var c: Vector2i = open.pop_at(bi)
		var cc: int = out[c][0]
		for d in DIRS:
			var n: Vector2i = c + d
			var o = at(n)
			if o != null and o.side != u.side:
				continue
			var nc := cc + cost(c, n, u)
			if nc > u.mv:
				continue
			var e := slide_end(n, d, u) if tile(n) == "i" else n
			if e == u.pos:
				continue
			if not out.has(e) or out[e][0] > nc:
				out[e] = [nc, c, d]
				open.append(e)
	# you may pass through friends but not stop on them
	var stops := {}
	for p in out.keys():
		if p == u.pos or at(p) == null:
			stops[p] = out[p]
	stops["_all"] = out
	return stops

func path_to(r: Dictionary, p: Vector2i) -> Array:
	var all: Dictionary = r["_all"]
	var path := [p]
	while all[path[0]][1] != path[0]:
		path.push_front(all[path[0]][1])
	return path

func dist(a: Vector2i, b: Vector2i) -> int:
	return abs(a.x - b.x) + abs(a.y - b.y)

func los(a: Vector2i, b: Vector2i) -> bool:
	var n := int(ceil(Vector2(b - a).length() * 5.0))
	for i in range(1, n):
		var x := int(round(a.x + (b.x - a.x) * float(i) / n))
		var y := int(round(a.y + (b.y - a.y) * float(i) / n))
		var q := Vector2i(x, y)
		if q == a or q == b:
			continue
		if tile(q) == "#":
			return false
	return true

func dir_to(a: Vector2i, b: Vector2i) -> Vector2i:
	var d := b - a
	if d == Vector2i.ZERO:
		return Vector2i.ZERO
	if abs(d.x) >= abs(d.y):
		return Vector2i(sign(d.x), 0)
	return Vector2i(0, sign(d.y))

func side_of(from: Vector2i, t: Dictionary) -> String:
	var v := dir_to(t.pos, from)
	if v == Vector2i.ZERO:
		v = t.face
	if v == t.face:
		return "front"
	if v == -t.face:
		return "back"
	return "side"

func card_ok(u: Dictionary, k: String) -> bool:
	var c: Dictionary = MAPS.CARDS[k]
	if c.has("kit") and not _kit_ok(u, k):
		return false
	return c.get("cost", 0) <= u.res and c.get("breath", 0) <= u.get("br", 0)

func in_range(u: Dictionary, c: Dictionary, p: Vector2i, from: Vector2i) -> bool:
	var dd := dist(from, p)
	return dd >= c.min and dd <= c.max and (not c.get("ranged", false) or los(from, p))

func targets(u: Dictionary, k: String, from: Vector2i) -> Array:
	var c: Dictionary = MAPS.CARDS[k]
	var out := []
	if c.get("sq", false):
		return out  # aimed at a square: see sq_targets
	if c.get("ally", false):
		for t in living():
			if t.side == u.side and (t.hp < t.max or not c.get("heal", false)) and in_range(u, c, t.pos, from) and (c.get("max", 0) < 2 or los(from, t.pos) or t == u):
				out.append(t.pos)
		return out
	for t in living():
		if t.side != u.side and t != u and in_range(u, c, t.pos, from):
			if c.get("melee", false) and abs(level(t.pos) - level(from)) >= 2 and not u.get("climb", false):
				continue  # two levels up or down is out of an arm's reach
			out.append(t.pos)
	return out

func mods(a: Dictionary, t: Dictionary, from: Vector2i) -> Array:
	var m := []
	var ta = tile(from)
	var tt = tile(t.pos)
	if level(from) > level(t.pos):
		m.append(["from above", 1])
	if ta == "r":
		m.append(["bad footing", -1])
	if tt == "c":
		m.append(["in cover", -1])
	if ta == "~":
		m.append(["stuck fast", -3])
	if a.get("blind", false):
		m.append(["smoke in its eyes", -2])
	if tt == "~":
		m.append(["it's stuck", 3])
	# flanking (as on the 2D maps): a friend of yours on the far side of the foe you're striking, +2
	if a.side == "you" and t.side != "you" and max(abs(t.pos.x - from.x), abs(t.pos.y - from.y)) == 1:
		var fl = at(t.pos * 2 - from)
		if fl != null and fl != a and fl.alive and fl.side == "you":
			m.append(["flanked", 2])
	var sd := side_of(from, t)
	if sd == "side":
		m.append(["from the side", 2])
	elif sd == "back":
		m.append(["from behind", 4])
	return m

func is_charge(u: Dictionary, t: Dictionary, c: Dictionary) -> bool:
	if not c.get("melee", false) or u.mv0.size() < 2 or tile(t.pos) == "r":
		return false
	for s in u.mv0:
		if s.d != u.mv0[0].d or s.t != ".":
			return false
	return true

func odds(a: Dictionary, t: Dictionary, k: String, from: Vector2i) -> float:
	if MAPS.CARDS[k].get("sure", false) or MAPS.CARDS[k].get("heal", false):
		return 1.0
	var need: int = t.ac - a.get("card_hit", {}).get(k, a.hit)
	for x in mods(a, t, from):
		need -= x[1]
	return clamp((21.0 - need) / 20.0, 0.05, 0.95)

func roll(die: Array) -> int:
	var tot: int = die[2]
	for i in die[0]:
		tot += rng.randi_range(1, die[1])
	return tot

func avg(die: Array) -> float:
	return die[0] * (die[1] + 1) * 0.5 + die[2]

# ---------------------------------------------------------------- the battle
func run() -> String:
	over = false
	_log("== %s: %d x %d board" % [board.title, W, H])
	for u in units:
		_hp_show(u)
	ui.banner(board.title, board.blurb)
	if not caps().is_empty() or String(board.get("key", "")).ends_with("boss") or (main.get("foes") is Dictionary and main.foes.get("boss", false)):
		await fx.sweep()
	await wait(2.2 if not fast else 0.4)
	while not over:
		var u = next_actor()
		active = u
		turns += 1
		u.moved = false
		u.acted = false
		u.mv0 = []
		u.res = min(3, u.res + 1)
		_active_glow()
		ui.order(preview(10), self)
		if not u.get("dots", []).is_empty():
			await _dots(u)
			check_end()
			if not u.alive or over:
				u.ct = 0.0
				continue
		if u.stun > 0:
			u.stun = 0
			_say(u, "reeling")
			_log("%s is still reeling and loses the turn" % u.name)
			await wait(0.6)
		elif u.side == "you" and (not auto or demo):
			await player_turn(u)
		else:
			await ai_turn(u)
		u.ct = 0.0
		check_end()
		if turns > 300:
			over = true
			result = "stalemate"
	_active_glow()
	_log("== END " + result)
	return result

func next_actor():
	var g := 0
	while g < 5000:
		g += 1
		var best = null
		for u in living():
			if u.ct >= 100.0 and (best == null or u.ct > best.ct):
				best = u
		if best != null:
			return best
		for u in living():
			u.ct += u.spd
	return living()[0]

func preview(n: int) -> Array:
	var sim := {}
	var alive := living()
	for u in alive:
		sim[u] = u.ct
	var out := []
	var g := 0
	while out.size() < n and g < 3000:
		g += 1
		var best = null
		for u in alive:
			if sim[u] >= 100.0 and (best == null or sim[u] > sim[best]):
				best = u
		if best != null:
			out.append(best)
			sim[best] = 0.0
		else:
			for u in alive:
				sim[u] += u.spd
	return out

# ---------------------------------------------------------------- your turn
func player_turn(u: Dictionary) -> void:
	kit_open = false
	sel_card = ""
	pend = null
	undo_to = null
	cur_unit = u
	_focus_on(u.pos)
	ui.banner(("Your turn" if u.id == "you" else u.name + "'s turn"), "")
	while u.alive and not over:
		if u.moved and u.acted:
			break
		_refresh(u)
		var ev: Dictionary
		if demo:
			ev = await _demo_event(u)
		else:
			ev = await picked
		if ev.type == "end":
			break
		elif ev.type == "undo" and u.moved and not u.acted and undo_to != null:
			u.pos = undo_to[0]
			u.node.position = tile_pos(u.pos)
			_face(u, undo_to[1])
			u.mv0 = []
			u.moved = false
			undo_to = null
			pend = null
			_log("%s step back" % ("You" if u.id == "you" else u.name))
		elif ev.type == "card":
			sel_card = "" if sel_card == ev.card else ev.card
			pend = null
		elif ev.type == "kit":
			kit_open = not kit_open
			sel_card = ""
			pend = null
		elif ev.type == "auto" and not u.acted:
			# the strike prompt: one tap, the piece's own weapon, at a foe right next to it
			var t = at(ev.pos)
			if t != null and t.alive and t.side != u.side and card_ok(u, u.cards[0]):
				sel_card = ""
				pend = null
				await act(u, u.cards[0], t)
				u.acted = true
		elif ev.type == "tile":
			await _tap(u, ev.pos)
	_clear_ov()
	check_end()
	if u.alive and not over and (not auto or demo):
		await _choose_face(u)
	_clear_ov()
	ui.panel(null, self)
	ui.info("")

func _tap(u: Dictionary, p: Vector2i) -> void:
	var card: String = sel_card if sel_card != "" else ("" if u.acted else u.cards[0])
	var t = at(p)
	if not u.acted and card != "" and MAPS.CARDS[card].get("sq", false) and card_ok(u, card) and p in sq_targets(u, card):
		if pend == p:
			pend = null
			sel_card = ""
			kit_open = false
			await dm_use(u, card, p)
			u.acted = true
		else:
			pend = p
		return
	if not u.acted and card != "" and card_ok(u, card) and t != null and (t.side == u.side) == MAPS.CARDS[card].get("ally", false) and p in targets(u, card, u.pos):
		if pend == p:
			pend = null
			sel_card = ""
			await act(u, card, t)
			u.acted = true
		else:
			pend = p
		return
	pend = null
	if not u.moved and reach.has(p) and p != u.pos:
		undo_to = [u.pos, u.face]
		await move_along(u, path_to(reach, p))
		u.moved = true
		return
	ui.tile_info(self, p)

func _choose_face(u: Dictionary) -> void:
	_auto_face(u)
	for d in DIRS:
		var n: Vector2i = u.pos + d
		if overlays.has(n) and tile(n) != "#":
			_ov(n, "face")
	_ov(u.pos, "focus")
	ui.facing(u, self)
	while true:
		var ev: Dictionary
		if demo:
			await wait(1.0)
			ev = {"type": "keep"}
		else:
			ev = await picked
		if ev.type == "tile" and dist(ev.pos, u.pos) == 1:
			_face(u, ev.pos - u.pos)
			break
		if ev.type in ["end", "keep"] or (ev.type == "tile" and ev.pos == u.pos):
			break

func _refresh(u: Dictionary) -> void:
	_clear_ov()
	reach = reachable(u) if not u.moved else {}
	for p in reach.keys():
		if p is Vector2i and p != u.pos:
			_ov(p, "move")
	var card: String = sel_card if sel_card != "" else ("" if u.acted else u.cards[0])
	var sqc: bool = card != "" and MAPS.CARDS[card].get("sq", false)
	if not u.acted and card != "" and card_ok(u, card):
		for p in targets(u, card, u.pos):
			_ov(p, "target")
		if sqc:
			for p in sq_targets(u, card):
				_ov(p, "place" if MAPS.CARDS[card].get("place", "") != "" and _breakable(p) == "" else ("target" if at(p) != null else "blast"))
	if pend != null:
		_ov(pend, "pend")
	_ov(u.pos, "focus")
	ui.panel(u, self)
	ui.prompt(_close_foes(u), self)
	if pend != null and sqc:
		ui.info(_sq_txt(u, card, pend))
	elif pend != null:
		var t = at(pend)
		var o := odds(u, t, card, u.pos)
		var c: Dictionary = MAPS.CARDS[card]
		var die: Array = u.get("card_die", {}).get(c.get("id", ""), c.get("die", u.die))
		var txt := "[b]%s[/b] at %s: [color=#f3d27a]%d%%[/color] to hit, %s" % [c.name, t.name, int(round(o * 100)), _die_txt(die, c.get("twice", false))]
		if c.get("heal", false):
			txt = "[b]%s[/b] on %s: [color=#8fd0a0]%s back[/color]" % [c.name, "yourself" if t == u else t.name, _die_txt(die, false).replace(" damage", " HP")]
		elif c.get("sure", false):
			txt = "[b]%s[/b] at %s: never misses, %s" % [c.name, t.name, _die_txt(die, false)]
		var ms := mods(u, t, u.pos)
		if is_charge(u, t, c):
			ms.append(["charge, +2 damage", 0])
		if not ms.is_empty():
			txt += "\n" + ", ".join(ms.map(func(x): return x[0] + ("" if x[1] == 0 else " %+d" % x[1])))
		txt += "\n[color=#a9b8c8]Tap it again to %s.[/color]" % ("mend" if c.get("heal", false) else "strike")
		ui.info(txt)
	elif sel_card != "":
		ui.info("[b]%s[/b]: %s" % [MAPS.CARDS[sel_card].name, MAPS.CARDS[sel_card].text])
	elif not u.moved and not u.acted:
		ui.info("Drag %s to a gold square (or tap one), or play a card. Tap a red target once to see the odds, again to strike." % ("your piece" if u.id == "you" else u.name))
	elif not u.acted:
		ui.info("Play a card, or end the turn.")
	else:
		ui.info("Move, or end the turn.")

# What a demolitions card will do at square p, before the second tap.
func _sq_txt(u: Dictionary, k: String, p: Vector2i) -> String:
	var c: Dictionary = MAPS.CARDS[k]
	var nm := card_name(u, k)
	var t = at(p)
	var br := _breakable(p)
	var what := "this square"
	if t != null:
		what = t.name
	elif br == "pillar":
		what = "the pillar"
	elif br != "":
		what = "the " + {"c": "cover", "p": "broken pillar", "#": "rock"}.get(raw(p), "cover")
	var txt := "[b]%s[/b] at %s." % [nm, what]
	if c.get("place", "") == "calt":
		txt += " A foe who steps here takes %s and stops." % _die_txt(c.die, false).replace(" damage", "")
	elif c.get("place", "") == "mine" and br == "":
		var ms := _mine_spec(u)
		txt += " The first foe to step here takes %s." % _die_txt(ms.die, false).replace(" damage", "")
	else:
		var die: Array = c.get("die", _mine_spec(u).die)
		if t != null:
			txt += " It takes %s and can't be missed; anyone beside it takes half." % _die_txt(die, false)
		if br == "pillar":
			txt += " The pillar comes down: you pick which way, and it crushes the %d squares it lands on (4d10)." % FALL_LEN
		elif br != "":
			txt += " The square is cleared."
	return txt + "\n[color=#a9b8c8]Tap it again to %s.[/color]" % ("set it" if c.get("place", "") != "" else "throw")

# Foes right next to u that its own weapon (its first card) can hit now, best odds first:
# these get the big strike buttons, so on a phone you don't have to tap the piece itself.
func _close_foes(u: Dictionary) -> Array:
	var out := []
	if u.acted or u.cards.is_empty():
		return out
	var k: String = u.cards[0]
	if not card_ok(u, k) or not MAPS.CARDS[k].get("melee", false):
		return out
	for p in targets(u, k, u.pos):
		var t = at(p)
		if t != null and t.side != u.side and dist(p, u.pos) == 1:
			out.append({"pos": p, "name": t.name, "named": t.get("named", t.get("kind", "") == "cap"), "hp": t.hp, "odds": odds(u, t, k, u.pos), "card": MAPS.CARDS[k].name})
	out.sort_custom(func(a, b): return a.odds > b.odds)
	return out.slice(0, 3)

func _die_txt(die: Array, twice: bool) -> String:
	var n: int = die[0] * (2 if twice else 1)
	return "%dd%d%s damage" % [n, die[1], (" + %d" % die[2]) if die[2] > 0 else ""]

# ---------------------------------------------------------------- moving and striking
func move_along(u: Dictionary, path: Array) -> void:
	_clear_ov()
	u.mv0 = []
	for i in range(1, path.size()):
		var a: Vector2i = path[i - 1]
		var b: Vector2i = path[i]
		var d := dir_to(a, b)
		_face(u, d)
		u.mv0.append({"d": d, "t": tile(b)})
		var tw := create_tween()
		var tt: float = (0.1 if fast else 0.14) * max(1, dist(a, b))
		if abs(top_y(a) - top_y(b)) > 0.2:
			var mid := (tile_pos(a) + tile_pos(b)) * 0.5 + Vector3(0, 0.5, 0)
			tw.tween_property(u.node, "position", mid, tt * 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tw.tween_property(u.node, "position", tile_pos(b), tt * 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		else:
			tw.tween_property(u.node, "position", tile_pos(b), tt)
		await tw.finished
		fx.step(u, b)
		if traps.has(b) and u.side != "you":
			u.pos = b
			if await _trap_step(u, b):
				u.moved = true
				if u.alive:
					_focus_on(u.pos)
				return
	u.pos = path[-1]
	u.moved = true
	_log("%s to %s" % [_verb(u, "move"), u.pos])
	if tile(u.pos) == "~":
		_say(u, "sinking")
	_focus_on(u.pos)

func lunge(u: Dictionary, p: Vector2i) -> void:
	var s: Vector3 = u.node.position
	var d: Vector3 = tile_pos(p) - s
	d.y = 0
	var tw := create_tween()
	tw.tween_property(u.node, "position", s + d.normalized() * min(0.45, d.length() * 0.4), 0.12)
	tw.tween_property(u.node, "position", s, 0.22)
	await wait(0.12)

func act(u: Dictionary, k: String, t: Dictionary) -> void:
	var c: Dictionary = MAPS.CARDS[k]
	u.res -= c.get("cost", 0)
	if c.get("breath", 0) > 0:
		u.br = max(0, u.get("br", 0) - c.breath)
		if u.id == "you" and main.get("voice") is Dictionary and not main.voice.is_empty():
			main.voice.br = u.br
	u.acted = true
	if c.get("kit", "") == "stone":
		_used(u, "stone")
		stone_n += 1
	_face(u, dir_to(u.pos, t.pos))
	if c.get("ranged", false):
		await _shot(u, t)
	else:
		await lunge(u, t.pos)
	await hit(u, t, c)

func _shot(u: Dictionary, t: Dictionary) -> void:
	var b := MeshInstance3D.new()
	b.mesh = M.sph(0.07, 6)
	b.material_override = M.glow(Color("b08cff") if u.caster else (Color("c8e070") if u.side == "foe" else Color("e0d0b0")), 2.0)
	root.add_child(b)
	b.position = u.node.position + Vector3(0, 0.8, 0)
	var tw := create_tween()
	tw.tween_property(b, "position", t.node.position + Vector3(0, 0.8, 0), 0.3)
	await tw.finished
	b.queue_free()

func hit(a: Dictionary, t: Dictionary, c: Dictionary) -> void:
	var cid: String = c.get("id", "")
	var die0: Array = a.get("card_die", {}).get(cid, c.get("die", a.die))
	if c.get("heal", false):
		var amt := roll(die0)
		var was: int = t.hp
		t.hp = min(t.max, t.hp + amt)
		_hp_show(t)
		_log("%s %s for %d (%s)" % [_verb(a, "mend"), "yourself" if t == a else t.name, t.hp - was, c.name])
		_say(t, "+%d" % (t.hp - was), Color("8fe0a0"))
		await wait(0.45)
		return
	if c.get("sure", false):
		var sd := roll(die0)
		_log("%s %s with a %s for %d" % [_verb(a, "hit"), t.name, c.name, sd])
		last_from = a.pos
		await hurt(t, sd, false)
		return
	var r := rng.randi_range(1, 20)
	var m := 0
	var hb: int = a.get("card_hit", {}).get(cid, a.hit)
	for x in mods(a, t, a.pos):
		m += x[1]
	if r == 1 or (r != 20 and r + hb + m < t.ac):
		_log("%s %s (d20 %d%+d vs AC %d)" % [_verb(a, "miss"), t.name, r, hb + m, t.ac])
		_say(t, "miss", Color("c0c8d0"))
		await wait(0.45)
		return
	var crit := r == 20
	var die: Array = die0
	var n: int = die[0] * (2 if crit else 1) * (2 if c.get("twice", false) else 1)
	var dmg := roll([n, die[1], die[2]])
	if level(a.pos) > level(t.pos):
		dmg += 1
	if is_charge(a, t, c):
		dmg += 2
		_say(a, "charge!", Color("f3d27a"))
		_log(_verb(a, "charge") + "!")
	_log("%s %s%s for %d (d20 %d)" % [_verb(a, "crit" if crit else "hit"), t.name, (" with a " + c.name) if c.get("ranged", false) else "", dmg, r])
	last_from = a.pos
	await hurt(t, dmg, crit)
	if c.get("stun", false) and t.alive:
		t.stun = 1
		_say(t, "down!", Color("f3d27a"))
		_log("%s goes down and loses the next turn" % t.name)
	if c.get("shove", false) and t.alive:
		await shove(a, t)

func shove(a: Dictionary, t: Dictionary) -> void:
	var d := dir_to(a.pos, t.pos)
	var n: Vector2i = t.pos + d
	var nt = tile(n)
	var o2 = at(n)
	if nt == null or nt == "#" or nt == "w" or level(n) - level(t.pos) >= 1:
		_log("%s slams into %s" % [t.name, "the edge" if nt == null else ("the water" if nt == "w" else ("the ledge" if nt != "#" else "rock"))])
		await hurt(t, rng.randi_range(1, 4))
	elif o2 != null:
		var x := rng.randi_range(1, 4)
		_log("%s crashes into %s" % [t.name, o2.name])
		await hurt(t, x)
		await hurt(o2, x)
	else:
		var drop: int = level(t.pos) - level(n)
		var fall: bool = drop >= 1
		t.pos = n
		var tw := create_tween()
		tw.tween_property(t.node, "position", tile_pos(n), 0.25).set_trans(Tween.TRANS_QUAD)
		await tw.finished
		if fall:
			_log("%s goes off the ledge" % t.name)
			var fd := 0
			for i in drop:
				fd += rng.randi_range(1, 6)
			await hurt(t, fd)
		elif nt == "~":
			_log("%s is shoved into the sinking ground" % t.name)
			_say(t, "sinking")
		else:
			_log("%s is shoved back" % t.name)
		if t.alive and traps.has(n):
			await _trap_step(t, n)

func hurt(u: Dictionary, d: int, crit := false) -> void:
	if not u.alive:
		return
	u.hp -= d
	_hp_show(u)
	_say(u, ("−%d" % d) + ("!" if crit else ""), Color("ff7060") if u.side == "you" else Color("ffd070"))
	world.flash(u.node.position + Vector3(0, 1.0, 0), Color("ff6040"), 2.5, 0.25, 3.0)
	var tw := create_tween()
	tw.tween_property(u.card, "rotation:z", 0.25, 0.06)
	tw.tween_property(u.card, "rotation:z", -0.15, 0.1)
	tw.tween_property(u.card, "rotation:z", 0.0, 0.12)
	if u.hp <= 0:
		await down(u)
	else:
		fx.struck(u, last_from, d, crit)
		await wait(0.35)

func down(u: Dictionary) -> void:
	u.alive = false
	u.hp = 0
	_hp_show(u)
	u.mat.set_shader_parameter("down", 1.0)
	var msg := "%s is down" % u.name
	if u.id == "you":
		msg = "You go down"
	elif u.side == "you":
		msg = "%s is out of the fight" % u.name
	_log(msg)
	_say(u, msg, Color("e0d0b0"))
	# the chess piece topples over, away from the blow
	fx.toppled(u, last_from)
	var caps: Array = caps()
	if u.side == "foe" and (living("foe").is_empty() or u.id in caps):
		await fx.final_blow(u.node.position)
	await wait(0.75)

# The pieces whose fall ends the fight. A story fight from the 2D game has none: every foe must fall.
func caps() -> Array:
	if main.get("foes") is Dictionary and not main.foes.is_empty():
		return []
	return board.get("captains", [])

func check_end() -> void:
	if over:
		return
	var you = me()
	if you == null or not you.alive:
		over = true
		result = "dragged out"
		return
	var caps: Array = caps()
	if not caps.is_empty():
		var up := false
		for u in living("foe"):
			if u.id in caps:
				up = true
		if not up:
			over = true
			result = "victory"
			for u in living("foe"):
				_say(u, "breaks and runs", Color("e0d0b0"))
				var tw := create_tween()
				tw.tween_property(u.node, "position", u.node.position + Vector3(0, 0, -8), 1.2)
				u.alive = false
			_log("the captain is down and the rest break")
			return
	if living("foe").is_empty():
		over = true
		result = "victory"

# ---------------------------------------------------------------- their turn (and autoplay's), as the 2D ai()
func ai_turn(u: Dictionary) -> void:
	_focus_on(u.pos)
	await wait(0.15 if fast else 0.35)
	var pl := plan(u)
	if pl.is_empty():
		return
	if pl.p != u.pos:
		await move_along(u, path_to(pl.r, pl.p))
		await wait(0.1 if fast else 0.3)
	if pl.has("k"):
		await act(u, pl.k, pl.t)
		_auto_face(u)
		await wait(0.2 if fast else 0.4)
		return
	_auto_face(u)
	await wait(0.15 if fast else 0.3)

# The 2D ai(): the best card from the best square, or else the way in.
func plan(u: Dictionary) -> Dictionary:
	var foes := []
	for t in living():
		if t.side != u.side:
			foes.append(t)
	if foes.is_empty():
		return {}
	var r := reachable(u)
	var spots := r.keys().filter(func(k): return k is Vector2i)
	var best = null
	for k in u.cards:
		if not card_ok(u, k):
			continue
		var c: Dictionary = MAPS.CARDS[k]
		var die: Array = c.get("die", u.die)
		var av := avg(die) * (2.0 if c.get("twice", false) else 1.0)
		for p in spots:
			var sink := 6.0 if tile(p) == "~" else 0.0
			for q in targets(u, k, p):
				var t = at(q)
				var sc: float = odds(u, t, k, p) * av + (8.0 if av >= t.hp else 0.0) + (2.0 if t.id == "you" else 0.0) \
					+ (3.0 if t.kind == "cap" else 0.0) - c.get("cost", 0) * 1.5 + (1.5 if c.get("stun", false) else 0.0)
				if c.get("heal", false):
					sc = min(av, t.max - t.hp) * (1.4 if t.id == "you" else 1.0) - c.get("breath", 0) * 0.5
				sc -= sink + (0.0 if p != u.pos else -0.3)
				sc += 0.3 * level(p)
				if u.caster and c.get("ranged", false):
					sc += 1.5  # a caster would rather throw a spell than come to blows
				if sc > 0.0 and (best == null or sc > best.sc):
					best = {"sc": sc, "k": k, "p": p, "t": t, "r": r}
	if best != null:
		return best
	var bs = null
	for p in spots:
		var dd := 999.0
		for t in foes:
			dd = min(dd, dist(t.pos, p))
		dd += 4.0 if tile(p) == "~" else 0.0
		# the ground's worth: cover and height draw them, as players learn to
		dd -= 0.6 if tile(p) == "c" else 0.0
		dd -= 0.5 * level(p)
		if bs == null or dd < bs.dd:
			bs = {"dd": dd, "p": p, "r": r}
	return bs if bs != null else {}

# For recorded samples: a player's turn played through the real screen, tap by tap.
var demo := false
func _demo_event(u: Dictionary) -> Dictionary:
	await wait(1.1)
	if not u.moved:
		var pl := plan(u)
		if not pl.is_empty() and pl.p != u.pos:
			demo_plan = pl
			return {"type": "tile", "pos": pl.p}
	if not u.acted and not demo_plan.is_empty() and demo_plan.has("k"):
		var t = demo_plan.t
		if t.alive and t.pos in targets(u, demo_plan.k, u.pos):
			if demo_plan.k != u.cards[0] and sel_card != demo_plan.k:
				return {"type": "card", "card": demo_plan.k}
			await wait(0.6)
			return {"type": "tile", "pos": t.pos}
	if not u.acted:
		var pl2 := plan(u)
		if not pl2.is_empty() and pl2.has("k") and pl2.p == u.pos:
			demo_plan = pl2
			if pl2.k != u.cards[0] and sel_card != pl2.k:
				return {"type": "card", "card": pl2.k}
			await wait(0.6)
			return {"type": "tile", "pos": pl2.t.pos}
	demo_plan = {}
	return {"type": "end"}
var demo_plan := {}

func _auto_face(u: Dictionary) -> void:
	var best = null
	var bd := 999
	for t in living():
		if t.side != u.side and dist(u.pos, t.pos) < bd:
			bd = dist(u.pos, t.pos)
			best = t
	if best != null:
		_face(u, dir_to(u.pos, best.pos))

# ---------------------------------------------------------------- overlays, camera, input
func _ov(p: Vector2i, k: String) -> void:
	if overlays.has(p):
		overlays[p].material_override = ov_mats[k]
		overlays[p].visible = true

func _clear_ov() -> void:
	for p in overlays:
		overlays[p].visible = false

func _active_glow() -> void:
	for u in units:
		u.mat.set_shader_parameter("active", 1.0 if (u == active and not over) else 0.0)

func _say(u: Dictionary, t: String, c := Color("e8e0c0")) -> void:
	world.float_text(u.node.position + Vector3(0, 1.5, 0), t, c)

var start_hp := 0
var tier := 0       # how far into the journey: you and Burr grow with each dungeon
var closeup := ""
var th := {}        # the dungeon's theme: stone, plants, light
var cover := ""     # how low cover looks here: eggs, roots, rocks, crates, ice, crystal, reeds   # a piece's id: the camera stays close on it (for stills)
# On a phone held upright the camera follows the piece whose turn it is, closer in,
# so the pieces are big enough to tap. Pinch or + / − overrides the distance.
var zoom_set := false
var cur_unit = null

func _portrait() -> bool:
	var vs := get_viewport().get_visible_rect().size
	return vs.y > vs.x

func _focus_on(p: Vector2i) -> void:
	if closeup == "" and _portrait():
		cam_focus = tile_pos(p)
		cam_pan = Vector3.ZERO
		if not zoom_set:
			cam_zoom = 0.55
		return
	if closeup != "":
		for u in units:
			if u.id == closeup and u.alive:
				var cu := tile_pos(u.pos)
				cam_focus = Vector3(cu.x, cu.y + 0.6, cu.z - 0.6)
				cam_zoom = 0.36
				return
	var t := tile_pos(p)
	cam_focus = Vector3(t.x * 0.35, 0, t.z * 0.35)

func _place_cam(snap := false) -> void:
	var vs := get_viewport().get_visible_rect().size
	var portrait := vs.y > vs.x
	# the overview pulls back a little for the wider squares (they still come out bigger); the close-in phone follow keeps its distance
	var d := (19.0 if portrait else 14.0) * cam_zoom * (1.0 if portrait and closeup == "" else sqrt(TS / TS0))
	var pitch := deg_to_rad(52.0)
	var off := Vector3(0, sin(pitch), cos(pitch)) * d
	off = off.rotated(Vector3.UP, cam_yaw + cam_spin)
	var look := cam_focus + cam_pan + shake_off + Vector3(0, 0.3, 0.6)
	world.cam_fixed_pos = look + off
	world.cam_fixed_look = look
	world.cam_yaw = cam_yaw
	if snap:
		world.cam.global_position = look + off
		world.cam_look = look

func _process(delta: float) -> void:
	if world == null or root == null:
		return
	world.inset = Vector2.ZERO
	var want := deg_to_rad(18.0) + cam_turn * PI * 0.5
	cam_yaw = lerp_angle(cam_yaw, want, 1.0 - exp(-delta * 6.0))
	_place_cam()
	# the painted pieces turn to face the camera, as standees on a table do when you lean in
	var cb: Basis = world.cam.global_transform.basis
	for u in units:
		if u.alive:
			# lean back toward the eye a little short of flat-on, like a standee seen from above
			var b := Basis(Vector3.UP, cam_yaw) * Basis(Vector3.RIGHT, -0.75)
			u.piv.global_transform.basis = b.scaled(u.piv.global_transform.basis.get_scale())

func turn_cam(d: int) -> void:
	cam_turn += d

func zoom(f: float) -> void:
	cam_zoom = clamp(cam_zoom * f, 0.28, 1.6)
	zoom_set = true

# "Me": in close on the piece whose turn it is (or on you), to pick out foes for a shot.
func focus_me() -> void:
	var u = cur_unit
	if u == null or not u.alive:
		for v in units:
			if v.id == "you" and v.alive:
				u = v
	if u == null:
		return
	cam_focus = tile_pos(u.pos)
	cam_pan = Vector3.ZERO
	cam_zoom = 0.4
	zoom_set = true

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_Q:
				turn_cam(1)
			KEY_E:
				turn_cam(-1)
			KEY_ENTER, KEY_SPACE:
				picked.emit({"type": "end"})
	if e is InputEventScreenTouch:
		if e.pressed:
			fingers[e.index] = e.position
		else:
			fingers.erase(e.index)
		if fingers.size() == 2:
			var v: Array = fingers.values()
			pinch_d = (v[0] as Vector2).distance_to(v[1])
			dragging = true
	if e is InputEventScreenDrag and fingers.size() == 2:
		fingers[e.index] = e.position
		var v: Array = fingers.values()
		var nd: float = (v[0] as Vector2).distance_to(v[1])
		if pinch_d > 1.0 and nd > 1.0:
			zoom(pinch_d / nd)
		pinch_d = nd
		return
	if e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			zoom(0.9)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			zoom(1.1)
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				press = true
				dragging = false
				drag_from = e.position
				# press on the piece whose turn it is (before it has moved) and you drag the piece, not the view
				var u0 = cur_unit
				piece_drag = u0 != null and u0.alive and u0.side == "you" and not u0.moved and active == u0 and not over \
					and _near_piece(u0, e.position)
				drag_to = null
			else:
				if piece_drag:
					piece_drag = false
					var to = drag_to
					_drag_show(null)
					if dragging and to != null:
						picked.emit({"type": "tile", "pos": to})
						press = false
						dragging = false
						return
				if press and not dragging and fingers.size() < 2:
					var p = pick(e.position)
					if p != null:
						picked.emit({"type": "tile", "pos": p})
				press = false
				dragging = false
	if e is InputEventMouseMotion and press and fingers.size() < 2:
		if not dragging and e.position.distance_to(drag_from) > 14.0:
			dragging = true
		if dragging and piece_drag:
			var p = _snap(e.position, reach.keys().filter(func(q): return q is Vector2i and q != cur_unit.pos), false)
			if p == null:
				p = _pick_square(e.position)
			_drag_show(p if p != null and reach.has(p) and p != cur_unit.pos else null)
			return
		if dragging:
			var r := Vector3(-e.relative.x, 0, -e.relative.y) * 0.025 * cam_zoom
			cam_pan += r.rotated(Vector3.UP, cam_yaw)
			cam_pan.x = clamp(cam_pan.x, -W * TS * 0.5, W * TS * 0.5)
			cam_pan.z = clamp(cam_pan.z, -H * TS * 0.5, H * TS * 0.5)

func _near_piece(u: Dictionary, sp: Vector2) -> bool:
	var cam: Camera3D = world.cam
	var wp: Vector3 = u.piv.global_position
	return not cam.is_position_behind(wp) and cam.unproject_position(wp).distance_to(sp) < 56.0

# The square under a screen point, ignoring the pieces standing on it (for dragging).
func _pick_square(sp: Vector2):
	var cam: Camera3D = world.cam
	var o := cam.project_ray_origin(sp)
	var n := cam.project_ray_normal(sp)
	if abs(n.y) < 0.0001:
		return null
	var best = null
	var bt := INF
	for y in H:
		for x in W:
			var p := Vector2i(x, y)
			if tile(p) == "#":
				continue
			var c := tile_pos(p)
			var t := (c.y - o.y) / n.y
			if t <= 0.0 or t >= bt:
				continue
			var hp := o + n * t
			if abs(hp.x - c.x) <= TS * 0.5 and abs(hp.z - c.z) <= TS * 0.5:
				bt = t
				best = p
	return best

# While you drag your piece: a gold path from it to the square under your finger, with an arrowhead
# on that square, and the square lit. Lift your finger to walk there; drag off the gold squares to cancel.
func _drag_show(p) -> void:
	if p == drag_to and drag_path != null:
		return
	drag_to = p
	if drag_path != null:
		drag_path.queue_free()
		drag_path = null
	if p == null or cur_unit == null:
		return
	drag_path = Node3D.new()
	root.add_child(drag_path)
	var path: Array = path_to(reach, p)
	var mat := M.glow(Color("f3d27a"), 2.2)
	for i in range(1, path.size()):
		var a := tile_pos(path[i - 1]) + Vector3(0, 0.14, 0)
		var b := tile_pos(path[i]) + Vector3(0, 0.14, 0)
		var seg := MeshInstance3D.new()
		var ln: float = a.distance_to(b)
		if i == path.size() - 1:
			ln -= 0.28  # leave room for the arrowhead
		seg.mesh = M.box(0.12, 0.04, max(0.05, ln))
		seg.material_override = mat
		drag_path.add_child(seg)
		var dir := (b - a).normalized()
		seg.position = a + dir * ln * 0.5
		seg.look_at(seg.position + dir, Vector3.UP)
	var last: Vector3 = tile_pos(path[path.size() - 1]) + Vector3(0, 0.14, 0)
	var prev: Vector3 = tile_pos(path[path.size() - 2]) + Vector3(0, 0.14, 0) if path.size() > 1 else last + Vector3(0, 0, 1)
	var head := MeshInstance3D.new()
	var pm := PrismMesh.new()
	pm.size = Vector3(0.5, 0.42, 0.08)
	head.mesh = pm
	head.material_override = mat
	drag_path.add_child(head)
	var d2 := (last - prev).normalized()
	head.position = last - d2 * 0.18 + Vector3(0, 0.04, 0)
	head.rotation = Vector3(-PI * 0.5, atan2(-d2.x, -d2.z), 0)
	# a ring on the square it will go to
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.34
	tm.outer_radius = 0.42
	ring.mesh = tm
	ring.material_override = mat
	ring.position = last + Vector3(0, -0.06, 0)
	drag_path.add_child(ring)

# How wide one square looks on screen just now, in pixels (round the middle of the board).
func _sq_px() -> float:
	var cam: Camera3D = world.cam
	var c := tile_pos(Vector2i(W / 2, H / 2))
	if cam.is_position_behind(c):
		return 60.0
	var a := cam.unproject_position(c - Vector3(TS * 0.5, 0, 0))
	var b := cam.unproject_position(c + Vector3(TS * 0.5, 0, 0))
	return max(24.0, a.distance_to(b))

# Forgiving taps (Adrian, 1 Dec 2026: "I wasn't able to select the correct square" while moving).
# Of the squares you can use right now (gold, red, blue), the one nearest the finger wins, if it is
# within most of a square. A square whose top is right under the finger counts as very near, and a
# piece standing on a lit square can be tapped on its painting as well as its square.
func _snap(sp: Vector2, keys: Array, pieces := true):
	var cam: Camera3D = world.cam
	var sq := _sq_px()
	var lim: float = max(40.0, sq * 0.8)
	var under = _pick_square(sp)
	var best = null
	var bd := INF
	for p in keys:
		if not (p is Vector2i):
			continue
		var c := tile_pos(p)
		if tile(p) == "#" and overlays.has(p):
			c = overlays[p].global_position  # a pillar's foot or a rock's top: where its highlight is
		if cam.is_position_behind(c):
			continue
		var d := cam.unproject_position(c).distance_to(sp)
		if p == under:
			d = min(d, sq * 0.2)
		if pieces:
			var u = at(p)
			if u != null and u.alive and u != cur_unit:  # your own painting stands over the square behind you
				d = min(d, cam.unproject_position(u.piv.global_position).distance_to(sp) * 0.8)
		if d < lim and d < bd:
			bd = d
			best = p
	return best

# The squares lit up for you right now: where you can walk, who you can hit, which way you can face.
func _lit() -> Array:
	var out := []
	for p in overlays:
		if overlays[p].visible:
			out.append(p)
	return out

# The square under a screen point: a lit square near the finger first (see _snap), then pieces
# (they stand up off the board), then square tops.
func pick(sp: Vector2):
	var lit = _snap(sp, _lit())
	if lit != null:
		return lit
	var cam: Camera3D = world.cam
	var best = null
	var bd := 48.0
	for u in living():
		var wp: Vector3 = u.piv.global_position
		if cam.is_position_behind(wp):
			continue
		var d := cam.unproject_position(wp).distance_to(sp)
		if d < bd:
			bd = d
			best = u.pos
	if best != null:
		return best
	var o := cam.project_ray_origin(sp)
	var n := cam.project_ray_normal(sp)
	var bt := INF
	for y in H:
		for x in W:
			var p := Vector2i(x, y)
			if tile(p) == "#" or abs(n.y) < 0.0001:
				continue
			var c := tile_pos(p)
			var t := (c.y - o.y) / n.y
			if t <= 0.0 or t >= bt:
				continue
			var hp := o + n * t
			if abs(hp.x - c.x) <= TS * 0.5 and abs(hp.z - c.z) <= TS * 0.5:
				bt = t
				best = p
	return best

func _exit_tree() -> void:
	if fx != null and is_instance_valid(fx):
		fx.queue_free()

# Every pause on the board runs at PACE (Adrian, 29 Nov 2026: "reduce the time of the animations").
const PACE := 0.6
func wait(t: float) -> void:
	await get_tree().create_timer(t * PACE).timeout

func _verb(u: Dictionary, v: String) -> String:
	return u.name + " " + (v if u.name == "You" else v + ("es" if v.ends_with("s") or v.ends_with("h") else "s"))

func _log(s: String) -> void:
	log_lines.append(s)
	if ui:
		ui.log_line(s)
	print(s)

# ---------------------------------------------------------------- Waspstill: demolitions on the board
# (Adrian, 1 Dec 2026: "You can also use explosives on the 3D maps as well, and place caltrops on the maps"
# and "clear obstructions, bushes, rocks, even pillars, and cause the pillars to collapse on the target.
# Be able to choose the direction where the pillar falls as well.") What you carry comes from the story
# (main.demo_kit); what you use is counted in main.demo_kit.used and goes back with the result.
var traps := {}        # square -> {"kind": "calt"|"mine", "name", "die", "fx", "node"}
var gren_n := 0        # grenades thrown this fight (2 at most)
var nest_n := 0        # Nestbreakers rolled this fight (1 at most)
var stone_n := 0       # hornet stones slung this fight (3 at most)
var kit_open := false  # the card row shows your demolitions instead of your moves
const FALL_DIE := [4, 10, 0]   # a pillar coming down on you
const FALL_LEN := 3            # squares a pillar covers when it falls

func _kit_give(u: Dictionary) -> void:
	var dk = main.get("demo_kit")
	if not (dk is Dictionary) or dk.is_empty():
		return
	u.kit = (dk.kit as Dictionary).duplicate()
	for k in ["iwasp", "pwasp", "swasp", "nest", "hive", "stone", "calf", "calc"]:
		if u.kit.get(k, 0) > 0:
			u.cards.append("dm_" + k)
	if _mine_key(u) != "":
		u.cards.append("dm_mine")

func is_kit(k: String) -> bool:
	return MAPS.CARDS[k].has("kit")

# the first regional mine you carry ("rm-roots" ...), or ""
func _mine_key(u: Dictionary) -> String:
	for k in u.get("kit", {}):
		if String(k).begins_with("rm-") and u.kit[k] > 0:
			return k
	return ""

func _kit_key(u: Dictionary, k: String) -> String:
	var c: Dictionary = MAPS.CARDS[k]
	return _mine_key(u) if c.kit == "mine" else String(c.kit)

func kit_left(u: Dictionary, k: String) -> int:
	var kk := _kit_key(u, k)
	return int(u.get("kit", {}).get(kk, 0)) if kk != "" else 0

func card_name(u: Dictionary, k: String) -> String:
	var c: Dictionary = MAPS.CARDS[k]
	if c.get("kit", "") == "mine":
		var mk := _mine_key(u)
		if mk != "" and MAPS.REGION_MINES.has(mk.substr(3)):
			return MAPS.REGION_MINES[mk.substr(3)].name
	return c.name

func _kit_ok(u: Dictionary, k: String) -> bool:
	var c: Dictionary = MAPS.CARDS[k]
	if kit_left(u, k) <= 0:
		return false
	if c.get("gren", false) and gren_n >= 2:
		return false
	if c.kit == "nest" and nest_n >= 1:
		return false
	if c.kit == "stone" and stone_n >= 3:
		return false
	return true

func _mine_spec(u: Dictionary) -> Dictionary:
	var mk := _mine_key(u)
	var r: Dictionary = MAPS.REGION_MINES.get(mk.substr(3), {"name": "Mine", "die": [3, 6, 0], "fx": ""})
	return {"name": r.name, "die": r.die, "fx": r.fx}

func _used(u: Dictionary, kk: String) -> void:
	u.kit[kk] = max(0, int(u.kit.get(kk, 0)) - 1)
	if u.id == "you" and main.get("demo_kit") is Dictionary and not main.demo_kit.is_empty():
		main.demo_kit.used[kk] = int(main.demo_kit.used.get(kk, 0)) + 1

# What a square holds that a blast can bring down: "low" (a bush, rock, egg clutch, broken pillar),
# "tall" (tall rock: a greater piece or a mine at its foot), "pillar" (a standing pillar), or "".
func _breakable(p: Vector2i) -> String:
	if tile(p) == null:
		return ""
	match raw(p):
		"c", "p":
			return "low"
		"P":
			return "pillar"
		"#":
			# the board's corners and edges hold the cave up; only tall rock inside the board can go
			return "tall" if p.x > 0 and p.y > 0 and p.x < W - 1 and p.y < H - 1 else ""
	return ""

# The squares a demolitions card can be aimed at from where u stands.
func sq_targets(u: Dictionary, k: String) -> Array:
	var c: Dictionary = MAPS.CARDS[k]
	var out := []
	if not c.get("sq", false):
		return out
	var from: Vector2i = u.pos
	for y in H:
		for x in W:
			var p := Vector2i(x, y)
			var dd := dist(from, p)
			if dd < c.min or dd > c.max or tile(p) == null:
				continue
			var br := _breakable(p)
			if c.get("place", "") != "":
				# set on an empty square you could stand on, or (a mine) at the foot of a pillar or tall rock
				var open: bool = tile(p) not in ["#", "w"] and at(p) == null and not traps.has(p)
				if open or (c.place == "mine" and br in ["pillar", "tall"]):
					out.append(p)
				continue
			if not los(from, p):
				continue
			var t = at(p)
			if (t != null and t.side != u.side) or br == "low" or br == "pillar" or (br == "tall" and c.get("great", false)):
				out.append(p)
	return out

# Your piece plays a demolitions card at square p.
func dm_use(u: Dictionary, k: String, p: Vector2i) -> void:
	var c: Dictionary = MAPS.CARDS[k]
	var kk := _kit_key(u, k)
	u.acted = true
	_face(u, dir_to(u.pos, p))
	if c.get("place", "") == "calt":
		_used(u, kk)
		await _lob(u, p, Color("9a8a70"), 0.35)
		_set_trap(p, {"kind": "calt", "name": c.name, "die": c.die, "fx": ""})
		_log("%s %s on %s" % [_verb(u, "scatter"), c.name.to_lower(), p])
		return
	if c.get("place", "") == "mine":
		var ms := _mine_spec(u)
		_used(u, kk)
		var br := _breakable(p)
		if br in ["pillar", "tall"]:
			_log("%s a %s at the foot of the %s" % [_verb(u, "set"), ms.name, "pillar" if br == "pillar" else "rock"])
			await _boom(p, ms.die, ms.fx, false, u, true)
			return
		await _lob(u, p, Color("c0603a"), 0.25)
		_set_trap(p, {"kind": "mine", "name": ms.name, "die": ms.die, "fx": ms.fx})
		_log("%s a %s on %s" % [_verb(u, "set"), ms.name, p])
		return
	_used(u, kk)
	if c.get("gren", false):
		gren_n += 1
		if c.kit == "nest":
			nest_n += 1
	_log("%s %s %s" % [_verb(u, "throw"), "an" if c.name[0] in "AEIOU" else "a", c.name])
	await _lob(u, p, Color("ff9a40"), 0.5)
	await _boom(p, c.die, c.get("fx", ""), true, u, c.get("great", false))

# A thrown thing arcs from u to square p.
func _lob(u: Dictionary, p: Vector2i, col: Color, secs: float) -> void:
	var b := MeshInstance3D.new()
	b.mesh = M.sph(0.11, 8)
	b.material_override = M.glow(col, 2.2)
	root.add_child(b)
	var a: Vector3 = u.node.position + Vector3(0, 0.9, 0)
	var z: Vector3 = tile_pos(p) + Vector3(0, 0.15, 0)
	var hgt: float = 1.2 + a.distance_to(z) * 0.25
	var tw := create_tween()
	tw.tween_method(func(t: float): b.position = a.lerp(z, t) + Vector3(0, sin(t * PI) * hgt, 0), 0.0, 1.0, secs * (0.6 if fast else 1.0))
	await tw.finished
	b.queue_free()

# The blast at p: die to whatever stands there (and fx), half to anyone beside it when splash, and whatever
# stands on the square comes down: low cover is cleared, tall rock breaks to rubble (great), a pillar falls.
func _boom(p: Vector2i, die: Array, fx_k: String, splash: bool, by: Dictionary, great: bool) -> void:
	var at3 := tile_pos(p) + Vector3(0, 0.4, 0)
	world.flash(at3 + Vector3(0, 0.6, 0), Color("ffa040"), 6.0, 0.4, 7.0)
	fx.burst(at3, Color(1.0, 0.6, 0.2, 0.9), 30, 3.0, 0.12, 1.2, 0.5)
	fx.burst(at3, Color(0.25, 0.22, 0.2, 0.8), 24, 1.4, 0.3, 0.6, 1.4)
	fx.shake = 1.0
	fx._play("thud", -3.0, 0.7)
	last_from = by.pos
	var t = at(p)
	if t != null:
		var d := roll(die)
		_log("the blast hits %s for %d" % [t.name, d])
		await hurt(t, d, d >= 20)
		if t.alive:
			_after(t, fx_k)
	if splash:
		for dd in DIRS:
			var o = at(p + dd)
			if o != null and o.alive:
				var h: int = max(1, roll(die) / 2)
				_log("%s is caught at the edge of it: %d" % [o.name, h])
				last_from = p
				await hurt(o, h)
	var br := _breakable(p)
	if br == "low":
		G[p.y][p.x] = "."
		_remake(p)
		_log("the blast clears the square")
	elif br == "tall" and great:
		G[p.y][p.x] = "r"
		_remake(p)
		_log("the rock breaks to rubble")
	elif br == "pillar":
		var d2: Vector2i = await _pick_fall(by, p)
		await topple(p, d2, by)

# what a blast or a mine does after the damage
func _after(t: Dictionary, k: String) -> void:
	match k:
		"burn":
			t.dots = t.get("dots", []) + [{"n": 3, "die": [1, 4, 0], "why": "burning"}]
			_say(t, "burning", Color("ff9a40"))
		"bleed":
			t.dots = t.get("dots", []) + [{"n": 3, "die": [1, 4, 0], "why": "bleeding"}]
			_say(t, "bleeding", Color("e05050"))
		"blind", "shade":
			t.blind = true
			_say(t, "blinded", Color("c0c8d0"))
		"still":
			t.stun = 1
			_say(t, "held fast", Color("f3d27a"))
		"soft":
			t.ac = max(8, t.ac - 2)
			_say(t, "armour split", Color("f3d27a"))

# burning and bleeding, at the start of the piece's turn
func _dots(u: Dictionary) -> void:
	var left := []
	for dt in u.get("dots", []):
		var d := roll(dt.die)
		_log("%s is %s: %d" % [u.name, dt.why, d])
		await hurt(u, d)
		if dt.n > 1:
			left.append({"n": dt.n - 1, "die": dt.die, "why": dt.why})
		if not u.alive:
			return
	u.dots = left

# Which way does the pillar fall? You tap a blue square beside it; the board's own players pick the way
# that lands on the most foes.
func _pick_fall(by: Dictionary, p: Vector2i) -> Vector2i:
	var ways := []
	for d in DIRS:
		if tile(p + d) != null and tile(p + d) != "#":
			ways.append(d)
	if ways.is_empty():
		return DIRS[0]
	var best: Vector2i = ways[0]
	var bs := -INF
	for d in ways:
		var sc := 0.0
		for q in _fall_line(p, d):
			var o = at(q)
			if o != null:
				sc += (1.0 if o.side != by.side else -1.5)
		if sc > bs:
			bs = sc
			best = d
	if by.side != "you" or (auto and not demo):
		return best
	_clear_ov()
	for d in ways:
		_ov(p + d, "face")
	ui.panel(null, self)
	ui.info("[b]The pillar is going.[/b] Tap a blue square to bring it down that way: everything in the %d squares it falls across takes 4d10, friends too." % FALL_LEN)
	while true:
		var ev: Dictionary
		if demo:
			await wait(1.0)
			ev = {"type": "tile", "pos": p + best}
		else:
			ev = await picked
		if ev.type == "tile" and (ev.pos - p) in ways:
			_clear_ov()
			return ev.pos - p
		if ev.type in ["end", "keep"]:
			_clear_ov()
			return best
	return best

func _fall_line(p: Vector2i, d: Vector2i) -> Array:
	var out := []
	for i in range(1, FALL_LEN + 1):
		var q := p + d * i
		if tile(q) == null or tile(q) == "#":
			break
		out.append(q)
	return out

# The pillar comes down along d: it tips over its foot, crashes across up to three squares, and leaves
# its stump and its broken drums behind as low cover.
func topple(p: Vector2i, d: Vector2i, by: Dictionary) -> void:
	var line := _fall_line(p, d)
	var t: Node3D = tile_nodes[p]
	var pv := Node3D.new()
	var edge := Vector3(t.position.x + d.x * TS * 0.5, level(p) * LV, t.position.z + d.y * TS * 0.5)
	pv.position = edge
	root.add_child(pv)
	t.reparent(pv)
	var axis := Vector3(d.x, 0, d.y).cross(Vector3.UP).normalized()
	_log("the pillar comes down")
	fx._play("topple", -2.0, 0.6)
	var tw := create_tween()
	tw.tween_property(pv, "quaternion", Quaternion(axis, -PI * 0.5), 0.75 if not fast else 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tw.finished
	fx.shake = 1.4
	fx._play("thud", 0.0, 0.5)
	for q in line:
		var at3 := tile_pos(q)
		fx.burst(at3 + Vector3(0, 0.2, 0), Color(0.75, 0.7, 0.62, 0.8), 18, 1.6, 0.18, 1.0, 1.0)
	world.flash(tile_pos(line[0] if not line.is_empty() else p), Color("ffe0b0"), 4.0, 0.3, 6.0)
	await wait(0.25)
	pv.queue_free()
	tile_nodes.erase(p)
	G[p.y][p.x] = "p"
	_remake(p, false)
	for q in line:
		if raw(q) in [".", "r", "c", "=", "h", "o", "i"]:
			G[q.y][q.x] = "p"
		_remake(q)
	for q in line:
		var o = at(q)
		if o != null and o.alive:
			var dmg := roll(FALL_DIE)
			_log("the pillar falls on %s: %d" % [o.name, dmg])
			last_from = p
			await hurt(o, dmg, dmg >= 30)
		if traps.has(q) and traps[q].kind == "calt":
			pass  # caltrops stay under the rubble

# Build a square again after its ground changed.
func _remake(p: Vector2i, free_old := true) -> void:
	if free_old and tile_nodes.has(p):
		tile_nodes[p].queue_free()
	overlays.erase(p)
	_make_tile(p)
	if traps.has(p) and traps[p].node != null:
		traps[p].node.position.y = top_y(p)

func _set_trap(p: Vector2i, tr: Dictionary) -> void:
	var n := Node3D.new()
	n.position = Vector3(tile_pos(p).x, top_y(p), tile_pos(p).z)
	root.add_child(n)
	if tr.kind == "calt":
		var m := M.mat(Color("4a4440"), 0.4, Color(0, 0, 0, 0), 1.0, 1.0, 0.8)
		for i in 9:
			var a := rng.randf() * TAU
			var r := rng.randf_range(0.05, 0.42)
			M.part(n, M.box(0.05, 0.16, 0.05), m, Vector3(cos(a) * r, 0.06, sin(a) * r), Vector3(rng.randf_range(-40, 40), rng.randf() * 90, rng.randf_range(-40, 40)))
	else:
		M.part(n, M.sph(0.2, 10), M.mat(Color("6a4a30"), 0.6), Vector3(0, 0.12, 0), Vector3.ZERO, Vector3(1, 0.8, 1))
		var fuse := M.part(n, M.sph(0.05, 6), M.glow(Color("ff8030"), 2.6), Vector3(0, 0.3, 0))
		var tw := fuse.create_tween().set_loops()
		tw.tween_property(fuse, "scale", Vector3.ONE * 1.6, 0.4)
		tw.tween_property(fuse, "scale", Vector3.ONE, 0.4)
	tr.node = n
	traps[p] = tr

# A foe steps on a square you set: caltrops hurt and stop it there; a mine goes off and is gone.
# Returns true when the piece has to stop.
func _trap_step(u: Dictionary, p: Vector2i) -> bool:
	if not traps.has(p) or u.side == "you":
		return false
	var tr: Dictionary = traps[p]
	var d := roll(tr.die)
	if tr.kind == "calt":
		_log("%s steps on the %s: %d" % [u.name, String(tr.name).to_lower(), d])
		_say(u, "caltrops!", Color("f3d27a"))
		await hurt(u, d)
		return true
	traps.erase(p)
	tr.node.queue_free()
	_log("%s sets off the %s: %d" % [u.name, tr.name, d])
	var at3 := tile_pos(p) + Vector3(0, 0.3, 0)
	world.flash(at3 + Vector3(0, 0.6, 0), Color("ffa040"), 5.0, 0.35, 6.0)
	fx.burst(at3, Color(1.0, 0.6, 0.2, 0.9), 24, 2.4, 0.12, 1.2, 0.5)
	fx.shake = 0.9
	fx._play("thud", -4.0, 0.75)
	last_from = p
	await hurt(u, d, d >= 15)
	if u.alive:
		_after(u, tr.fx)
	return true
