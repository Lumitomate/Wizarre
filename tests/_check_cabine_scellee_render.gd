extends Node2D

## Outil d'inspection manuel (la CI ne le lance pas) : une cabine du
## magasin classique avec son objet, scellée par sceller(). Après la
## fermeture ANIMÉE de la porte, capture A (cabine + objet devant la
## porte fermée), puis l'objet est retiré et capture B (la même porte
## fermée sans objet). Attendu si sceller() conserve bien l'objet :
## l'analyse PIL de A contient les couleurs de la médaille là où B n'en
## a pas. Capture dans tests/_capture_cabine_scellee_A.png et _B.png.
## Lancer FENÊTRÉ : godot res://tests/_check_cabine_scellee_render.tscn

const DUREE_FERMETURE := 1.0  # animation de la porte, cf. test_shop_classique

func _ready() -> void:
	var fond := ColorRect.new()
	fond.color = Color(0.05, 0.05, 0.08)
	fond.size = Vector2(1280, 720)
	add_child(fond)

	var cabine: Node2D = load("res://scenes/niveaux/magasin/bubble_cabine.tscn").instantiate()
	cabine.position = Vector2(640, 360)
	cabine.scale = Vector2(6, 6)
	add_child(cabine)

	# L'objet est adopté par la cabine via child_entered_tree
	# (capturable = false), comme quand le spawner le dépose.
	var objet: Node2D = load("res://scenes/objets/obj_f1_medal.tscn").instantiate()
	objet.position = Vector2(0, 0)
	cabine.add_child(objet)
	await get_tree().process_frame

	# Capture 0 : porte OUVERTE avec l'objet (référence de visibilité).
	_capture("res://tests/_capture_cabine_scellee_0.png")

	(cabine as Cabin).sceller()
	# L'animation de fermeture dure ~1 s : on attend PLUS LONGTEMPS
	# (chronomètre, pas compte de frames — cf. docs/agents/checks.md).
	await _attendre(DUREE_FERMETURE + 0.5)

	# Capture A : porte FERMÉE, objet toujours présent.
	_capture("res://tests/_capture_cabine_scellee_A.png")

	objet.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

	# Capture B : la même porte fermée SANS objet (fond de référence).
	_capture("res://tests/_capture_cabine_scellee_B.png")

	print("captures écrites : _capture_cabine_scellee_{0,A,B}.png")
	get_tree().quit(0)


func _capture(chemin: String) -> void:
	get_viewport().get_texture().get_image().save_png(chemin)
	print("capture écrite : ", chemin)


func _attendre(secondes: float) -> void:
	var butoir := Time.get_ticks_msec() + int(secondes * 1000.0)
	while Time.get_ticks_msec() < butoir:
		await get_tree().process_frame