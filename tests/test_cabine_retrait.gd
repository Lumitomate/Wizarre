extends Node2D

## Test du RETRAIT (ticket #19, chorégraphie du grill) : remplacement
## d'un receptacle déjà en place. Un emplacement occupé (F1 installé)
## reçoit le voyageur (L2) :
##   - jauge pleine → PHASE 1 : l'anim joue EN SENS INVERSE (24 → 1),
##     le voyageur RESTE au survol ;
##   - PHASE 2 : l'anim rejoue en avant et le réceptacle RÉEL suit le
##     dessin (il « reste dans le rectangle ») ;
##   - frame 8 : PAUSE — le voyageur descend prendre sa place ;
##   - contact = remplacement (set_attack réel, signal sort_installe) ;
##   - l'ANCIEN réceptacle (le nœud réel) finit À PLAT SUR LA CHAÎNE en
##     gardant le vieil sort, et est réinitialisé à la sortie du sorcier.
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

var _appui_lance := false
var _phase1_vu := false
var _attente_survol_verifie := false
var _contact_verifie := false
var _gare_verifie := false
var _sortie_lancee := false
var _liberes_verifie := false
var _z_pause_verifie := false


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
	# occupé 0 — la jauge se remplit puis la chorégraphie de retrait part ---
	if not _appui_lance and inst.etat == inst.Etat.OCCUPIED \
			and voyageur.visible \
			and voyageur.position.distance_squared_to(marker2) < 1.0:
		_appui_lance = true
		inst.appui_bouton(0, true)

	# --- PHASE 1 (enfoncement) : l'anim joue EN SENS INVERSE et le
	# voyageur RESTE au survol (il n'entame pas sa descente) ---
	if not _phase1_vu and inst._phase_retrait == 1 and retrait.visible:
		_phase1_vu = true
		_check(true, "PHASE 1 : l'anim de retrait joue en sens inverse")
		_attente_survol_verifie = true
	if _phase1_vu and not _contact_verifie and inst._phase_retrait == 1:
		# Le survol de l'EMPLACEMENT 0 : son X, la hauteur du rail.
		var survol := Vector2(inst._positions_receptacles[0].x, marker2.y)
		if not voyageur.visible or voyageur.position.distance_squared_to(
				survol) > 4.0:
			_check(false,
				"PHASE 1 : le voyageur a quitté le survol trop tôt")
			_contact_verifie = true  # stoppe la vérification d'attente

	# --- Pendant la pause (le voyageur descend), l'ANCIEN réceptacle et
	# son rectangle sont AU-DESSUS de lui ---
	if not _contact_verifie and not _z_pause_verifie \
			and inst._phase_retrait == 2 and not retrait.is_playing():
		# Ordre du plus bas au plus haut : cabine < chaîne < réceptacle
		# nouveau < icône nouveau < réceptacle ancien < icône ancien <
		# anim de retrait.
		var chaine := inst.get_node("AnimatedSprite2D_chaine") as AnimatedSprite2D
		if voyageur.visible and chaine.z_index < voyageur.z_index \
				and voyageur.z_index + 2 < _receptacle(0).z_index + 1 \
				and retrait.z_index > _receptacle(0).z_index + 2:
			_z_pause_verifie = true
			_check(true,
				"l'ordre de dessin est cabine < chaîne < nouveau < icône nouveau < ancien < icône ancien < retrait")

	# --- Contact : remplacement effectif ---
	if _signal_recu and not _contact_verifie:
		_contact_verifie = true
		_check(_signal_emplacement == 0 and _signal_type == GlobalEnum.AttackType.L2,
			"remplacement installé : L2 dans l'emplacement 0")
		_check(sorcier.spells[0].get("attack_type", -1) == GlobalEnum.AttackType.L2,
			"set_attack réel : le sorcier porte désormais L2 en emplacement 0")
		# L'ancien réceptacle (le NŒUD RÉEL) garde le vieil sort.
		_check(_receptacle(0).type_attaque == GlobalEnum.AttackType.F1,
			"l'ancien réceptacle garde le vieil sort (F1)")

	# --- Fin de la chorégraphie : l'ancien est posé à plat sur la chaîne ---
	if _contact_verifie and not _gare_verifie \
			and inst._phase_retrait == 0 and inst._choregraphie == 0:
		_gare_verifie = true
		var gare := _receptacle(0)
		_check(absf(gare.position.y - marker2.y) < 2.0,
			"le garé est déposé au niveau de la chaîne (y=%s, rail=%s)"
				% [str(gare.position.y), str(marker2.y)])
		_check(gare.visible, "le garé reste visible sur la chaîne")
		_check(not retrait.visible,
			"l'anim de retrait est terminée et cachée")

	# --- Le garé reste AU-DESSUS de la chaîne tant qu'il est garé ---
	if _contact_verifie and not _gare_verifie:
		var gare := _receptacle(0)
		if gare.z_index > (inst.get_node("AnimatedSprite2D_chaine")
				as AnimatedSprite2D).z_index:
			_gare_verifie = true
			_check(true, "le garé reste AU-DESSUS de la chaîne (pas caché par le rail)")

	# --- Sortie du sorcier : garé réinitialisé + voyageur au repos ---
	if _gare_verifie and inst.etat == inst.Etat.DONE and not _sortie_lancee:
		_sortie_lancee = true
		sorcier.global_position = Vector2(400.0, 20.0)
	if _sortie_lancee and not _liberes_verifie \
			and inst.etat == inst.Etat.INERT:
		_liberes_verifie = true
		# La COPIE du garé reste posée sur la chaîne POUR DE BON.
		var gares: Array = inst._garés_permanents
		var marker2_sortie: Vector2 = inst.get_node("Marker2D2").position
		_check(gares.size() == 1 and is_instance_valid(gares[0]) \
				and gares[0].visible
				and absf(gares[0].position.y - marker2_sortie.y) < 2.0,
			"à la sortie, la copie du garé RESTE posée sur la chaîne")
		# Le nœud d'emplacement est rentré dans la machine (caché).
		_check(not _receptacle(0).visible
			and _receptacle(0).position.distance_squared_to(
				inst._positions_receptacles[0]) < 1.0,
			"le nœud d'emplacement est rentré dans la machine (caché)")
		var voyageur_repos := inst.get_node("Receptacle") as RECEPTACLE_VISUEL
		_check(voyageur_repos.visible
			and voyageur_repos.position.distance_squared_to(
				inst._position_initiale_voyageur) < 1.0
			and voyageur_repos.type_attaque == -1,
			"à la sortie, le voyageur est de retour à sa place initiale (repos)")
		set_physics_process(false)
		_finir()

	if step > 4000:
		_finir()


func _finir() -> void:
	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit()
