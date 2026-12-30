extends Node

## Test headless de la munition physique du HUD : spawn au point de spawn
## (placé dans l'éditeur), chute physique, retention dans le réceptacle,
## stabilisation, fondu de disparition. Se ferme seul :
## RESULT: PASS / RESULT: FAIL (n).
##
## DÉTERMINISME : le test secoue les corps avec des impulsions aléatoires.
## Godot 4 mélange le RNG global à CHAQUE lancement — sans seed fixe, le
## test passait ou échouait au gré du lancer (1 appel fortuit sur 4). Un
## seed fixe rend chaque run reproductible : le même échec revient, et
## l'A/B « mon changement est-il en cause ? » n'a plus besoin d'etre
## relancé dix fois.
const SEED_TEST := 20250715

const HUD_SCENE := preload("res://scenes/hud/hud_players_info.tscn")
const TEST_TEXTURE := preload("res://assets/sprites/Munitions/Ammo/Ammo_Coal_V2.png")

var _failures: int = 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("OK: ", label)
	else:
		_failures += 1
		print("ÉCHEC: ", label)


func _compter_munitions(hud: PlayerInfo, emplacement: int = -1) -> int:
	var total := 0
	for enfant in hud._monde_physique.get_children():
		if enfant is RigidBody2D and (emplacement < 0 or enfant.get_meta("emplacement", -1) == emplacement):
			total += 1
	return total


## Parois intérieures de la cavité (gauche, droite) : arêtes verticales
## du polygone traversant le niveau du fond, de part et d'autre du point
## de lâcher. Dérivé du polygone édité — aucun x codé en dur.
func _murs_cavite(poly: CollisionPolygon2D, lacher_x: float, fond: float) -> Vector2:
	var gauche := -INF
	var droite := INF
	var points := poly.polygon
	for i in range(points.size()):
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		if absf(a.x - b.x) > 0.5:
			continue  # arête non verticale
		if minf(a.y, b.y) > fond + 0.5 or maxf(a.y, b.y) < fond - 0.5:
			continue  # ne traverse pas le niveau du fond
		if a.x <= lacher_x and a.x > gauche:
			gauche = a.x
		if a.x >= lacher_x and a.x < droite:
			droite = a.x
	return Vector2(gauche, droite)


## Toutes les munitions de l'emplacement sont-elles DANS la cavité — hors de la
## matière du polygone, à hauteur de pile légitime, entre les parois ?
func _toutes_dans_cavite(hud: PlayerInfo, emplacement: int) -> bool:
	var poly := _polygone(hud.get_node(["HudFosil", "HudPure", "HudTainted"][emplacement]))
	if poly == null or not hud._fonds_cavite.has(emplacement):
		return true
	var fond: float = hud._fonds_cavite[emplacement]
	var lacher_x: float = hud._containers[emplacement].position.x - poly.position.x
	var murs := _murs_cavite(poly, lacher_x, fond)
	var rayon: float = 6.5 / poly.global_transform.get_scale().x
	for enfant in hud._monde_physique.get_children():
		if enfant is RigidBody2D and enfant.get_meta("emplacement", -1) == emplacement:
			if not enfant.freeze:
				continue  # encore en stabilisation : hors de portée du check
			var c: Vector2 = poly.global_transform.affine_inverse() * enfant.global_position
			if Geometry2D.is_point_in_polygon(c, poly.polygon):
				return false  # dans la matière
			if c.y < fond - 3.0 * rayon - 1.0 or c.y > fond + rayon:
				return false  # au-dessus de la cavité ou échappée dessous
			if c.x < murs.x + rayon - 1.0 or c.x > murs.y - rayon + 1.0:
				return false  # hors des parois intérieures
	return true


func _polygone(gemme: Node2D) -> CollisionPolygon2D:
	for enfant in gemme.get_children():
		if enfant is StaticBody2D:
			for sous in enfant.get_children():
				if sous is CollisionPolygon2D:
					return sous
	return null


## Toutes les munitions de l'emplacement sont-elles gelées (stabilisation finie) ?
func _toutes_gelees(hud: PlayerInfo, emplacement: int) -> bool:
	for enfant in hud._monde_physique.get_children():
		if enfant is RigidBody2D and enfant.get_meta("emplacement", -1) == emplacement:
			if not enfant.freeze:
				return false
	return true


## Attend (polling) que TOUTES les munitions de l'emplacement soient gelées, dans
## la cavité et posées — l'invariant « ça finit par se poser ». Retourne
## false si le délai max est dépassé sans stabilisation complète.
func _attendre_pose(hud: PlayerInfo, emplacement: int, delai_max: float) -> bool:
	var ecoule := 0.0
	while ecoule < delai_max:
		if _toutes_gelees(hud, emplacement) and _toutes_dans_cavite(hud, emplacement) \
				and _toutes_posees(hud, emplacement):
			return true
		await get_tree().create_timer(0.5).timeout
		ecoule += 0.5
	return false


## Attend (polling) que TOUTES les munitions de l'emplacement soient gelées.
func _attendre_gelees(hud: PlayerInfo, emplacement: int, delai_max: float) -> bool:
	var ecoule := 0.0
	while ecoule < delai_max:
		if _toutes_gelees(hud, emplacement):
			return true
		await get_tree().create_timer(0.5).timeout
		ecoule += 0.5
	return false


## Attend (polling) que l'emplacement compte `n` corps, tous gelés et DANS la
## cavité — l'état attendu, à durée variable selon la charge (règle 5 :
## jamais un timer fixe avant un assert d'état de stabilisation).
func _attendre_etat(hud: PlayerInfo, emplacement: int, n: int, delai_max: float) -> bool:
	var ecoule := 0.0
	while ecoule < delai_max:
		if _compter_munitions(hud, emplacement) == n \
				and _toutes_gelees(hud, emplacement) and _toutes_dans_cavite(hud, emplacement):
			return true
		await get_tree().create_timer(0.5).timeout
		ecoule += 0.5
	return false


## Toutes les munitions gelées de l'emplacement sont-elles POSÉES — au fond, ou
## soutenues par une voisine plus basse (contact à ~2 rayons) ? Détecte
## les munitions gelées en l'air après la disparition de leur support.
func _toutes_posees(hud: PlayerInfo, emplacement: int) -> bool:
	var poly := _polygone(hud.get_node(["HudFosil", "HudPure", "HudTainted"][emplacement]))
	if poly == null or not hud._fonds_cavite.has(emplacement):
		return true
	var fond: float = hud._fonds_cavite[emplacement]
	var rayon: float = 6.5 / poly.global_transform.get_scale().x
	var corps: Array = []
	for enfant in hud._monde_physique.get_children():
		if enfant is RigidBody2D and enfant.get_meta("emplacement", -1) == emplacement:
			if not enfant.freeze:
				continue  # encore en stabilisation : hors de portée du check
			corps.append(poly.global_transform.affine_inverse() * enfant.global_position)
	for c: Vector2 in corps:
		if fond - c.y <= rayon + 1.0:
			continue  # posée au fond
		var soutenue := false
		for autre: Vector2 in corps:
			if autre != c and autre.y > c.y + 1.0 \
					and c.distance_to(autre) <= 2.0 * rayon + 1.5:
				soutenue = true
		if not soutenue:
			return false
	return true


func _ready() -> void:
	seed(SEED_TEST)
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

	# Emplacement inconnu : ignoré proprement, sans crash ni effet
	hud.spawn_ammo_body(3, TEST_TEXTURE)
	await get_tree().physics_frame
	_check(_compter_munitions(hud) == 1,
			"un emplacement inconnu est ignoré sans effet")

	# La munition tombée doit rester DANS le réceptacle (pas à travers les
	# parois) : une fois posée au fond (~40 px sous le point de spawn,
	# rayon de collision 2,5), pas 20 px plus bas (fuite à travers le
	# fond, dont le bord extérieur est ~42 px plus bas). Attente bornée
	# sur la stabilisation — le temps de chute varie selon la charge
	# (règle 5 de CODING_STANDARDS.md).
	var stabilisee: bool = await _attendre_gelees(hud, 0, 8.0)
	if stabilisee and _compter_munitions(hud) == 1:
		var body_tombee: RigidBody2D = hud._monde_physique.get_children()[-1]
		var profondeur: float = body_tombee.global_position.y - point_spawn.y
		_check(profondeur < 45.0,
				"la munition reste dans le réceptacle (profondeur %.0f px < 45)" % profondeur)
	else:
		_check(false, "la munition reste dans le réceptacle (jamais stabilisée ou déjà disparue)")

	# Persistance : la munition posée RESTE dans le réceptacle (elle ne
	# disparaît que quand un sort consomme la munition, via ammo_changed).
	# Assert temporel VOLONTAIRE : l'invariant testé EST la persistance
	# dans le temps, pas un état de stabilisation (règle 5 non visée).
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
	# munitions tombent dans le réceptacle et y restent. Attente bornée
	# sur l'état (gelées, dans la cavité) — jamais un timer fixe (règle 5).
	hud.ammo_counts[0] = 3
	hud._reconcilier_munitions(0)
	var remplies: bool = await _attendre_etat(hud, 0, 3, 15.0)
	_check(_compter_munitions(hud, 0) == 3,
			"compteur à 3 → 3 munitions visibles dans le réceptacle (%d)" % _compter_munitions(hud, 0))
	_check(remplies, "les 3 munitions remplies restent dans le réceptacle (gelées, dans la cavité)")

	# FIFO : consommation d'une munition → la PREMIÈRE apparue disparaît,
	# les deux autres se restackent (elles étaient gelées sur elle).
	hud.ammo_counts[0] = 2
	hud._reconcilier_munitions(0)
	var restackees: bool = await _attendre_etat(hud, 0, 2, 15.0)
	_check(_compter_munitions(hud, 0) == 2,
			"consommation d'une remplie → 2 munitions restantes (%d)" % _compter_munitions(hud, 0))
	_check(restackees, "les 2 restantes se restackent dans le réceptacle (gelées, dans la cavité)")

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

	# ANTI-BLOCAGE : une munition posée sur le REBORD du réceptacle (en
	# haut du réservoir — la lèvre plate au-dessus de l'ouverture, pose
	# parfaitement stable pour la physique) ne doit pas rester gelée là :
	# le HUD refuse la pose, la renvoie au point de lâcher, et elle
	# retombe dans la cavité où elle se regèle. On vide d'abord une place
	# (compteur 4 → 3) : le réceptacle doit avoir une place libre pour
	# accueillir la munition récupérée, comme dans le vrai jeu (un
	# réceptacle plein refuse les vols avant même le spawn).
	hud.ammo_counts[0] = 3
	hud._reconcilier_munitions(0)
	await get_tree().create_timer(0.4).timeout
	hud.spawn_ammo_body(0, TEST_TEXTURE)
	await get_tree().physics_frame
	var rebelle: RigidBody2D = null
	for enfant in hud._monde_physique.get_children():
		if enfant is RigidBody2D:
			rebelle = enfant
	_check(rebelle != null, "munition pour le test du rebord : présente")
	if rebelle != null:
		var monde: Node2D = hud._monde_physique
		var gemme: Node2D = hud.get_node("HudFosil")
		var poly: CollisionPolygon2D = null
		for enfant in gemme.get_children():
			if enfant is StaticBody2D:
				for sous in enfant.get_children():
					if sous is CollisionPolygon2D:
						poly = sous
						break
		_check(poly != null, "polygone des parois trouvé pour le test du rebord")
		if poly != null:
			# Centre du rebord GAUCHE (poly x -17..-10 → x -13.5), 6 px
			# au-dessus de la surface (y -16) : la munition y tombe et se
			# pose sur le rebord — la pose « bloquée en haut du réservoir ».
			var sur_rebord: Vector2 = monde.global_transform.affine_inverse() \
					* poly.to_global(Vector2(-13.5, -22.0))
			rebelle.position = sur_rebord
			rebelle.linear_velocity = Vector2.ZERO
			rebelle.relancer()  # dynamique : pour que le HUD revalide sa pose
			# Repères MONDE du rebord et des parois intérieures (pour les
			# assertions, dans le même repère que body.position). Parois
			# dérivées du polygone édité — aucun x codé en dur.
			var vers_monde: Transform2D = monde.global_transform.affine_inverse()
			var y_rebord: float = (vers_monde * poly.to_global(Vector2(0, -16))).y
			var murs: Vector2 = _murs_cavite(poly,
					hud._containers[0].position.x - poly.position.x,
					hud._fonds_cavite[0])
			var x_gauche: float = (vers_monde * poly.to_global(Vector2(murs.x, 0))).x
			var x_droite: float = (vers_monde * poly.to_global(Vector2(murs.y, 0))).x
			var regeli := 0.0
			while is_instance_valid(rebelle) and not rebelle.freeze and regeli < 8.0:
				await get_tree().create_timer(0.5).timeout
				regeli += 0.5
			_check(is_instance_valid(rebelle),
					"la munition du rebord existe encore (pas de disparition sauvage)")
			if is_instance_valid(rebelle):
				_check(rebelle.position.y > y_rebord + 4.0,
						"la munition posée sur le rebord est retombée dans la cavité "
						+ "(y %.0f > rebord+4 %.0f)" % [rebelle.position.y, y_rebord + 4.0])
				_check(rebelle.position.x > x_gauche + 4.0 \
						and rebelle.position.x < x_droite - 4.0,
						"la munition du rebord est revenue dans la cavité "
						+ "(x %.0f dans [%0.f, %0.f])" % [rebelle.position.x, x_gauche, x_droite])
				_check(rebelle.freeze,
						"la munition récupérée est regelée dans le réceptacle")
			_check(_toutes_dans_cavite(hud, 0),
					"après récupération du rebord : tout l'emplacement dans la cavité")

	# RESTACK APRÈS TIR : la consommation instantanée (munition_consommee)
	# retire la plus ancienne munition, qui portait peut-être la pile —
	# les gelées du-dessus doivent retomber et se reposer (au fond ou sur
	# une voisine), jamais rester gelées en l'air.
	hud.ammo_counts[0] = 4
	hud._reconcilier_munitions(0)
	await get_tree().create_timer(3.0).timeout
	hud.ammo_counts[0] = 3
	hud._reconcilier_munitions.call_deferred(0)
	hud._on_munition_consommee(0, 0)
	await get_tree().create_timer(2.0).timeout
	_check(_compter_munitions(hud) == 3,
			"après tir 1 : 3 munitions restantes (%d)"
			% _compter_munitions(hud))
	var posees_tir1: bool = await _attendre_pose(hud, 0, 15.0)
	_check(posees_tir1,
			"après tir 1 : toutes les munitions finissent posées (fond ou pile)")
	hud.ammo_counts[0] = 2
	hud._reconcilier_munitions.call_deferred(0)
	hud._on_munition_consommee(0, 0)
	await get_tree().create_timer(2.0).timeout
	_check(_compter_munitions(hud, 0) == 2,
			"après tir 2 : 2 munitions restantes (%d)" % _compter_munitions(hud, 0))
	var posees_tir2: bool = await _attendre_pose(hud, 0, 15.0)
	_check(posees_tir2,
			"après tir 2 : toutes les munitions finissent posées (fond ou pile)")

	# ANTI-ÉVASION (secousse) : le réceptacle ne doit jamais laisser
	# sortir une munition. On secoue fort : impulsions aléatoires sur les
	# corps dynamiques de l'emplacement Pure pendant la stabilisation — des
	# munitions peuvent sortir de la cavité en vol, mais aucune ne doit
	# y RESTER : toutes reviennent se poser dans la cavité.
	hud.ammo_counts[1] = 4
	hud._reconcilier_munitions(1)
	for i in 6:
		await get_tree().create_timer(0.35).timeout
		for enfant in hud._monde_physique.get_children():
			if enfant is RigidBody2D and enfant.get_meta("emplacement", -1) == 1 \
					and not enfant.freeze:
				enfant.apply_impulse(Vector2(
						randf_range(-160.0, 160.0), randf_range(-420.0, -140.0)))
	await get_tree().create_timer(3.0).timeout
	# Invariant « ça finit par se poser », pas « posé à t=3,0 s » : la
	# durée de stabilisation varie selon la charge — assert l'état STABLE
	# via une attente bornée (cf. docs/agents/checks.md, Design de test).
	var stables_secousse: bool = await _attendre_pose(hud, 1, 15.0)
	_check(stables_secousse,
			"secousse : stabilisation complète atteinte dans le délai (15 s)")
	_check(_compter_munitions(hud, 1) == 4,
			"secousse : 4 munitions toujours comptées dans l'emplacement (%d)"
			% _compter_munitions(hud, 1))
	_check(_toutes_dans_cavite(hud, 1),
			"secousse : aucune munition ne reste hors de la cavité")
	_check(_toutes_posees(hud, 1),
			"secousse : toutes les munitions sont posées (fond ou pile)")

	# ANTI-ÉVASION (échappées forcées) : des munitions éjectées hors du
	# réceptacle — sur le rebord droit, sous le panneau — sont ramenées
	# dans la cavité par le refus de pose du HUD.
	hud.ammo_counts[2] = 3
	hud._reconcilier_munitions(2)
	await get_tree().create_timer(2.5).timeout
	var poly_t2 := _polygone(hud.get_node("HudTainted"))
	var monde_t2: Node2D = hud._monde_physique
	var vers_monde_t2: Transform2D = monde_t2.global_transform.affine_inverse()
	var index := 0
	for enfant in monde_t2.get_children():
		if enfant is RigidBody2D and enfant.get_meta("emplacement", -1) == 2:
			var cible_poly := Vector2(20.5, -22.0)  # rebord droit
			if index == 1:
				cible_poly = Vector2(0.0, 40.0)  # sous le réceptacle
			enfant.relancer()  # dégèle : un corps gelé ne retombe jamais
			enfant.position = vers_monde_t2 * poly_t2.to_global(cible_poly)
			enfant.linear_velocity = Vector2.ZERO
			index += 1
	# Le polling _attendre_pose couvre les cycles de refus (~2 s chacun)
	# jusqu'à la pose forcée au fond.
	await get_tree().create_timer(1.0).timeout
	_check(_compter_munitions(hud, 2) == 3,
			"échappées forcées : 3 munitions toujours comptées (%d)"
			% _compter_munitions(hud, 2))
	var posees_echappees: bool = await _attendre_pose(hud, 2, 15.0)
	_check(posees_echappees,
			"échappées forcées : toutes finissent ramenées et posées dans la cavité")

	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)
