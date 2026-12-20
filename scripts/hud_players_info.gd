class_name PlayerInfo extends Control

# La munition physique du HUD (RigidBody2D qui tombe dans le réceptacle)
const HUD_AMMO_BODY_SCENE := preload("res://scenes/hud/hud_ammo_body.tscn")

# Textures monde standard par tube (Fossil, Pure, Tainted) : utilisées
# pour le remplissage du réceptacle (compteur restauré, remboursement de
# tir annulé) et pour le mode test WIZARDE_TEST_HUD_AMMO_SPAWN. Une
# munition RAMASSÉE, elle, vole avec la texture exacte du sprite ramassé.
const TEXTURES_TUBES := [
	preload("res://assets/sprites/Munitions/Ammo/Ammo_Coal_V2.png"),
	preload("res://assets/sprites/Munitions/Ammo/Ammo_Pure_V2.png"),
	preload("res://assets/sprites/Munitions/Ammo/Ammo_Tainted_V2.png"),
]

var controller_id: int = 0

var ammo_counts: Array = [0, 0, 0]
var lives: int = 0

@export_group("Chute des munitions")
## Hauteur (px) au-dessus du point de spawn où la munition apparaît.
## Laisser 0 : pour ajuster la position, déplacez plutôt le point Ammo*
## (AmmoFosil / AmmoPure / AmmoTainted) dans l'éditeur.
@export var drop_height: float = 0.0
## Décalage horizontal aléatoire (± px) au lâcher : évite des piles
## parfaitement empilées, effet plus naturel.
@export var drop_jitter: float = 2.5
## Durée du fondu de disparition d'une munition consommée (sort lancé)
## ou refusée (réceptacle plein).
@export var fade_duration: float = 0.15

@export_group("Test")
## Cocher pour faire tomber 1 munition par réceptacle au démarrage du HUD
## (outil de vérification visuelle, à décocher ensuite — ne jamais committer
## cochée).
@export var test_chute_au_demarrage: bool = false

# Conteneurs des munitions physiques, dans l'ordre des tubes
# (Fossil = 0, Pure = 1, Tainted = 2)
const AMMO_CONTAINERS := [
	"HudFosil/AmmoFosil", "HudPure/AmmoPure", "HudTainted/AmmoTainted",
]

## Plafond de munitions physiques visibles par réceptacle (même valeur que
## Sorcerer.MAX_ENERGY : un ramassage au-delà ne rentre pas, le compteur
## étant de toute façon plafonné par le sorcier).
const MAX_PAR_RECEPTACLE := 4

## Couche de collision (bit 20) réservée à la physique du HUD munitions :
## parois dessinées (Parois* dans le .tscn), fonds épais runtime et
## munitions. Même valeur cuite dans les scènes.
const LAYER_MUNITIONS_HUD := 524288

## Conteneur top_level où vit toute la physique du HUD (fonds + munitions).
## Un RigidBody2D ne suit pas les changements de transform de ses parents :
## or le HUD (un Control avec layout différé et zoom) recalcule ses
## transforms après le démarrage. La physique vit donc dans un Node2D
## indépendant, construit une fois le layout stabilisé.
var _monde_physique: Node2D

## Fantômes de munitions actuellement en vol vers chaque tube : évite que
## le remplissage double une munition dont le vol est déjà parti (le
## compteur s'incrémente AVANT le départ du vol, cf. _on_ammo_changed).
var _en_vol: Array[int] = [0, 0, 0]

# Références mises en cache au premier usage (évite un get_node par
# tir/touche) : points Ammo* et gemmes, dans l'ordre des tubes. Le
# remplissage est PARESSEUX car load_data est appelé AVANT add_child dans
# les 3 scènes (niveau, homepage, boss) — donc avant _ready — alors que
# refresh_status s'exécute dès load_data. Les nœuds existent pourtant dès
# instantiate(), d'où un cache possible malgré tout.
var _containers: Array[Node2D] = []
var _gemmes: Array[AnimatedSprite2D] = []
var _positions_locale_tube: Array[Vector2] = []

# Vol de la munition ramassée vers son réceptacle (purement cosmétique : le
# compteur est déjà à jour quand le vol démarre)
const FLIGHT_DURATION := 0.2

## Teinte du flash « tube vide » (refus du réceptacle).
const ROUGE_REFUS := Color(1.0, 0.3, 0.3)

# Tremblements en cours par tube (tube_index → Tween) : un nouvel appui
# sur un tube déjà en train de trembler relance l'effet proprement.
var _tremblements: Dictionary = {}

func _ready() -> void:
	add_to_group("player_hud_group")
	_assurer_references()
	_construire_monde_physique()
	refresh_status()


## Remplit les caches de références s'ils sont vides (premier usage).
func _assurer_references() -> void:
	if not _gemmes.is_empty():
		return
	for chemin in AMMO_CONTAINERS:
		var container: Node2D = get_node(chemin)
		_containers.append(container)
		_positions_locale_tube.append(container.get_parent().position + container.position)
		_gemmes.append(container.get_parent())
	if test_chute_au_demarrage or OS.get_environment("WIZARDE_TEST_HUD_AMMO_SPAWN") != "":
		_run_spawn_test()


## Construit le monde physique du HUD : un conteneur top_level (hors de la
## hiérarchie du Control, donc jamais bougé par le layout) qui reprend la
## transform du HUD une fois son layout appliqué. Les munitions physiques
## y vivent : un RigidBody2D ne suit pas les changements de transform de
## ses parents, il lui faut donc un conteneur dont la transform ne bouge
## plus. Les PAROIS des réceptacles ne sont PAS reconstruites ici : la
## géométrie réelle, c'est les CollisionPolygon2D dessinés dans l'éditeur
## (HudFosil/ParoisFosil et sœurs, layer 524288 — le même que les
## munitions). La munition repose ainsi exactement sur le fond dessiné,
## sans jamais chevaucher l'image ; une reconstruction approximative au
## rectangle englobant la faisait s'enfoncer à moitié dans le réceptacle.
## NB : les parois éditées restent actives pendant les 2 frames d'attente,
## sans conséquence (aucune munition n'existe encore).
func _construire_monde_physique() -> void:
	# Le layout du Control s'applique après _ready : attendre deux frames
	# pour que la transform globale du HUD soit fiable
	await get_tree().process_frame
	await get_tree().process_frame
	_monde_physique = Node2D.new()
	_monde_physique.name = "PhysiqueHUD"
	add_child(_monde_physique)
	_monde_physique.top_level = true
	# top_level coupe l'héritage du z_index du HUD (700) : sans z explicite,
	# les munitions restent à 0 et passent DERRIÈRE le panneau — on ne les
	# voit jamais tomber. 800 = le niveau du fantôme du vol (700 + 100) :
	# munitions visibles par-dessus la gemme et le panneau.
	_monde_physique.z_index = 800
	_monde_physique.z_as_relative = false
	# Control n'expose pas la propriété global_transform (c'est un Node2D) :
	# on passe par la méthode héritée de CanvasItem.
	_monde_physique.global_transform = get_global_transform()
	for tube_index in range(AMMO_CONTAINERS.size()):
		_construire_fond_tube(tube_index)
	# Remplit les réceptacles à hauteur du compteur restauré (load_data
	# est appelé AVANT l'ajout dans l'arbre dans les 3 scènes qui utilisent
	# ce HUD) : les munitions déjà possédées tombent dans leurs réceptacles
	# dès l'arrivée dans la scène.
	for tube_index in range(AMMO_CONTAINERS.size()):
		_reconcilier_munitions(tube_index)


## Ajoute sous le réceptacle du tube un FOND ÉPAIS invisible, aligné sur
## le fond DESSINÉ du réceptacle (déduit du polygone édité, jamais codé en
## dur). Pourquoi : le polygone édité, décomposé en formes convexes par le
## moteur, n'a qu'une fine lame de fond (~3 px) — une munition qui tombe
## la traverse parfois (même avec CCD), et parfois s'y enfonce à moitié :
## comportement chaotique, déterminé au pixel près. Un rectangle épais
## (6 px) posé exactement au niveau du fond dessiné supprime les deux
## défauts : la munition repose sur la ligne du dessin, et ne traverse
## plus jamais. Les parois latérales restent celles du polygone édité.
func _construire_fond_tube(tube_index: int) -> void:
	var container: Node2D = _containers[tube_index]
	var gemme: Node2D = container.get_parent()
	var poly := _polygone_parois(gemme)
	if poly == null or poly.polygon.size() < 3:
		return
	# Point de lâcher (Ammo*) exprimé dans le repère du polygone édité :
	# c'est lui qui désigne la cavité (l'utilisateur l'a placé dedans).
	var lacher_poly: Vector2 = container.position - poly.position
	# Cherche parmi les arêtes horizontales du polygone celle du FOND
	# intérieur de la cavité : sous le point de lâcher, englobant son x,
	# vide juste au-dessus (la cavité) et plein juste en dessous (la matière
	# du réceptacle) — ceci distingue le fond intérieur du rebord extérieur
	# du bas, qui a la signature inverse.
	var points := poly.polygon
	var fond := -INF
	var gauche := 0.0
	var droite := 0.0
	for i in range(points.size()):
		var a := points[i]
		var b := points[(i + 1) % points.size()]
		if absf(a.y - b.y) > 0.5:
			continue  # arête non horizontale
		if minf(a.x, b.x) > lacher_poly.x or maxf(a.x, b.x) < lacher_poly.x:
			continue  # ne passe pas sous le point de lâcher
		if a.y < lacher_poly.y:
			continue  # au-dessus du point de lâcher : pas un fond
		var milieu := (a + b) / 2.0
		if Geometry2D.is_point_in_polygon(milieu + Vector2(0, -1), points):
			continue  # plein au-dessus : rebord extérieur, pas la cavité
		if not Geometry2D.is_point_in_polygon(milieu + Vector2(0, 1), points):
			continue  # vide en dessous : ce n'est pas non plus un fond
		if a.y > fond:
			fond = a.y
			gauche = minf(a.x, b.x)
			droite = maxf(a.x, b.x)
	if fond == -INF:
		return  # polygone sans cavité identifiable : on ne rajoute rien
	# Rectangle épais : dessus pile au niveau du fond dessiné, s'étendant
	# un peu plus bas que la matière dessinée (invisible : un collideur ne
	# se rend pas).
	var epaisseur := 6.0
	var parois := StaticBody2D.new()
	parois.name = "FondPhysique%d" % tube_index
	parois.collision_layer = LAYER_MUNITIONS_HUD
	parois.collision_mask = LAYER_MUNITIONS_HUD
	parois.position = gemme.position + poly.position
	_monde_physique.add_child(parois)
	var shape := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(droite - gauche, epaisseur)
	shape.shape = rectangle
	shape.position = Vector2((gauche + droite) / 2.0, fond + epaisseur / 2.0)
	parois.add_child(shape)


## Retrouve le CollisionPolygon2D dessiné dans l'éditeur pour la gemme du
## réceptacle (enfant Parois* du gemme).
func _polygone_parois(gemme: Node2D) -> CollisionPolygon2D:
	for enfant in gemme.get_children():
		if enfant is StaticBody2D:
			for sous_enfant in enfant.get_children():
				if sous_enfant is CollisionPolygon2D:
					return sous_enfant
	return null


## Mode test (case à cocher « Test chute au démarrage » dans l'inspecteur,
## ou variable d'environnement WIZARDE_TEST_HUD_AMMO_SPAWN=1) : fait tomber
## 1 munition dans chaque réceptacle, espacées de 0,8 s, pour vérifier
## visuellement la chute et les rebonds. Jamais actif par défaut.
func _run_spawn_test() -> void:
	var schedule := [[0, 0.5], [1, 1.3], [2, 2.1]]
	for entry in schedule:
		var tube: int = entry[0]
		var delay: float = entry[1]
		get_tree().create_timer(delay).timeout.connect(
				spawn_ammo_body.bind(tube, TEXTURES_TUBES[tube]))


## Fait apparaître une munition physique juste au-dessus du réceptacle du
## tube (0,1,2) avec la texture passée, et la laisse tomber. Cosmétique :
## le compteur réel est déjà à jour (signal ammo_changed) ; appelée APRÈS
## add_energy, jamais bloquante, sans effet si le tube est inconnu.
func spawn_ammo_body(tube_index: int, ammo_texture: Texture2D) -> void:
	if tube_index < 0 or tube_index >= AMMO_CONTAINERS.size():
		return
	if _monde_physique == null:
		return
	var body := _creer_corps(tube_index, ammo_texture)
	# Position locale au monde physique : point de spawn du propriétaire
	# + petit décalage de lâcher. La transform du monde physique étant
	# fixe, cette position ne bouge plus jamais.
	body.position = _position_locale_hud(tube_index) + _point_lacher_local()


## Instancie un corps de munition et l'ajoute au monde physique (tube en
## méta pour _reconcilier_munitions, signal stabilized branché). La
## position est à régler par l'appelant juste après.
func _creer_corps(tube_index: int, ammo_texture: Texture2D) -> HudAmmoBody:
	var body: HudAmmoBody = HUD_AMMO_BODY_SCENE.instantiate()
	body.texture = ammo_texture
	body.set_meta("tube", tube_index)  # pour _reconcilier_munitions
	_monde_physique.add_child(body)
	body.stabilized.connect(_on_ammo_body_stabilized)
	return body


## Position locale (dans le monde physique) du point de lâcher du tube :
## position du gemme + décalage du point Ammo* placé dans l'éditeur.
## (valeurs figées en _ready : le layout ne déplace plus ces nœuds)
func _position_locale_hud(tube_index: int) -> Vector2:
	_assurer_references()
	return _positions_locale_tube[tube_index]


## Point de lâcher, en coordonnées locales au point de spawn : petit
## décalage horizontal aléatoire autour du point marqué, et drop_height
## au-dessus (0 par défaut : le point marqué EST le point d'apparition).
func _point_lacher_local() -> Vector2:
	return Vector2(randf_range(-drop_jitter, drop_jitter), -drop_height)


## La munition physique s'est stabilisée dans le réceptacle : gelée sur
## place (pile stable), elle Y RESTE — elle ne s'effacera que lorsque le
## sorcier consommera une munition du tube (signal ammo_changed, cf.
## _reconcilier_munitions).
func _on_ammo_body_stabilized(body: HudAmmoBody) -> void:
	body.geler()


## Corps de munitions actuellement visibles dans le réceptacle du tube
## (ordre d'apparition ; vide si le monde physique n'existe pas encore).
func _corps_du_tube(tube_index: int) -> Array:
	if _monde_physique == null:
		return []
	var corps: Array = []
	for enfant in _monde_physique.get_children():
		if enfant is RigidBody2D and enfant.get_meta("tube", -1) == tube_index:
			corps.append(enfant)
	return corps


## Nombre de munitions physiques actuellement visibles dans le réceptacle.
func _compter_corps(tube_index: int) -> int:
	return _corps_du_tube(tube_index).size()


## Aligne le nombre de munitions physiques visibles du tube sur le
## compteur réel du sorcier (plafonné à MAX_PAR_RECEPTACLE), dans les deux
## sens :
## - trop de corps (sort lancé, munition consommée) → les PREMIÈRES
##   apparues s'effacent en fondu (la plus ancienne d'abord), et les autres
##   sont relâchées pour se restacker naturellement ;
## - pas assez de corps (compteur restauré au chargement, remboursement
##   d'un tir annulé) → les manquantes tombent du point de lâcher, comme
##   une munition ramassée. Les fantômes déjà en vol (_en_vol) comptent
##   comme présents pour ne pas les doubler.
## Appelée à chaque ammo_changed (en différé, cf. _on_ammo_changed), à
## chaque arrivée de munition volante, et à la construction du monde
## physique (remplissage initial). Sans effet si le monde n'existe pas.
func _reconcilier_munitions(tube_index: int) -> void:
	if tube_index < 0 or tube_index >= AMMO_CONTAINERS.size():
		return
	if _monde_physique == null:
		return
	var cible: int = mini(ammo_counts[tube_index], MAX_PAR_RECEPTACLE)
	var corps_du_tube := _corps_du_tube(tube_index)
	var excedent: int = corps_du_tube.size() - cible
	for i in range(maxi(excedent, 0)):
		var body: HudAmmoBody = corps_du_tube[i]  # la plus ancienne d'abord
		body.remove_meta("tube")  # ne sera plus comptée pendant son fondu
		body.fade_out(fade_duration)
	if excedent > 0:
		# Le corps effacé pouvait porter la pile : on relâche les autres
		# pour qu'ils retombent et se restackent.
		for i in range(excedent, corps_du_tube.size()):
			corps_du_tube[i].freeze = false
	var manquantes: int = cible - corps_du_tube.size() - _en_vol[tube_index]
	for i in range(maxi(manquantes, 0)):
		spawn_ammo_body(tube_index, TEXTURES_TUBES[tube_index])


func load_data(data_to_load: Dictionary) -> void:
	lives = data_to_load["lives"]
	ammo_counts = data_to_load["energy_counts"]
	# Applique tout de suite l'état chargé : ce load_data est appelé AVANT
	# l'ajout dans l'arbre (level.gd), donc _ready/refresh_status initial
	# passerait sinon à côté des vraies valeurs.
	refresh_status()
	# Sécurité pour un éventuel chargement tardif (après construction du
	# monde physique) : réaligne les corps visibles sur le compteur. Pour
	# le chargement normal, le monde n'existe pas encore et c'est
	# _construire_monde_physique qui remplit.
	if _monde_physique != null:
		for tube_index in range(AMMO_CONTAINERS.size()):
			_reconcilier_munitions.call_deferred(tube_index)


func refresh_status() -> void:
	_assurer_references()
	# Vies : le sprite couvre 0 à 3 (frame = nombre de vies)
	$HudVie.frame = clampi(lives, 0, 3)

	# Gemmes : sprites de 5 frames dans l'ordre naturel des images V3
	# (frame 0 = réceptacle vide, frame 4 = 4 munitions)
	for tube_index in range(ammo_counts.size()):
		_gemmes[tube_index].frame = clampi(ammo_counts[tube_index], 0, 4)

func set_bg_color(color_id: GlobalEnum.SorcererColor):
	# Le matériau du .tscn est partagé entre les 4 HUD joueurs : on en
	# duplique un par instance avant d'y écrire les couleurs du joueur
	var sprite: AnimatedSprite2D = $SorcereColor
	var mat: ShaderMaterial = sprite.material.duplicate()
	WizardPalette.apply_to_material(mat, color_id)
	sprite.material = mat


## Branche les signaux d'un sorcier sur ce HUD et resynchronise
## l'affichage sur son état réel. Utilisé à la création du HUD, et au
## RESPAWN d'un joueur mort sur la homepage : le cadavre recrée un
## sorcier neuf, dont les signaux ne sont branchés sur AUCUN HUD sinon —
## le compteur de munitions et les vies restent figés aux dernières
## valeurs de l'ancien sorcier.
func brancher_sorcier(player: Sorcerer) -> void:
	if not player.ammo_changed.is_connected(_on_ammo_changed):
		player.ammo_changed.connect(_on_ammo_changed)
	if not player.tentative_sans_munition.is_connected(_on_tentative_sans_munition):
		player.tentative_sans_munition.connect(_on_tentative_sans_munition)
	if not player.life_changed.is_connected(_on_life_changed):
		player.life_changed.connect(_on_life_changed)
	# Resynchronise l'affichage sur l'état réel du sorcier (au respawn :
	# valeurs par défaut, vies rechargées).
	ammo_counts = player.energy_counts.duplicate()
	lives = player.lives
	refresh_status()


func _on_ammo_changed(tube_index: int, ammo_amount: int):
	ammo_counts[tube_index] = ammo_amount
	refresh_status()
	# RÉALIGNEMENT EN DIFFÉRÉ : add_energy émet ammo_changed AVANT le départ
	# du vol de la munition ramassée (cf. ammo.gd) ; en différant, le compteur
	# _en_vol est déjà à jour quand le réalignement s'exécute, qui ne double
	# donc pas la munition en cours de vol. Consommation comme remboursement
	# passent tous deux par ici.
	_reconcilier_munitions.call_deferred(tube_index)
	
func _on_life_changed(amount: int) -> void:
	lives = amount
	refresh_status()


## Retour « sans munition » (signal tentative_sans_munition du sorcier) :
## la gemme du tube flashe en rouge et tremble avec une amplitude
## décroissante — la façon classique des jeux de dire « out of ammo ».
## Le tremblement passe par offset du sprite (décalage du DESSIN seul) :
## la physique du réceptacle (parois éditées, fonds, munitions) ne bouge
## pas d'un pixel.
func _on_tentative_sans_munition(tube_index: int) -> void:
	_assurer_references()
	if tube_index < 0 or tube_index >= _gemmes.size():
		return
	var ancien: Tween = _tremblements.get(tube_index)
	if ancien != null and ancien.is_valid():
		ancien.kill()
	var gemme: AnimatedSprite2D = _gemmes[tube_index]
	gemme.offset = Vector2.ZERO
	gemme.modulate = Color.WHITE
	var tween := create_tween()
	_tremblements[tube_index] = tween
	# Flash rouge, pendant les premières oscillations
	tween.tween_property(gemme, "offset", Vector2(4, 0), 0.04)
	tween.parallel().tween_property(gemme, "modulate", ROUGE_REFUS, 0.05)
	tween.tween_property(gemme, "offset", Vector2(-4, 0), 0.04)
	tween.parallel().tween_property(gemme, "modulate", Color.WHITE, 0.2)
	# Tremblement horizontal décroissant, puis retour au centre
	for amplitude in [3.0, 2.0, 1.0, 0.5]:
		tween.tween_property(gemme, "offset", Vector2(amplitude, 0), 0.04)
		tween.tween_property(gemme, "offset", Vector2(-amplitude, 0), 0.04)
	tween.tween_property(gemme, "offset", Vector2.ZERO, 0.03)


## Fait voler une copie de la munition ramassée jusqu'au point de lâcher
## (juste au-dessus du réceptacle du tube correspondant, 0,2 s, ease-out)
## puis la transforme en munition physique qui tombe dans le réceptacle,
## rebondit sur les parois, et Y RESTE posée jusqu'à consommation. La copie
## part de la position/taille de la munition dans le monde et rétrécit
## jusqu'à la taille d'une munition du HUD, avec la texture de la munition
## ramassée passée en paramètre. Cosmétique : appelée APRÈS add_energy,
## jamais bloquante, et sans effet si le tube est inconnu.
func fly_ammo_in(tube_index: int, from_position: Vector2, from_scale: Vector2, ammo_texture: Texture2D) -> void:
	if tube_index < 0 or tube_index >= AMMO_CONTAINERS.size():
		return
	if _monde_physique == null:
		return
	_assurer_references()
	# Réceptacle déjà plein (4 munitions physiques) : le vol ne démarre
	# pas du tout — la munition ramassée est perdue (le compteur du
	# sorcier est de toute façon plafonné à MAX_ENERGY).
	if _compter_corps(tube_index) >= MAX_PAR_RECEPTACLE:
		return
	var container: Node2D = _containers[tube_index]
	var drop_local := _point_lacher_local()
	var drop := container.to_global(drop_local)
	_en_vol[tube_index] += 1
	var ghost := Sprite2D.new()
	ghost.texture = ammo_texture
	ghost.texture_filter = TEXTURE_FILTER_NEAREST
	ghost.z_index = 100  # passe devant le décor et le panneau HUD
	add_child(ghost)
	# Position/scale globales APRÈS add_child : hors de l'arbre, ces setters
	# ignorent la transformation du parent (le Level est scalé 0.7) et la
	# valeur serait réinterprétée en local → fantôme décalé au départ
	ghost.global_position = from_position
	ghost.global_scale = from_scale

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(ghost, "global_position", drop, FLIGHT_DURATION) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(ghost, "global_scale", container.global_scale, FLIGHT_DURATION) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.chain().tween_callback(_on_ammo_arrived.bind(ghost, tube_index, drop_local))


## Arrivée du vol : le fantôme disparaît et devient une munition physique
## (Étape 2) au point de lâcher, qui tombe dans le réceptacle, rebondit,
## puis Y RESTE posée (gelée) jusqu'à ce qu'un sorte consomme la munition
## (signal ammo_changed → _reconcilier_munitions).
func _on_ammo_arrived(ghost: Sprite2D, tube_index: int, drop_local: Vector2) -> void:
	var ghost_texture: Texture2D = ghost.texture
	ghost.queue_free()
	_en_vol[tube_index] = maxi(_en_vol[tube_index] - 1, 0)
	if _monde_physique == null:
		return
	# Garde-fou : plusieurs vols lancés avant que les premiers n'arrivent
	# peuvent dépasser le plafond entre deux reconciliations — au moment
	# de DEVENIR physique, la munition en trop s'évanouit simplement.
	if _compter_corps(tube_index) >= MAX_PAR_RECEPTACLE:
		return
	var body := _creer_corps(tube_index, ghost_texture)
	body.position = _position_locale_hud(tube_index) + drop_local
	# Réceptacle déjà plein (compteur au max) : la nouvelle arrivante
	# s'efface aussitôt au lieu de s'empiler au-delà du compteur réel.
	_reconcilier_munitions(tube_index)
