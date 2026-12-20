class_name DesintegrationLumineuse
extends Node2D

## ═══════════════════════════════════════════════════════════════════════
##  DÉSINTÉGRATION LUMINEUSE — une munition ramassée alors que le
##  réceptacle est PLEIN s'évapore en particules de lumière montantes
## ═══════════════════════════════════════════════════════════════════════
##  Références du genre : Dead Cells (objets non ramassables qui se
##  défont en étincelles), Hollow Knight (geo et essence qui éclatent en
##  motes de lumière), Zelda BotW (matériaux absorbés qui montent en
##  poussière lumineuse). Grammaire commune : l'objet reste un instant,
##  se dissout, pendant qu'une gerbe de motes claires s'en détache, monte
##  en ondulant, prend de l'altitude et s'éteint — rendu ADDITIF (la
##  lumière s'ajoute au fond, elle ne le masque pas).
##
##  TIMELINE :
##    t = 0           : une copie du sprite de la munition apparaît à sa
##                      place ; 14 à 20 motes blanches naissent DANS la
##                      silhouette (disque du rayon dessiné de la
##                      munition), chacune avec un halo additif.
##    t = 0.1 → 0.35  : la copie s'efface en montant doucement (elle
##                      « se dématérialise ») ; les motes montent en
##                      ondulant (dérive sinusoïdale horizontale) et
##                      prennent de l'altitude (légère accélération).
##    t ≈ 0.9 s       : toutes les motes se sont éteintes →
##                      auto-suppression du nœud.
##
##  ÉCHELLE : le spawn reçoit l'échelle LOCALE de la munition (l'effet est
##  ajouté au même parent qu'elle, donc hérite des mêmes déformations) —
##  les constantes ci-dessous sont en px « munition », indépendants du
##  zoom du niveau.

## Nombre de motes de lumière : une évaporation délicate, pas un feu
## d'artifice — la munition doit se FONDRE, pas éclater.
const NB_MOTES_MIN := 8
const NB_MOTES_MAX := 12

## La silhouette d'une munition dessinée fait 16 px de diamètre → disque
## de rayon 8 d'où partent les motes.
const RAYON_SILHOUETTE := 8.0

## Montée : vitesse initiale vers le haut + petite accélération (la gerbe
## « prend son envol » au lieu de partir en ligne droite morte).
const VITESSE_MONTEE_MIN := 30.0
const VITESSE_MONTEE_MAX := 70.0
const ACCEL_MONTEE_MIN := 40.0
const ACCEL_MONTEE_MAX := 80.0

## Ondulation horizontale : chaque mote ondule autour de sa trajectoire
## droite (amplitude et cadence propres → gerbe vivante, pas un jet).
const ONDULE_AMPLITUDE_MIN := 2.0
const ONDULE_AMPLITUDE_MAX := 5.0
const ONDULE_CADENCE_MIN := 4.0
const ONDULE_CADENCE_MAX := 7.0

## Vie des motes : le nuage entier s'éteint en moins d'une seconde.
const VIE_MOTE_MIN := 0.4
const VIE_MOTE_MAX := 0.7
## Pop de naissance (alpha passe de 0 à 1 en ce temps).
const POP_NAISSANCE := 0.08

## Halo doux autour de chaque mote (texture 64 px, radial, additif).
## Échelle réduite : le glow d'une mote doit rester plus petit que la
## munition (16 px) — des halos de 30-50 px s'empilant en rendu additif
## formeraient un nuage blanc aveuglant au lieu d'une gerbe délicate.
const HALO_ECHELLE_MIN := 0.08
const HALO_ECHELLE_MAX := 0.15
const HALO_ALPHA := 0.22

## La copie du sprite : reste entière un instant, puis fond en montant.
const COPIE_ATTENTE := 0.08
const COPIE_FONDU := 0.2
const COPIE_MONTEE := 5.0

## Opacité maximale d'une mote (0 = invisible) : plafonne toute la gerbe.
const ALPHA_MAX_MOTE := 0.65

## Auto-suppression une fois la mote la plus longue éteinte.
const DUREE_TOTALE := 0.8

## Légère chaleur du blanc (lumière « claire et chaude », pas néon).
const TEINTE_LUMIERE := Color(1.0, 1.0, 0.92)

static var _texture_halo: GradientTexture2D = null
static var _texture_mote: ImageTexture = null
static var _materiel_additif: CanvasItemMaterial = null

var _motes: Array[Dictionary] = []   # {noeud, halo, depart, v0, accel, onde_ampl, onde_cad, phase, vie}
var _copie: Sprite2D = null
var _age := 0.0


## Spawn la désintégration : parent = conteneur de la munition (la Level,
## comme ImpactExplosion — coordonnées locales valables), centre =
## position locale de la munition, texture = son sprite, echelle = son
## échelle locale (l'effet hérite du même zoom que la munition).
static func spawn(parent: Node, centre: Vector2, texture: Texture2D, echelle: Vector2) -> void:
	var fx := DesintegrationLumineuse.new()
	fx.position = centre
	fx.scale = echelle
	fx._preparer_copie(texture)
	parent.add_child(fx)


func _ready() -> void:
	_creer_motes()


func _process(delta: float) -> void:
	_age += delta
	_animer_copie()
	for mote: Dictionary in _motes:
		_avancer_mote(mote)
	if _age >= DUREE_TOTALE:
		queue_free()


# --- Motes de lumière ----------------------------------------------------

func _creer_motes() -> void:
	var n := randi_range(NB_MOTES_MIN, NB_MOTES_MAX)
	for i in n:
		# Départ uniformément réparti dans le disque de la silhouette.
		var angle := randf() * TAU
		var rayon := RAYON_SILHOUETTE * sqrt(randf())
		var depart := Vector2.from_angle(angle) * rayon
		# Halo derrière la mote.
		var halo := Sprite2D.new()
		halo.name = "Halo%d" % i
		halo.texture = _texture_halo_lumiere()
		halo.material = _materiel_lumiere()
		halo.position = depart
		var echelle_halo := randf_range(HALO_ECHELLE_MIN, HALO_ECHELLE_MAX)
		halo.scale = Vector2(echelle_halo, echelle_halo)
		halo.modulate = TEINTE_LUMIERE
		add_child(halo)
		# Mote : petit point blanc pur, la lumière vient du halo.
		var mote := Sprite2D.new()
		mote.name = "Mote%d" % i
		mote.texture = _texture_point_blanc()
		mote.material = _materiel_lumiere()
		mote.position = depart
		mote.modulate.a = 0.0  # pop de naissance via _avancer_mote
		add_child(mote)
		_motes.append({
			"noeud": mote,
			"halo": halo,
			"depart": depart,
			"v0": randf_range(VITESSE_MONTEE_MIN, VITESSE_MONTEE_MAX),
			"accel": randf_range(ACCEL_MONTEE_MIN, ACCEL_MONTEE_MAX),
			"onde_ampl": randf_range(ONDULE_AMPLITUDE_MIN, ONDULE_AMPLITUDE_MAX),
			"onde_cad": randf_range(ONDULE_CADENCE_MIN, ONDULE_CADENCE_MAX),
			"phase": randf() * TAU,
			"vie": randf_range(VIE_MOTE_MIN, VIE_MOTE_MAX),
		})


## Trajectoire PARAMÉTRIQUE (pas d'intégration) : stable et déterministe.
## x(t) = oscillation autour du départ ; y(t) = montée v0·t + ½a·t².
## Alpha : pop de naissance puis extinction linéaire sur la vie.
func _avancer_mote(mote: Dictionary) -> void:
	var t := _age
	var vie: float = mote["vie"]
	var noeud: Sprite2D = mote["noeud"]
	var halo: Sprite2D = mote["halo"]
	if t >= vie:
		noeud.visible = false
		halo.visible = false
		return
	var depart: Vector2 = mote["depart"]
	var x: float = depart.x + sin(float(mote["phase"]) + float(mote["onde_cad"]) * t) * float(mote["onde_ampl"])
	var y: float = depart.y - (float(mote["v0"]) * t + 0.5 * float(mote["accel"]) * t * t)
	noeud.position = Vector2(x, y)
	halo.position = noeud.position
	var alpha: float = clampf(t / POP_NAISSANCE, 0.0, 1.0) * (1.0 - t / vie)
	# ALPHA_MAX : l'évaporation doit rester discrète — les motes ne
	# dépassent jamais cette opacité.
	noeud.modulate.a = alpha * ALPHA_MAX_MOTE
	halo.modulate.a = HALO_ALPHA * alpha


# --- Copie du sprite (la munition qui se dématérialise) ------------------

func _preparer_copie(texture: Texture2D) -> void:
	_copie = Sprite2D.new()
	_copie.name = "CopieMunition"
	_copie.texture = texture
	_copie.texture_filter = TEXTURE_FILTER_NEAREST
	# Ajoutée dans _process du spawn (avant _ready du nœud) : sera enfant
	# à la première entrée dans l'arbre.
	add_child(_copie)


## La copie reste entière COPIE_ATTENTE, puis fond en montant sur
## COPIE_FONDU : elle « se dématérialise » pendant que les motes s'en
## détachent.
func _animer_copie() -> void:
	if _copie == null:
		return
	if _age <= COPIE_ATTENTE:
		return
	var t := (_age - COPIE_ATTENTE) / COPIE_FONDU
	if t >= 1.0:
		_copie.visible = false
		return
	_copie.modulate.a = 1.0 - t
	_copie.position.y = -COPIE_MONTEE * t


# --- Textures et matériaux (créés une fois, partagés) ---------------------

## Halo radial : blanc au centre, transparent au bord (même patron que
## ImpactExplosion, taille réduite : glow de mote, pas d'explosion).
static func _texture_halo_lumiere() -> GradientTexture2D:
	if _texture_halo == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.3, 0.6, 1.0])
		g.colors = PackedColorArray([
			Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.5),
			Color(1, 1, 1, 0.25), Color(1, 1, 1, 0.0),
		])
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(0.5, 0.0)
		tex.width = 64
		tex.height = 64
		_texture_halo = tex
	return _texture_halo


## Mote = 2×2 pixels blancs purs (le modulate porte la teinte/l'alpha).
static func _texture_point_blanc() -> ImageTexture:
	if _texture_mote == null:
		var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_texture_mote = ImageTexture.create_from_image(img)
	return _texture_mote


## Lumière = rendu additif (la lumière s'ajoute au fond).
static func _materiel_lumiere() -> CanvasItemMaterial:
	if _materiel_additif == null:
		_materiel_additif = CanvasItemMaterial.new()
		_materiel_additif.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _materiel_additif
