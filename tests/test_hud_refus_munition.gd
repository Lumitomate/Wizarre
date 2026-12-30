extends Node

## Test headless du retour « sans munition » du HUD : flash + tremblement
## de la gemme au refus de tir. Vérifie l'OBJET réel observable : la gemme
## quitte son état de repos pendant l'effet et y REVIENT proprement après
## (offset et modulate), et un re-déclenchement en plein tremblement ne
## laisse aucun résidu. RESULT: PASS / RESULT: FAIL (n).

const HUD_SCENE := preload("res://scenes/hud/hud_players_info.tscn")

var _failures: int = 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("OK: ", label)
	else:
		_failures += 1
		print("ÉCHEC: ", label)


func _gemme_repos(gem: AnimatedSprite2D) -> bool:
	return gem.offset == Vector2.ZERO and gem.modulate == Color.WHITE


func _ready() -> void:
	var hud: PlayerInfo = HUD_SCENE.instantiate()
	add_child(hud)
	await get_tree().process_frame

	var gem: AnimatedSprite2D = hud.get_node("HudFosil")
	_check(_gemme_repos(gem), "la gemme est au repos avant l'effet")

	# Réaction au refus : la gemme quitte son état de repos
	hud._on_tentative_sans_munition(0)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not _gemme_repos(gem),
			"le refus fait réagir la gemme (offset ou teinte modifiés)")

	# Nettoyage : une fois l'effet fini (~0,5 s), tout revient au repos
	await get_tree().create_timer(1.2).timeout
	_check(_gemme_repos(gem), "la gemme revient exactement au repos après l'effet")

	# Re-déclenchement en PLEIN tremblement : relance propre, aucun résidu
	hud._on_tentative_sans_munition(0)
	await get_tree().create_timer(0.15).timeout
	hud._on_tentative_sans_munition(0)
	await get_tree().create_timer(1.2).timeout
	_check(_gemme_repos(gem), "re-déclenchement en plein tremblement : retour au repos propre")

	# Emplacement inconnu : sans effet ni crash
	hud._on_tentative_sans_munition(3)
	hud._on_tentative_sans_munition(-1)
	await get_tree().process_frame
	_check(_gemme_repos(gem), "un emplacement inconnu est ignoré sans effet")

	# Les AUTRES gemmes ne réagissent pas à l'emplacement 0
	var pure: AnimatedSprite2D = hud.get_node("HudPure")
	_check(_gemme_repos(pure), "les autres gemmes restent au repos")

	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)
