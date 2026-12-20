extends Node

## Test headless de la munition physique du HUD : spawn au point de spawn
## (placé dans l'éditeur), chute physique, retention dans le réceptacle,
## stabilisation, fondu de disparition. Se ferme seul :
## RESULT: PASS / RESULT: FAIL (n).

const HUD_SCENE := preload("res://scenes/hud/hud_players_info.tscn")
const TEST_TEXTURE := preload("res://assets/sprites/Munitions/Ammo/Ammo_Coal_V2.png")

var _failures: int = 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("OK: ", label)
	else:
		_failures += 1
		print("ÉCHEC: ", label)


func _compter_munitions(hud: PlayerInfo) -> int:
	var total := 0
	for enfant in hud._monde_physique.get_children():
		if enfant is RigidBody2D:
			total += 1
	return total


func _ready() -> void:
	var hud: PlayerInfo = HUD_SCENE.instantiate()
	add_child(hud)
	# Les parois se construisent après le layout du HUD (2 frames) :
	# attendre un peu plus avant de spawn
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	_check(hud._monde_physique != null, "le monde physique du HUD est construit")

	var container: Node2D = hud.get_node("HudFosil/AmmoFosil")
	var point_spawn: Vector2 = container.global_position

	hud.spawn_ammo_body(0, TEST_TEXTURE)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(_compter_munitions(hud) == 1,
			"la munition physique est ajoutée au monde physique")
	if _compter_munitions(hud) == 1:
		var body: RigidBody2D = hud._monde_physique.get_children()[-1]
		_check(body.global_position.distance_to(point_spawn) < 6.0,
				"la munition part du point de spawn placé dans l'éditeur")

	# Tube inconnu : ignoré proprement, sans crash ni effet
	hud.spawn_ammo_body(3, TEST_TEXTURE)
	await get_tree().physics_frame
	_check(_compter_munitions(hud) == 1,
			"un tube inconnu est ignoré sans effet")

	# La munition tombée doit rester DANS le réceptacle (pas à travers les
	# parois) : à 0,6 s elle est posée au fond (~40 px sous le point de
	# spawn, rayon de collision 2,5), pas 20 px plus bas (fuite à travers
	# le fond, dont le bord extérieur est ~42 px plus bas)
	await get_tree().create_timer(0.6).timeout
	if _compter_munitions(hud) == 1:
		var body_tombee: RigidBody2D = hud._monde_physique.get_children()[-1]
		var profondeur: float = body_tombee.global_position.y - point_spawn.y
		_check(profondeur < 45.0,
				"la munition reste dans le réceptacle (profondeur %.0f px < 45)" % profondeur)
	else:
		_check(false, "la munition reste dans le réceptacle (elle a déjà disparu)")

	# Persistance : la munition posée RESTE dans le réceptacle (elle ne
	# disparaît que quand un sort consomme la munition, via ammo_changed)
	await get_tree().create_timer(3.0).timeout
	_check(_compter_munitions(hud) == 1,
			"la munition stabilisée reste dans le réceptacle")

	# Consommation : le compteur baisse (ammo_changed) → la PREMIÈRE
	# apparue s'efface en fondu. Le compteur du test est à 0 : simule un
	# lancement en le passant à 0 puis en réalignant.
	hud.ammo_counts[0] = 0
	hud._reconcilier_munitions(0)
	await get_tree().create_timer(0.4).timeout
	_check(_compter_munitions(hud) == 0,
			"la munition consommée disparaît en fondu")

	# REMPLISSAGE : compteur à 3 sans ramassage (état restauré) → 3
	# munitions tombent dans le réceptacle et y restent.
	hud.ammo_counts[0] = 3
	hud._reconcilier_munitions(0)
	await get_tree().create_timer(1.2).timeout
	_check(_compter_munitions(hud) == 3,
			"compteur à 3 → 3 munitions visibles dans le réceptacle (%d)" % _compter_munitions(hud))
	var dans_le_vrai: bool = true
	for enfant in hud._monde_physique.get_children():
		if enfant is RigidBody2D and enfant.global_position.y > point_spawn.y + 45.0:
			dans_le_vrai = false
	_check(dans_le_vrai, "les 3 munitions remplies restent dans le réceptacle")

	# FIFO : consommation d'une munition → la PREMIÈRE apparue disparaît,
	# les deux autres se restackent (elles étaient gelées sur elle).
	hud.ammo_counts[0] = 2
	hud._reconcilier_munitions(0)
	await get_tree().create_timer(0.6).timeout
	_check(_compter_munitions(hud) == 2,
			"consommation d'une remplie → 2 munitions restantes (%d)" % _compter_munitions(hud))
	dans_le_vrai = true
	for enfant in hud._monde_physique.get_children():
		if enfant is RigidBody2D and enfant.global_position.y > point_spawn.y + 45.0:
			dans_le_vrai = false
	_check(dans_le_vrai, "les 2 restantes se restackent dans le réceptacle")

	# Plafond : impossible de dépasser 4 munitions physiques par
	# réceptacle. Compteur plein (4) + 6 vols lancés d'affilée : seulement
	# 4 corps doivent exister, même au pic des arrivées (0,2 s de vol).
	hud.ammo_counts[0] = 4
	for i in 6:
		hud.fly_ammo_in(0, Vector2(100, 100), Vector2.ONE, TEST_TEXTURE)
	await get_tree().create_timer(0.3).timeout
	_check(_compter_munitions(hud) == 4,
			"6 vols avec compteur plein → exactement 4 munitions (%d)" % _compter_munitions(hud))
	# Un vol supplémentaire est refusé d'emblée (réceptacle plein)
	hud.fly_ammo_in(0, Vector2(100, 100), Vector2.ONE, TEST_TEXTURE)
	await get_tree().create_timer(0.3).timeout
	_check(_compter_munitions(hud) == 4,
			"un vol supplémentaire est refusé quand le réceptacle est plein")

	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)
