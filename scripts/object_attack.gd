class_name AttackObject extends Area2D

## Émis quand un sorcier attrape l'objet (juste avant sa disparition) :
## le magasin Shophands s'en sert pour ouvrir sa porte de sortie une fois
## l'objet pris (cf. shop_hands.gd).
signal attrapee(sorcier: Sorcerer)

## Émis à la FIN du vol d'absorption, quand le sort est chargé dans le
## emplacement (juste avant la libération de l'objet) : la machine à sous du
## casino s'en sert pour savoir quand ouvrir la porte de sortie
## (cf. gambling_machine.gd).
signal delivre(sorcier: Sorcerer, emplacement_index: int)

var item_attack_family: GlobalEnum.AttackFamily
@export var item_attack_type: GlobalEnum.AttackType
var item_attack_tier: GlobalEnum.AttackTier

var animation_name: String

## Un objet de cabine lévite mais ne s'attrape ni ne se bouscule : la
## cabine le passe à false. Défaut true : les objets de boutique
## existants ne changent pas de comportement.
@export var capturable: bool = true

# --- Vol d'absorption (prise de l'objet) ---
# Au contact : collision coupée, signal attrapee émis (les portes des
# hôtes s'ouvrent — inchangé), puis l'objet s'envole en arc de cloche
# vers l'emplacement sélectionné du sorcier en rétrécissant et en fondant
# vers une petite sphère blanche (générée en code). Le sort n'est
# chargé dans l'emplacement qu'à l'ARRIVÉE (set_attack → icône + délai de
# refermeture du sac), pour que le vol garde son sens : l'objet rejoint
# visiblement un emplacement encore vide. Le signal attrapee, lui, reste émis
# au contact : aucun impact gameplay.
const VOL_DURATION := 0.6      # vol complet (rétrécissement sur la 1re moitié)
const VOL_ARC_HAUTEUR := 40.0  # sommet de l'arc au-dessus de la ligne de vol
const VOL_SPHERE_DIAMETRE := 12.0  # diamètre final de la perle (unités locales)
const VOL_ABSORPTION := 0.05   # fondu d'absorption dans l'emplacement à l'arrivée

# --- Objet vivant (lévitation, ébranlement, onde de chaleur) ---
# Mêmes réglages que le titre Wezarb vivant (cf. liquid_flow_controller) :
# les deux motifs partagent la grammaire « objet vivant ».
const LEVITATION_AMPLITUDE := 5.0   # oscillation verticale (px locaux)
const LEVITATION_PERIODE := 2.0     # durée d'un cycle complet (s)
const POUSSANCE_DISTANCE := 13.0    # recul au contact sans emplacement (px locaux)
const POUSSANCE_DUREE := 0.13       # poussee avant le retour élastique (s)
const RETOUR_ELASTIQUE_DUREE := 2.1 # oscillations décroissantes (s)
const ONDE_PERIODE := 2.0           # délai entre deux ondes de chaleur (s)
const ONDE_DUREE := 0.8             # durée d'expansion d'une onde (s)
const ONDE_RAYON_DEPART := 12.0     # rayon de départ (bord de l'objet)
const ONDE_RAYON_MAX := 40.0        # rayon maximal de l'onde
const ONDE_TEX_TAILLE := 64.0       # résolution de la texture carrée de l'onde
## Onde de chaleur DÉSACTIVÉE (réfraction d'écran jugée trop présente,
## shader conservé de côté : assets/shaders/heat_wave.gdshader). Passer
## à true pour la réactiver telle quelle.
const ONDE_ACTIVE := false
const HEAT_SHADER := preload("res://assets/shaders/heat_wave.gdshader")

var _sorcier_cible: Sorcerer = null
## Emplacement de destination FORCÉ (>= 0) : utilisé par la livraison dirigée de
## la machine à sous (donner_a) — le rouleau central de la machine décide
## de l'emplacement, pas la sélection du joueur ni la famille de l'attaque.
var _emplacement_force: int = -1
var _depart: Vector2 = Vector2.ZERO
var _sphere: Node2D = null
# Garde anti double-catch : la coupure de collision est différée (serveur
# physique), deux corps entrant dans la même frame déclencheraient sinon
# deux vols.
var _attrapee_deja := false

## Objet vivant : position de base (lévitation), phase aléatoire, recul
## courant de l'ébranlement, onde de chaleur en cours.
var _base_position := Vector2.ZERO
var _base_initialisee := false
var _phase_levitation := 0.0
var _temps := 0.0
var _recul := Vector2.ZERO
var _ebranlement_tween: Tween = null
var _onde: Sprite2D = null
var _onde_temps := 0.0
## Texture blanche de l'onde (le dessin de l'anneau est fait par le
## shader) — cache statique, identique pour tous les objets.
static var _onde_texture: ImageTexture = null

func _ready() -> void:
	_phase_levitation = randf() * TAU
	# Groupe permettant au sorcier de retrouver les objets qui le
	# chevauchent : quand il ouvre un emplacement alors que le contact date
	# d'avant la sélection, aucun body_entered ne repartira (il est déjà
	# immobile sur l'objet) — c'est lui qui relance la tentative.
	add_to_group("attack_object_group")
	match item_attack_tier:
		GlobalEnum.AttackTier.III:
			animation_name = "Or"
		GlobalEnum.AttackTier.II:
			animation_name = "Argent"
		GlobalEnum.AttackTier.I:
			animation_name = "Bronze"
			
	$ObjetAttaqueAnimation.play(animation_name)
	
## Livraison dirigée (machine à sous du casino, Q4) : lance le vol
## d'absorption vers le sorcier désigné en FORÇANT l'index de l'emplacement de
## destination — pas de contact requis, la machine « offre » l'objet.
## Émet attrapee (parité avec la prise au contact) ; le signal delivre
## partira à la fin du vol (cf. _finaliser).
func donner_a(sorcier: Sorcerer, emplacement_index: int) -> void:
	if _attrapee_deja:
		return
	_emplacement_force = clampi(emplacement_index, 0, 2)
	_attrapee_deja = true
	_sorcier_cible = sorcier
	set_deferred("monitoring", false)
	_lancer_vol(sorcier)
	attrapee.emit(sorcier)


func _on_body_entered(body: Node2D) -> void:
	if not capturable:
		return
	if body.is_in_group("player_group"):
		essayer_attraper(body as Sorcerer)

## Tente d'attraper l'objet au nom d'un sorcier — logique partagée entre
## le contact initial (body_entered) et la relance à l'ouverture d'un
## emplacement (cf. Sorcerer.select_emplacement) : si le sorcier est déjà immobile sur
## l'objet quand il ouvre son emplacement, aucun body_entered ne repartira, il
## faut donc retenter depuis l'extérieur. Retourne true si le vol de
## capture a été lancé.
func essayer_attraper(sorcier: Sorcerer) -> bool:
	if not capturable:
		return false
	if _attrapee_deja or sorcier == null:
		return false
	if not overlaps_body(sorcier):
		return false
	
	# En boutique : le remplacement n'a lieu que si un emplacement est activé.
	# Sinon l'objet reste en place MAIS réagit : il est bousculé
	# légèrement et revient élastiquement à sa place (règle du titre
	# Wezarb vivant, cf. _ebranler).
	if sorcier.in_shop and sorcier.selected_emplacement == -1:
		_ebranler(sorcier)
		return false
	
	_lancer_vol(sorcier)
	attrapee.emit(sorcier)
	return true

## Démarre le vol d'absorption : collision coupée (l'objet n'est plus
## attrapable), rétrécissement + fondu vers la sphère blanche sur la
## première moitié du vol, arc de cloche piloté par _vol_etape (cible
## suivie en live : le sorcier peut marcher et changer de emplacement). Le
## sort est chargé à l'arrivée (cf. _finaliser) ; l'objet n'est libéré
## qu'à la fin de l'absorption.
func _lancer_vol(sorcerer: Sorcerer) -> void:
	_attrapee_deja = true
	_sorcier_cible = sorcerer
	_depart = global_position
	set_deferred("monitoring", false)
	# L'objet cesse d'être « vivant » : ébranlement coupé net, onde de
	# chaleur terminée (le vol prend le relais)
	if _ebranlement_tween != null and _ebranlement_tween.is_valid():
		_ebranlement_tween.kill()
	if _onde != null and is_instance_valid(_onde):
		_onde.queue_free()
		_onde = null
	# Sphère LUMINEUSE qui remplace l'objet en vol (enfant : hérite du
	# rétrécissement du parent) — même langage que le rayon des emplacements :
	# halo additive coloré par la famille de l'objet + cœur blanc-brûlant.
	var couleur: Color = WizardPalette.get_attack_family_color(item_attack_type)
	_sphere = _creer_sphere(couleur)
	add_child(_sphere)
	# Taille cible : le sprite de l'objet réduit au diamètre de la sphère
	var sprite := $ObjetAttaqueAnimation as AnimatedSprite2D
	var tex := sprite.sprite_frames.get_frame_texture(sprite.animation, 0)
	var taille_sprite: float = maxf(tex.get_size().x, tex.get_size().y)
	var echelle_finale := VOL_SPHERE_DIAMETRE / maxf(taille_sprite, 1.0)
	# Rétrécissement pendant la première moitié du vol
	var retrecir := create_tween()
	retrecir.tween_property(self, "scale", Vector2.ONE * echelle_finale, VOL_DURATION * 0.5)
	# Fondu enchaîné : l'anim d'origine s'efface, la sphère apparaît
	var fondu := create_tween()
	fondu.set_parallel(true)
	fondu.tween_property(sprite, "modulate:a", 0.0, VOL_DURATION * 0.5)
	fondu.tween_property(_sphere, "modulate:a", 1.0, VOL_DURATION * 0.5)
	# Arc de cloche (cible suivie en live), puis absorption dans l'emplacement
	var vol := create_tween()
	vol.tween_method(_vol_etape, 0.0, 1.0, VOL_DURATION)
	vol.tween_callback(_absorption)

## Une étape du vol : t ∈ [0, 1] le long de la ligne départ → cible
## actuelle, avec un sommet en cloche (sinus) recalculé chaque frame sur
## la position COURANTE de l'emplacement (le sorcier bouge pendant le vol).
func _vol_etape(t: float) -> void:
	var cible := _position_emplacement()
	var ligne := _depart.lerp(cible, t)
	global_position = ligne + Vector2(0, -VOL_ARC_HAUTEUR * sin(PI * t))

## Position actuelle de l'emplacement de destination (suivi en live : le sorcier
## bouge, et peut changer de emplacement sélectionné en cours de vol — la
## sphère rejoint l'emplacement sélectionné à l'arrivée).
func _position_emplacement() -> Vector2:
	if _sorcier_cible == null or not is_instance_valid(_sorcier_cible):
		return _depart
	var sac := _sorcier_cible.get_node_or_null("SacManager") as SacManager
	if sac == null:
		return _sorcier_cible.global_position
	var emplacement := sac.get_emplacement_node(_emplacement_cible(_sorcier_cible))
	if emplacement == null:
		return _sorcier_cible.global_position
	return emplacement.global_position

## Index de l'emplacement de destination : forcé si la livraison vient de la
## machine à sous (donner_a), sinon l'emplacement SÉLECTIONNÉ par le joueur en
## boutique. Un objet porte un ÉLÉMENT (feu/glace/lumière/plante), jamais
## une famille d'énergie : il peut aller dans n'importe lequel des 3 emplacements
## (cf. CONTEXT.md). Si aucun emplacement n'est sélectionné, on retombe sur un
## emplacement par défaut — non pas « la famille de l'objet », mais l'emplacement que
## sa famille d'énergie a l'habitude d'occuper.
func _emplacement_cible(sorcier: Sorcerer) -> int:
	if _emplacement_force >= 0:
		return _emplacement_force
	var emplacement_index: int = sorcier.selected_emplacement
	if emplacement_index == -1:
		match item_attack_family:
			GlobalEnum.AttackFamily.Fossil:
				emplacement_index = 0   # Fossil
			GlobalEnum.AttackFamily.Pure:
				emplacement_index = 1   # Pure
			GlobalEnum.AttackFamily.Tainted:
				emplacement_index = 2   # Tainted
			_:
				emplacement_index = 0
	return emplacement_index

## Arrivée dans l'emplacement : onde radiale d'arrivée (l'anneau jaillit de la
## bouche de l'emplacement dès le début de l'absorption) puis absorption visuelle
## (la sphère fond dans l'emplacement) et chargement du sort.
func _absorption() -> void:
	_lancer_onde_arrivee()
	if _sphere == null or not is_instance_valid(_sphere):
		_finaliser()
		return
	var fondu := create_tween()
	fondu.tween_property(_sphere, "modulate:a", 0.0, VOL_ABSORPTION)
	fondu.tween_callback(_finaliser)

## Onde d'arrivée : anneau radial coloré par la famille de l'objet,
## géré par le SacManager (même langage visuel que le flash de
## sélection). Déclenchée au début de l'absorption — l'instant où la
## sphère touche l'emplacement.
func _lancer_onde_arrivee() -> void:
	if _sorcier_cible == null or not is_instance_valid(_sorcier_cible):
		return
	var sac := _sorcier_cible.get_node_or_null("SacManager") as SacManager
	if sac == null:
		return
	sac.flasher_onde(_emplacement_cible(_sorcier_cible), item_attack_type)

## Chargement du sort dans l'emplacement de destination : emplacement re-déterminé à
## l'arrivée (le joueur peut avoir changé de sélection pendant le vol)
## et tier recalculé sur les sorts ACTUELS du sorcier. Puis libération.
func _finaliser() -> void:
	if _sorcier_cible != null and is_instance_valid(_sorcier_cible):
		var emplacement_index := _emplacement_cible(_sorcier_cible)
		# Tier = nombre d'attaques du même élément que le joueur aura
		# après l'échange (1 → tier I, 2 → tier II, 3 ou plus → tier III).
		# On simule l'ajout de l'objet dans l'emplacement pour que le comptage
		# inclue le nouvel objet lui-même.
		var projected_spells: Dictionary = _sorcier_cible.spells.duplicate(true)
		projected_spells[emplacement_index] = { "attack_type": item_attack_type, "attack_tier": 0 }
		var tier: int = SpellRules.compute_tier(projected_spells, item_attack_type)
		_sorcier_cible.set_attack(emplacement_index, item_attack_type, tier)
		delivre.emit(_sorcier_cible, emplacement_index)
	queue_free()

## Petite sphère lumineuse générée en code (aucun asset) : deux couches
## additives — un HALO coloré (l'élément) et un CŒUR blanc-brûlant —
## sur une texture à fondu doux, même langage que le rayon des emplacements.
## Le conteneur porte l'alpha (fondu du vol et d'absorption) ; les
## couleurs sont posées par couche pour que le cœur reste blanc quelle
## que soit la teinte de l'élément.
## Texture en CACHE STATIQUE : identique pour tous les objets, elle
## n'est générée qu'une fois par partie.
static var _sphere_texture: ImageTexture = null

func _creer_sphere(couleur: Color) -> Node2D:
	if _sphere_texture == null:
		_sphere_texture = _generer_texture_sphere()
	var conteneur := Node2D.new()
	conteneur.modulate.a = 0.0
	var halo := Sprite2D.new()
	halo.name = "Halo"
	halo.texture = _sphere_texture
	halo.modulate = Color(couleur.r, couleur.g, couleur.b, 1.0)
	_halo_additif(halo)
	var coeur := Sprite2D.new()
	coeur.name = "Coeur"
	coeur.texture = _sphere_texture
	coeur.modulate = Color(1.0, 1.0, 1.0, 1.0)
	coeur.scale = Vector2.ONE * 0.55
	_halo_additif(coeur)
	conteneur.add_child(halo)
	conteneur.add_child(coeur)
	conteneur.z_index = 1
	return conteneur


## Blending additif (lueur) sur un sprite d'effet
func _halo_additif(sprite: Sprite2D) -> void:
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	sprite.material = mat


## Génération de la texture de la sphère (pixel par pixel) : fondu doux
## et long — un cœur plein au centre qui s'évanouit en halo.
func _generer_texture_sphere() -> ImageTexture:
	var taille := 24
	var rayon := (taille - 1) * 0.5
	var img := Image.create(taille, taille, false, Image.FORMAT_RGBA8)
	for y in taille:
		for x in taille:
			var d := Vector2(x - rayon, y - rayon).length() / rayon
			var a := clampf((1.0 - d) / 0.5, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


# --- Objet vivant : lévitation, ébranlement, onde de chaleur ---

## Tant que l'objet n'est pas attrapé : lévitation (sinus vertical,
## phase aléatoire) + onde de chaleur périodique. La position vaut
## base + flottement + recul d'ébranlement — les trois effets se
## composent, comme le titre Wezarb vivant.
func _physics_process(delta: float) -> void:
	if _attrapee_deja:
		return
	# Base capturée à la première frame physique : le spawner positionne
	# l'objet (parfois après l'ajout dans l'arbre), la base doit être la
	# position réelle de départ.
	if not _base_initialisee:
		_base_position = position
		_base_initialisee = true
	_temps += delta
	var flottement := Vector2(
		0.0, sin(TAU * _temps / LEVITATION_PERIODE + _phase_levitation) * LEVITATION_AMPLITUDE
	)
	position = _base_position + flottement + _recul
	_maj_onde(delta)


## Repositionne l'objet et RE-CALE sa lévitation sur un nouveau point
## d'ancrage (utilisé par Shophands : téléport au bloc lors de la
## décision, puis re-calage à la position flottante après l'émergence —
## sinon la lévitation ramènerait l'objet à son ANCIENNE base à chaque
## frame physique). Réinitialise le flottement : l'objet repose calme.
func reposer_a(pos: Vector2) -> void:
	position = pos
	_base_position = pos
	_base_initialisee = true
	_temps = 0.0
	_recul = Vector2.ZERO


## Ébranlement « objet poussé » (motif du titre, cf.
## liquid_flow_controller) : poussee rapide opposée au joueur, puis
## retour élastique en oscillations décroissantes vers la base. Un
## nouvel ébranlement remplace le précédent (recul courant conservé).
func _ebranler(sorcier: Sorcerer) -> void:
	var direction := global_position - sorcier.global_position
	if direction.length() < 1.0:
		direction = Vector2.UP
	direction = direction.normalized()
	var poussee := direction * POUSSANCE_DISTANCE
	if _ebranlement_tween != null and _ebranlement_tween.is_valid():
		_ebranlement_tween.kill()
	_ebranlement_tween = create_tween()
	# Poussée rapide depuis le recul courant
	_ebranlement_tween.tween_method(
		func(v: Vector2) -> void: _recul = v,
		_recul, _recul + poussee, POUSSANCE_DUREE
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# Retour élastique : oscillations décroissantes vers la position d'origine
	_ebranlement_tween.tween_method(
		func(v: Vector2) -> void: _recul = v,
		_recul + poussee, Vector2.ZERO, RETOUR_ELASTIQUE_DUREE
	).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## Cycle de l'onde de chaleur : à chaque période, l'anneau s'étend du
## bord de l'objet jusqu'à son rayon maximal en s'estompant, puis se
## tait jusqu'au cycle suivant. Un seul sprite réutilisé.
## DÉSACTIVÉE (ONDE_ACTIVE = false) : aucune création, aucun coût.
func _maj_onde(delta: float) -> void:
	if not ONDE_ACTIVE:
		return
	if _onde == null:
		_onde = _creer_onde()
		add_child(_onde)
	_onde_temps += delta
	if _onde_temps >= ONDE_PERIODE:
		_onde_temps -= ONDE_PERIODE
	var t := _onde_temps / ONDE_DUREE
	if t <= 1.0:
		_onde.visible = true
		var rayon := lerpf(ONDE_RAYON_DEPART, ONDE_RAYON_MAX, t)
		_onde.scale = Vector2.ONE * (rayon * 2.0 / ONDE_TEX_TAILLE)
		_onde.modulate.a = 1.0 - t
	else:
		_onde.visible = false


## Le sprite de l'onde : carré plein recouvert du shader de réfraction
## (le dessin de l'anneau — bande, ondulation, transparence — est
## entièrement fait dans heat_wave.gdshader, qui lit l'écran derrière).
func _creer_onde() -> Sprite2D:
	if _onde_texture == null:
		var img := Image.create(int(ONDE_TEX_TAILLE), int(ONDE_TEX_TAILLE), false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_onde_texture = ImageTexture.create_from_image(img)
	var onde := Sprite2D.new()
	onde.texture = _onde_texture
	var mat := ShaderMaterial.new()
	mat.shader = HEAT_SHADER
	onde.material = mat
	onde.visible = false
	return onde
