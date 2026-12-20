extends Node

## Test headless des positions de HUD par marqueur d'éditeur : dans les 3
## scènes qui instancient des HUD (level, boss_fight, homepage), chaque
## HUD doit se poser sur le marqueur PositionsHUD/HUD_J<slot+1> (le même
## que celui que l'utilisateur déplace dans l'éditeur), quel que soit
## l'endroit de la hiérarchie où le HUD est accroché.
## RESULT: PASS / RESULT: FAIL (n).

const SCENES := [
	"res://scenes/niveaux/terrain1/level.tscn",
	"res://scenes/niveaux/terrain1/boss_fight.tscn",
	"res://scenes/niveaux/terrain1/homepage.tscn",
]

var _failures: int = 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("OK: ", label)
	else:
		_failures += 1
		print("ÉCHEC: ", label)


func _ready() -> void:
	for chemin: String in SCENES:
		# Joindre AVANT l'ajout de la page : chemin réel (les joueurs
		# rejoignent d'abord, PUIS la scène se charge).
		for i in 2:
			PlayerManager._try_join(i)
		var page: Node2D = (load(chemin) as PackedScene).instantiate()
		add_child(page)
		# Le boss diffère son arrivée des joueurs (call_deferred) et la
		# cinématique de porte s'exécute : attendre assez largement
		await get_tree().create_timer(2.0).timeout
		var marqueurs: Node = page.get_node_or_null("PositionsHUD")
		_check(marqueurs != null, "%s : conteneur PositionsHUD présent" % chemin)
		var huds: Array = []
		_cueillir_huds(page, huds)
		_check(huds.size() == 2, "%s : 2 HUD instanciés (%d)" % [chemin, huds.size()])
		for hud in huds:
			var slot: int = PlayerManager.get_player_slot(hud.controller_id)
			var attendu: Vector2 = marqueurs.get_child(slot).global_position
			var ok: bool = hud.position.distance_to(attendu) < 1.0
			_check(ok, "%s : HUD slot %d sur le marqueur J%d (pos %s)" % [
					chemin, slot, slot + 1, str(hud.position)])
		# Le state de l'autoload persiste entre les scènes : reset dédié
		page.queue_free()
		await get_tree().process_frame
		PlayerManager.reset_tests()

	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


func _cueillir_huds(noeud: Node, huds: Array) -> void:
	for enfant in noeud.get_children():
		if enfant is PlayerInfo:
			huds.append(enfant)
		_cueillir_huds(enfant, huds)
