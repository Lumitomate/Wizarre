extends Node2D

## Aperçu VISUEL du réceptacle V3 : grille 4 éléments × 5 niveaux de
## munitions. Ouvrir la scène et lancer (F6). Servira à valider les 20
## PNG exportés : chaque case doit montrer le cadre aux couleurs de son
## élément, avec exactement `colonne` pixels d'angle allumés (0 = les
## 4 pixels en marron foncé, aucune autre couleur).
## État 0 (marron foncé) est partagé par les 4 éléments : les quatre
## cases de la colonne 0 montrent la même texture canonique
## (ReceptacleV1_Feu0), cf. receptacle_visuel.gd pour la convention.

const SCENE_RECEPTACLE := preload(
	"res://scenes/entities/players/sac/receptacle/receptacle.tscn")

## Une ligne par élément, avec un type d'attaque représentatif.
const LIGNES := [
	["Feu", GlobalEnum.AttackType.F1],
	["Glace", GlobalEnum.AttackType.G1],
	["Lumiere", GlobalEnum.AttackType.L1],
	["Plante", GlobalEnum.AttackType.P1],
]
const ECHELLE := 3.0
const PAS := 100.0
const ORIGINE := Vector2(120.0, 150.0)


func _ready() -> void:
	for colonne in range(5):
		var etiquette := Label.new()
		etiquette.text = "%d munitions" % colonne
		etiquette.position = ORIGINE + Vector2(colonne * PAS - 24.0, -36.0)
		add_child(etiquette)
	for ligne in LIGNES.size():
		var etiquette := Label.new()
		etiquette.text = str(LIGNES[ligne][0])
		etiquette.position = ORIGINE + Vector2(-86.0, ligne * PAS + 6.0)
		add_child(etiquette)
		for colonne in range(5):
			var receptacle := SCENE_RECEPTACLE.instantiate()
			receptacle.position = ORIGINE + Vector2(colonne * PAS, ligne * PAS)
			receptacle.scale = Vector2(ECHELLE, ECHELLE)
			receptacle.set_attaque(LIGNES[ligne][1])
			receptacle.set_munitions(colonne)
			add_child(receptacle)
	$Label.text = "Aperçu réceptacle V3 — 4 éléments × 5 munitions (état 0 partagé, textures ReceptacleV1)"
