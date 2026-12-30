extends Node
## Test headless du flash de sélection des emplacements : rayon créé au
##moment de la sortie d'un emplacement, couleur selon la famille du sort
## (feu → rouge, vide → blanc), pas de flash pour le sorcier d'affichage
## du pause, re-flash sur changement de emplacement. Lancé comme scène :
## godot --headless res://tests/test_flash_emplacement.tscn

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


func _flash_color(emplacement_idx: int) -> Color:
	var receptacle = sac.get_emplacement_node(emplacement_idx)
	return receptacle._flash.modulate if receptacle != null and receptacle._flash != null else Color(-1, -1, -1, -1)


func _physics_process(_delta: float) -> void:
	step += 1
	if step == 3:
		# Emplacement 0 = feu (F1) → flash rouge attendu
		sorcier.spells[0] = {"attack_type": GlobalEnum.AttackType.F1, "attack_tier": 0}
		sorcier.select_emplacement(0)
		var c := _flash_color(0)
		print("flash emplacement feu: ", c, " (rouge ~#ff5544 attendu)")
	if step == 5:
		# Changement de emplacement : emplacement 1 VIDÉ explicitement (load_data le remplit
		# avec les sorts par défaut) → flash blanc, et le rayon est réutilisé
		sorcier.spells[1] = {}
		sorcier.select_emplacement(1)
		print("flash emplacement vide: ", _flash_color(1), " (blanc 1,1,1,1 attendu)")
		print("rayon unique (réutilisé): ", sac.get_emplacement_node(1)._flash != null, " (true attendu)")
	if step == 7:
		# Refermeture (ré-appui sur l'emplacement sorti) : PAS de nouveau flash —
		# vérifié structurellement : le tween du flash n'est PAS recréé
		var tween_avant: Tween = sac.get_emplacement_node(1)._flash_tween
		sorcier.select_emplacement(1)  # ré-appui → refermeture
		print("refermeture sans re-flash (tween inchangé): ",
			sac.get_emplacement_node(1)._flash_tween == tween_avant, " (true attendu)")
	if step == 9:
		# Sorcier d'affichage du pause (frozen) : aucun flash
		sorcier.frozen = true
		var avant := _flash_color(1).a
		sorcier.select_emplacement(2)
		print("flash en pause (frozen) bloqué: ", _flash_color(1).a == avant,
			" (true attendu; rayon emplacement 2 non créé: ", sac.get_emplacement_node(2)._flash == null, ")")
	if step == 11:
		# Table de couleurs : les 4 familles + vide
		var wp := WizardPalette
		print("F1→", wp.get_attack_family_color(GlobalEnum.AttackType.F1),
			" G3→", wp.get_attack_family_color(GlobalEnum.AttackType.G3),
			" L1→", wp.get_attack_family_color(GlobalEnum.AttackType.L1),
			" P2→", wp.get_attack_family_color(GlobalEnum.AttackType.P2),
			" vide→", wp.get_attack_family_color(-1))
		print("=== TEST TERMINÉ ===")
		get_tree().quit()
