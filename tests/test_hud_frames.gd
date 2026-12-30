extends Node

## Test headless de la synchronisation frames ↔ nombre de munitions du HUD :
## pour chaque emplacement (Fossil, Pure, Tainted) et chaque compte de 0 à 4, la
## frame affichée doit être égale au compte (frame 0 = réceptacle vide,
## frame 4 = plein). Se ferme seul : RESULT: PASS / RESULT: FAIL (n).

const HUD_SCENE := preload("res://scenes/hud/hud_players_info.tscn")

# Ordre des énergies des emplacements : Fossil = 0, Pure = 1, Tainted = 2
const GEM_NODES := ["HudFosil", "HudPure", "HudTainted"]

var _failures: int = 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("OK: ", label)
	else:
		_failures += 1
		print("ÉCHEC: ", label)


func _ready() -> void:
	# Chemin RÉEL des 3 scènes (niveau, homepage, boss) : load_data est
	# appelé AVANT add_child — donc avant _ready. Régression réelle : les
	# caches paresseux du HUD doivent survivre à cet ordre (crash
	# « Out of bounds » vu en jeu sur homepage.gd:42).
	var hud_avant: PlayerInfo = HUD_SCENE.instantiate()
	hud_avant.load_data({"lives": 2, "energy_counts": [1, 3, 4]})
	_check(hud_avant.get_node(GEM_NODES[0]).frame == 1,
			"load_data AVANT add_child : Fossil 1 → frame 1 (sans crash)")
	_check(hud_avant.get_node(GEM_NODES[2]).frame == 4,
			"load_data AVANT add_child : Tainted 4 → frame 4")
	hud_avant.queue_free()

	var hud: PlayerInfo = HUD_SCENE.instantiate()
	add_child(hud)

	# État initial via load_data (chemin réel : snapshot du run)
	hud.load_data({"lives": 3, "energy_counts": [4, 2, 0]})
	_check(hud.get_node(GEM_NODES[0]).frame == 4, "load_data : Fossil 4 munitions → frame 4")
	_check(hud.get_node(GEM_NODES[1]).frame == 2, "load_data : Pure 2 munitions → frame 2")
	_check(hud.get_node(GEM_NODES[2]).frame == 0, "load_data : Tainted 0 munition → frame 0 (vide)")

	# Mise à jour via le signal (chemin réel : ramassage / consommation)
	for emplacement in range(3):
		for count in range(5):
			hud._on_ammo_changed(emplacement, count)
			var gem: AnimatedSprite2D = hud.get_node(GEM_NODES[emplacement])
			_check(gem.frame == count,
					"emplacement %d, %d munition(s) → frame %d" % [emplacement, count, gem.frame])

	# Clamping : au-delà de 4, la frame reste à 4
	hud._on_ammo_changed(1, 9)
	_check(hud.get_node(GEM_NODES[1]).frame == 4,
			"9 munitions → frame 4 (clamp au maximum)")

	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)
