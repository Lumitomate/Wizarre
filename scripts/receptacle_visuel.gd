@tool
extends Node2D

## Réceptacle V3 — le cadre visuel qui porte une attaque.
##
## Un cadre dont le centre accueille l'icône de l'attaque et dont les
## 4 pixels d'angle matérialisent les munitions : une texture par couple
## (élément, munitions), exportée par l'artiste (20 PNG).
##
## Composant VISUEL PUR : l'état est poussé de l'extérieur
## (set_munitions / set_attaque) ; aucune logique de rituel ici. Le même
## composant sert au-dessus de la cabine ET dans le sac.
##
## Convention textures (validée avec l'artiste) — dossier
## res://assets/sprites/Sorciers/Sac/ReceptacleV1/ :
##   ReceptacleV1_<Element><Munitions>.png
## avec <Element> ∈ {Feu, Glace, Lumiere, Plante} collé au numéro
## (ex. ReceptacleV1_Glace3), <Munitions> ∈ 0..4.
## L'élément suit l'ATTAQUE portée (préfixe du code : F1 → feu, G2 →
## glace, L3 → lumière, P1 → plante). L'état 0 (marron foncé) est COMMUN
## aux 4 éléments : les fichiers exportés sont octet-pour-octet
## identiques (md5 vérifié) → une seule texture canonique est chargée
## (ReceptacleV1_Feu0). Si un PNG manque, on retombe sur le placeholder
## feu (Atk_Receptacle.png) : la grille de preview révèle immédiatement
## les textures absentes.

const DOSSIER := "res://assets/sprites/Sorciers/Sac/ReceptacleV1/"
const CANONIQUE_ETAT_ZERO := DOSSIER + "ReceptacleV1_Feu0.png"
const FALLBACK := "res://assets/sprites/Magasin/BulleV3/Atk_Receptacle.png"
const NOMS_ELEMENTS := {
	"F": "Feu",
	"G": "Glace",
	"L": "Lumiere",
	"P": "Plante",
}

## Munitions affichées (0..4). 4 = plein : un réceptacle non assigné
## apparaît toujours plein (règle design, cf. ticket #16).
@export_range(0, 4) var munitions: int = 4:
	set(valeur):
		munitions = clampi(valeur, 0, 4)
		_maj_cadre()

## Aperçu type d'attaque portée (GlobalEnum.AttackType) ; -1 = vide.
@export_range(-1, 12) var type_attaque: int = -1:
	set(valeur):
		type_attaque = valeur
		_maj_cadre()
		_maj_icone()

@onready var _cadre: Sprite2D = $Cadre
@onready var _icone: AnimatedSprite2D = $Icone

var _cache_textures: Dictionary = {}

func set_munitions(nouvelles: int) -> void:
	munitions = nouvelles

func set_attaque(nouveau_type: int) -> void:
	type_attaque = nouveau_type

func _ready() -> void:
	_maj_cadre()
	_maj_icone()

## Texture du cadre pour un couple (élément, munitions). L'élément est
## déduit de l'attaque portée ; sans attaque, la variante d'état courant
## reste affichée (les états 0 sont identiques entre éléments).
func _maj_cadre() -> void:
	if _cadre == null:
		return
	var lettre := "F"
	if type_attaque >= 0 and type_attaque < GlobalEnum.AttackType.size():
		lettre = GlobalEnum.AttackType.keys()[type_attaque].left(1)
	_cadre.texture = _texture_pour(lettre, munitions)

func _maj_icone() -> void:
	if _icone == null:
		return
	var nom := SpellIcons.anim_name(type_attaque)
	if nom == "" or not _icone.sprite_frames.has_animation(nom):
		_icone.visible = false
		return
	_icone.animation = nom
	_icone.frame = 0
	_icone.visible = true

func _texture_pour(lettre: String, etat: int) -> Texture2D:
	# État 0 (marron foncé) : commun aux 4 éléments (fichiers identiques,
	# md5 vérifié) → texture canonique unique.
	var nom: String = ("Feu" if etat == 0 else NOMS_ELEMENTS.get(lettre, "Feu"))
	var chemin := "%sReceptacleV1_%s%d.png" % [DOSSIER, nom, etat]
	if ResourceLoader.exists(chemin):
		if not _cache_textures.has(chemin):
			_cache_textures[chemin] = load(chemin)
		return _cache_textures[chemin]
	# Placeholder : la variante feu (état plein) tant que les 20 PNG
	# n'ont pas été exportés — la grille de preview les rend visibles.
	if not _cache_textures.has(FALLBACK):
		_cache_textures[FALLBACK] = load(FALLBACK)
	return _cache_textures[FALLBACK]
