class_name HudAmmoBrule
extends Node2D

## ═══════════════════════════════════════════════════════════════════════
##  COMBUSTION D'UNE MUNITION DU HUD — petite gerbe d'étincelles colorées
## ═══════════════════════════════════════════════════════════════════════
##  Quand un sort consomme la munition d'un emplacement, elle ne s'efface pas en
##  fondu : elle « brûle » d'un coup en une vingtaine d'étincelles (1 px,
##  rendu additif) qui giclent puis s'évaporent — version DISCRÈTE des
##  étincelles d'ImpactExplosion : pas de grosses particules dessinées,
##  pas de halo, pas de physique. La munition elle-même disparaît
##  instantanément à t = 0 (cf. _on_munition_consommee dans
##  hud_players_info.gd).
##
##  COULEUR : bref flash blanc à la naissance, puis couleur VIVE de
##  l'élément (nuance centrale de la rampe, saturation renforcée pour
##  bien séparer jaune lumière / bleu glace) tenue jusqu'au fondu final.
##  La rampe est partagée avec le jeu (ImpactExplosion
##  .rampe_pour_type) : une munition de feu brûle en feu, une de glace
##  en glace, etc.
##
##  OPACITÉ : palier — opaque (alpha 1) pendant T_PLATEAU, puis fondu
##  exponentiel rapide. Les étincelles ne clignotent pas, elles durent.
##
##  MOUVEMENT : giclée radiale freinée, puis FLOTTAISON — une poussée
##  vers le haut s'accumule après l'explosion, les étincelles finissent
##  par monter doucement comme des braises.
##
##  Purement décoratif : les étincelles traversent le dessin du
##  réceptacle sans collision. Vit dans le monde physique du HUD
##  (PhysiqueHUD, z 800). S'auto-supprime après DUREE_VIE.

## Vie d'une étincelle (s) : burst bref + montée en flottaison.
const DUREE_VIE := 0.45

## Part de la vie en alpha 1 (palier), avant le fondu final.
const PLATEAU := 0.6

const NB_ETINCELLES_MIN := 14
const NB_ETINCELLES_MAX := 20
const RAYON_DEPART_MIN := 0.5    # px, départ au cœur de la munition
const RAYON_DEPART_MAX := 3.0
const VITESSE_BASE := 55.0       # px/s même au centre
const VITESSE_PAR_PX := 8.0      # px/s ajoutés par px d'excentrance
const FREINAGE := 5.0            # décélération exponentielle (1/s)
const FLOTTAISON := 90.0         # px/s² de poussée vers le haut
const T_FLASH_BLANC := 0.04      # s : blanc → couleur vive
const DECRO_ALPHA := 9.0         # fondu final après le palier
const JITTER := 0.3              # jitter angulaire (radians)

## Texture des étincelles : 1 pixel blanc pur (le modulate porte la
## couleur). Créée une seule fois pour toutes les combustions.
static var _texture_etincelle: ImageTexture = null

var _rampe: Array[Color] = []
var _couleur_vive: Color
var _etincelles: Array[Dictionary] = []
var _age := 0.0


## Spawn la combustion : parent = monde physique du HUD (PhysiqueHUD),
## centre = position LOCALE au monde physique de la munition consommée,
## rampe = couleurs de l'élément de l'attaque (cf.
## ImpactExplosion.rampe_pour_type).
static func spawn(parent: Node, centre: Vector2, rampe: Array[Color]) -> void:
	var fx := HudAmmoBrule.new()
	fx.position = centre
	fx._rampe = rampe
	# Couleur tenue par les étincelles : la nuance VIVE centrale de la
	# rampe, saturation renforcée — sinon les rampes pâles (lumière,
	# glace claire) fondent vers le blanc et jaune/bleu se ressemblent.
	fx._couleur_vive = _saturer(rampe[2])
	parent.add_child(fx)


## Saturation renforcée (1,6×, plafonnée) en gardant teinte et valeur :
## rend les nuances pâles franches sans en changer la teinte. 1,6× :
## la nuance centrale de la glace (62d8ff, s≈0,62) monte à ≈0,99 — jaune
## lumière et bleu glace restent bien distincts au rendu additif.
static func _saturer(c: Color) -> Color:
	return Color.from_hsv(c.h, clampf(c.s * 1.6, 0.0, 1.0), c.v)


func _ready() -> void:
	_creer_etincelles()


func _process(delta: float) -> void:
	_age += delta
	for e: Dictionary in _etincelles:
		var noeud: Sprite2D = e["noeud"]
		e["age"] = e["age"] + delta
		var t: float = e["age"]
		noeud.position += e["vitesse"] * delta
		e["vitesse"] = e["vitesse"] * exp(-FREINAGE * delta)
		# FLOTTAISON : la poussée vers le haut s'accumule frame après
		# frame — après la giclée, les étincelles montent comme des
		# braises.
		e["vitesse"].y -= FLOTTAISON * delta
		# Couleur : flash blanc bref, puis couleur vive de l'élément
		# tenue jusqu'au bout.
		var melange := clampf(t / T_FLASH_BLANC, 0.0, 1.0)
		# Opacité en palier : opaque pendant PLATEAU de la vie, puis
		# fondu exponentiel rapide (les étincelles durent, ne clignotent
		# pas).
		var alpha := 1.0
		var t_fondu := DUREE_VIE * PLATEAU
		if t > t_fondu:
			alpha = exp(-DECRO_ALPHA * (t - t_fondu))
		var couleur := Color.WHITE.lerp(_couleur_vive, melange)
		noeud.modulate = Color(couleur.r, couleur.g, couleur.b, alpha)
		# Vie écoulée : déjà quasi transparente (fondu exponentiel), on
		# coupe net pour ne pas garder des nœuds inutiles en vie.
		if t >= DUREE_VIE:
			noeud.visible = false
	if _age >= DUREE_VIE:
		queue_free()


func _creer_etincelles() -> void:
	var n := randi_range(NB_ETINCELLES_MIN, NB_ETINCELLES_MAX)
	# Directions réparties de façon homogène sur le cercle (offset global
	# aléatoire + léger jitter) : gerbe lisible, pas d'amas.
	var offset := randf() * TAU
	for i in n:
		var dir := Vector2.from_angle(
				offset + TAU * float(i) / float(n) + randf_range(-JITTER, JITTER))
		var depart := (dir * randf_range(RAYON_DEPART_MIN, RAYON_DEPART_MAX)).round()
		var noeud := Sprite2D.new()
		noeud.name = "Etincelle%d" % i
		noeud.texture = _texture_pixel_blanc()
		noeud.texture_filter = TEXTURE_FILTER_NEAREST
		noeud.material = _materiel_lumiere()
		noeud.position = depart
		add_child(noeud)
		_etincelles.append({
			"noeud": noeud,
			"vitesse": dir * (VITESSE_BASE + VITESSE_PAR_PX * depart.length()),
			"age": 0.0,
		})


## Étincelle = 1 pixel blanc pur (le modulate porte la couleur).
static func _texture_pixel_blanc() -> ImageTexture:
	if _texture_etincelle == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_texture_etincelle = ImageTexture.create_from_image(img)
	return _texture_etincelle


## Rendu additif : la lumière des étincelles s'ajoute au fond.
static func _materiel_lumiere() -> CanvasItemMaterial:
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return mat
