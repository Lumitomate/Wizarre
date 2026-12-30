extends Node
## Test headless de la cabine (Cabin) : remplace la bulle de verre.
## Vérifie, en pilotant la cabine par ses seams (entrer / appui_bouton) :
##  - l'objet est intrapable (lévitation conservée) ;
##  - un sorcier qui entre est enfermé ; les réceptacles sortent SEULEMENT une
##    fois la porte fermée, de gauche à droite, et le panneau apparaît ;
##  - tant que la porte n'est pas fermée, les appuis ne font rien ;
##  - une lumière maintenue jusqu'au bout verrouille le choix ;
##  - explosion + sortie du réceptacle, puis le bras installe le sort :
##    set_attack RÉEL, signal sort_installe, cabine inerte ensuite ;
##  - une cabine sans objet est inerte (entrer ne fait rien) ;
##  - une cabine VERROUILLÉE est fermée de base (porte fermée, entrée
##    refusée) jusqu'à ouvrir(), qui ouvre les portes tout de suite.
## Lancé : godot --headless res://tests/test_cabine.tscn
##
## Le test est PILOTÉ PAR ÉVÉNEMENTS (porte fermée, état CONFIRMING,
## explosion passée, état DONE/INERT) et non par des numéros de frame :
## les tweens et animations utilisent le temps « idle », qui n'avance pas
## au même rythme que _physics_process en headless.

var inst: Cabin
var inst_vide: Cabin
var sorcier: Sorcerer

const RECEPTACLE_VISUEL := preload("res://scripts/receptacle_visuel.gd")

var step := 0
var _failures := 0
var _positions_receptacles: Array[Vector2] = []
var _objet: AttackObject = null

var _monte_verifie := false
var _monte2_verifie := false
var _objet_disparu_verifie := false
var _explosion_vu := false
var _voyageur_verifie := false
var _parking_verifie := false
var _marker1_verifie := false
var _depart_glisse := 0.0
var _chaine_verifie := false
var _montee_chaine_verifie := false
var _jauge_partielle_vue := false
var _monte_bas_vue := false
var _relache_lance := false
var _relache_verifie := false
var _relache_frame := 0
var _glisse_lance := false
var _glisse_verifie := false
var _y_sur_chaine := 0.0
var _descente_vu := false
var _snap_lance := false
var _snap_verifie := false
var _retract_verifie := false
var _done_verifie := false
var _inert_verifie := false
var _fade_verifie := false

# Scénario « cabine verrouillée » (fermée de base, ouvrir()).
var inst_verrou: Cabin
var _verrou_ferme_verifie := false
var _verrou_ouvert_verifie := false
var _verrou_occup_verifie := false

var _signal_recu := false
var _signal_emplacement := -1
var _signal_type := -1


func _check(cond: bool, label: String) -> void:
	if cond:
		print("OK: " + label)
	else:
		print("FAIL: " + label)
		_failures += 1


func _receptacle(i: int) -> Node2D:
	return [inst.get_node("Receptacle Fossil"), inst.get_node("Receptacle energy"),
		inst.get_node("Receptacle tainted")][i] as Node2D


func _ready() -> void:
	# Sol : sans lui, le CharacterBody2D tombe à l'infini.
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
	# Type d'objet forcé AVANT le _ready du spawner (sinon tirage aléatoire).
	inst.get_node("SpawnerObjet").chosen_object_type = GlobalEnum.AttackType.L2
	inst.lit_entree = false
	add_child(inst)

	# Deuxième cabine, privée de son objet, assez loin pour ne pas capter
	# le sorcier de test.
	inst_vide = scene.instantiate()
	inst_vide.get_node("SpawnerObjet").chosen_object_type = GlobalEnum.AttackType.L2
	inst_vide.lit_entree = false
	inst_vide.position = Vector2(2000, 0)
	add_child(inst_vide)

	# Troisième cabine, VERROUILLÉE (fermée de base, comme le montage du
	# magasin reflex), loin de tout pour ne rien capter.
	inst_verrou = scene.instantiate()
	inst_verrou.get_node("SpawnerObjet").chosen_object_type = GlobalEnum.AttackType.L2
	inst_verrou.lit_entree = false
	inst_verrou.verrouillee = true
	inst_verrou.position = Vector2(3000, 0)
	add_child(inst_verrou)

	var sorc_scene: PackedScene = load("res://scenes/entities/players/sorcerer.tscn")
	sorcier = sorc_scene.instantiate()
	sorcier.controller_id = 0
	sorcier.load_data()
	sorcier.in_shop = true
	# Position loin de la cabine AVANT add_child : le corps physique est
	# enregistré ici (sinon il l'est à (0,0), qui chevauche le seuil).
	sorcier.position = Vector2(400.0, 20.0)
	add_child(sorcier)
	# APRÈS add_child : le _ready du sorcier recharge les sorts sauvegardés.
	sorcier.spells = {
		0: {"attack_type": GlobalEnum.AttackType.F1, "attack_tier": 0},
		1: {},
		2: {"attack_type": GlobalEnum.AttackType.G1, "attack_tier": 0},
	}
	sorcier.energy_counts = [1, 2, 3]
	sorcier.global_position = Vector2(400.0, 20.0)

	inst.sort_installe.connect(func(_s: Sorcerer, emplacement: int, type: int, tier: int) -> void:
		_signal_recu = true
		_signal_emplacement = emplacement
		_signal_type = type)


func _physics_process(_delta: float) -> void:
	step += 1
	var porte := inst.get_node("AnimatedSprite2D_porte") as AnimatedSprite2D
	var explosion := inst.get_node("AnimatedSprite2D_explosion") as AnimatedSprite2D
	var chaine := inst.get_node("AnimatedSprite2D_chaine") as AnimatedSprite2D
	var voyageur := inst.get_node("Receptacle") as RECEPTACLE_VISUEL

	# --- Mise en place ---
	if step == 3:
		_objet = _trouver_objet(inst)
		_check(_objet != null, "l'objet de la cabine a été posé")
		_check(_objet != null and _objet.capturable == false,
			"l'objet de la cabine est intrapable")
		for i in range(3):
			_positions_receptacles.append(_receptacle(i).position)
		var vide := _trouver_objet(inst_vide)
		if vide != null:
			vide.queue_free()

	if step == 6:
		_check(inst.etat == Cabin.Etat.ACTIVE, "cabine ACTIVE avant entrée")
		var lueurs_vides := true
		for n in ["BoutonsLumiere/BoutonLumiere_fossil", "BoutonsLumiere/BoutonLumiere_energy",
				"BoutonsLumiere/BoutonLumiere_tainted"]:
			if (inst.get_node(n) as AnimatedSprite2D).frame != 0:
				lueurs_vides = false
		_check(lueurs_vides, "les 3 lumières démarrent sur la frame vide")
		_check(porte.z_index == 0,
			"porte au z_index de base tant que le sorcier n'est pas dedans")

	# --- Entrée par détection physique réelle ---
	if step == 8:
		sorcier.global_position = Vector2(-22.5, 20.0)

	if step == 12:
		_check(inst.etat == Cabin.Etat.OCCUPIED,
			"la détection physique fait entrer le sorcier (OCCUPIED)")
		_check(sorcier.cabin_lock, "le sorcier est verrouillé (cabin_lock)")
		_check(porte.z_index == Cabin.Z_PORTE_DEVANT,
			"la porte passe devant le sorcier enfermé")
		_check(sorcier.get_node("SacManager").visible,
			"le sac est encore visible pendant la fermeture")
		var au_repos := true
		for i in range(3):
			if absf(_receptacle(i).position.y - _positions_receptacles[i].y) > 0.5:
				au_repos = false
		_check(au_repos, "les receptacles restent en place tant que la porte n'est pas fermée")
		# Appui AVANT la fermeture (le voyageur n'existe pas encore) :
		# ne doit rien déclencher.
		inst.appui_bouton(0, true)
		_check(not (inst.get_node("BoutonsLumiere/BoutonLumiere_fossil/Icone") as AnimatedSprite2D).visible,
			"le panneau n'apparaît pas tant que la porte n'est pas fermée")
		inst.appui_bouton(0, false)

	# --- La porte est fermée : seuls les réceptacles AVEC sort
	# apparaissent, EN MONTANT depuis la machine vers leur position
	# d'éditeur (comme les tubes de l'ancienne cabine) ---
	if not _monte_bas_vue and inst.etat == Cabin.Etat.OCCUPIED \
			and _receptacle(0).visible \
			and _receptacle(0).position.y > _positions_receptacles[0].y + 5.0:
		_monte_bas_vue = true
	if not _monte_verifie and inst.etat == Cabin.Etat.OCCUPIED \
			and _receptacle(0).visible \
			and _receptacle(0).position.distance_squared_to(
				_positions_receptacles[0]) < 0.25:
		_monte_verifie = true
		_check(_monte_bas_vue,
			"le réceptacle avec sort apparaît EN MONTANT (vu plus bas avant)")
		_check((inst.get_node("BoutonsLumiere/BoutonLumiere_fossil/Icone") as AnimatedSprite2D).visible,
			"le panneau apparaît à la fermeture de la porte")
		_check(not _receptacle(1).visible,
			"l'emplacement sans sort ne sort pas de réceptacle")

	if not _monte2_verifie and inst.etat == Cabin.Etat.OCCUPIED \
			and _receptacle(2).visible \
			and _receptacle(2).position.distance_squared_to(
				_positions_receptacles[2]) < 0.25:
		_monte2_verifie = true
		_check(absf(_receptacle(2).position.y
				- _positions_receptacles[2].y) < 0.5,
			"le réceptacle avec sort monte jusqu'à sa position d'éditeur (y=%s)"
				% str(_receptacle(2).position))

	# --- L'explosion est AUTOMATIQUE (aucun appui n'a rien déclenché) ---
	if not _explosion_vu and inst.etat == Cabin.Etat.OCCUPIED \
			and explosion.visible and explosion.frame >= 3:
		_explosion_vu = true
		_check(true, "l'explosion se déclenche automatiquement après la fermeture")

	# L'objet disparaît pendant l'explosion (marge : l'ordre _physics_process
	# (test) / _process (cabine) peut décaler d'une frame).
	if not _objet_disparu_verifie and explosion.frame >= 10:
		_objet_disparu_verifie = true
		_check(_objet == null or not _objet.visible,
			"l'objet disparaît pendant l'explosion")

	# --- Le voyageur apparaît : PLEIN, icône de l'objet ---
	# Le voyageur est visible dès le début (vide) : on attend qu'il soit
	# PLEN et portant l'icône de l'objet (après l'explosion).
	if not _voyageur_verifie and inst.etat == Cabin.Etat.OCCUPIED \
			and voyageur.visible and voyageur.munitions == 4:
		_voyageur_verifie = true
		_check((voyageur.get_node("Icone") as AnimatedSprite2D).animation == "Icone_AtkL2",
			"le voyageur porte l'icône de l'objet (L2)")
		_check(voyageur.munitions == 4,
			"le voyageur apparaît PLEIN (pas encore assigné)")
		_check(not sorcier.get_node("SacManager").visible,
			"le sac a disparu à l'avant-dernière frame de fermeture")
		# Puis il rejoint son parking sur la chaîne (marker 1).

	# --- Glissement le long de la chaîne (chaîne animée) ---
	var marker1: Vector2 = inst.get_node("Marker2D1").position
	var marker2: Vector2 = inst.get_node("Marker2D2").position
	if not _montee_chaine_verifie and voyageur.visible \
			and not _marker1_verifie:
		# Pendant la MONTÉE au marker 1, la chaîne s'anime aussi
		# (c'est son mécanisme qui soulève le voyageur).
		if chaine.is_playing() and chaine.speed_scale > 1.0:
			_montee_chaine_verifie = true
			_check(true,
				"la chaîne s'anime pendant la montée au marker 1")

	if not _marker1_verifie and voyageur.visible \
			and voyageur.position.distance_squared_to(marker1) < 4.0:
		_marker1_verifie = true
		_check(true, "le voyageur passe par le marker 1 (l'angle du trajet)")

	if not _parking_verifie and voyageur.visible \
			and voyageur.position.distance_squared_to(marker2) < 1.0:
		_parking_verifie = true
		_check(true, "le voyageur se parque au marker 2 après l'angle du marker 1")
		# Un appui : glissement vers l'emplacement 0.
		_depart_glisse = voyageur.position.x
		inst.appui_bouton(0, true)
		_glisse_lance = true

	if _glisse_lance and not _chaine_verifie:
		# La chaîne défile à la vitesse du voyageur : speed_scale = la
		# vitesse du voyageur (px/s) divisée par sa vitesse propre
		# (pixels_par_boucle × fps / nb frames).
		if chaine.is_playing():
			var frames: SpriteFrames = chaine.sprite_frames
			var vitesse_chaine := inst.pixels_chaine_par_boucle \
				* frames.get_animation_speed(&"default") \
				/ frames.get_frame_count(&"default")
			var distance := absf(_depart_glisse
				- _positions_receptacles[0].x)
			var attendu := distance / inst.duree_glissement / vitesse_chaine
			_check(absf(chaine.speed_scale - attendu) < 1.0,
				"la vitesse de la chaîne est calée sur le voyageur (%.1f ≈ %.1f)"
				% [chaine.speed_scale, attendu])
			_chaine_verifie = true
	if _glisse_lance and not _jauge_partielle_vue:
		var lumiere := inst.get_node("BoutonsLumiere/BoutonLumiere_fossil") as AnimatedSprite2D
		if lumiere.frame >= 2 and lumiere.frame < lumiere.sprite_frames.get_frame_count(lumiere.animation) - 1:
			_jauge_partielle_vue = true
			_check(true,
				"la jauge se remplit progressivement (frame intermédiaire %d)" % lumiere.frame)

	if _glisse_lance and not _glisse_verifie \
			and absf(voyageur.position.x - _positions_receptacles[0].x) < 0.5:
		_glisse_verifie = true
		_y_sur_chaine = voyageur.position.y

	# --- Relâchement avant jauge pleine : la jauge se vide, aucune
	# descente (il faut MAINTENIR jusqu'au plein pour valider). ---
	if _glisse_verifie and not _relache_lance:
		_relache_lance = true
		_relache_frame = (inst.get_node(
			"BoutonsLumiere/BoutonLumiere_fossil") as AnimatedSprite2D).frame
		inst.appui_bouton(0, false)
	if _relache_lance and not _relache_verifie:
		var lum := inst.get_node("BoutonsLumiere/BoutonLumiere_fossil") as AnimatedSprite2D
		if lum.frame < _relache_frame:
			_relache_verifie = true
			_check(not _descente_vu,
				"relâchement : la jauge se vide, aucune descente lancée")
			# Ré-appui, maintenu jusqu'à la jauge pleine.
			inst.appui_bouton(0, true)

	# --- Jauge pleine : le voyageur rejoint l'emplacement (chaîne
	# arrêtée). L'emplacement monté est AU-DESSUS du rail : le voyageur
	# MONTE (y décroît) — on détecte tout déplacement vertical. ---
	if _glisse_verifie and not _descente_vu:
		if absf(voyageur.position.y - _y_sur_chaine) > 1.0:
			_descente_vu = true
			var lumiere0 := inst.get_node("BoutonsLumiere/BoutonLumiere_fossil") as AnimatedSprite2D
			var pleine := lumiere0.frame == lumiere0.sprite_frames.get_frame_count(lumiere0.animation) - 1
			_check(pleine,
				"la descente démarre seulement jauge pleine (frame %d)" % lumiere0.frame)
			_check(not chaine.is_playing(),
				"la chaîne est arrêtée pendant la descente")

	# --- Relâchement en pleine descente : la jauge pleine a VALIDÉ le
	# choix (règle de l'ancienne cabine), la descente continue jusqu'à
	# l'installation. ---
	if _descente_vu and not _snap_lance:
		_snap_lance = true
		inst.appui_bouton(0, false)
		# Le joueur re-maintient pendant la descente (réflexe de
		# l'ancienne cabine) : AUCUN nouveau glissement ne doit partir,
		# la descente continue jusqu'à l'installation.
		inst.appui_bouton(0, true)
	if _snap_lance and not _snap_verifie and inst.etat == Cabin.Etat.RETRACTING:
		_snap_verifie = true
		# La preuve que le relâchement n'a rien annulé : le rituel a
		# continué jusqu'au set_attack RÉEL (vérifié aux checks DONE).
		_check(true,
			"jauge pleine : le relâchement n'a pas annulé la descente")

	# --- Les réceptacles se replient AVANT l'ouverture de la porte ---
	if not _retract_verifie and inst.etat == Cabin.Etat.RETRACTING:
		_retract_verifie = true
		_check(porte.frame == 11,
			"la porte reste fermée pendant que les receptacles se replient")
		_check(not sorcier.get_node("SacManager").visible,
			"le sac reste caché pendant le repli")
		_check(voyageur.visible,
			"le voyageur RESTE affiché à l'emplacement (il montre le nouveau sort)")
		var r0 := _receptacle(0) as RECEPTACLE_VISUEL
		_check(r0.visible and r0.munitions == 1,
			"le receptacle de l'emplacement 0 affiche le nouveau sort (1 munition)")

	# --- Fin du rituel : set_attack réel, signal, affichages ---
	if not _done_verifie and inst.etat == Cabin.Etat.DONE:
		_done_verifie = true
		_check(_signal_recu, "signal sort_installe émis")
		_check(_signal_emplacement == 0, "sort installé dans l'emplacement 0")
		_check(_signal_type == GlobalEnum.AttackType.L2, "nouveau sort = L2")
		_check(sorcier.spells[0].get("attack_type", -1) == GlobalEnum.AttackType.L2,
			"set_attack RÉEL appliqué au sorcier")
		_check(not sorcier.cabin_lock, "le sorcier est déverrouillé")
		_check(sorcier.get_node("SacManager").visible,
			"le sac réapparaît à l'ouverture de la porte")
		_check((voyageur.get_node("Icone") as AnimatedSprite2D).animation == "Icone_AtkL2",
			"l'icône du voyageur restait celle de l'objet installé")
		_check(voyageur.visible,
			"le voyageur reste affiché à l'emplacement (fin du rituel)")
		var r0 := _receptacle(0) as RECEPTACLE_VISUEL
		_check(r0.visible,
			"le réceptacle garé (emplacement 0) reste sur la chaîne à la fin")
		var lueurs_eteintes := true
		for n in ["BoutonsLumiere/BoutonLumiere_fossil", "BoutonsLumiere/BoutonLumiere_energy",
				"BoutonsLumiere/BoutonLumiere_tainted"]:
			if (inst.get_node(n) as AnimatedSprite2D).frame != 0:
				lueurs_eteintes = false
		_check(lueurs_eteintes, "les lumières sont éteintes après l'installation")
		var icone_panneau := inst.get_node("BoutonsLumiere/BoutonLumiere_fossil/Icone") as AnimatedSprite2D
		_check(not icone_panneau.visible or icone_panneau.modulate.a < 1.0,
			"les icônes du panneau disparaissent en fondu à la réouverture")
		# Le sorcier sort : on l'éloigne pour déclencher body_exited.
		sorcier.global_position = Vector2(400.0, 20.0)

	if _done_verifie and not _inert_verifie and inst.etat == Cabin.Etat.INERT:
		_inert_verifie = true
		_check(porte.z_index == 0,
			"le z_index de la porte revient à sa base après la sortie")
		# Cabine sans objet : inerte.
		inst_vide.entrer(sorcier)
		_check(inst_vide.etat == Cabin.Etat.ACTIVE,
			"une cabine sans objet reste ACTIVE (inerte)")
		_check(inst_vide.est_inerte(), "est_inerte() vrai sans objet")

	if _inert_verifie and not _fade_verifie:
		if not (inst.get_node("BoutonsLumiere/BoutonLumiere_fossil/Icone") as AnimatedSprite2D).visible:
			_fade_verifie = true
			_check(true, "fade out terminé : icône du panneau masquée")

	# --- Cabine verrouillée : fermée de base, entrée refusée ---
	if _inert_verifie and not _verrou_ferme_verifie:
		_verrou_ferme_verifie = true
		_check(inst_verrou.verrouillee, "cabine verrouillée : verrouillee vrai")
		_check(not inst_verrou.get_node("ZoneEntree").monitoring,
			"cabine verrouillée : détection d'entrée coupée")
		var objet_verrou := _trouver_objet(inst_verrou)
		_check(objet_verrou != null and objet_verrou.capturable == false,
			"cabine verrouillée : objet présent et intrapable")
		inst_verrou.entrer(sorcier)
		_check(inst_verrou.etat == Cabin.Etat.ACTIVE,
			"cabine verrouillée : entrer() est refusé")
		# Déverrouillage : les portes s'ouvrent tout de suite.
		inst_verrou.ouvrir()
		_check(not inst_verrou.verrouillee, "ouvrir() déverrouille la cabine")
		_check(inst_verrou.get_node("ZoneEntree").monitoring,
			"ouvrir() réarme la détection d'entrée")
		_verrou_ouvert_verifie = true
		sorcier.global_position = inst_verrou.position + Vector2(-22.5, 20.0)

	if _verrou_ouvert_verifie and not _verrou_occup_verifie:
		if inst_verrou.etat == Cabin.Etat.OCCUPIED:
			_verrou_occup_verifie = true
			_check(true, "cabine déverrouillée : la détection fait entrer le sorcier")

	# --- Fin ---
	if (_fade_verifie and _verrou_occup_verifie) or step > 4000:
		if not _fade_verifie:
			_check(false, "le rituel s'est terminé dans le temps imparti")
		if not _verrou_occup_verifie:
			_check(false, "la cabine verrouillée s'est ouverte et a accueilli le sorcier dans le temps imparti")
		if _failures == 0:
			print("RESULT: PASS")
			get_tree().quit(0)
		else:
			print("RESULT: FAIL (%d)" % _failures)
			get_tree().quit(1)


func _trouver_objet(cabine: Node) -> AttackObject:
	for c in cabine.get_children():
		if c is AttackObject:
			return c
	return null
