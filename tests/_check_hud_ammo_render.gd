extends Node2D

## Outil d'inspection manuel (la CI ne le lance pas) : montre le HUD avec des
## munitions physiques qui tombent dans le réceptacle Fossil, et capture le
## rendu à plusieurs instants (chronométrés en secondes réelles) :
##   t0 (0 s) → t6 (1,5 s), pas de 0,25 s : la 1ʳᵉ munition tombe puis
##   RESTE posée dans le réceptacle (persistance), la 2ᵉ arrive à 0,5 s.
## Lancer FENÊTRÉ : godot res://tests/_check_hud_ammo_render.tscn

const HUD_SCENE := preload("res://scenes/hud/hud_players_info.tscn")
const TEX_COAL := preload("res://assets/sprites/Munitions/Ammo/Ammo_Coal_V2.png")
const TEX_PURE := preload("res://assets/sprites/Munitions/Ammo/Ammo_Pure_V2.png")


func _ready() -> void:
	var fond := ColorRect.new()
	fond.color = Color(0.05, 0.05, 0.08)
	fond.size = Vector2(1280, 720)
	add_child(fond)

	var hud: PlayerInfo = HUD_SCENE.instantiate()
	add_child(hud)

	# Attendre que le monde physique du HUD soit construit (2 frames après
	# _ready) : un spawn avant serait silencieusement ignoré.
	while hud._monde_physique == null:
		await get_tree().process_frame

	# 1ʳᵉ munition, puis 2ᵉ 0,5 s plus tard (autre type, autre réceptacle),
	# et remplissage du réceptacle Tainted à hauteur d'un compteur restauré
	# de 3 (les munitions « déjà possédées » tombent à l'arrivée en scène).
	hud.spawn_ammo_body(0, TEX_COAL)
	get_tree().create_timer(0.5).timeout.connect(
			hud.spawn_ammo_body.bind(1, TEX_PURE))
	hud.ammo_counts[2] = 4
	hud._reconcilier_munitions(2)

	for i in 7:
		await _capture_at(i * 250, "res://tests/_capture_hud_t%d.png" % i)
	print("captures terminées")
	get_tree().quit(0)


## Attend que l'horloge réelle atteigne l'instant voulu (compté depuis le
## démarrage de la scène) puis capture le viewport dans un PNG.
func _capture_at(delay_ms: int, path: String) -> void:
	await get_tree().create_timer(delay_ms / 1000.0).timeout
	get_viewport().get_texture().get_image().save_png(path)
	print("capture écrite : ", path)
