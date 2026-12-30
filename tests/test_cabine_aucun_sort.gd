extends Node
## Test headless : un sorcier SANS AUCUN sort (le cas du magasin intro)
## entre dans la cabine → le rituel démarre sans tween vide (l'erreur
## « started with no Tweeners » venait d'un tween de montée créé puis
## abandonné), et le voyageur apparaît quand même après l'explosion.
## Lancé : godot --headless res://tests/test_cabine_aucun_sort.tscn

var cabine: Cabin
var sorcier: Sorcerer
var step := 0
var erreur_vue := false


func _ready() -> void:
	# Sol : sans lui, le sorcier tombe et ne reste jamais dans le seuil.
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
	cabine = scene.instantiate()
	cabine.get_node("SpawnerObjet").chosen_object_type = GlobalEnum.AttackType.L2
	cabine.lit_entree = false
	add_child(cabine)
	var s: PackedScene = load("res://scenes/entities/players/sorcerer.tscn")
	sorcier = s.instantiate()
	sorcier.controller_id = 0
	sorcier.load_data()
	sorcier.in_shop = true
	sorcier.position = Vector2(400.0, 20.0)
	add_child(sorcier)
	sorcier.spells = {0: {}, 1: {}, 2: {}}
	sorcier.energy_counts = [0, 0, 0]


func _physics_process(_delta: float) -> void:
	step += 1
	if step == 8:
		sorcier.global_position = Vector2(-22.5, 20.0)
	if step == 30:
		var objets := 0
		for c in cabine.get_children():
			if c is AttackObject:
				objets += 1
		print("DEBUG step30: etat=", cabine.etat, " objets dans la cabine=", objets,
			" porte frame=", (cabine.get_node("AnimatedSprite2D_porte") as AnimatedSprite2D).frame)
	var voyageur := cabine.get_node("Receptacle") as Node2D
	if step == 400:
		var ok_voyageur := voyageur.visible
		var ok_sort := (voyageur.get_node("Icone") as AnimatedSprite2D).animation == "Icone_AtkL2"
		var etat_ok := cabine.etat == Cabin.Etat.OCCUPIED
		print("voyageur visible: ", ok_voyageur, " | icône L2: ", ok_sort,
			" | état OCCUPIED: ", etat_ok)
		if ok_voyageur and ok_sort and etat_ok:
			print("RESULT: PASS")
			get_tree().quit(0)
		else:
			print("RESULT: FAIL")
			get_tree().quit(1)
