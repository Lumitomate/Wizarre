extends Node
## Test headless de la fumée de contact : chute RÉELLE du sorcier sur un
## sol factice → bouffée à l'atterrissage ; modulation par la vitesse
## (grande chute → plus de particules que petite chute) ; seuil (force
## sous Dust.SPEED_THRESHOLD → rien) ; force max → le quota complet.
## Lancé comme scène : godot --headless res://tests/test_poussiere.tscn

var step := 0
var phase := 0
var sorcier: Sorcerer
var compte_chute_courte := 0
var compte_chute_longue := 0
var echecs := 0


func _verifier(nom: String, ok: bool) -> void:
	print("%s: %s" % [nom, "OK" if ok else "ÉCHEC"])
	if not ok:
		echecs += 1


func _terminer() -> void:
	print("=== TEST TERMINÉ ===")
	if echecs == 0:
		print("RESULT: PASS")
		get_tree().quit(0)
	else:
		print("RESULT: FAIL (%d)" % echecs)
		get_tree().quit(echecs)


func _compter_particules() -> int:
	# Les particules sont attachées au niveau (parent du sorcier) : la
	# fumée reste à l'endroit du contact au lieu de suivre le sorcier
	var nombre := 0
	for enfant in sorcier.get_parent().get_children():
		if enfant is Sprite2D and enfant.has_meta("poussiere"):
			nombre += 1
	return nombre


func _premiere_particule() -> Sprite2D:
	for enfant in sorcier.get_parent().get_children():
		if enfant is Sprite2D and enfant.has_meta("poussiere"):
			return enfant
	return null


func _ready() -> void:
	# Sol factice : couche 1 (lue par le masque de collision du sorcier),
	# 600 px de large, 100 px d'épaisseur — haut de la surface à y = 450
	var sol := StaticBody2D.new()
	sol.collision_layer = 1
	var forme := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(600, 100)
	forme.shape = rectangle
	sol.add_child(forme)
	sol.position = Vector2(300, 500)
	add_child(sol)
	var scene: PackedScene = load("res://scenes/entities/players/sorcerer.tscn")
	sorcier = scene.instantiate()
	sorcier.controller_id = 0
	sorcier.load_data()
	add_child(sorcier)
	# Le sorcier repose à y = 418 (pieds = centre + 32 px, capsule ×2).
	# Chute 1 : 40 px → vitesse ~490 px/s, juste au-dessus du seuil (400)
	sorcier.global_position = Vector2(300, 378)


func _physics_process(_delta: float) -> void:
	step += 1
	match phase:
		0:
			# Chute courte : on attend les premières particules de fumée
			if step > 5 and _compter_particules() > 0:
				compte_chute_courte = _compter_particules()
				_verifier("fumée à l'atterrissage (chute 40 px, %d particules) > 0" % compte_chute_courte,
					compte_chute_courte > 0)
				phase = 1
				step = 0
			elif step > 300:
				print("ÉCHEC: aucune fumée à l'atterrissage")
				echecs += 1
				_terminer()
		1:
			if step == 5:
				# La fumée est fixée au monde : les particules ne doivent PAS
				# être enfants du sorcier (sinon elles colleraient à ses pieds)
				var particule := _premiere_particule()
				_verifier("fumée attachée au niveau, pas au sorcier",
					particule != null and particule.get_parent() != sorcier)
			# Laisser les particules de la chute 1 mourir (durée 0.35s ~ 21 frames)
			if step > 40:
				# Chute 2 : 400 px → vitesse ~1550 px/s, force maximale
				sorcier.global_position = Vector2(300, 18)
				print(">>> remonté pour la grande chute")
				phase = 2
				step = 0
		2:
			if step > 5 and _compter_particules() > 0:
				compte_chute_longue = _compter_particules()
				_verifier("modulation par la vitesse (longue %d ≥ courte %d)" % [
					compte_chute_longue, compte_chute_courte],
					compte_chute_longue >= compte_chute_courte)
				# Seuil : juste en dessous → aucune particule de plus
				var base := _compter_particules()
				sorcier.dust.spawn_puff(sorcier.global_position, Vector2.UP,
					Dust.SPEED_THRESHOLD - 1.0)
				_verifier("seuil respecté (rien sous 400 px/s)",
					_compter_particules() == base)
				# Force maximale → le quota complet de particules
				sorcier.dust.spawn_puff(sorcier.global_position, Vector2.UP,
					Dust.MAX_SPEED)
				var apres := _compter_particules() - base
				_verifier("force max → %d particules (attendu %d)" % [apres, Dust.FORCE_MAX],
					apres == Dust.FORCE_MAX)
				_terminer()
			elif step > 300:
				print("ÉCHEC: pas de fumée à la grande chute")
				echecs += 1
				_terminer()
