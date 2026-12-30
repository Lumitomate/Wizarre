extends Node2D

## Test headless de la régression « compteur de munitions figé après une
## mort sur la homepage » : le cadavre recrée un sorcier, dont les signaux
## doivent être rebranchés sur le HUD existant. RESULT: PASS / FAIL (n).

const HOMEPAGE := "res://scenes/niveaux/terrain1/homepage.tscn"

var _failures: int = 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("OK: ", label)
	else:
		_failures += 1
		print("ÉCHEC: ", label)


func _ready() -> void:
	PlayerManager._try_join(0)
	var page: Node2D = (load(HOMEPAGE) as PackedScene).instantiate()
	add_child(page)
	# Laisser spawn le joueur et le HUD se construire
	await get_tree().create_timer(0.8).timeout

	var hud: PlayerInfo = null
	var sorcier: Sorcerer = null
	for enfant in page.get_children():
		if enfant is PlayerInfo:
			hud = enfant
		if enfant is Sorcerer:
			sorcier = enfant
	_check(hud != null and sorcier != null, "HUD et sorcier présents sur la homepage")

	# Le compteur suit le 1er sorcier (l'énergie de départ est 3/emplacement :
	# on descend à 0 puis on remonte, pour un résultat déterministe)
	sorcier.add_energy(0, -3)
	sorcier.add_energy(0, 2)
	await get_tree().process_frame
	_check(hud.ammo_counts[0] == 2, "avant mort : HUD suit le sorcier (2)")

	# MORT sur la homepage (respawn géré par le cadavre après 1,5 s)
	sorcier.lives = 1
	sorcier.hit(1)
	await get_tree().create_timer(3.0).timeout

	# Un nouveau sorcier a spawné, l'ancien est libéré
	var nouveau: Sorcerer = null
	for enfant in page.get_children():
		if enfant is Sorcerer:
			nouveau = enfant
	_check(nouveau != null and nouveau != sorcier and is_instance_valid(nouveau),
			"un NOUVEAU sorcier a spawné après la mort")
	_check(is_instance_valid(sorcier) == false, "l'ancien sorcier est libéré")

	# Le HUD suit le NOUVEAU sorcier : le compteur de munitions répond
	nouveau.add_energy(0, -3)
	nouveau.add_energy(0, 1)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(hud.ammo_counts[0] == 1,
			"après mort : le HUD suit le NOUVEAU sorcier (1, pas figé)")

	# Les vies aussi (le nouveau sorcier a 3 vies par défaut, le HUD doit
	# l'afficher — life_changed est émis à chaque coup reçu)
	_check(hud.lives == nouveau.lives,
			"après mort : le HUD affiche les vies du nouveau sorcier (%d)" % nouveau.lives)

	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)
