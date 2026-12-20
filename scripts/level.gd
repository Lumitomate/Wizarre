extends Node2D

signal block_spawn
signal save_data

@export var enemies_to_kill: int = 25

# Espacement du HUD des joueurs : largeur d'un panneau + moitié pour le
# décalage visuel (layout 4 joueurs : 0, 269, 807, 1076 px)
const HUD_PANEL_SPACING := 269
const START_Y_POSITION := 25

var enemies_killed: int = 0
var enemies_spawned: int = 0
var level_start_time: int

var player_info_scene: PackedScene = preload("res://scenes/hud/hud_players_info.tscn")


func _ready() -> void:

	# Si on arrive depuis la homepage, reset les munitions et les vies
	if Run.consume_from_homepage():
		Run.reset_lives_and_energies()

	enemies_to_kill += 3 * Run.wave_number()
	level_start_time = Time.get_ticks_msec()

	# Spawn players via PlayerManager (joueurs figés au démarrage de la
	# partie : les manettes branchées en cours de partie ne créent aucun
		# joueur, elles ne peuvent que reprendre une place déconnectée)
	PlayerManager.spawn_all_players(self, {"lives": 3})

	# Create HUD for each player
	for controller_id in PlayerManager.active_player_ids():
		add_player_hud(controller_id)

	$ProgressBar.set_percent(0)
	$AudioStreamPlayer.play()

	# Cinématique d'arrivée : gèle les spawners le temps que les sorciers
	# sortent de la porte d'entrée, puis libère tout quand la porte se referme
	_set_spawners_frozen(true)
	var porte := _find_entry_door()
	if porte != null:
		porte.cinematique_terminee.connect(_liberer_spawners)
		porte.lancer_cinematique()
	else:
		_liberer_spawners()


## Gèle (ou libère) les spawners d'ennemis et de munitions du niveau
func _set_spawners_frozen(frozen: bool) -> void:
	for spawner in get_tree().get_nodes_in_group("enemy_spawner_group"):
		spawner.set_physics_process(not frozen)
		spawner.set_process(not frozen)
		# Gel complet : timer + animation en cours (une vague déjà
		# programmée sinon apparaîtrait pendant l'ouverture de la porte)
		spawner.set_spawning_frozen(frozen)
	for spawner in get_tree().get_nodes_in_group("ammo_spawner_group"):
		spawner.set_physics_process(not frozen)
		spawner.set_process(not frozen)
	for director in get_tree().get_nodes_in_group("ammo_spawn_director_group"):
		director.set_physics_process(not frozen)
		director.set_process(not frozen)
		var timer: Timer = director.get_node_or_null("Cycle")
		if timer != null:
			if frozen:
				timer.stop()
			else:
				timer.start()


## Fin de la cinématique d'arrivée : les spawners démarrent
func _liberer_spawners() -> void:
	_set_spawners_frozen(false)


## Porte d'entrée cinématique du niveau (une seule dans level.tscn)
func _find_entry_door() -> EntryDoorCinematic:
	for child in get_children():
		if child is EntryDoorCinematic:
			return child
	return null



func add_player_hud(controller_id):

	var player_info : PlayerInfo = player_info_scene.instantiate()
	player_info.controller_id = controller_id

	# Décalage horizontal par joueur : emplacement + emplacement/2 (division
	# entière) (layout 4 joueurs : 0, 269, 807, 1076 px). L'emplacement
	# (0-3) remplace l'id de device : les joueurs clavier sont intégrés
	@warning_ignore("integer_division")
	var slot: int = PlayerManager.get_player_slot(controller_id)
	@warning_ignore("integer_division")
	var hud_offset: int = HUD_PANEL_SPACING * (slot + slot / 2)
	player_info.position = Vector2(8, START_Y_POSITION) + Vector2(hud_offset, 0)
	# Position du HUD = le marqueur placé dans l'éditeur
	# (PositionsHUD/HUD_J1..J4, un par slot — repli sur la formule ci-dessus
	# si le conteneur manque : la scène ne casse jamais par accident).
	var positions := get_node_or_null("PositionsHUD")
	if positions != null and slot < positions.get_child_count():
		player_info.position = positions.get_child(slot).global_position

	player_info.set_bg_color(slot)

	player_info.load_data(Run.player_snapshot(controller_id))

	var player = PlayerManager.players[controller_id]

	save_data.connect(player._on_save_data)

	player_info.brancher_sorcier(player)

	add_child(player_info)



func _on_enemy_killed() -> void:

	enemies_killed += 1

	$ProgressBar.set_percent(float(enemies_killed) / float(enemies_to_kill))

	if enemies_killed == enemies_to_kill:
		$Terrain1PortesSortieOuverture1.play()
		# Les plantes carnivores (P1) encore en jeu se rétractent au lieu
		# de continuer à attaquer une fois la vague terminée
		for plant in get_tree().get_nodes_in_group("atk_p1"):
			if plant.has_method("retract"):
				plant.retract()
		# Fin de vague : chaque spawner de munitions projette UNE
		# munition (le sorcier doit survivre à vague en vue), puis
		# son cycle de tir s'arrête (→ passage au shop).
		_spawn_une_munition_par_spawner()




## Fin de vague : chaque spawner de munitions projette UNE
## munition, puis on arrête son cycle de tir (passage au shop).
func _spawn_une_munition_par_spawner() -> void:
	for spawner in get_tree().get_nodes_in_group("ammo_spawner_group"):
		if spawner.has_method("spawn_now"):
			spawner.spawn_now()
	for director in get_tree().get_nodes_in_group("ammo_spawn_director_group"):
		if director.has_method("stop_spawning"):
			director.stop_spawning()


func _on_enemy_spawned() -> void:

	enemies_spawned += 1

	if enemies_spawned == enemies_to_kill:
		block_spawn.emit()



func go_to_shop() -> void:

	save_data.emit()

	Run.set_run_duration(Time.get_ticks_msec() - level_start_time)
	Run.advance_wave()

	Global.goto_scene(GlobalEnum.Location.SHOP)




func _on_terrain_1_portes_sortie_ouverture_1_shop_entered() -> void:
	go_to_shop()
