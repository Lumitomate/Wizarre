extends Node

## Test headless de la combustion des munitions du HUD : quand un tir
## consomme une munition (signal munition_consommee du sorcier), la plus
## ancienne munition physique de l'emplacement disparaît INSTANTANÉMENT dans une
## gerbe d'étincelles, SANS passer par le fondu de _reconcilier_munitions —
## et la réconciliation déclenchée par le même ammo_changed ne retire
## personne en plus. Se ferme seul : RESULT: PASS / RESULT: FAIL (n).

const HUD_SCENE := preload("res://scenes/hud/hud_players_info.tscn")

## Script de la gerbe d'étincelles : en preload et non via le class_name
## (un class_name nouveau n'est résolu qu'après une passe d'import).
const BRULE_SCRIPT := preload("res://scripts/hud_ammo_brule.gd")

var _failures: int = 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("OK: ", label)
	else:
		_failures += 1
		print("ÉCHEC: ", label)


## Corps de munitions comptés pour un emplacement (méta « emplacement »), comme
## _corps_emplacement du HUD — recopié ici pour observer l'OBJET réel, pas
## l'interne du HUD.
func _corps_meta(monde: Node2D, emplacement: int) -> Array:
	var corps: Array = []
	for enfant in monde.get_children():
		if enfant is RigidBody2D and enfant.get_meta("emplacement", -1) == emplacement:
			corps.append(enfant)
	return corps


func _compte_brule(monde: Node2D) -> int:
	var n := 0
	for enfant in monde.get_children():
		if enfant.get_script() == BRULE_SCRIPT:
			n += 1
	return n


func _ready() -> void:
	# Chemin RÉEL des 3 scènes (niveau, homepage, boss) : load_data AVANT
	# add_child. Le monde physique se construit 2 frames après _ready.
	var hud: PlayerInfo = HUD_SCENE.instantiate()
	hud.load_data({"lives": 3, "energy_counts": [4, 2, 0]})
	add_child(hud)
	for i in range(4):
		await get_tree().process_frame
	var monde: Node2D = hud.get_node("PhysiqueHUD")
	_check(monde != null, "PhysiqueHUD construit après 4 frames")
	_check(_corps_meta(monde, 0).size() == 4, "Fossil : 4 munitions physiques posées")
	_check(_corps_meta(monde, 1).size() == 2, "Pure : 2 munitions physiques posées")

	# Ordre RÉEL du tir (sorcerer._try_fire) : consume_energy émet
	# ammo_changed D'ABORD, puis munition_consommee.
	var corps_avant := _corps_meta(monde, 0)
	hud._on_ammo_changed(0, 3)
	hud._on_munition_consommee(0, GlobalEnum.AttackType.F0)

	# Disparition INSTANTANÉE : sans attendre une seule frame, le corps
	# consommé n'est plus compté (un fondu l'aurait laissé visible
	# ~0,15 s) et la gerbe d'étincelles existe déjà.
	_check(_corps_meta(monde, 0).size() == 3,
			"munition consommée : comptée à 3 IMMÉDIATEMENT (pas de fondu)")
	_check(_compte_brule(monde) == 1, "une gerbe d'étincelles spawnée")
	if _compte_brule(monde) == 1:
		var brule: Node2D = null
		for enfant in monde.get_children():
			if enfant.get_script() == BRULE_SCRIPT:
				brule = enfant
		_check(brule.get_child_count() >= BRULE_SCRIPT.NB_ETINCELLES_MIN,
				"la gerbe porte des étincelles")
		# Couleurs marquées : lumière (jaune) et glace (bleu) saturées
		# doivent rester bien distinctes (teintes éloignées).
		var jaune: Color = BRULE_SCRIPT._saturer(
				ImpactExplosion.rampe_pour_type(GlobalEnum.AttackType.L1)[2])
		var bleu: Color = BRULE_SCRIPT._saturer(
				ImpactExplosion.rampe_pour_type(GlobalEnum.AttackType.G1)[2])
		var ecart_teinte: float = absf(jaune.h - bleu.h)
		_check(ecart_teinte > 0.2,
				"lumière et glace saturées : teintes éloignées (%.2f)" % ecart_teinte)
		_check(jaune.s >= 0.95 and bleu.s >= 0.95,
				"lumière et glace saturées : saturation pleine")
		_check(brule.position.is_equal_approx(corps_avant[0].position),
				"la gerbe part de la position de la munition consommée")

	# La réconciliation différée (déclenchée par le même ammo_changed) ne
	# doit PAS retirer une 2e munition : le compteur reste à 3.
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_corps_meta(monde, 0).size() == 3,
			"réconciliation différée : toujours 3 corps (pas de double retrait)")
	_check(_compte_brule(monde) == 1, "la gerbe vit encore après 2 frames")

	# Palier d'opacité : après 2 frames (bien avant le fondu final), les
	# étincelles sont ENCORE pleinement opaques.
	for enfant in monde.get_children():
		if enfant.get_script() == BRULE_SCRIPT:
			var opaques := 0
			for etincelle in enfant.get_children():
				if etincelle.modulate.a >= 1.0:
					opaques += 1
			_check(opaques == enfant.get_child_count(),
					"palier d'opacité : étincelles encore opaques après 2 frames")

	# La gerbe s'auto-supprime (DUREE_VIE 0,3 s).
	await get_tree().create_timer(0.5).timeout
	_check(_compte_brule(monde) == 0, "la gerbe s'auto-supprime après sa vie")

	# Emplacement vide : consommation sans corps → pas de crash, pas de gerbe.
	var brules_avant := _compte_brule(monde)
	hud._on_ammo_changed(2, 0)
	hud._on_munition_consommee(2, GlobalEnum.AttackType.L1)
	_check(_compte_brule(monde) == brules_avant,
			"emplacement vide : aucune gerbe, aucun crash")

	# Le signal du sorcier est bien branché par brancher_sorcier (chemin
	# réel : création du HUD, aussi utilisé au respawn). Le sorcier est
	# instancié sans être ajouté à l'arbre : on ne teste que le câblage.
	var sorcier: Sorcerer = load("res://scenes/entities/players/sorcerer.tscn").instantiate()
	var hud2: PlayerInfo = HUD_SCENE.instantiate()
	hud2.load_data({"lives": 2, "energy_counts": [3, 3, 3]})
	add_child(hud2)
	hud2.brancher_sorcier(sorcier)
	_check(sorcier.munition_consommee.is_connected(hud2._on_munition_consommee),
			"brancher_sorcier branche munition_consommee")

	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)

