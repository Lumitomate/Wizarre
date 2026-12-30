extends Node
## Test headless de la source de vérité de l'emplacement sélectionné : ré-appui
## (refermeture) et fermeture après échange doivent remettre
## selected_emplacement du sorcier à -1 — sinon un objet serait attrapable dans
## un emplacement descendu (la règle d'attrapage en boutique teste l'emplacement du
## sorcier). Lancé comme scène :
## godot --headless res://tests/test_desync_emplacement.tscn

var step := 0
var sorcier: Sorcerer
var sac: SacManager


func _ready() -> void:
	var sorc_scene: PackedScene = load("res://scenes/entities/players/sorcerer.tscn")
	sorcier = sorc_scene.instantiate()
	sorcier.controller_id = 0
	sorcier.load_data()
	add_child(sorcier)
	sac = sorcier.get_node("SacManager")


func _physics_process(_delta: float) -> void:
	step += 1
	if step == 2:
		# Soulève l'emplacement 0 : le sorcier est à 0
		sorcier.select_emplacement(0)
		print("emplacement 0 soulevé : sorcier=", sorcier.selected_emplacement, " (0 attendu)")
	if step == 4:
		# Ré-appui : l'emplacement se RABAIT (anim reverse) — le sorcier doit
		# suivre (bug d'origine : sorcier.selected_emplacement restait à 0)
		sorcier.select_emplacement(0)
		print("emplacement 0 rabattu (ré-appui) : sorcier=", sorcier.selected_emplacement,
			" (-1 attendu)")
	if step == 6:
		# Changement de emplacement : le nouveau est à 0
		sorcier.select_emplacement(2)
		print("emplacement 2 soulevé : sorcier=", sorcier.selected_emplacement, " (2 attendu)")
	if step == 8:
		# Fermeture après échange (le sorcier rabaisse seul, après un
		# délai en jeu) : l'emplacement doit se refermer et se désélectionner
		sorcier._close_emplacement_after_swap(2)
		print("emplacement 2 fermé après échange : sorcier=", sorcier.selected_emplacement,
			" (-1 attendu)")
	if step == 9:
		print("=== TEST TERMINÉ ===")
		get_tree().quit()
