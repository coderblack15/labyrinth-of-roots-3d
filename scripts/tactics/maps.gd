# Battle boards and rules for the 3D tactics fights, matched to the 2D game's
# Tactical Advantage (index.html: FD_RULES, TA_CARDS, TA_CO, tacCompany).
# Created by: Adrian Blackshire and Claude.
#
# Each board is a grid of the 2D ground types, row 0 at the far side (the foes' end):
#   .  open ground     c  low cover      #  tall cover     r  rugged ground
#   h  high ground     ~  sinking ground i  black ice      o  warm stone     w  deep water
# The 3D board raises high ground, sinks the sinking ground, and dresses each square
# for its place (in the nest, low cover is a clutch of egg sacs and rugged ground is web).
extends RefCounted

const GEN = preload("res://scripts/tactics/gen_boards.gd")

# A board or a unit by key: the hand-made ones here first, then the dungeons' generated ones.
static func board(key: String) -> Dictionary:
	return BOARDS[key] if BOARDS.has(key) else GEN.BOARDS[key]

static func unit(id: String) -> Dictionary:
	return UNITS[id] if UNITS.has(id) else GEN.UNITS[id]

const BOARDS := {
	# The nest under the Hollow Chamber: Ryytaa the Ender and four of her brood. 14 x 9,
	# wider than the 2D 7 x 6, so the fight has room and the ground is worth racing for.
	"nest": {
		"title": "The Nest",
		"blurb": "Ryytaa's cavern: her ledge at the back, steps cut up to it, old stone pillars, egg clutches to hide behind, webs that drag at your feet and sinking silk-mire.",
		"stage": "nest",
		"dress": "nest",
		"grid": [
			"#c.rr....rr.c#",
			"..r..=..=..r..",
			"c...~~..~~...c",
			".r.P~....~P.r.",
			"..p...cc...p..",
			".=..r.P..r..=.",
			".c.....p.....c",
			"..r..........r",
			"#....r..r....#",
		],
		"heights": [
			"02211222211120",
			"21110100101112",
			"11000000000011",
			"00000000000000",
			"01000000000010",
			"21000000000012",
			"22100000000122",
			"11000000000011",
			"00000000000000",
		],
		"units": [
			["you", 6, 7], ["burr", 7, 7],
			["ryytaa", 6, 0], ["spider", 3, 2], ["spider", 10, 2], ["spider", 2, 1], ["spider", 11, 1],
		],
		"captains": ["ryytaa"],
	},
	# The Root Gallery (the 2D roots field), widened: root-curtains, a sap-pool, a rise.
	"gallery": {
		"title": "The Root Gallery",
		"blurb": "A long hall of the labyrinth where the roots have come down from the ceiling like curtains, and a sap-pool shines in the middle of the floor.",
		"stage": "nest",
		"dress": "roots",
		"grid": [
			"c#..rc..P..c",
			"...~...=..p.",
			".r.~.r......",
			"c....P..c.=.",
			"..rr...~~.r.",
			".c..=.c.....",
			"...r.....P..",
			"............",
		],
		"heights": [
			"000001112222",
			"000000012222",
			"000000011122",
			"000000000011",
			"000000000000",
			"111100000000",
			"222100000000",
			"110000000000",
		],
		"units": [
			["you", 5, 7], ["burr", 6, 7],
			["spider", 3, 0], ["spider", 7, 1], ["spider", 10, 3],
		],
		"captains": [],
	},
}

# The ground, word for word from the 2D game.
const GROUND := {
	".": ["Open ground", "Easy going. A straight run of 2 or more steps across it, ending in a blow, is a charge: +2 damage. It can charge you here too."],
	"c": ["Low cover", "Blows at you get −1. Nothing charges you through it."],
	"#": ["Tall cover", "Can't be crossed. It blocks a sling or bow shot."],
	"r": ["Rugged ground", "Costs 2 steps. Whoever swings from it is at −1, and nobody can charge someone standing in it."],
	"h": ["High ground", "Each level up costs 2 steps to climb (1 on cut steps); two levels at once can't be climbed, and a blow can't reach two levels up or down. +1 to hit and +1 damage against anyone below. A foe shoved off a ledge falls, 1d6 a level."],
	"~": ["Sinking ground", "Whoever is in it is stuck: −3 to their blows and +3 to blows at them, and 2 steps to get out. Shove a foe in."],
	"i": ["Black ice", "Step onto it and you slide the same way until something stops you: a wall, a block, a warm stone or another body."],
	"o": ["Warm stone", "A stone that holds a little heat. Anyone sliding stops on it."],
	"P": ["Stone pillar", "An old carved pillar of the labyrinth. Tall cover: can't be crossed, and it blocks a sling or bow shot."],
	"p": ["Broken pillar", "A stump and a fallen drum. Low cover: blows at you get −1. Nothing charges you through it."],
	"=": ["Cut steps", "Stairs in the stone: climbing a level here costs 1 step, not 2."],
	"w": ["Deep water", "Nobody can stand in it. It doesn't block a shot. Shove a foe in and the water has it for a moment."],
}

# The cards (2D TA_CARDS), the ones these fights use. die = [count, sides, bonus].
const CARDS := {
	"strike": {"name": "Strike", "min": 1, "max": 1, "melee": true, "text": "Your weapon. A straight run of 2+ steps into it is a charge, +2."},
	"heavy": {"name": "Heavy Blow", "cost": 2, "min": 1, "max": 1, "melee": true, "twice": true, "text": "Roll the weapon's dice twice."},
	"shove": {"name": "Shove", "cost": 1, "min": 1, "max": 1, "melee": true, "shove": true, "die": [1, 4, 0], "text": "Push it a square: into sinking ground, off a ledge, into rock."},
	"sling": {"name": "Sling", "min": 2, "max": 4, "ranged": true, "die": [1, 4, 1], "text": "A stone from range. Tall cover blocks it."},
	"bite": {"name": "Bite", "min": 1, "max": 1, "melee": true, "text": "Teeth at the knee."},
	"drag": {"name": "Drag Down", "cost": 1, "min": 1, "max": 1, "melee": true, "stun": true, "die": [1, 4, 0], "text": "It goes down and loses its next turn."},
	"breath": {"name": "Furnace Breath", "min": 2, "max": 3, "ranged": true, "die": [1, 6, 0], "text": "A gout of kiln-heat. Tall cover blocks it."},
	"lash": {"name": "Lash", "min": 2, "max": 2, "ranged": true, "die": [1, 4, 1], "text": "A whip of vine or chain from two squares off."},
	"jolt": {"name": "Jolt", "min": 2, "max": 3, "ranged": true, "die": [1, 4, 1], "text": "A crack of brine-lightning through the air."},
	# the Rootsinger's songs (2D: the tenth calling). Breath pays for songs; Thorn Shot costs none.
	"thorn": {"id": "thorn", "name": "Thorn Shot", "min": 1, "max": 7, "ranged": true, "text": "A singing stone, thrown and called home. Needs sight. No Breath."},
	"briar": {"id": "briar", "name": "Briar Lash", "breath": 2, "min": 1, "max": 5, "ranged": true, "sure": true, "text": "A sung whip of briar. Needs sight; it never misses. 2 Breath."},
	"hum": {"id": "hum", "name": "Mending Hum", "breath": 2, "min": 0, "max": 3, "ally": true, "heal": true, "text": "Hum a wound shut: you or a friend within 3 squares. 2 Breath."},
	"bolt": {"id": "bolt", "name": "Crossbow", "min": 2, "max": 6, "ranged": true, "die": [1, 8, 1], "text": "A bolt from range. Tall cover blocks it."},
	"patch": {"id": "patch", "name": "Patch Up", "min": 0, "max": 1, "ally": true, "heal": true, "die": [1, 6, 1], "text": "A hedge-surgeon's needle and salve: you or a friend beside her."},
	"hexbolt": {"name": "Hex Bolt", "min": 2, "max": 4, "ranged": true, "die": [1, 8, 0], "text": "A caster's curse, thrown from range. Tall cover blocks it."},
	"spray": {"name": "Venom Spray", "min": 2, "max": 3, "ranged": true, "die": [1, 6, 0], "text": "Venom from range. Tall cover blocks it."},
	# Waspstill, the 2D demolitions talent (Adrian, 1 Dec 2026): what you carry comes over from the story (&dm=),
	# and what you use goes back (dmu). "sq" cards are aimed at a square, not a piece. Grenades: 2 a fight,
	# 4 squares, need sight, never miss; anyone beside the blast takes half. They clear low cover and broken
	# pillars where they land, and bring a standing pillar down the way you choose (a greater piece breaks tall rock).
	"dm_iwasp": {"id": "dm_iwasp", "kit": "iwasp", "gren": true, "sq": true, "name": "Iron Wasp", "min": 1, "max": 4, "die": [3, 6, 0],
		"text": "Throw it at a square up to 4 off that you can see: 3d6 to whatever stands there, half to anyone beside it. Clears a bush or rock; brings a pillar down."},
	"dm_pwasp": {"id": "dm_pwasp", "kit": "pwasp", "gren": true, "sq": true, "name": "Pitch Wasp", "min": 1, "max": 4, "die": [2, 6, 0], "fx": "burn",
		"text": "Hot pitch round a powder heart: 2d6, and it burns 1d4 a turn for 3 turns. Half to anyone beside it."},
	"dm_swasp": {"id": "dm_swasp", "kit": "swasp", "gren": true, "sq": true, "name": "Smoke Wasp", "min": 1, "max": 4, "die": [1, 4, 0], "fx": "blind",
		"text": "Black smoke: 1d4, and it's at −2 to hit for the rest of the fight."},
	"dm_nest": {"id": "dm_nest", "kit": "nest", "gren": true, "great": true, "sq": true, "name": "Nestbreaker", "min": 1, "max": 4, "die": [6, 8, 0], "fx": "still",
		"text": "A powder keg rolled in, once a fight: 6d8 and it loses its next turn. Half to anyone beside it. Breaks even tall rock."},
	"dm_hive": {"id": "dm_hive", "kit": "hive", "gren": true, "great": true, "sq": true, "name": "Hornet's Hive", "min": 1, "max": 4, "die": [4, 6, 0], "fx": "bleed",
		"text": "Bursts, then bursts again: 4d6 and it bleeds 1d4 a turn for 3 turns. Half to anyone beside it. Breaks even tall rock."},
	"dm_stone": {"id": "dm_stone", "kit": "stone", "name": "Hornet Stone", "min": 2, "max": 7, "ranged": true, "die": [2, 8, 0],
		"text": "A lit stone from the Hornet Sling, up to 7 squares off that you can see: roll to hit, 2d8 thunder. 3 a fight."},
	"dm_calf": {"id": "dm_calf", "kit": "calf", "sq": true, "place": "calt", "name": "Fine Caltrops", "min": 1, "max": 2, "die": [1, 6, 0],
		"text": "Scatter them on an empty square up to 2 off. A foe who steps on them takes 1d6 and stops there. They stay."},
	"dm_calc": {"id": "dm_calc", "kit": "calc", "sq": true, "place": "calt", "name": "Crude Caltrops", "min": 1, "max": 2, "die": [1, 4, 0],
		"text": "Scatter them on an empty square up to 2 off. A foe who steps on them takes 1d4 and stops there. They stay."},
	"dm_mine": {"id": "dm_mine", "kit": "mine", "sq": true, "place": "mine", "name": "Mine", "min": 1, "max": 1,
		"text": "Set it on an empty square beside you: the first foe to step there sets it off. Set at a pillar's foot, it brings the pillar down the way you choose."},
}

# The 2D REGION_MINES: what a regional mine is called, its dice and what it does after.
const REGION_MINES := {
	"table": {"name": "Pollen-pot", "die": [3, 6, 0], "fx": "blind"},
	"vell": {"name": "Mill-dust pot", "die": [3, 6, 0], "fx": "blind"},
	"wetwood": {"name": "Gum-pot", "die": [3, 6, 0], "fx": "still"},
	"dunvaar": {"name": "Thaw-jar", "die": [3, 6, 0], "fx": "still"},
	"rime": {"name": "Frost-pot", "die": [3, 6, 0], "fx": "still"},
	"roots": {"name": "Rootsnare", "die": [2, 6, 0], "fx": "still"},
	"desert": {"name": "Glasswind", "die": [3, 6, 0], "fx": "blind"},
	"fen": {"name": "Marsh-lamp", "die": [3, 6, 0], "fx": "bleed"},
	"mere": {"name": "Drowned Bell", "die": [2, 8, 0], "fx": "still"},
	"lastwell": {"name": "Hob-iron", "die": [3, 6, 0], "fx": "bleed"},
	"glass": {"name": "Slagburst", "die": [3, 8, 0], "fx": ""},
	"corrach": {"name": "Spore-pod", "die": [2, 6, 0], "fx": "soft"},
	"noon": {"name": "Noonflash", "die": [3, 8, 0], "fx": "shade"},
	"undermoon": {"name": "Tidepull", "die": [2, 8, 0], "fx": "blind"},
	"rahdaria": {"name": "Pitch-pot", "die": [3, 8, 0], "fx": "bleed"},
	"bathyrra": {"name": "Plummet", "die": [3, 6, 0], "fx": "still"},
	"reach": {"name": "Smoke-pot", "die": [3, 6, 0], "fx": "blind"},
}

# Who fights. hit and ac as in the story (Parts I–IV); Burr from TA_CO (hp 45% of yours,
# AC one under yours, speed 12, 4 steps, Bite and Drag Down). Ryytaa (hp 28) is the captain, tougher than the 2D one so the boss fight runs longer:
# drop her and the rest break.
const UNITS := {
	"you": {"name": "You", "side": "you", "kind": "you", "hp": 24, "hit": 5, "ac": 13, "die": [1, 12, 3], "spd": 10, "mv": 3,
		"cards": ["strike", "heavy", "shove", "sling"], "art": "hero"},
	"burr": {"name": "Burr", "side": "you", "kind": "co", "hp": 11, "hit": 5, "ac": 12, "die": [1, 6, 1], "spd": 12, "mv": 4,
		"cards": ["bite", "drag"], "art": "res://art/pieces/tok_burr.webp", "small": true},
	"spider": {"name": "Spider", "side": "foe", "kind": "sol", "hp": 6, "hit": 4, "ac": 12, "die": [1, 4, 1], "spd": 7, "mv": 3,
		"cards": ["strike", "spray"], "art": "res://art/pieces/tok_spider.png", "medal": true, "climb": true},
	"ryytaa": {"name": "Ryytaa", "side": "foe", "kind": "cap", "hp": 28, "hit": 5, "ac": 13, "die": [1, 8, 1], "spd": 8, "mv": 3,
		"cards": ["strike", "heavy"], "art": "res://art/pieces/tok_ryytaa.webp", "big": true, "climb": true},
}
