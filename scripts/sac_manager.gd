class_name SacManager extends Node2D

## Sac du sorcier : orchestre les 3 réceptacles (Réceptacle) autonomes qu'il contient.
## Rôle : ORCHESTRATEUR VISUEL uniquement. Il anime la sélection d'un emplacement
## (sortie/refermeture), affiche l'icône du sort chargé et les effets
## (flash, onde), et se synchronise avec l'état du Sorcerer.
##
## Toute la DONNÉE (munitions, sorts, emplacement sélectionné) vit dans le
## Sorcerer, source de vérité. La référence au Sorcerer est INJECTÉE par
## le Sorcerer lui-même (cf. setup(), appelé dans son _ready) — ce script
## ne fait AUCUN get_parent() : la dépendance est explicite et testable.
## Toute la logique de décision (toggle de sélection, fermeture après
## échange, consommation d'énergie) vit aussi dans le Sorcerer ; ce
## script ne fait qu'animer ce que le Sorcerer lui ordonne.

## Sorcier auquel ce sac est rattaché (injecté via setup()). Source de
## vérité : energy_counts, spells, selected_emplacement, frozen.
var sorcerer: Sorcerer = null

@onready var receptacle_coal: Receptacle = $ReceptacleCoal
@onready var receptacle_pure: Receptacle = $ReceptaclePure
@onready var receptacle_tainted: Receptacle = $ReceptacleTainted

## Injection de la référence au Sorcerer : branche les signaux de mise à
## jour (munitions, sorts) et synchronise l'affichage avec l'état actuel.
## Appelé par le Sorcerer dans son _ready, avant load_data().
func setup(sorcier: Sorcerer) -> void:
	sorcerer = sorcier
	if not sorcerer.ammo_changed.is_connected(_on_ammo_changed):
		sorcerer.ammo_changed.connect(_on_ammo_changed)
	if not sorcerer.spell_changed.is_connected(_on_spell_changed):
		sorcerer.spell_changed.connect(_on_spell_changed)
	refresh_all()

## Renvoie le réceptacle d'index `index` (0 = Coal/Fossil, 1 = Pure, 2 = Tainted).
## Utilisé aussi par object_attack.gd pour connaître la position de l'emplacement.
func get_emplacement_node(index: int) -> Receptacle:
	match index:
		0: return receptacle_coal
		1: return receptacle_pure
		2: return receptacle_tainted
	return null

## Munitions d'un emplacement : le Sorcerer émet ammo_changed, le réceptacle se
## met à jour avec la valeur de la source de vérité.
func _on_ammo_changed(emplacement_index: int, _ammo_amount: int) -> void:
	if sorcerer == null or emplacement_index < 0 or emplacement_index >= 3:
		return
	get_emplacement_node(emplacement_index).set_ammo(sorcerer.energy_counts[emplacement_index])

## Sort chargé d'un emplacement : le Sorcerer émet spell_changed, l'icône du
## réceptacle se met à jour (famille + tier).
func _on_spell_changed(emplacement_index: int, spell: Dictionary) -> void:
	if emplacement_index < 0 or emplacement_index >= 3:
		return
	get_emplacement_node(emplacement_index).set_spell(spell)

## Anime la sélection d'un emplacement : ORDRE de la source de vérité (le
## Sorcerer a déjà calculé selected_emplacement). Ce script ne décide rien.
## - selected == -1          → refermeture (anim reverse) de `previous` ;
## - selected != -1          → ouverture (Grow) de `selected` + flash,
##   refermeture de `previous` si ouvert, retour statique des autres.
func apply_selection(selected: int, previous: int) -> void:
	if selected == -1:
		# Refermeture seule (ré-appui sur l'emplacement sorti, ou fermeture
		# après échange en boutique)
		if previous != -1 and previous != selected:
			get_emplacement_node(previous).play_reverse()
		return

	# L'ancien emplacement se referme (reverse) pendant que le nouveau sort
	if previous != -1 and previous != selected:
		get_emplacement_node(previous).play_reverse()

	# Le nouveà l'emplacement sort (16 frames)
	var receptacle := get_emplacement_node(selected)
	receptacle.play_grow()
	# Flash de sélection au-dessus de l'emplacement qui sort — sauf pour le sorcier
	# d'affichage du pause (frozen) : le soulèvement des réceptacles y est
	# décoratif, un flash lumineux au milieu du menu serait du bruit
	if sorcerer == null or not sorcerer.frozen:
		receptacle.flash_select(_emplacement_spell_type(selected))

	# Les emplacements non concernés reviennent à l'affichage statique
	for i in range(3):
		if i != selected and i != previous:
			get_emplacement_node(i).reset_display()

## Type du sort porté par l'emplacement (pour la couleur du flash) :
## lit le sort du Sorcerer, source de vérité (blanc si emplacement vide)
func _emplacement_spell_type(emplacement_index: int) -> int:
	if sorcerer == null or emplacement_index < 0 or emplacement_index >= 3:
		return -1
	var spell: Dictionary = sorcerer.spells[emplacement_index]
	return spell.get("attack_type", -1)

## Synchronise tous les réceptacles avec l'état du Sorcerer (munitions + sorts).
## Appelé par setup() et à l'entrée en boutique (cf. shop_intro_base.gd).
func refresh_all() -> void:
	for i in range(3):
		var receptacle := get_emplacement_node(i)
		if receptacle == null:
			continue
		if sorcerer != null:
			receptacle.set_ammo(sorcerer.energy_counts[i])
			receptacle.set_spell(sorcerer.spells.get(i, {}))
		else:
			receptacle.reset_display()

## Onde d'arrivée d'objet dans l'emplacement `emplacement_index` (délégation au réceptacle).
## Rien pour le sorcier d'affichage du pause (frozen) : décoratif.
func flasher_onde(emplacement_index: int, attack_type: int) -> void:
	if sorcerer != null and sorcerer.frozen:
		return
	if emplacement_index < 0 or emplacement_index >= 3:
		return
	get_emplacement_node(emplacement_index).flasher_onde(attack_type)
