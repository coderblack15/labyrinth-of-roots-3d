# Labyrinth of Roots 3D. Created by: Adrian Blackshire and Claude.
# Builds the world, the story panel and the story, then runs Parts I to IV.
#
# Test flags (after "--" on the command line):
#   --autoplay        picks choices and presses every button by itself
#   --seed=N          fixes the dice
#   --shots=DIR       saves screenshots at the story's key moments
#   --fast            no typewriter, short waits (for headless runs)
#   --look            the painted diorama look (test)
#   --explore=KEY     play a dungeon's fight boards in order (scripts/tactics/campaign.gd);
#                     --explore=all plays all twenty in chapter order
#   --battle=KEY      straight into a tactics battle (nest, gallery); with --autoplay both sides play themselves
extends Node3D

signal advance(how)

var rng := RandomNumberGenerator.new()
var ui
var world
var story
var autoplay := false
var fast := false
var test_tier := 0   # --tier=N: a single battle as the Nth dungeon would play it
var shots_dir := ""
var shot_n := 0

func _ready() -> void:
	var seeded := false
	for a in OS.get_cmdline_user_args():
		if a == "--autoplay":
			autoplay = true
		elif a == "--fast":
			fast = true
		elif a.begins_with("--seed="):
			rng.seed = int(a.substr(7))
			seeded = true
		elif a.begins_with("--tier="):
			test_tier = int(a.substr(7))
		elif a.begins_with("--shots="):
			shots_dir = a.substr(8)
	if not seeded:
		rng.randomize()
	world = preload("res://scripts/world.gd").new()
	world.name = "World"
	world.main = self
	world.look = true  # the painted look, everywhere (it was --look while on trial)
	add_child(world)
	ui = preload("res://scripts/ui.gd").new()
	ui.name = "UI"
	ui.main = self
	add_child(ui)
	story = preload("res://scripts/story.gd").new()
	story.name = "Story"
	story.main = self
	add_child(story)
	if fast:
		Engine.time_scale = 4.0
	get_tree().root.size_changed.connect(_fit)
	_fit()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--battle="):
			battle_key = a.substr(9)
	var dungeon := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--explore="):
			dungeon = a.substr(10)
	var q := _query()
	if q.has("d"):
		await _from_2d(q)
	elif dungeon != "":
		_web_ready.call_deferred()
		await _explore(dungeon)
	elif battle_key != "":
		await _battle()
	else:
		_web_ready.call_deferred()
		var pick: String = await ui.start_menu()
		if pick == "story":
			story.run()
		else:
			await _explore(pick)
			get_tree().reload_current_scene()

var kith := {}   # the Kithcaller's beast for this fight, from the 2D game (see _from_2d)
var voice := {}  # a Rootsinger's Breath and songs, from the 2D game (see _voice)
var demo_kit := {} # Waspstill: the grenades, stones, caltrops and mines you carry, from the 2D game (see _demo)
var company := []  # your company from the 2D game (Tyra, the sellswords...): unit dicts (see _company)
var text_scale := 1.0  # the 2D game's text size (ts=s|m|l|xl), so the board's writing matches it
var foes := {}   # the story fight's own foe, from the 2D game: {"unit": unit dict, "count": n, "boss": bool} (see _foes)
var battle_key := ""
var battle

# The tactics battle (scripts/tactics/): the painted look, the board, its screen.
func _battle() -> void:
	while true:
		var r := await run_battle(battle_key, 0, "Fight again", test_tier)
		if autoplay:
			get_tree().quit()
			return

# One fight on the tactics board: build it, play it, show the result, clear it away.
# hp: your HP going in (0 = full). Returns {"result", "hp"}.
# The loading screen (web/shell.html) stays up until the first board or menu is drawn.
func _web_ready() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.lorReady && window.lorReady()", true)

func run_battle(key: String, hp := 0, after := "Continue", tier := 0) -> Dictionary:
	battle = preload("res://scripts/tactics/battle.gd").new()
	battle.name = "Battle"
	battle.main = self
	battle.world = world
	battle.rng = rng
	battle.auto = autoplay
	battle.demo = "--demo" in OS.get_cmdline_user_args()
	battle.start_hp = hp
	battle.tier = tier
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--closeup="):
			battle.closeup = a.substr(10)
	battle.fast = fast
	battle.setup(key)
	add_child(battle)
	var bui = preload("res://scripts/tactics/battle_ui.gd").new()
	bui.main = self
	add_child(bui)
	battle.ui = bui
	battle.build()
	await get_tree().process_frame
	_web_ready()
	ui.fade_in(0.8)
	var r: String = await battle.run()
	bui.result(r, battle, after)
	await shot("battle-" + key)
	if autoplay:
		await get_tree().create_timer(1.5).timeout
	else:
		while true:
			var ev: Dictionary = await battle.picked
			if ev.type == "again":
				break
	var you = battle.me()
	var left: int = you.hp if you != null else 0
	await ui.fade_out(0.6)
	bui.queue_free()
	battle.queue_free()
	battle = null
	world.player.visible = true
	world.player.process_mode = Node.PROCESS_MODE_INHERIT
	world.set_physics_process(true)
	world.set_process_unhandled_input(true)
	world.joy.visible = true
	world.cam_fixed = false
	return {"result": r, "hp": left}

# The 2D game can send one of its fights here: it opens this page in a frame with
# ?d=DUNGEON&f=N&hpf=0.73&pr=she (f: which fight board, "boss" for the boss board; hpf: your HP
# as a share of your most). When it's over, the result goes back to the 2D game by postMessage.
func _query() -> Dictionary:
	var q := {}
	var src := ""
	if OS.has_feature("web"):
		var v = JavaScriptBridge.eval("window.location.search", true)
		if v is String:
			src = v
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--from2d="):
			src = a.substr(9)
	for pair in src.trim_prefix("?").split("&", false):
		var kv: PackedStringArray = pair.split("=")
		if kv.size() == 2:
			q[kv[0].uri_decode()] = kv[1].uri_decode()
	return q

func _from_2d(q: Dictionary) -> void:
	var DG = preload("res://scripts/explore/dungeons.gd")
	var key: String = q.d if DG.DUNGEONS.has(q.d) else "roots"
	var dd: Dictionary = DG.DUNGEONS[key]
	var boards := []
	var digits: Array = dd.get("fights", {}).keys()
	digits.sort()
	for dg in digits:
		boards.append(dd.fights[dg])
	var board: String = dd.boss
	if q.get("f", "") != "boss" and boards.size() > 0:
		board = boards[clampi(int(q.get("f", "0")), 0, boards.size() - 1)]
	if q.has("pr"):
		story.S["pr"] = q.pr
	text_scale = {"s": 0.94, "l": 1.125, "xl": 1.25}.get(String(q.get("ts", "m")), 1.0)
	_fit()
	if q.get("auto", "") == "1":
		autoplay = true  # for the 2D game's tests
	var tier: int = max(0, DG.ORDER.find(key))
	var mx: int = 24 + tier * 2
	var hp: int = clampi(int(round(float(q.get("hpf", "1")) * mx)), 1, mx)
	if q.has("kith"):
		await _kith(q, tier)
	if q.has("co1"):
		await _company(q, tier)
	if q.has("fn"):
		await _foes(q, tier)
	if q.get("cast", "") == "1":
		_voice(q)
	if q.has("dmr"):
		_demo(q)
	world.player.visible = false
	var res: Dictionary = await run_battle(board, hp, "Back to the story", tier)
	var hpf: float = float(res.hp) / float(mx)
	print("[from2d] ", res.result, " ", hpf, (" br " + str(voice.br)) if not voice.is_empty() else "", (" dmu " + demo_used()) if not demo_kit.is_empty() else "")
	if OS.has_feature("web"):
		var brs := (", br: %d" % int(voice.br)) if not voice.is_empty() else ""
		var used := demo_used()
		if used != "":
			brs += ", dmu: %s" % JSON.stringify(used)
		JavaScriptBridge.eval("window.parent.postMessage({lor3d: 1, result: '%s', hpf: %f%s}, '*')" % [res.result, hpf, brs], true)
	if autoplay and not OS.has_feature("web"):
		get_tree().quit()

# Your company walks onto the board with you: co1=ID&co1n=Name&co1p=art path (up to three). Each is your
# piece to move and play, as Burr is. The roles follow the 2D company: Odran holds a shield (AC 15), Wenna
# shoots a crossbow, Mother Caddock patches wounds, and the rest fight with a blade and a shove.
func _company(q: Dictionary, tier: int) -> void:
	company = []
	for i in range(1, 4):
		var id := String(q.get("co%d" % i, ""))
		if id == "":
			continue
		var mx: int = 13 + tier
		var u := {"name": String(q.get("co%dn" % i, id)), "side": "you", "kind": "co", "hp": mx, "max": mx, "hit": 5 + tier / 5,
			"ac": 13, "die": [1, 8, tier / 4], "spd": 10, "mv": 4, "cards": ["strike", "shove"],
			"art": "res://art/pieces/tok_burr.webp", "tex": null, "named": true}
		match id:
			"odran":
				u.ac = 15
				u.hp = mx + 4
				u.max = mx + 4
				u.mv = 3
			"wenna":
				u.cards = ["strike", "bolt"]
				u.die = [1, 6, tier / 4]
			"caddock":
				u.cards = ["strike", "patch"]
				u.die = [1, 6, tier / 4]
			"tyra":
				u.spd = 12
				u.cards = ["strike", "heavy", "shove"]
		var img = await _art_2d(String(q.get("co%dp" % i, "")))
		if img != null and img.get_width() != img.get_height():
			# a portrait is taller than wide: keep the square with the face in it, so the round frames fit
			var sq: int = min(img.get_width(), img.get_height())
			img = img.get_region(Rect2i((img.get_width() - sq) / 2, 0, sq, sq))
		if img == null:
			img = Image.new()
			img.load_svg_from_string(FACES.SVG.person, 1.0)
		u.tex = ImageTexture.create_from_image(img)
		company.append(u)

# The Kithcaller's beast fights beside you: kith=ID&kn=Name&khf=HP share&kac=&katk=&kd=NdS.
# Its painting comes from the 2D game's art folder (../../art/b_ID.webp) when there is one.
func _kith(q: Dictionary, tier: int) -> void:
	var dd: PackedStringArray = String(q.get("kd", "1d6")).split("d")
	var mx: int = 11 + tier  # as Burr grows from dungeon to dungeon
	kith = {"name": String(q.get("kn", "Your kith")), "side": "you", "kind": "co", "hp": mx, "hit": int(q.get("katk", "4")),
		"ac": int(q.get("kac", "12")), "die": [int(dd[0]) if dd.size() == 2 else 1, int(dd[1]) if dd.size() == 2 else 6, 0],
		"spd": 11, "mv": 4, "cards": ["bite", "drag"], "art": "res://art/pieces/tok_burr.webp", "small": true, "tex": null}
	kith.max = mx
	kith.hp = clampi(int(round(float(q.get("khf", "1")) * mx)), 1, mx)
	var img = null
	if q.get("kpic", "") == "1":
		img = await _art_2d("art/b_%s.webp" % String(q.kith).uri_encode())
	if img == null:
		# no painting: a plain dark disc with a pale ring, the way an unpainted piece looks
		img = Image.create(64, 64, false, Image.FORMAT_RGBA8)
		img.fill(Color("3a3028"))
	kith.tex = ImageTexture.create_from_image(img)

# The Rootsinger (the 2D game's tenth calling): cast=1&br=&brmax=&pow=&tsatk=&tsd=1d8&tsr=7&sp=ts,lash,hum,...
# Thorn Shot (no Breath, d20 + tsatk vs AC, tsd + 2 + pow) takes the sling's place; Briar Lash (2d4 + pow,
# never misses, needs sight) and Mending Hum (2d4 + pow back) come along when the singer knows them.
# The Breath left goes back to the story with the result.
func _voice(q: Dictionary) -> void:
	var dd: PackedStringArray = String(q.get("tsd", "1d8")).split("d")
	voice = {"br": int(q.get("br", "0")), "brmax": max(1, int(q.get("brmax", q.get("br", "1")))), "pow": int(q.get("pow", "0")),
		"tsatk": int(q.get("tsatk", "5")), "tsd": [int(dd[0]) if dd.size() == 2 else 1, int(dd[1]) if dd.size() == 2 else 8],
		"sp": String(q.get("sp", "ts")).split(","), "aff": String(q.get("aff", ""))}

# Waspstill (the 2D demolitions talent): dmr=rank, dmsl=1 with the Hornet Sling, dm=key.count,... where key is
# iwasp, pwasp, swasp, nest, hive (grenades), stone (hornet stones), calf / calc (caltrop bags) or rm-REGION (mines).
# What you use on the board goes back as dmu, the same "key.count" list.
func _demo(q: Dictionary) -> void:
	var kit := {}
	for pair in String(q.get("dm", "")).split(",", false):
		var kv: PackedStringArray = pair.rsplit(".", true, 1)
		if kv.size() == 2 and int(kv[1]) > 0:
			kit[kv[0]] = int(kv[1])
	if q.get("dmsl", "") != "1":
		kit.erase("stone")
	demo_kit = {"rank": int(q.get("dmr", "1")), "kit": kit, "used": {}}

func demo_used() -> String:
	if demo_kit.is_empty():
		return ""
	var out := []
	for k in demo_kit.used:
		if int(demo_kit.used[k]) > 0:
			out.append("%s.%d" % [k, int(demo_kit.used[k])])
	return ",".join(out)

# A painting from the 2D game's own folder (path as the 2D page has it, e.g. art/b_ID.webp).
# Only on the web, where the 3D page sits at godot/play/ beside the game. null if it can't be had.
func _art_2d(path: String):
	if not OS.has_feature("web") or path == "" or path.begins_with("data:") or ".." in path:
		return null
	var img := Image.new()
	var ok := false
	var hr := HTTPRequest.new()
	add_child(hr)
	var url = JavaScriptBridge.eval("new URL('../../' + %s, window.location.href).href" % JSON.stringify(path), true)
	if url is String and hr.request(url) == OK:
		var r: Array = await hr.request_completed
		if r[1] == 200:
			var b: PackedByteArray = r[3]
			var low := path.to_lower()
			var err := ERR_FILE_UNRECOGNIZED
			if low.ends_with(".webp"):
				err = img.load_webp_from_buffer(b)
			elif low.ends_with(".png"):
				err = img.load_png_from_buffer(b)
			elif low.ends_with(".jpg") or low.ends_with(".jpeg"):
				err = img.load_jpg_from_buffer(b)
			ok = err == OK
	hr.queue_free()
	return img if ok else null

# The story fight's own foe takes the board instead of the dungeon's: one foe, or a pack of them.
#   fn = its name, fu = one of a pack (e.g. "spider"), fc = how many (1 = a single foe),
#   fhf = its HP share left, fac / fatk / fd = AC, to-hit and damage dice (NdS), fb = 1 for a boss,
#   fk = person | beast | pack, fpic = its painting in the 2D art folder, fcast = 1 for a caster.
# Its look: the 2D painting first, then a 3D piece of the same name, then a plain silhouette.
func _foes(q: Dictionary, tier: int) -> void:
	var count: int = clampi(int(q.get("fc", "1")), 1, 6)
	var boss: bool = q.get("fb", "") == "1"
	# a short name for the piece: "Varro Duskwane, the Violet Baron" → "Varro Duskwane", "A gang Hexer" → "Gang Hexer"
	var nm := String(q.fn).get_slice(",", 0).strip_edges()
	var named := count == 1 and nm != "" and nm[0] == nm[0].to_upper()
	for art in ["A ", "An ", "The "]:
		if nm.begins_with(art):
			nm = nm.substr(art.length())
			named = false
	nm = nm.substr(0, 1).to_upper() + nm.substr(1)
	var one := String(q.get("fu", ""))
	if count > 1 and one != "":
		nm = one.substr(0, 1).to_upper() + one.substr(1)
	var dd: PackedStringArray = String(q.get("fd", "1d6")).split("d")
	var dn: int = clampi(int(dd[0]) if dd.size() == 2 else 1, 1, 3)
	var ds: int = clampi(int(dd[1]) if dd.size() == 2 else 6, 4, 12)
	var base: int = ((30 if boss else 16) + tier * 3) if count == 1 else 5 + tier
	var u := {"name": nm, "side": "foe", "kind": "cap" if boss else "sol", "hp": base, "max": base,
		"hit": clampi(int(q.get("fatk", "4")), 2, 9) + tier / 5, "ac": clampi(int(q.get("fac", "12")), 9, 19),
		"die": [dn, ds, tier / 4], "spd": 8 if count == 1 else 7, "mv": 3,
		"cards": ["strike", "heavy"] if count == 1 else ["strike"], "big": boss, "small": count > 2, "tex": null, "named": named}
	if q.get("fcast", "") == "1":
		# a caster (fcast=1): throws hexes from range and would rather keep its distance
		u.caster = true
		u.cards = ["hexbolt", "strike"]
	if count == 1:
		u.hp = clampi(int(round(float(q.get("fhf", "1")) * base)), 1, base)
	var img = await _art_2d(String(q.get("fpic", "")))
	if img != null:
		u.tex = ImageTexture.create_from_image(img)
	else:
		var art := _piece_for(String(q.fn), one)
		if art != "":
			u.art = art
			u.medal = art.ends_with("tok_spider.png")
		else:
			var svg := Image.new()
			var kind := String(q.get("fk", "pack" if count > 1 else "beast"))
			svg.load_svg_from_string(FACES.SVG.get(kind, FACES.SVG.beast), 1.0)
			u.tex = ImageTexture.create_from_image(svg)
	foes = {"unit": u, "count": count, "boss": boss}

const FACES = preload("res://scripts/tactics/faces.gd")

# A 3D piece whose name the 2D foe carries ("Varro Duskwane, the Violet Baron" → Varro Duskwane's piece),
# or whose single name is the pack's ("spider"). Empty when none fits.
func _piece_for(name: String, one: String) -> String:
	var MP = preload("res://scripts/tactics/maps.gd")
	var GN = preload("res://scripts/tactics/gen_boards.gd")
	var n := name.to_lower()
	var o := one.to_lower()
	for table in [MP.UNITS, GN.UNITS]:
		for k in table:
			var d: Dictionary = table[k]
			if d.side != "foe":
				continue
			var core := String(d.name).to_lower().trim_prefix("the ").get_slice(",", 0).strip_edges()
			if core.length() >= 4 and (core in n or (o != "" and (core == o or core + "s" == o or core == o.trim_suffix("s")))):
				return d.art
	return ""

# A dungeon is its run of tactics boards (scripts/tactics/campaign.gd).
# "all" plays every dungeon in chapter order, starting fresh in each.
# "chapter1" plays Chapter I with its story between the fights.
func _explore(key: String) -> void:
	var ch := key == "chapter1"
	if ch:
		key = "roots"
	var keys: Array = preload("res://scripts/explore/dungeons.gd").ORDER if key == "all" else [key]
	for k in keys:
		var c = preload("res://scripts/tactics/campaign.gd").new()
		c.name = "Campaign"
		c.main = self
		c.auto = autoplay
		c.chapter = ch
		add_child(c)
		var r: String = await c.run(k)
		print("== DUNGEON ", k, " ", r)
		c.queue_free()
		await get_tree().process_frame
	if autoplay:
		await get_tree().create_timer(1.0).timeout
		get_tree().quit()

# Keeps text readable on phones and desktops alike: the UI scale follows the screen,
# and the 3D camera is told how much of the screen the story panel covers.
func _fit() -> void:
	var win := get_tree().root
	var ws := Vector2(win.size)
	if ws.x < 2 or ws.y < 2:
		return
	var dpr := DisplayServer.screen_get_scale()
	var f: float = max(min(ws.x / 520.0, ws.y / 760.0), dpr)
	f = clamp(f * text_scale, 0.75, 4.0)
	win.content_scale_size = Vector2i(int(ws.x / f), int(ws.y / f))
	if ui:
		ui.layout(Vector2(ws.x / f, ws.y / f))

func shot(tag: String) -> void:
	if shots_dir == "":
		return
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	shot_n += 1
	DirAccess.make_dir_recursive_absolute(shots_dir)
	img.save_png(shots_dir.path_join("%02d-%s.png" % [shot_n, tag]))
	print("[shot] ", tag)
