class_name PlayerInfo extends Control

# La munition physique du HUD (RigidBody2D qui tombe dans le réceptacle)
const HUD_AMMO_BODY_SCENE := preload("res://scenes/hud/hud_ammo_body.tscn")

## Effet de combustion d'une munition consommée (étincelles colorées).
## En PRELOAD et non via le class_name : un nouveau class_name n'est
## résolu qu'après une passe d'import de l'éditeur — le preload marche
## partout, toujours.
const HUD_AMMO_BRULE := preload("res://scripts/hud_ammo_brule.gd")

## Ressource d'icônes de sorts partagée : c'est LA MÊME que les réceptacles
## du sac, la cabine, etc. (cf. spell_icons.gd) — un sort donné s'affiche
## partout avec la même icône. PRELOAD (règle générale, cf.
## docs/agents/checks.md) : marche sans passe d'import.
const SPELL_ICONS_FRAMES := preload(
	"res://scenes/entities/players/sac/receptacle/spell_icons.tres")

# Textures monde standard par emplacement (Fossil, Pure, Tainted) : utilisées
# pour le remplissage du réceptacle (compteur restauré, remboursement de
# tir annulé) et pour le mode test WIZARDE_TEST_HUD_AMMO_SPAWN. Une
# munition RAMASSÉE, elle, vole avec la texture exacte du sprite ramassé.
const TEXTURES_EMPLACEMENTS := [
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

# Conteneurs des munitions physiques, dans l'ordre des emplacements
# (Fossil = 0, Pure = 1, Tainted = 2)
const AMMO_CONTAINERS := [
	"HudFosil/AmmoFosil", "HudPure/AmmoPure", "HudTainted/AmmoTainted",
]

## Plafond de munitions physiques visibles par réceptacle : la même
## valeur que Sorcerer.MAX_ENERGY (le compteur du sorcier est plafonné
## pareil) — référence directe, donc impossible de désynchroniser. La
## valeur 4 est aussi une contrainte géométrique : 4 munitions en pile
## 2×2 remplissent exactement la cavité dessinée de 26 px (cf.
## hud_ammo_body.gd).
const MAX_PAR_RECEPTACLE := Sorcerer.MAX_ENERGY

## Couche de collision (bit 20) réservée à la physique du HUD munitions :
## parois dessinées (Parois* dans le .tscn), fonds épais runtime et
## munitions. Même valeur cuite dans les scènes.
const LAYER_MUNITIONS_HUD := 524288

## Rayon de collision d'une munition physique du HUD (unités MONDE) :
## valeur par défaut de HudAmmoBody.collider_radius (contrainte
## géométrique 2×2 dans la cavité dessinée de 26 px, cf.
## hud_ammo_body.gd). Sert à délimiter la zone de pose valide. En
## coordonnées locales du polygone des parois, le rayon effectif est
## RAYON / échelle du polygone (le HUD vit sous un zoom, cf.
## _dans_zone_réceptacle).
const RAYON_MUNITION_HUD := 6.5

## Conteneur top_level où vit toute la physique du HUD (fonds + munitions).
## Un RigidBody2D ne suit pas les changements de transform de ses parents :
## or le HUD (un Control avec layout différé et zoom) recalcule ses
## transforms après le démarrage. La physique vit donc dans un Node2D
## indépendant, construit une fois le layout stabilisé.
var _monde_physique: Node2D

## Fantômes de munitions actuellement en vol vers chaque emplacement : évite que
## le remplissage double une munition dont le vol est déjà parti (le
## compteur s'incrémente AVANT le départ du vol, cf. _on_ammo_changed).
var _en_vol: Array[int] = [0, 0, 0]

# Références mises en cache au premier usage (évite un get_node par
# tir/touche) : points Ammo* et gemmes, dans l'ordre des emplacements. Le
# remplissage est PARESSEUX car load_data est appelé AVANT add_child dans
# les 3 scènes (niveau, homepage, boss) — donc avant _ready — alors que
# refresh_status s'exécute dès load_data. Les nœuds existent pourtant dès
# instantiate(), d'où un cache possible malgré tout.
var _containers: Array[Node2D] = []
var _gemmes: Array[AnimatedSprite2D] = []
var _positions_locale_emplacement: Array[Vector2] = []

## Niveau du fond intérieur de chaque cavité (emplacement_index → y, en
## coordonnées locales du polygone des parois) : repère pour la zone de
## pose valide (cf. _dans_zone_réceptacle). Rempli par
## _construire_fond_emplacement, qui détecte déjà ce fond.
var _fonds_cavite: Dictionary = {}

## Centre du fond intérieur de chaque cavité (emplacement_index → Vector2, en
## coordonnées locales du polygone des parois) : point de pose du dernier
## recours anti-évasion (cf. _poser_au_fond).
var _centres_cavite: Dictionary = {}

# Vol de la munition ramassée vers son réceptacle (purement cosmétique : le
# compteur est déjà à jour quand le vol démarre)
const FLIGHT_DURATION := 0.2

## Teinte du flash « emplacement vide » (refus du réceptacle).
const ROUGE_REFUS := Color(1.0, 0.3, 0.3)

# Tremblements en cours par emplacement (emplacement_index → Tween) : un nouvel appui
# sur un emplacement déjà en train de trembler relance l'effet proprement.
var _tremblements: Dictionary = {}

## Sorcier branché (source de vérité des sorts chargés par emplacement) :
## injecté par brancher_sorcier, suivi pour afficher les icônes de sorts.
var _sorcier: Sorcerer = null

## Icônes des sorts chargés (créées au premier usage sur les Marker2D du
## .tscn), dans l'ordre des emplacements — null si le marqueur manque.
var _icones_sort: Array = []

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
		_positions_locale_emplacement.append(container.get_parent().position + container.position)
		_gemmes.append(container.get_parent())
	if test_chute_au_demarrage or OS.get_environment("WIZARDE_TEST_HUD_AMMO_SPAWN") != "":
		_run_spawn_test()
	_creer_icones_sort()


## Crée (une fois) l'icône du sort chargé de chaque emplacement, centrée sur le
## Marker2D posé dans l'éditeur sous l'emplacement voulu. La ressource
## d'icônes est celle des réceptacles du sac : même sort, même icône partout.
## L'icône est cachée tant que l'emplacement est vide (cf. _maj_icone_sort).
func _creer_icones_sort() -> void:
	for emplacement_index in range(AMMO_CONTAINERS.size()):
		var emplacement: Node2D = _containers[emplacement_index].get_parent()
		var marker: Marker2D = emplacement.get_node_or_null("Marker2D")
		if marker == null:
			_icones_sort.append(null)
			continue
		var icone := AnimatedSprite2D.new()
		icone.sprite_frames = SPELL_ICONS_FRAMES
		icone.texture_filter = TEXTURE_FILTER_NEAREST
		marker.add_child(icone)
		_icones_sort.append(icone)


## Met à jour l'icône de l'emplacement : le sort chargé du sorcier (source de
## vérité) via la même correspondance d'animations que les réceptacles
## (SpellIcons.anim_name). Emplacement vide ou animation inconnue → cachée.
func _maj_icone_sort(emplacement_index: int) -> void:
	if emplacement_index < 0 or emplacement_index >= _icones_sort.size():
		return
	var icone: AnimatedSprite2D = _icones_sort[emplacement_index]
	if icone == null:
		return
	var sort: Dictionary = {}
	if _sorcier != null:
		sort = _sorcier.spells.get(emplacement_index, {})
	var anim := ""
	if not sort.is_empty():
		anim = SpellIcons.anim_name(sort.get("attack_type", -1))
	if anim != "" and icone.sprite_frames.has_animation(anim):
		icone.visible = true
		icone.play(anim)
	else:
		icone.visible = false


## Resynchronise les 3 icônes sur l'état réel du sorcier branché.
func _maj_toutes_icones_sort() -> void:
	for emplacement_index in range(_icones_sort.size()):
		_maj_icone_sort(emplacement_index)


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
	for emplacement_index in range(AMMO_CONTAINERS.size()):
		_construire_fond_emplacement(emplacement_index)
	# Remplit les réceptacles à hauteur du compteur restauré (load_data
	# est appelé AVANT l'ajout dans l'arbre dans les 3 scènes qui utilisent
	# ce HUD) : les munitions déjà possédées tombent dans leurs réceptacles
	# dès l'arrivée dans la scène.
	for emplacement_index in range(AMMO_CONTAINERS.size()):
		_reconcilier_munitions(emplacement_index)


## Ajoute sous le réceptacle de l'emplacement un FOND ÉPAIS invisible, aligné sur
## le fond DESSINÉ du réceptacle (déduit du polygone édité, jamais codé en
## dur). Pourquoi : le polygone édité, décomposé en formes convexes par le
## moteur, n'a qu'une fine lame de fond (~3 px) — une munition qui tombe
## la traverse parfois (même avec CCD), et parfois s'y enfonce à moitié :
## comportement chaotique, déterminé au pixel près. Un rectangle épais
## (6 px) posé exactement au niveau du fond dessiné supprime les deux
## défauts : la munition repose sur la ligne du dessin, et ne traverse
## plus jamais. Les parois latérales restent celles du polygone édité.
func _construire_fond_emplacement(emplacement_index: int) -> void:
	var container: Node2D = _containers[emplacement_index]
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
	_fonds_cavite[emplacement_index] = fond  # repère pour _dans_zone_receptacle
	_centres_cavite[emplacement_index] = Vector2(
			(gauche + droite) / 2.0, fond)  # pose du dernier recours
	# Rectangle épais : dessus pile au niveau du fond dessiné, s'étendant
	# un peu plus bas que la matière dessinée (invisible : un collideur ne
	# se rend pas).
	var epaisseur := 6.0
	var parois := StaticBody2D.new()
	parois.name = "FondPhysique%d" % emplacement_index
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
		var emplacement: int = entry[0]
		var delay: float = entry[1]
		get_tree().create_timer(delay).timeout.connect(
				spawn_ammo_body.bind(emplacement, TEXTURES_EMPLACEMENTS[emplacement]))


## Fait apparaître une munition physique juste au-dessus du réceptacle du
## emplacement (0,1,2) avec la texture passée, et la laisse tomber. Cosmétique :
## le compteur réel est déjà à jour (signal ammo_changed) ; appelée APRÈS
## add_energy, jamais bloquante, sans effet si l'emplacement est inconnu.
func spawn_ammo_body(emplacement_index: int, ammo_texture: Texture2D) -> void:
	if emplacement_index < 0 or emplacement_index >= AMMO_CONTAINERS.size():
		return
	if _monde_physique == null:
		return
	var body := _creer_corps(emplacement_index, ammo_texture)
	# Position locale au monde physique : point de spawn du propriétaire
	# + petit décalage de lâcher. La transform du monde physique étant
	# fixe, cette position ne bouge plus jamais.
	body.position = _position_locale_hud(emplacement_index) + _point_lacher_local()


## Instancie un corps de munition et l'ajoute au monde physique (emplacement en
## méta pour _reconcilier_munitions, signal stabilized branché). La
## position est à régler par l'appelant juste après.
func _creer_corps(emplacement_index: int, ammo_texture: Texture2D) -> HudAmmoBody:
	var body: HudAmmoBody = HUD_AMMO_BODY_SCENE.instantiate()
	body.texture = ammo_texture
	body.set_meta("emplacement", emplacement_index)  # pour _reconcilier_munitions
	_monde_physique.add_child(body)
	body.stabilized.connect(_on_ammo_body_stabilized)
	return body


## Position locale (dans le monde physique) du point de lâcher de l'emplacement :
## position du gemme + décalage du point Ammo* placé dans l'éditeur.
## (valeurs figées en _ready : le layout ne déplace plus ces nœuds)
func _position_locale_hud(emplacement_index: int) -> Vector2:
	_assurer_references()
	return _positions_locale_emplacement[emplacement_index]


## Point de lâcher, en coordonnées locales au point de spawn : petit
## décalage horizontal aléatoire autour du point marqué, et drop_height
## au-dessus (0 par défaut : le point marqué EST le point d'apparition).
func _point_lacher_local() -> Vector2:
	return Vector2(randf_range(-drop_jitter, drop_jitter), -drop_height)


## La munition est-elle posée DANS la cavité du réceptacle ? Test en
## coordonnées du POLYGONE VIVANT des parois (son global_transform intègre
## le zoom du HUD, recalculé après _ready) : immunisé contre le décalage
## entre le repère du monde physique (figé à la construction) et le
## layout réel. Validé = centre hors de la matière du polygone, à une
## hauteur de pile légitime (≤ 3 rayons au-dessus du fond intérieur — la
## pile 2×2 culmine à 2 rayons) et pas échappée sous le réceptacle.
## Sinon : posée sur le rebord du réceptacle (la lèvre plate au-dessus de
## l'ouverture offre une pose parfaitement stable — le bug « munition
## bloquée en haut du réservoir »), gelée en l'air, ou échappée du
## panneau. Polygone ou fond indétectable : true (comportement historique).
func _dans_zone_receptacle(emplacement_index: int, body: HudAmmoBody) -> bool:
	var poly := _polygone_parois(_gemmes[emplacement_index])
	if poly == null or poly.polygon.size() < 3 or not _fonds_cavite.has(emplacement_index):
		return true
	var centre: Vector2 = poly.global_transform.affine_inverse() * body.global_position
	if Geometry2D.is_point_in_polygon(centre, poly.polygon):
		return false  # dans la matière (paroi ou fond)
	var echelle: float = poly.global_transform.get_scale().x
	var rayon: float = RAYON_MUNITION_HUD / maxf(absf(echelle), 0.01)
	var fond: float = _fonds_cavite[emplacement_index]
	if centre.y < fond - 3.0 * rayon - 1.0:
		return false  # posée sur le rebord ou en l'air au-dessus de la cavité
	if centre.y > fond + rayon:
		return false  # échappée sous le réceptacle
	return true


## La munition physique se déclare stabilisée : le HUD vérifie qu'elle est
## posée DANS la cavité (zone valide + contact réel) avant de la geler.
## Sinon — posée à plat sur le rebord du réceptacle (le bug « munition
## bloquée en haut du réservoir » : la lèvre plate au-dessus de l'ouverture
## offre une pose parfaitement stable), gelée en l'air par le garde-fou de
## délai, ou échappée hors du panneau — la pose est REFUSÉE : la munition
## est renvoyée au point de lâcher (petit saut, rare) et retente sa chute.
## Garde-fou anti-boucle : au-delà de 4 refus (rebonds qui rééjectent la
## munition à chaque téléport), pose forcée AU FOND de la cavité —
## garantissant qu'aucune munition ne reste jamais hors du réceptacle
## (cf. _poser_au_fond).
func _on_ammo_body_stabilized(body: HudAmmoBody) -> void:
	var emplacement: int = body.get_meta("emplacement", -1)
	if emplacement < 0 or emplacement >= AMMO_CONTAINERS.size():
		body.geler()  # corps en cours d'effacement : peu importe sa pose
		return
	var dans_zone := _dans_zone_receptacle(emplacement, body)
	if dans_zone and body.est_en_contact():
		body.geler()
		return
	body.essais += 1
	if body.essais >= 4:
		_poser_au_fond(body, emplacement)
		return
	if dans_zone:
		body.relancer()  # en lévitation dans la cavité : elle retombe seule
	else:
		# Différé : on ne téléporte pas un RigidBody2D pendant sa
		# _physics_process (signal émis depuis là).
		_relocaliser_munition.call_deferred(body, emplacement)


## Dernier recours anti-évasion : une munition refusée plusieurs fois (ses
## rebonds la rééjectent de la cavité à chaque téléport) est posée
## DIRECTEMENT au fond de sa cavité, au centre, et gelée là — aucune
## munition ne reste jamais hors du réceptacle.
func _poser_au_fond(body: HudAmmoBody, emplacement_index: int) -> void:
	var poly := _polygone_parois(_gemmes[emplacement_index])
	if poly == null or poly.polygon.size() < 3 or not _centres_cavite.has(emplacement_index):
		body.geler()  # cavité indétectable : comportement historique
		return
	var echelle: float = maxf(absf(poly.global_transform.get_scale().x), 0.01)
	var rayon: float = RAYON_MUNITION_HUD / echelle
	var centre: Vector2 = _centres_cavite[emplacement_index]
	# Choix d'un emplacement LIBRE (fonder au milieu d'une voisine ferait
	# éjecter les corps autour par le serveur physique) : rangée du bas au
	# centre, sinon rangée du haut — la pile 2×2 couvre les deux.
	var autres: Array = []
	for enfant in _monde_physique.get_children():
		if enfant is RigidBody2D and enfant != body \
				and enfant.get_meta("emplacement", -1) == emplacement_index:
			autres.append(poly.global_transform.affine_inverse()
					* enfant.global_position)
	var candidats := [
		Vector2(centre.x, centre.y - rayon),
		Vector2(centre.x, centre.y - 3.0 * rayon),
	]
	var libre := false
	var pose: Vector2 = candidats[0]
	for candidat: Vector2 in candidats:
		libre = true
		for autre: Vector2 in autres:
			if autre.distance_to(candidat) < 2.0 * rayon - 0.5:
				libre = false
				break
		if libre:
			pose = candidat
			break
	body.relancer()  # dégèle/réveille : un corps gelé n'obéit pas
	body.position = _monde_physique.global_transform.affine_inverse() \
			* poly.to_global(pose)
	body.linear_velocity = Vector2.ZERO
	body.angular_velocity = 0.0
	body.geler()


## Renvoie une munition refusée au point de lâcher de l'emplacement (juste
## au-dessus de la cavité, centrée) et la laisse retomber. Cible calculée
## en coordonnées MONDE via le nœud Ammo* vivant (immunisé contre le
## décalage layout/monde physique), puis convertie dans le repère du monde
## physique où vivent les body.position.
func _relocaliser_munition(body: HudAmmoBody, emplacement_index: int) -> void:
	body.relancer()  # réveille le corps : un corps endormi ignore le
					 # téléport (le serveur physique restaure son ancien état)
	var cible: Vector2 = _containers[emplacement_index].to_global(_point_lacher_local())
	body.position = _monde_physique.global_transform.affine_inverse() * cible
	# SANS ÇA, un corps échappé en chute rapide est retéléporté en
	# conservant sa vitesse : il traverse la cavité, rebondit hors du
	# réceptacle et repart — cycle de téléports à vitesse croissante.
	body.linear_velocity = Vector2.ZERO
	body.angular_velocity = 0.0


## Corps de munitions actuellement visibles dans le réceptacle de l'emplacement
## (ordre d'apparition ; vide si le monde physique n'existe pas encore).
func _corps_emplacement(emplacement_index: int) -> Array:
	if _monde_physique == null:
		return []
	var corps: Array = []
	for enfant in _monde_physique.get_children():
		if enfant is RigidBody2D and enfant.get_meta("emplacement", -1) == emplacement_index:
			corps.append(enfant)
	return corps


## Nombre de munitions physiques actuellement visibles dans le réceptacle.
func _compter_corps(emplacement_index: int) -> int:
	return _corps_emplacement(emplacement_index).size()


## Aligne le nombre de munitions physiques visibles de l'emplacement sur le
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
func _reconcilier_munitions(emplacement_index: int) -> void:
	if emplacement_index < 0 or emplacement_index >= AMMO_CONTAINERS.size():
		return
	if _monde_physique == null:
		return
	var cible: int = mini(ammo_counts[emplacement_index], MAX_PAR_RECEPTACLE)
	var corps_emplacement := _corps_emplacement(emplacement_index)
	var excedent: int = corps_emplacement.size() - cible
	for i in range(maxi(excedent, 0)):
		var body: HudAmmoBody = corps_emplacement[i]  # la plus ancienne d'abord
		body.remove_meta("emplacement")  # ne sera plus comptée pendant son fondu
		body.fade_out(fade_duration)
	if excedent > 0:
		# Le corps effacé pouvait porter la pile : on relance les autres
		# pour qu'ils retombent et se restackent — relancer (et pas un
		# simple freeze = false) remet aussi leurs compteurs de
		# stabilisation à zéro : ils repasseront par la vérification de
		# zone et se regèleront une fois reposés.
		for i in range(excedent, corps_emplacement.size()):
			corps_emplacement[i].relancer()
	var manquantes: int = cible - corps_emplacement.size() - _en_vol[emplacement_index]
	for i in range(maxi(manquantes, 0)):
		spawn_ammo_body(emplacement_index, TEXTURES_EMPLACEMENTS[emplacement_index])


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
		for emplacement_index in range(AMMO_CONTAINERS.size()):
			_reconcilier_munitions.call_deferred(emplacement_index)


func refresh_status() -> void:
	_assurer_references()
	# Vies : le sprite couvre 0 à 3 (frame = nombre de vies)
	$HudVie.frame = clampi(lives, 0, 3)

	# Gemmes : sprites de 5 frames dans l'ordre naturel des images V3
	# (frame 0 = réceptacle vide, frame 4 = 4 munitions)
	for emplacement_index in range(ammo_counts.size()):
		_gemmes[emplacement_index].frame = clampi(ammo_counts[emplacement_index], 0, 4)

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
	_sorcier = player
	if not player.ammo_changed.is_connected(_on_ammo_changed):
		player.ammo_changed.connect(_on_ammo_changed)
	if not player.munition_consommee.is_connected(_on_munition_consommee):
		player.munition_consommee.connect(_on_munition_consommee)
	if not player.tentative_sans_munition.is_connected(_on_tentative_sans_munition):
		player.tentative_sans_munition.connect(_on_tentative_sans_munition)
	if not player.life_changed.is_connected(_on_life_changed):
		player.life_changed.connect(_on_life_changed)
	if not player.spell_changed.is_connected(_on_spell_changed):
		player.spell_changed.connect(_on_spell_changed)
	# Resynchronise l'affichage sur l'état réel du sorcier (au respawn :
	# valeurs par défaut, vies rechargées).
	ammo_counts = player.energy_counts.duplicate()
	lives = player.lives
	refresh_status()
	_maj_toutes_icones_sort()


## Sort chargé dans un emplacement (émis par set_attack) : met à jour l'icône
## de l'emplacement (le dictionnaire est déjà lu depuis le sorcier, source de
## vérité — paramètre ignoré).
func _on_spell_changed(emplacement_index: int, _spell: Dictionary) -> void:
	_maj_icone_sort(emplacement_index)


func _on_ammo_changed(emplacement_index: int, ammo_amount: int):
	ammo_counts[emplacement_index] = ammo_amount
	refresh_status()
	# RÉALIGNEMENT EN DIFFÉRÉ : add_energy émet ammo_changed AVANT le départ
	# du vol de la munition ramassée (cf. ammo.gd) ; en différant, le compteur
	# _en_vol est déjà à jour quand le réalignement s'exécute, qui ne double
	# donc pas la munition en cours de vol. Consommation comme remboursement
	# passent tous deux par ici.
	_reconcilier_munitions.call_deferred(emplacement_index)

## Munition consommée par un tir qui part réellement (signal
## munition_consommee du sorcier) : la plus ancienne munition physique du
## emplacement disparaît INSTANTANÉMENT dans une petite gerbe d'étincelles à la
## couleur de l'élément de l'attaque — pas le fondu, réservé aux
## réalignements cosmétiques du compteur (cf. _reconcilier_munitions).
## Les étincelles sont purement décoratives : elles vivent dans le monde
## physique du HUD (PhysiqueHUD, z 800) mais ignorent la physique.
## ORDRE : le sorcier émet ce signal APRÈS ammo_changed, dont la
## réconciliation est différée — le corps est donc déjà retiré (méta
## enlevée) quand elle court, qui ne fond alors personne.
func _on_munition_consommee(emplacement_index: int, attack_type: int) -> void:
	if emplacement_index < 0 or emplacement_index >= AMMO_CONTAINERS.size():
		return
	if _monde_physique == null:
		return
	var corps := _corps_emplacement(emplacement_index)
	if corps.is_empty():
		# Rien à brûler (monde pas encore construit, compteur déjà aligné) :
		# la réconciliation différée fera le fondu de secours.
		return
	var body: HudAmmoBody = corps[0]  # la plus ancienne d'abord
	body.remove_meta("emplacement")  # ne sera plus comptée par la réconciliation
	HUD_AMMO_BRULE.spawn(_monde_physique, body.position,
			ImpactExplosion.rampe_pour_type(attack_type))
	body.queue_free()
	# Les gelées posées SUR la munition retirée perdaient leur support et
	# restaient gelées en l'air (« munitions qui ne touchent plus le fond »)
	# : on les relance toutes pour qu'elles retombent et se restackent au
	# fond — elles repasseront par la validation de pose en se regelant.
	# La réconciliation différée d'ammo_changed ne s'en charge pas : le
	# corps retiré n'y est déjà plus compté, elle ne voit aucun excédent.
	for i in range(1, corps.size()):
		corps[i].relancer()

func _on_life_changed(amount: int) -> void:
	lives = amount
	refresh_status()


## Retour « sans munition » (signal tentative_sans_munition du sorcier) :
## la gemme de l'emplacement flashe en rouge et tremble avec une amplitude
## décroissante — la façon classique des jeux de dire « out of ammo ».
## Le tremblement passe par offset du sprite (décalage du DESSIN seul) :
## la physique du réceptacle (parois éditées, fonds, munitions) ne bouge
## pas d'un pixel.
func _on_tentative_sans_munition(emplacement_index: int) -> void:
	_assurer_references()
	if emplacement_index < 0 or emplacement_index >= _gemmes.size():
		return
	var ancien: Tween = _tremblements.get(emplacement_index)
	if ancien != null and ancien.is_valid():
		ancien.kill()
	var gemme: AnimatedSprite2D = _gemmes[emplacement_index]
	gemme.offset = Vector2.ZERO
	gemme.modulate = Color.WHITE
	var tween := create_tween()
	_tremblements[emplacement_index] = tween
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
## (juste au-dessus du réceptacle de l'emplacement correspondant, 0,2 s, ease-out)
## puis la transforme en munition physique qui tombe dans le réceptacle,
## rebondit sur les parois, et Y RESTE posée jusqu'à consommation. La copie
## part de la position/taille de la munition dans le monde et rétrécit
## jusqu'à la taille d'une munition du HUD, avec la texture de la munition
## ramassée passée en paramètre. Cosmétique : appelée APRÈS add_energy,
## jamais bloquante, et sans effet si l'emplacement est inconnu.
func fly_ammo_in(emplacement_index: int, from_position: Vector2, from_scale: Vector2, ammo_texture: Texture2D) -> void:
	if emplacement_index < 0 or emplacement_index >= AMMO_CONTAINERS.size():
		return
	if _monde_physique == null:
		return
	_assurer_references()
	# Réceptacle déjà plein (4 munitions physiques) : le vol ne démarre
	# pas du tout — la munition ramassée est perdue (le compteur du
	# sorcier est de toute façon plafonné à MAX_ENERGY).
	if _compter_corps(emplacement_index) >= MAX_PAR_RECEPTACLE:
		return
	var container: Node2D = _containers[emplacement_index]
	var drop_local := _point_lacher_local()
	var drop := container.to_global(drop_local)
	_en_vol[emplacement_index] += 1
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
	tween.chain().tween_callback(_on_ammo_arrived.bind(ghost, emplacement_index, drop_local))


## Arrivée du vol : le fantôme disparaît et devient une munition physique
## (Étape 2) au point de lâcher, qui tombe dans le réceptacle, rebondit,
## puis Y RESTE posée (gelée) jusqu'à ce qu'un sorte consomme la munition
## (signal ammo_changed → _reconcilier_munitions).
func _on_ammo_arrived(ghost: Sprite2D, emplacement_index: int, drop_local: Vector2) -> void:
	var ghost_texture: Texture2D = ghost.texture
	ghost.queue_free()
	_en_vol[emplacement_index] = maxi(_en_vol[emplacement_index] - 1, 0)
	if _monde_physique == null:
		return
	# Garde-fou : plusieurs vols lancés avant que les premiers n'arrivent
	# peuvent dépasser le plafond entre deux reconciliations — au moment
	# de DEVENIR physique, la munition en trop s'évanouit simplement.
	if _compter_corps(emplacement_index) >= MAX_PAR_RECEPTACLE:
		return
	var body := _creer_corps(emplacement_index, ghost_texture)
	body.position = _position_locale_hud(emplacement_index) + drop_local
	# Réceptacle déjà plein (compteur au max) : la nouvelle arrivante
	# s'efface aussitôt au lieu de s'empiler au-delà du compteur réel.
	_reconcilier_munitions(emplacement_index)
