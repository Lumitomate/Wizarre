extends Node
## Test headless du composant ReceptacleVisuel (cadre V3 + icône centrale
## + pixels d'angle de munitions).
## Vérifie :
##  - le réceptacle non assigné apparaît PLEIN (4 munitions par défaut,
##    règle design) ;
##  - set_attaque type l'icône (animation SpellIcons), un type inconnu la
##    cache ;
##  - set_munitions borne entre 0 et 4 et met à jour la texture du cadre ;
##  - l'absence de PNG exporté retombe sur le placeholder feu sans crash ;
##  - la cabine instancie bien le composant (nœud « Receptacle »).
## Lancé : godot --headless res://tests/test_receptacle.tscn

const SCENE_RECEPTACLE := preload(
	"res://scenes/entities/players/sac/receptacle/receptacle_visuel.tscn")
const RECEPTACLE_VISUEL := preload("res://scripts/receptacle_visuel.gd")
const TEXTURE_ETAT_ZERO := preload(
	"res://assets/sprites/Sorciers/Sac/ReceptacleV1/ReceptacleV1_Feu0.png")
const TEXTURE_FEU1 := preload(
	"res://assets/sprites/Sorciers/Sac/ReceptacleV1/ReceptacleV1_Feu1.png")
const TEXTURE_GLACE1 := preload(
	"res://assets/sprites/Sorciers/Sac/ReceptacleV1/ReceptacleV1_Glace1.png")

const SORTS := [
	GlobalEnum.AttackType.F1,
	GlobalEnum.AttackType.G2,
	GlobalEnum.AttackType.L3,
	GlobalEnum.AttackType.P1,
]

var _echecs := 0


func _verifier(cond: bool, libelle: String) -> void:
	if cond:
		print("  OK: " + libelle)
	else:
		print("  ÉCHEC: " + libelle)
		_echecs += 1


func _ready() -> void:
	_test_composant()
	_test_integration_cabine()
	if _echecs == 0:
		print("RESULT: PASS")
		get_tree().quit(0)
	else:
		print("RESULT: FAIL (%d)" % _echecs)
		get_tree().quit(1)


func _test_composant() -> void:
	print("--- ReceptacleVisuel ---")
	var receptacle: RECEPTACLE_VISUEL = SCENE_RECEPTACLE.instantiate()
	add_child(receptacle)

	_verifier(receptacle.munitions == 4,
		"réceptacle non assigné = PLEIN (4 munitions par défaut)")
	_verifier(not (receptacle.get_node("Icone") as AnimatedSprite2D).visible,
		"aucune icône tant qu'aucune attaque n'est assignée")

	for sorte in SORTS:
		receptacle.set_attaque(sorte)
		var icone := receptacle.get_node("Icone") as AnimatedSprite2D
		_verifier(icone.visible,
			"icône visible pour %s" % GlobalEnum.AttackType.keys()[sorte])
		_verifier(icone.animation == SpellIcons.anim_name(sorte),
			"animation d'icône = SpellIcons.anim_name(%d)" % sorte)
	_verifier((receptacle.get_node("Cadre") as Sprite2D).texture != null,
		"le cadre porte une texture de la convention ReceptacleV1")
	_verifier((receptacle.get_node("Icone") as AnimatedSprite2D).z_index \
		> (receptacle.get_node("Cadre") as Sprite2D).z_index,
		"l'icône est dessinée DEVANT le cadre (PNG plein, pas de trou)")

	# Borne des munitions + mise à jour de la texture du cadre.
	receptacle.set_munitions(-3)
	_verifier(receptacle.munitions == 0, "munitions bornées à 0")
	_verifier((receptacle.get_node("Cadre") as Sprite2D).texture
		== TEXTURE_ETAT_ZERO,
		"état 0 : texture canonique partagée (marron foncé)")
	receptacle.set_munitions(9)
	_verifier(receptacle.munitions == 4, "munitions bornées à 4")
	# La texture suit l'élément de l'attaque portée (feu ≠ glace à
	# munitions égales) ; l'état 0 reste partagé dans les deux cas.
	receptacle.set_attaque(GlobalEnum.AttackType.F1)
	receptacle.set_munitions(1)
	_verifier((receptacle.get_node("Cadre") as Sprite2D).texture
		== TEXTURE_FEU1, "munitions 1 + feu → texture feu")
	receptacle.set_attaque(GlobalEnum.AttackType.G2)
	_verifier((receptacle.get_node("Cadre") as Sprite2D).texture
		== TEXTURE_GLACE1, "munitions 1 + glace → texture glace")
	_verifier((receptacle.get_node("Cadre") as Sprite2D).texture
		!= TEXTURE_FEU1, "feu et glace portent des textures différentes")

	receptacle.set_attaque(-1)
	_verifier(not (receptacle.get_node("Icone") as AnimatedSprite2D).visible,
		"set_attaque(-1) cache l'icône")
	receptacle.queue_free()


func _test_integration_cabine() -> void:
	print("--- Cabine instancie le composant ---")
	var cabine: Cabin = load(
		"res://scenes/niveaux/magasin/bubble_cabine.tscn").instantiate()
	add_child(cabine)
	var receptacle := (cabine.get_node_or_null("Receptacle")
		as RECEPTACLE_VISUEL)
	_verifier(receptacle != null,
		"la cabine possède le nœud « Receptacle » (ReceptacleVisuel)")
	if receptacle != null:
		_verifier(not (receptacle.get_node("Icone") as AnimatedSprite2D).visible,
			"icône cachée au repos dans la cabine")
		_verifier(receptacle.visible and receptacle.munitions == 0,
			"le voyageur est visible dès le début, vide (marron foncé)")
	cabine.queue_free()
