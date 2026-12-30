extends Node2D

## Test headless de la régression « plus aucune attaque après un respawn
## sur la homepage » : un sorcier qui meurt PENDANT son cooldown d'attaque
## (can_fire=false, 0,4 s après un tir — typique du spam du bouton)
## respawnait avec can_fire=false à jamais, car le cadavre capturait cet
## état passager et le timer qui le réarmait mourait avec l'ancien corps.
## RESULT: PASS / FAIL (n).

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
	# Laisser spawn le joueur
	await get_tree().create_timer(0.8).timeout

	var sorcier: Sorcerer = null
	for enfant in page.get_children():
		if enfant is Sorcerer:
			sorcier = enfant
	_check(sorcier != null, "sorcier présent sur la homepage")
	if sorcier == null:
		print("RESULT: FAIL (%d)" % _failures)
		get_tree().quit(1)
		return

	# Simule la mort PENDANT le cooldown d'attaque (spam du bouton : le
	# dernier tir a mis can_fire=false, le joueur meurt avant la fin des
	# 0,4 s — par exemple avec sa propre attaque, tir ami autorisé ici)
	sorcier.can_fire = false
	_check(sorcier.can_fire == false, "sorcier figé en cooldown (can_fire=false)")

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
	if nouveau == null:
		print("RESULT: FAIL (%d)" % _failures)
		get_tree().quit(1)
		return

	# Le cœur du test : le respawné doit pouvoir attaquer, même si la mort
	# a eu lieu en plein cooldown
	_check(nouveau.can_fire == true,
			"le sorcier respawné peut attaquer (can_fire=true)")

	# Les munitions ne sont pas en cause dans cette régression, mais on
	# les vérifie : le respawn repart avec les valeurs par défaut (3/emplacement)
	_check(nouveau.energy_counts == [3, 3, 3],
			"le sorcier respawné a ses munitions par défaut (3/3/3)")

	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)
