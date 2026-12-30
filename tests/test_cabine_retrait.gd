extends Node2D

## Test du RETRAIT (ticket #19) : remplacement d'un receptacle déjà en
## place. Un emplacement occupe (F1 installé) reçoit le voyageur (L2) :
##   - jauge pleine → descente + anim retrait au-dessus du cadre ;
##   - le voyageur passe DERRIÈRE l'anim (z plus bas) pendant le retrait ;
##   - contact = remplacement (set_attack réel, signal sort_installe) ;
##   - l'ANCIEN réceptacle est garé sur la chaîne (doublon visible, à la
##     hauteur du rail), jusqu'à la réouverture.
## Piloté par ÉVÉNEMENTS/ÉTATS (visibilité, positions, signaux), jamais
## par des numéros de frame (règle docs/agents/checks.md).

const RECEPTACLE_VISUEL := preload("res://scripts/receptacle_visuel.gd")

var inst: Node2D
var sorcier: CharacterBody2D
var step := 0
var _failures := 0

var _signal_recu := false
var _signal_emplacement := -1
var _signal_type := -1

var _retrait_vu := false
var _derriere_vu := false
var _gare_verifie := false
var _appui_lance := false
var _nouveau_vue := false
var _sortie_lancee := false
var _liberes_verifie := false


func _check(cond: bool, label: String) -> void:
	if cond:
		print("OK: " + label)
	else:
		print("FAIL: " + label)
		_failures += 1


func _receptacle(i: int) -> RECEPTACLE_VISUEL:
	return [inst.get_node("Receptacle Fossil"), inst.get_node("Receptacle energy"),
		inst.get_node("Receptacle tainted")][i] as RECEPTACLE_VISUEL


func _ready() -> void:
	var sol := StaticBody2D.new()
	sol.collision_layer = 1
	var forme := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(4000, 40)
	forme.shape = rect
	forme.position = Vector2(0, 90)
	sol.add_child(forme)
	add_child(sol)

	var scene: PackedScene = load("res://scenes/niveaux/magasin/bubble_cabine.tscn")
	inst = scene.instantiate()
	inst.get_node("SpawnerObjet").chosen_object_type = GlobalEnum.AttackType.L2
	inst.lit_entree = false
	add_child(inst)

	var sorc_scene: PackedScene = load("res://scenes/entities/players/sorcerer.tscn")
	sorcier = sorc_scene.instantiate()
	sorcier.controller_id = 0
	sorcier.load_data()
	sorcier.in_shop = true
	sorcier.position = Vector2(400.0, 20.0)
	add_child(sorcier)
	# Un sort DÉJÀ installé sur l'emplacement 0 : le cas « occupé ».
	sorcier.spells = {
		0: {"attack_type": GlobalEnum.AttackType.F1, "attack_tier": 0},
		1: {},
		2: {},
	}
	sorcier.energy_counts = [1, 2, 3]
	sorcier.global_position = Vector2(400.0, 20.0)

	inst.sort_installe.connect(func(_s: Sorcerer, emplacement: int, type: int, tier: int) -> void:
		_signal_recu = true
		_signal_emplacement = emplacement
		_signal_type = type)

	# Entrée physique réelle, comme test_cabine.
	sorcier.global_position = Vector2(-22.5, 20.0)


func _physics_process(_delta: float) -> void:
	step += 1

	var retrait := inst.get_node("AnimatedSprite2D_retrait") as AnimatedSprite2D
	var voyageur := inst.get_node("Receptacle") as RECEPTACLE_VISUEL
	var marker2: Vector2 = inst.get_node("Marker2D2").position

	# --- Le voyageur est parqué au marker 2 : appui tenu sur l'emplacement
	# occupé 0 — la jauge se remplit puis la descente part avec le retrait ---
	if not _appui_lance and inst.etat == inst.Etat.OCCUPIED \
			and voyageur.visible \
			and voyageur.position.distance_squared_to(marker2) < 1.0:
		_appui_lance = true
		inst.appui_bouton(0, true)

	# --- Le retrait se joue pendant la descente vers l'occupé ---
	if not _retrait_vu and inst.etat == inst.Etat.OCCUPIED \
			and retrait.visible:
		_retrait_vu = true
		_check(retrait.frame >= 0, "l'anim de retrait démarre sur l'emplacement occupé")
		_check(absf(retrait.position.x - _receptacle(0).position.x) < 1.0,
			"l'anim de retrait est posée à l'aplomb de l'emplacement occupé")

	if _retrait_vu and not _derriere_vu \
			and retrait.visible and voyageur.visible:
		if voyageur.z_index < retrait.z_index:
			_derriere_vu = true
			_check(true,
				"le voyageur passe DERRIÈRE le retrait (z %d < %d)"
					% [voyageur.z_index, retrait.z_index])

	# --- Contact : remplacement effectif ---
	if _signal_recu and not _gare_verifie:
		_gare_verifie = true
		_check(_signal_emplacement == 0 and _signal_type == GlobalEnum.AttackType.L2,
			"remplacement installé : L2 dans l'emplacement 0")
		_check(sorcier.spells[0].get("attack_type", -1) == GlobalEnum.AttackType.L2,
			"set_attack réel : le sorcier porte désormais L2 en emplacement 0")
		# (Le réceptacle d'emplacement porte le NOUVEAU sort pendant le
		# repli, avant d'être caché : vérifié ci-dessous à RETRACTING.)
		# L'ancien réceptacle est garé sur la chaîne.
		var gares: Array = inst._gares
		_check(gares.size() == 1 and is_instance_valid(gares[0]) \
				and gares[0].visible,
			"l'ancien réceptacle est garé, visible sur la chaîne")
		if gares.size() == 1 and is_instance_valid(gares[0]):
			var gare: RECEPTACLE_VISUEL = gares[0]
			_check(absf(gare.position.y - marker2.y) < 1.0,
				"le garé repose à la hauteur de la chaîne (y=%s, rail=%s)"
					% [str(gare.position.y), str(marker2.y)])
			_check(absf(gare.position.x - _receptacle(0).position.x) < 1.0,
				"le garé est à l'aplomb de son emplacement")
			_check(gare.type_attaque == GlobalEnum.AttackType.F1,
				"le garé garde l'identité de l'ANCIEN sort (F1)")

	# --- Le réceptacle d'emplacement porte le NOUVEAU sort pendant le
	# repli (avant d'être caché) ---
	if not _nouveau_vue and inst.etat == inst.Etat.RETRACTING \
			and _receptacle(0).visible \
			and _receptacle(0).type_attaque == GlobalEnum.AttackType.L2:
		_nouveau_vue = true
		_check(true,
			"le réceptacle d'emplacement 0 porte le NOUVEAU sort (L2) au repli")

	# --- Sortie du sorcier : les garés sont libérés ---
	if _gare_verifie and inst.etat == inst.Etat.DONE and not _sortie_lancee:
		_sortie_lancee = true
		sorcier.global_position = Vector2(400.0, 20.0)
	if _sortie_lancee and not _liberes_verifie \
			and inst.etat == inst.Etat.INERT:
		_liberes_verifie = true
		_check(inst._gares.is_empty(),
			"à la sortie du sorcier, les garés sont libérés")
		set_physics_process(false)
		_finir()

func _finir() -> void:
	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit()
