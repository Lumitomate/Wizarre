extends Node2D

func _ready():
	# Échauffement du rendu (anti micro-freezes à la première attaque,
	# première explosion, premières particules) : toutes les attaques et
	# effets sont affichés une frame derrière l'écran home, cachés par
	# l'interface. Inactif en headless — cf. scripts/warmup_rendu.gd.
	WarmupRendu.lancer(self)
	# can_fire=true : les attaques sont utilisables sur l'écran home
	# (tir ami : les joueurs peuvent s'atteindre entre eux).
	# PAS d'emplacements_selectable ici : X/Y/B doivent uniquement TIRER — en
	# le laissant à true, la fenêtre de cooldown après un tir (can_fire
	# false pendant 0,4 s) ouvrait la branche emplacements_selectable et un
	# spam des boutons soulevait les réceptacles (exploit corrigé).
	# in_homepage=true : si un joueur perd toutes ses vies, son cadavre
	# reste 1,5 s puis il respawn (valeurs par défaut, comme une nouvelle
	# manette) — jamais de game over sur cet écran.
	var config := {"can_fire": true, "in_homepage": true}
	PlayerManager.spawn_all_players(self, config)
	PlayerManager.player_added.connect(_on_player_added)

	# Créer le HUD pour chaque joueur (même si pas visible, le système
	# d'amidon recharge doit fonctionner)
	for controller_id in PlayerManager.active_player_ids():
		add_player_hud(controller_id)

func _on_player_added(controller_id):
	PlayerManager.spawn_player(self, controller_id, {"can_fire": true, "in_homepage": true})
	add_player_hud(controller_id)

func add_player_hud(controller_id):
	var player_info_scene = preload("res://scenes/hud/hud_players_info.tscn")
	var player_info = player_info_scene.instantiate()
	# Identité du HUD = l'id du joueur : sans elle, tous les HUD restent à
	# controller_id 0 (défaut) et le vol des munitions du joueur 2 partait
	# vers le HUD du joueur 1 (recherche hud.controller_id == sorcier).
	player_info.controller_id = controller_id
	var slot = PlayerManager.get_player_slot(controller_id)
	# Position du HUD = le marqueur placé dans l'éditeur
	# (HomePage/PositionsHUD/HUD_J1..J4, un par slot de joueur) : déplacez
	# ces marqueurs dans la scène pour disposer les 4 panneaux. Repli sur
	# l'ancienne formule (espacement horizontal, cf. level.gd) si le
	# conteneur manque — la scène ne casse jamais par accident.
	@warning_ignore("integer_division")
	var hud_offset = 269 * (slot + slot / 2)
	player_info.position = Vector2(8, 25) + Vector2(hud_offset, 0)
	var positions := get_node_or_null("PositionsHUD")
	if positions != null and slot < positions.get_child_count():
		player_info.position = positions.get_child(slot).global_position
	player_info.set_bg_color(slot)

	player_info.load_data(Run.player_snapshot(controller_id))

	var player = PlayerManager.players[controller_id]
	player_info.brancher_sorcier(player)

	add_child(player_info)
