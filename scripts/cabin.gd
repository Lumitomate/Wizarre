class_name Cabin extends Node2D

## Cabine du magasin (remplace la bulle de verre, cf. CONTEXT.md). Un
## sorcier s'y enferme ; les réceptacles de ses sorts montent au-dessus
## de la machine, et le power-up de la boutique se transforme en
## réceptacle voyageur porté par la chaîne. Un APPUI fait glisser le
## voyageur au-dessus de l'emplacement choisi, un MAINTIEN le fait
## descendre dedans ; au contact, le sort est installé. Une fois
## consommée, la cabine est inerte.
##
## Le changement de sort est RÉEL : il est appliqué juste avant la
## réouverture des portes (Sorcerer.set_attack). Tout le rituel (charge
## des lumières, explosion, bras) n'en est que la mise en scène.
##
## L'entrée et les murs sont GÉNÉRÉS depuis CollisionShape2D_Interieur :
## la scène ne contient que des repères, on peut donc déplacer la cabine
## entière sans repositionner une foule de nœuds.
##
## Les appuis de boutons sont poussés par appui_bouton() : en jeu depuis
## _process, dans les tests directement (lit_entree = false).
##
## Garder un bouton d'attaque appuyé (ou le mash, appuis rapprochés)
## ACCÉLÈRE le rituel : fermeture de la porte, montée des réceptacles,
## explosion, repli et réouverture (facteur BOOST_RITUEL, lissé pour
## éviter les à-coups). SEULS les déplacements du réceptacle voyageur
## (glissement et descente) n'en font pas partie : ils sont le signal
## du joueur et avancent toujours à vitesse normale.
##
## Une cabine peut être VERROUILLÉE (verrouillee, ex. l'épreuve des
## plaques de pression du magasin reflex) : portes fermées, entrée et
## murs bloqués, jusqu'à l'appel de ouvrir() — alors les portes s'ouvrent
## tout de suite et restent ouvertes jusqu'à ce qu'un sorcier entre.

signal sort_installe(sorcier: Sorcerer, emplacement_index: int, attack_type: int, attack_tier: int)
## Émis dès qu'un sorcier est enfermé (début du rituel) — pas à la fin
## de l'installation : l'hôte (magasin classique) s'en sert pour sceller
## les autres cabines AU MOMENT DU CHOIX, l'équivalent cabine de l'ancien
## contact bulle. Les magasins qui referment leur sortie pendant un
## rituel s'en servent aussi pour la FERMER.
signal sorcier_entre(sorcier: Sorcerer)
## Émis quand le rituel est fini ET que le sorcier a physiquement
## ressorti (la cabine redevient libre) : les magasins qui referment
## leur sortie pendant un rituel la ROUVRENT à cet instant.
signal sorcier_sorti(sorcier: Sorcerer)

enum Etat { ACTIVE, OCCUPIED, CONFIRMING, INSTALLING, RETRACTING, DONE, INERT }

const ReceptacleVisuel := preload("res://scripts/receptacle_visuel.gd")
const RECEPTACLE_VISUEL_SCENE := preload(
	"res://scenes/entities/players/sac/receptacle/receptacle_visuel.tscn")

## La ligne d'encastrément est le repère LigneMachine (Marker2D placé
## dans l'éditeur) : tout ce que les réceptacles dessinent SOUS le
## repère est effacé par le shader — ils s'enfoncent visuellement dans
## la machine en redescendant et en émergent en montant. DÉPLACE LE
## REPÈRE À LA SOURIS pour régler la hauteur.
## Pause du NOUVEAU réceptacle à la place montée (s) — au niveau de la
## ligne, bien visible — avant de s'enfoncer totalement dans la machine
## (pendant la pause frame 8 du retrait). RÉGLABLE DANS L'INSPECTOR.
@export var pause_sur_emplacement := 5.0
## Durée de CHAQUE phase de la chorégraphie de retrait (s) : l'anim
## (24 frames) est redistribuée sur cette durée. RÉGLABLE DANS
## L'INSPECTOR.
@export var duree_retrait := 0.7
## Centre vertical du réceptacle DESSINÉ dans chaque frame de l'anim de
## retrait (0..23, en pixels de la texture 17x33) — le réceptacle réel
## suit ce dessin frame par frame pendant la remontée (il « reste dans
## le rectangle »). Mesuré sur les PNG.
const CENTRES_RETRAIT: Array[float] = [
	20.0, 19.5, 19.0, 18.5, 18.0, 17.0, 16.0, 16.0, 15.0, 14.0,
	14.5, 14.5, 14.5, 14.5, 14.5, 13.0, 11.5, 10.5, 9.5, 8.5,
	7.5, 7.5, 7.5, 7.5,
]
## Centre vertical de la texture de l'anim (33 px / 2).
const CENTRE_FRAME_RETRAIT := 16.5
## L'emplacement pour lequel l'artiste a calé l'anim de retrait (le
## tainted) : les autres se décalent horizontalement par rapport à lui.
const EMPLACEMENT_RETRAIT_REFERENCE := 2
## La position de l'anim de retrait posée dans l'éditeur (le calage de
## l'artiste pour l'emplacement de référence), capturée au démarrage.
var _position_retrait_reference := Vector2.ZERO
## Décalage entre le centre du sprite « retrait » (17x33) et le centre
## du réceptacle qu'il recouvre : aligne le réceptacle dessiné dans
## l'anim sur le réceptacle réel de l'emplacement occupé. RÉGLABLE DANS
## L'INSPECTOR.
@export var offset_retrait := Vector2(0.0, -3.5)
## Montée des réceptacles à l'entrée (comme les tubes de l'ancienne
## cabine) : ils apparaissent d'autant plus bas SOUS leur position
## d'éditeur et montent vers le haut jusqu'à l'atteindre.
const SORTIE_RECEPTACLES := 25.0

## Durée du glissement des réceptacles qui sortent (et qui se replient) à
## l'entrée / à la sortie du sorcier.
const DUREE_SORTIE_RECEPTACLES := 0.5
## Très léger décalage entre le départ des réceptacles, de la gauche vers la
## droite (Fossil, puis energy, puis tainted).
const DECALAGE_RECEPTACLES := 0.08
## Épaisseur des murs physiques générés autour de l'intérieur (local).
const EPAISSEUR_MURS := 6.0
## Le seuil de détection est le rectangle intérieur réduit de ce facteur :
## le sorcier est ainsi bien à l'intérieur quand les murs se ferment.
const FACTEUR_SEUIL := 0.4
## z_index de la machine pendant un rituel : elle passe DEVANT le
## sorcier, qui disparaît à l'intérieur. La chaîne et le réceptacle
## vitrine sont dessinés au-dessus d'elle ; à la fin du rituel, la
## machine retrouve son z_index de base.
const Z_PORTE_DEVANT := 5
## Temps mort de fermeture de la cabine (s) : la machine passe devant le
## sorcier et « claque ». La machine V3 n'a pas d'animation de porte —
## la durée est accélérable par le boost comme l'ancienne animation.
const DUREE_FERMETURE := 0.35
## Durée du glissement horizontal du réceptacle voyageur le long de la
## chaîne (s) — vitesse fixe : le déplacement suit le bouton du joueur,
## pas le boost. RÉGLABLE DANS L'INSPECTOR.
@export var duree_glissement: float = 0.4
## Distance en px parcourue visuellement par le motif de la chaîne pour
## une boucle complète de son animation (mesuré sur les PNG : 1 px par
## frame × 4 frames). Sert à caler la vitesse de la chaîne sur celle du
## voyageur. RÉGLABLE DANS L'INSPECTOR.
@export var pixels_chaine_par_boucle := 4.0
## Temps pendant lequel les réceptacles RESTENT à leur place (s) après
## l'installation, avant de replonger dans la machine — la redescente se
## fait comme s'ils rentraient dedans. RÉGLABLE DANS L'INSPECTOR.
@export var delai_avant_repli := 0.2
## Arrêt marqué au-dessus de l'emplacement (s) quand la jauge s'est
## remplie pendant le glissement : le voyageur se pose, marque un temps
## d'arrêt, PUIS descend derrière la machine — comme les tuyaux de
## l'ancienne cabine. RÉGLABLE DANS L'INSPECTOR.
@export var arret_sur_emplacement := 0.5
## Durée de la descente en maintien (s), de la chaîne à l'emplacement —
## c'est le signal du joueur : JAMAIS accélérée par le boost. RÉGLABLE
## DANS L'INSPECTOR.
@export var duree_descente: float = 0.7
## Réduction totale de la largeur de l'espace de jeu (px), répartie sur
## les deux côtés (1 px par mur latéral quand vaut 2).
const RETRAIT_HORIZONTAL := 2.0
## Réduction totale de la hauteur de l'espace de jeu (px), répartie entre
## le plafond et le sol.
const RETRAIT_VERTICAL := 2.0
## Durée du fondu (s) des icônes du panneau : fade in à l'apparition,
## fade out à la disparition.
const FADE_ICONES := 0.2
## Facteur d'accélération du rituel quand un bouton d'attaque est tenu
## appuyé ou mashé (cf. en-tête de classe).
const BOOST_RITUEL := 1.5
## Fraction de la charge sur laquelle la lumière monte en opacité (la
## montée en luminosité est progressive sur le début du remplissage).
const FONDU_LUMIERE := 0.18
## Durée (s) pendant laquelle un appui isolé compte encore comme un mash
## actif (le bouton peut être relâché entre deux taps).
const FENETRE_MASH := 0.35
## Vitesse (unités/s) de montée/descente du facteur d'accélération, pour
## éviter les à-coups quand le boost s'active ou se relâche.
const VITESSE_BOOST := 8.0

@onready var _receptacles: Array[ReceptacleVisuel] = [$"Receptacle Fossil", $"Receptacle energy", $"Receptacle tainted"]
@onready var _porte: AnimatedSprite2D = $AnimatedSprite2D_porte
@onready var _chaine: AnimatedSprite2D = $AnimatedSprite2D_chaine
## Les repères posés par l'artiste : marker 1 = le parking du voyageur
## sur le rail, marker 2 = la hauteur de survol au-dessus des
## emplacements (son Y ; le X vient de chaque réceptacle d'emplacement).
@onready var _marker_parking: Marker2D = $Marker2D1
@onready var _marker_survol: Marker2D = $Marker2D2
@onready var _box: AnimatedSprite2D = $AnimatedSprite2D_box
@onready var _ligne_machine: Marker2D = $LigneMachine
@onready var _retrait: AnimatedSprite2D = $AnimatedSprite2D_retrait
## Repères de placement (inertes) et zone de détection, séparés des
## sprites : la racine est un simple Node2D, aucun repère n'est une zone.
@onready var _interieur: CollisionShape2D = $Reperes/CollisionShape2D_Interieur
@onready var _zone_entree: Area2D = $ZoneEntree
@onready var _murs_racine: Node2D = $Murs
@onready var _explosion: AnimatedSprite2D = $AnimatedSprite2D_explosion
## Le réceptacle VOYAGEUR : cadre V3 + icône au centre, porté par la
## chaîne (composant visuel pur, cf. receptacle_visuel.gd). Il apparaît
## après l'explosion, se déplace aux boutons, et s'installe au contact.
@onready var _receptacle: ReceptacleVisuel = $Receptacle
@onready var _boutons_lumiere: Array[AnimatedSprite2D] = [
	$"BoutonsLumiere/BoutonLumiere_fossil",
	$"BoutonsLumiere/BoutonLumiere_energy",
	$"BoutonsLumiere/BoutonLumiere_tainted",
]
@onready var _icones_panneau: Array[AnimatedSprite2D] = [
	$"BoutonsLumiere/BoutonLumiere_fossil/Icone",
	$"BoutonsLumiere/BoutonLumiere_energy/Icone",
	$"BoutonsLumiere/BoutonLumiere_tainted/Icone",
]
## État courant (observable par les tests et l'hôte).
var etat: Etat = Etat.ACTIVE
## Sorcier enfermé (null sinon).
var sorcier: Sorcerer = null
## Power-up posé dans la cabine (null quand la cabine est inerte).
var objet: AttackObject = null
## Lecture manette/clavier active : faux dans les tests, qui poussent les
## appuis via appui_bouton().
var lit_entree: bool = true
## Cabine fermée de base (ex. épreuve des plaques de pression) : porte
## fermée, entrée refusée et murs bloqués jusqu'à ouvrir(). Faux par
## défaut : les cabines du magasin intro restent ouvertes tant qu'un
## sorcier n'est pas entré. Posée aussi par sceller() (magasin classique :
## une seule cabine par visite) — là, la fermeture est ANIMÉE.
var verrouillee := false

var _appuye: Array[bool] = [false, false, false]
## Facteur d'accélération courant (1.0 = vitesse normale), lissé vers sa
## cible (BOOST_RITUEL si bouton tenu ou mash récent, sinon 1.0).
var _vitesse := 1.0
## Temps restant (s) de la fenêtre de mash (rafraîchi à chaque appui).
var _mash := 0.0
## Nombre de frames VISIBLES de la lumière (on retire la frame 0, vide).
var _nb_frames_lumiere := 6
## Charge (0..1) de la jauge de chaque bouton : le MAINTIEN la remplit,
## le relâchement la vide — quand elle est pleine, le réceptacle descend
## (cf. _avancer_charge). Restauré de l'ancienne cabine.
var _charge: Array[float] = [0.0, 0.0, 0.0]
## Durée (s) du remplissage complet d'une jauge.
var _duree_charge := 1.0
## Jauge pleine mais glissement pas encore arrivé : la descente part
## dès l'arrivée au-dessus de l'emplacement.
var _confirmation_en_attente := false
var _emplacement_en_attente := -1
## Un repli des réceptacles est en cours : TOUTE réouverture de la
## porte attend qu'il soit terminé (les réceptacles redescendent
## toujours AVANT que la porte ne se rouvre).
var _repli_en_cours := false
## L'emplacement dont le réceptacle est en cours de retrait/garé sur la
## chaîne (-1 = aucun). C'est le NŒUD RÉEL qui rejoint la chaîne (il
## « reste dans le rectangle » de l'anim) — plus de doublon.
var _emplacement_gare := -1
## Les réceptacles garés DÉFINITIVEMENT sur la chaîne : une copie de
## chaque ancien réceptacle remplacé, posée à plat — ils y restent (le
## cimetière des remplacements).
var _garés_permanents: Array[Node2D] = []
## Phase de la chorégraphie de retrait : 0 = inactive, 1 = enfoncement
## (anim en sens inverse), 2 = remontée (anim en avant).
var _phase_retrait := 0
## Vrai pendant le gel de l'anim (stop + repositionnement de frame) :
## le suivi et le gestionnaire de frame ne réagissent pas (sinon la
## pause se re-déclenche et recurse à l'infini).
var _fige_retrait := false

var _emplacement_choisi := -1
var _type_choisi := -1
var _tier_choisi := 0

var _z_porte_base := 0
## La cabine est refermée : les réceptacles sortent, le choix de
## l'emplacement devient possible.
var _cabine_fermee := false
var _frame_sac_cache := 0
## Tweens de fondu en cours, par icône (pour tuer un fondu précédent).
var _tweens_icones: Dictionary = {}
var _positions_receptacles: Array[Vector2] = []
## Tweens de glissement des réceptacles en cours (suivis pour appliquer le
## boost d'accélération ; nettoyés à chaque (re)lancement).
var _tweens_receptacles: Array[Tween] = []
var _murs: Array[StaticBody2D] = []
## Le réceptacle voyageur est-il apparu (explosion passée) ? Tant qu'il
## n'est pas actif, les appuis de boutons ne font rien.
var _voyageur_actif := false
## Chorégraphie en cours (glissement / descente du voyageur).
var _choregraphie: Choregraphie = Choregraphie.AUCUNE
var _tween_chore: Tween = null
## L'emplacement au-dessus duquel le voyageur se trouve.
var _emplacement_sur_chaine := -1
## Le transport initial (marker 1 → marker 2) est-il en cours ?
var _transport_initial := false
## La position sur la chaîne, mémorisée au départ de la descente (le
## relâchement y fait remonter brusquement le voyageur).
var _position_sur_chaine := Vector2.ZERO


var _position_initiale_voyageur := Vector2.ZERO


func _ready() -> void:
	for p in _receptacles:
		_positions_receptacles.append(p.position)
	_position_initiale_voyageur = _receptacle.position
	_position_retrait_reference = _retrait.position
	_z_porte_base = _porte.z_index
	_frame_sac_cache = maxi(
		_porte.sprite_frames.get_frame_count(_porte.animation) - 2, 1)
	_nb_frames_lumiere = maxi(
		_boutons_lumiere[0].sprite_frames.get_frame_count(_boutons_lumiere[0].animation) - 1, 1)
	_duree_charge = _duree_lumiere()
	# Les 3 lumières commencent sur la frame VIDE (aucune allumée au
	# repos, cf. SpriteFrames : frame 0 = texture nulle).
	for lumiere in _boutons_lumiere:
		lumiere.frame = 0
		lumiere.frame_progress = 0.0
	_initialiser_detection()
	_creer_murs()
	if verrouillee:
		_appliquer_fermee()
	_explosion.visible = false
	_appliquer_ligne_encastrement()
	# Repos : la box est déployée (dernière frame) et immobile — elle ne
	# s'anime qu'AVEC la porte (ouverture/fermeture), en sens opposé.
	_box.stop()
	_box.frame = _box.sprite_frames.get_frame_count(_box.animation) - 1
	# État de repos du réceptacle vitrine : pas encore d'attaque portée →
	# icône cachée et pixels marron foncé (règle design, ticket #16) ;
	# il passera « plein » quand l'attaque apparaît après l'explosion.
	# Le voyageur est visible DÈS LE DÉBUT à sa place initiale : vide
	# (pixels marron foncé, pas encore d'attaque) — l'explosion y fera
	# apparaître l'icône et ses pixels passeront au plein.
	_receptacle.set_attaque(-1)
	_receptacle.set_munitions(0)
	_receptacle.visible = true
	for receptacle in _receptacles:
		receptacle.visible = false
	_masquer_icones_panneau()
	child_entered_tree.connect(_on_enfant)
	_explosion.animation_finished.connect(_on_explosion_finie)
	_zone_entree.body_entered.connect(_on_body_entered)
	_zone_entree.body_exited.connect(_on_body_exited)


func _process(delta: float) -> void:
	match etat:
		Etat.OCCUPIED:
			_lire_entree()
			_avancer_charge(delta)
			_maj_ligne_encastrement()
			# L'objet posé disparaît à la frame 3 de l'explosion.
			if _explosion.visible and objet != null \
					and is_instance_valid(objet) and objet.visible \
					and _explosion.frame >= 3:
				objet.visible = false
			_maj_sac()
			_actualiser_vitesse(delta)
		Etat.CONFIRMING, Etat.INSTALLING, Etat.RETRACTING, Etat.DONE:
			# L'entrée continue d'être lue après le choix : tenir ou masher
			# un bouton accélère le reste du rituel.
			_lire_entree()
			_actualiser_vitesse(delta)
			_maj_ligne_encastrement()


func ouvrir() -> void:
	if not verrouillee:
		return
	verrouillee = false
	_desactiver_murs()
	_zone_entree.monitoring = true
	_ouvrir_cabine()


## MODE TEST : remet la cabine en service pour un nouveau rituel —
## l'ancien objet est libéré, un NOUVEAU est tiré (type aléatoire) et
## l'état repasse à ACTIVE. Utilisée par le mode test retrait du magasin
## intro (mode_test_retrait) pour enchaîner les remplacements.
func rearmer(_sorcier_sorti: Sorcerer = null) -> void:
	if objet != null and is_instance_valid(objet):
		objet.queue_free()
	objet = null
	var spawner := get_node_or_null("SpawnerObjet")
	if spawner != null:
		spawner.chosen_object_type = -1
		spawner.spawn_object()
	etat = Etat.ACTIVE
	_zone_entree.monitoring = true
	_reinitialiser_emplacement_gare()


## Scelle la cabine pour toute la visite (règle « un seul objet par
## visite » du magasin classique) : l'entrée est bloquée (murs +
## détection coupée) et la porte SE FERME AVEC SON ANIMATION — feedback
## visible pour le joueur, la cabine est morte. L'objet restant
## s'affiche devant la porte fermée : on voit toujours quel choix a été
## écarté. Il reste non attrapable (jamais capturable dans une cabine).
## Sans effet sur une cabine occupée (un rituel en cours se termine
## normalement) ou déjà scellée.
func sceller() -> void:
	if etat != Etat.ACTIVE or verrouillee:
		return
	verrouillee = true
	_zone_entree.monitoring = false
	_activer_murs()
	_fermer_cabine()


## Le sorcier entre : la cabine se verrouille autour de lui et démarre le
## rituel de choix. Appelée par la détection physique.
func entrer(s: Sorcerer) -> void:
	if verrouillee or etat != Etat.ACTIVE or s == null:
		return
	if objet == null or not is_instance_valid(objet):
		return
	sorcier = s
	sorcier.cabin_lock = true
	_reinitialiser_vitesse()
	# Sécurité : le réceptacle garé du rituel précédent est réinitialisé.
	_reinitialiser_emplacement_gare()
	# Un emplacement levé à l'entrée (sélection pour attraper un objet) doit être
	# rabattu : le sac va être masqué pendant le rituel, et à sa
	# réapparition aucun emplacement ne doit rester levé (cf. test
	# test_emplacement_leve_sortie_shop). Le sac est caché dès la fermeture de la
	# porte : la refermeture passe inaperçue.
	sorcier.fermer_emplacement_selectionne()
	etat = Etat.OCCUPIED
	_cabine_fermee = false
	# La porte passe devant le sorcier tant qu'il est enfermé.
	_porte.z_index = Z_PORTE_DEVANT
	_activer_murs()
	_fermer_cabine()
	# L'hôte (magasin classique) scelle les autres cabines dès CE moment
	# (l'équivalent du contact qui cassait la première bulle de verre).
	sorcier_entre.emit(s)


## Appui/relâchement d'un bouton d'attaque (0/1/2). En jeu, _process lit
## PlayerInput et le pousse ici ; les tests l'appellent directement.
## Chaque bord montant rafraîchit la fenêtre de mash (boost du rituel),
## quel que soit l'état ; la CHARGE elle-même ne s'ouvre qu'une fois la
## porte fermée (et les réceptacles sortis).
func appui_bouton(emplacement: int, enfonce: bool) -> void:
	if emplacement < 0 or emplacement >= 3:
		return
	var bord_montant := enfonce and not _appuye[emplacement]
	_appuye[emplacement] = enfonce
	if bord_montant:
		_mash = FENETRE_MASH
	if not _voyageur_actif:
		return
	if bord_montant and _voyageur_actif \
			and _choregraphie != Choregraphie.DESCENTE \
			and _choregraphie != Choregraphie.RETRAIT:
		_lancer_glissement(emplacement)


func est_inerte() -> bool:
	# Une cabine scellée est inerte même avec son objet conservé
	# (l'objet reste affiché devant la porte fermée, non attrapable).
	return verrouillee or objet == null or not is_instance_valid(objet)


## Vrai tant qu'un sorcier occupe la cabine, de son entrée jusqu'à ce
## qu'il soit ressorti (les états ACTIVE et INERT sont libres).
func est_occupee() -> bool:
	return etat != Etat.ACTIVE and etat != Etat.INERT


# --- Détection, murs, portes ---

## État « fermée de base » d'une cabine verrouillée : porte fermée (dernière
## frame de l'anim, ombre sur la première), détection d'entrée coupée et
## murs actifs (la porte n'a pas de collision propre : ce sont eux qui
## bloquent physiquement l'entrée tant que ouvrir() n'est pas appelé).
func _appliquer_fermee() -> void:
	_porte.stop()
	_porte.frame = _porte.sprite_frames.get_frame_count(_porte.animation) - 1
	_box.stop()
	_box.frame = 0
	_zone_entree.monitoring = false
	_activer_murs()


func _initialiser_detection() -> void:
	var rect := _interieur.shape as RectangleShape2D
	if rect == null:
		push_error("Cabin: CollisionShape2D_Interieur doit porter un RectangleShape2D")
		return
	var seuil := CollisionShape2D.new()
	var forme := RectangleShape2D.new()
	forme.size = rect.size * FACTEUR_SEUIL
	seuil.shape = forme
	seuil.position = _interieur.position
	_zone_entree.add_child(seuil)
	_zone_entree.collision_mask = 1
	_zone_entree.monitoring = true


func _creer_murs() -> void:
	var rect := _interieur.shape as RectangleShape2D
	if rect == null:
		return
	# Demi-dimensions de l'espace de jeu. La largeur est réduite de
	# RETRAIT_HORIZONTAL, réparti sur les deux côtés.
	var hx := rect.size.x * 0.5 - RETRAIT_HORIZONTAL * 0.5
	var hy := rect.size.y * 0.5 - RETRAIT_VERTICAL * 0.5
	var centre := _interieur.position
	var t := EPAISSEUR_MURS
	var specs := [
		[Vector2(2.0 * hx + 2.0 * t, t), centre + Vector2(0.0, -hy - t * 0.5)],
		[Vector2(2.0 * hx + 2.0 * t, t), centre + Vector2(0.0, hy + t * 0.5)],
		[Vector2(t, 2.0 * hy + 2.0 * t), centre + Vector2(-hx - t * 0.5, 0.0)],
		[Vector2(t, 2.0 * hy + 2.0 * t), centre + Vector2(hx + t * 0.5, 0.0)],
	]
	for spec in specs:
		var corps := StaticBody2D.new()
		corps.collision_layer = 1
		corps.collision_mask = 0
		var cs := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.size = spec[0]
		cs.shape = rs
		cs.position = spec[1]
		cs.disabled = true
		corps.add_child(cs)
		_murs_racine.add_child(corps)
		_murs.append(corps)


func _activer_murs() -> void:
	for corps in _murs:
		(corps.get_child(0) as CollisionShape2D).set_deferred("disabled", false)


func _desactiver_murs() -> void:
	for corps in _murs:
		(corps.get_child(0) as CollisionShape2D).set_deferred("disabled", true)


## La porte a fini de se fermer : les réceptacles sortent et le panneau
## Referme la cabine : la porte s'anime (fermeture) devant le sorcier,
## qui reste visible derrière la vitre ; à la fin de l'animation, la
## charge des lumières s'ouvre. Le boost accélère l'animation comme le
## reste du rituel.
func _fermer_cabine() -> void:
	_porte.play(&"default")
	_box.play_backwards(&"default")
	await _porte.animation_finished
	if etat != Etat.OCCUPIED:
		return
	_afficher_icones_panneau()
	var montee := _sortir_receptacles()
	if montee != null:
		_tweens_receptacles = [montee]
		await montee.finished
	if etat != Etat.OCCUPIED:
		return
	# L'objet se transforme : l'explosion révèle le réceptacle voyageur
	# (cf. _on_explosion_finie, branchée sur animation_finished).
	_explosion.frame = 0
	_explosion.visible = true
	_explosion.play(&"default")


func _ouvrir_cabine() -> void:
	# Les réceptacles redescendent TOUJOURS avant que la porte ne se
	# rouvre — y compris quand l'ouverture vient de l'extérieur
	# (magasins, plaques de pression).
	if _repli_en_cours:
		await _tweens_receptacles[0].finished
	_porte.play_backwards(&"default")
	_box.play(&"default")


# --- Réceptacles, icônes ---

## --- Chorégraphie du réceptacle voyageur ---
## Le réceptacle apporté par la chaîne : un appui le fait GLISSER le
## long du rail au-dessus de l'emplacement choisi, un MAINTIEN le fait
## DESCENDRE vers lui, relâcher le fait remonter brusquement. Ces
## déplacements sont le signal du joueur : JAMAIS accélérés par le boost.

enum Choregraphie { AUCUNE, GLISSEMENT, DESCENTE, RETRAIT }


func _arreter_choregraphie() -> void:
	if _tween_chore != null and _tween_chore.is_valid():
		_tween_chore.kill()
	_tween_chore = null
	_choregraphie = Choregraphie.AUCUNE
	_chaine.speed_scale = 1.0
	_chaine.pause()


## Fait glisser le voyageur le long du rail jusqu'au-dessus de
## `emplacement` ; la chaîne s'anime dans le sens du déplacement.
func _lancer_glissement(emplacement: int) -> void:
	# Hauteur de survol : le Y du marker 2 ; le X vient de l'emplacement.
	_lancer_transport(Vector2(_receptacles[emplacement].position.x,
		_marker_survol.position.y), emplacement)


func _lancer_transport(cible: Vector2, emplacement: int) -> void:
	_arreter_choregraphie()
	_emplacement_sur_chaine = emplacement
	if _receptacle.position.distance_squared_to(cible) < 0.01:
		_transport_termine()
		return
	_choregraphie = Choregraphie.GLISSEMENT
	# Mouvement EN L : d'abord l'axe vertical (jusqu'à la hauteur de la
	# cible), puis l'axe horizontal — l'angle droit reste visible quel
	# que soit le point de départ.
	var dxy := cible - _receptacle.position
	var longueur := dxy.length()
	# Vitesse constante sur tout le trajet : la chaîne peut s'y caler.
	var vitesse_voyageur := longueur / duree_glissement
	# Sens du motif : celui du déplacement horizontal ; sans déplacement
	# horizontal (montée pure), le motif va à gauche (sens du roulage
	# qui suit vers le marker 2).
	var sens_gauche := true if dxy.x == 0.0 else dxy.x < 0.0
	_tween_chore = create_tween()
	var chaine_lancee := false
	# Jambe verticale (la montée) : la chaîne s'anime aussi — c'est son
	# mécanisme qui soulève le voyageur.
	if absf(dxy.y) > 0.01:
		_tween_chore.tween_callback(_demarrer_chaine.bind(
			sens_gauche, vitesse_voyageur))
		chaine_lancee = true
		_tween_chore.tween_property(_receptacle, "position:y", cible.y,
			duree_glissement * absf(dxy.y) / longueur)
	# Jambe horizontale : la chaîne défile dans le MÊME sens que le
	# voyageur, à sa vitesse exacte (play = motif vers la gauche).
	if absf(dxy.x) > 0.01:
		if not chaine_lancee:
			_tween_chore.tween_callback(_demarrer_chaine.bind(
				sens_gauche, vitesse_voyageur))
		_tween_chore.tween_property(_receptacle, "position:x", cible.x,
			duree_glissement * absf(dxy.x) / longueur)
	_tween_chore.finished.connect(_transport_termine, CONNECT_ONE_SHOT)


## Démarre la chaîne dans le sens du voyageur et à sa vitesse exacte :
## le motif des frames avance de `pixels_chaine_par_boucle` px par
## boucle, on ajuste donc `speed_scale` pour que le défilement du motif
## (en px/s, à l'échelle du nœud) égale la vitesse du voyageur.
func _demarrer_chaine(vers_la_gauche: bool, vitesse_voyageur: float) -> void:
	var frames := _chaine.sprite_frames
	var vitesse_chaine := pixels_chaine_par_boucle \
		* frames.get_animation_speed(&"default") \
		/ frames.get_frame_count(&"default") * _chaine.scale.x
	_chaine.speed_scale = vitesse_voyageur / maxf(vitesse_chaine, 0.01)
	if vers_la_gauche:
		_chaine.play(&"default")
	else:
		_chaine.play_backwards(&"default")


## Arrivé au-dessus de l'emplacement : la chaîne s'arrête, et si le
## bouton est encore tenu, la descente commence.
func _transport_termine() -> void:
	_tween_chore = null
	_chaine.pause()
	if _choregraphie != Choregraphie.GLISSEMENT:
		return
	_choregraphie = Choregraphie.AUCUNE
	if _transport_initial:
		# Première jambe faite (marker 1) : deuxième jambe jusqu'au
		# marker 2, où le voyageur attend les boutons.
		_transport_initial = false
		_lancer_transport(_marker_survol.position, -1)
		return
	# Une jauge s'est remplie pendant le glissement : le voyageur arrive,
	# MARQUE UN ARRÊT au-dessus de l'emplacement, puis descend (comme
	# les tuyaux de l'ancienne cabine). Emplacement occupé : c'est la
	# chorégraphie de retrait qui prend le relais.
	if _confirmation_en_attente \
			and _emplacement_en_attente == _emplacement_sur_chaine \
			and _charge[_emplacement_sur_chaine] >= 1.0:
		_confirmation_en_attente = false
		_emplacement_en_attente = -1
		if _receptacles[_emplacement_sur_chaine].visible:
			_lancer_retrait(_emplacement_sur_chaine)
			return
		_tween_chore = create_tween()
		_tween_chore.tween_interval(arret_sur_emplacement)
		_tween_chore.tween_callback(_lancer_descente.bind(
			_emplacement_sur_chaine))
		return
	# Un bouton tenu : aller au-dessus de son emplacement (la jauge se
	# remplit pendant le trajet ; la descente partira quand elle sera
	# pleine). Si le voyageur y est déjà, ne rien relancer : la jauge
	# pleine s'en charge (sinon boucle marker 2 ↔ emplacement).
	for i in range(3):
		if _appuye[i] and _emplacement_sur_chaine != i:
			_lancer_glissement(i)
			return


## Descente progressive vers l'emplacement (la base : le réceptacle
## entre dans la machine). Fin de course : installé si le bouton est
## encore tenu, remontée brusque sinon.
func _lancer_descente(emplacement: int) -> void:
	_choregraphie = Choregraphie.DESCENTE
	_emplacement_sur_chaine = emplacement
	_position_sur_chaine = _receptacle.position
	_tween_chore = create_tween()
	_tween_chore.tween_property(_receptacle, "position",
		_receptacles[emplacement].position, duree_descente)
	_tween_chore.finished.connect(_arrivee, CONNECT_ONE_SHOT)


## ── Chorégraphie de retrait (ticket #19, retour de grill) ──────────────
## PHASE 1 — l'anim joue EN SENS INVERSE (24 → 1) au-dessus de
## l'emplacement occupé : le « rectangle » de l'anim descend de la
## chaîne et vient se poser SUR l'ancien réceptacle (aligné par
## Offset Retrait). Le voyageur attend au survol.
## PHASE 2 — l'anim rejoue EN AVANT (1 → 24) et le réceptacle RÉEL suit
## le dessin frame par frame (il « reste dans le rectangle ») :
##   - à la frame 8, PAUSE : l'ancien est figé au centre du carré de la
##     frame 8, et le NOUVEAU réceptacle descend prendre sa place ;
##   - au contact, le sort est remplacé et la remontée reprend ;
##   - l'anim finit en déposant l'ancien réceptacle À PLAT SUR LA
##     CHAÎNE — c'est LUI le garé (plus de doublon).
func _lancer_retrait(emplacement: int) -> void:
	_choregraphie = Choregraphie.RETRAIT
	_emplacement_sur_chaine = emplacement
	_emplacement_gare = emplacement
	_phase_retrait = 1
	# L'anim est calée par l'artiste pour l'emplacement tainted ; pour
	# les autres, décalage HORIZONTAL seulement (le Y reste son réglage).
	_retrait.position = _position_retrait_reference + Vector2(
		_receptacles[emplacement].position.x
		- _receptacles[EMPLACEMENT_RETRAIT_REFERENCE].position.x, 0.0)
	_retrait.speed_scale = _retrait.sprite_frames.get_frame_count(&"default") \
		/ maxf(_retrait.sprite_frames.get_animation_speed(&"default")
			* duree_retrait, 0.01)
	# L'anim de retrait boucle par défaut : la chorégraphie a besoin de
	# la fin de lecture (la phase 1 enchaîne sur la phase 2).
	_retrait.sprite_frames.set_animation_loop(&"default", false)
	if not _retrait.frame_changed.is_connected(_on_retrait_frame_changed):
		_retrait.frame_changed.connect(_on_retrait_frame_changed)
	if not _retrait.animation_finished.is_connected(_on_retrait_anim_finie):
		_retrait.animation_finished.connect(_on_retrait_anim_finie)
	_retrait.frame = _retrait.sprite_frames.get_frame_count(&"default") - 1
	_retrait.visible = true
	_retrait.play_backwards(&"default")
	# Ordre de dessin pendant la chorégraphie, du plus bas au plus haut :
	# cabine (0) < chaîne (6) < réceptacle NOUVEAU (racine 7 : cadre 8,
	# icône 9 — son z naturel, devant la chaîne) < réceptacle ANCIEN
	# (racine 9 : cadre 10, icône 11) < anim de retrait (12, provisoire).
	_receptacle.z_index = 7
	_receptacles[emplacement].z_index = 9
	_retrait.z_index = 12


func _on_retrait_anim_finie() -> void:
	if _phase_retrait == 1:
		# L'enfoncement est fini : le rectangle est posé sur l'ancien
		# réceptacle. La remontée démarre (sens avant) — PARTIE 1
		# (frames 1-8) : elle se fige toute seule à sa dernière frame.
		_phase_retrait = 2
		_retrait.play(&"remontee_1")
	elif _phase_retrait == 2:
		# PARTIE 1 finie : le réceptacle est figé au centre du carré de
		# la frame 8 (l'anim ne joue plus, sa dernière frame reste
		# affichée). Le NOUVEAU glisse maintenant du survol à sa place
		# montée et y ATTEND pendant que le retrait dépose l'ancien.
		_phase_retrait = 3
		_tween_chore = create_tween()
		_tween_chore.tween_property(_receptacle, "position",
			_positions_receptacles[_emplacement_gare], duree_descente)
		_tween_chore.tween_interval(pause_sur_emplacement)
		_tween_chore.tween_callback(_reprendre_retrait)
	elif _phase_retrait == 3:
		# PARTIE 2 finie : l'ancien est déposé à plat sur la chaîne — il
		# y RESTE, garé (devant la chaîne : son z élevé est conservé,
		# sinon le rail le recouvrirait et on ne le verrait plus),
		# jusqu'à la sortie du sorcier. La chorégraphie RESTE « retrait » :
		# le nouveau est en train de s'enfoncer dans la machine
		# (l'installation suit son enfoncement).
		_phase_retrait = 0
		_retrait.visible = false
		_retrait.stop()
		_retrait.z_index = 6
		_receptacle.z_index = 7


## La remontée de l'ancien REPREND — PARTIE 2 (frames 9-24) : il finit
## de monter et se fait déposer à plat sur la chaîne (la copie du garé
## reste posée pour de bon). SEULEMENT ALORS le nouveau réceptacle
## s'enfonce dans la machine (caché par la ligne) et l'installation se
## fait à la fin de son enfoncement.
func _reprendre_retrait() -> void:
	_phase_retrait = 4
	_retrait.play(&"remontee_2")


func _on_retrait_frame_changed() -> void:
	if _fige_retrait or not (_phase_retrait == 2 or _phase_retrait == 4):
		return
	var emp := _emplacement_gare
	if emp < 0:
		return
	# Le réceptacle réel SUIT le dessin : il reste dans le rectangle.
	# RELATIF à la frame 1 (l'alignement initial à l'emplacement) :
	# indépendant du calage de l'anim posée par l'artiste.
	var frame_originale := _retrait.frame
	if _retrait.animation == &"remontee_2":
		frame_originale += 8
	_receptacles[emp].position = _positions_receptacles[emp] + Vector2(0.0,
		CENTRES_RETRAIT[frame_originale] - CENTRES_RETRAIT[0])
	# Frame 8 : PAUSE — le nouveau réceptacle descend prendre sa place
	# pendant que l'ancien est figé au centre du carré de la frame 8.
	# STOP explicite (et non pause()) : la lecture ne peut pas atteindre
	# la fin avant le contact — la reprise est forcée à la frame 9.
	if _retrait.frame == 7 and _tween_chore == null:
		# Frame 8 : PAUSE — le nouveau réceptacle DESCEND JUSQU'À
		# S'ENFONCER dans la machine (sous la ligne d'encastrément : il se
		# fait caché par le shader en passant la ligne).
		# Gel : stop() remet la frame à 0 (frame_changed !) et le
		# repositionnement à 7 la re-déclenche — sans ce garde, la pause
		# se re-déclenche elle-même et recurse à l'infini.
		_fige_retrait = true
		_retrait.stop()
		_retrait.frame = 7
		_fige_retrait = false
		_tween_chore = create_tween()
		# (1) Le nouveau glisse du survol à sa place montée.
		_tween_chore.tween_property(_receptacle, "position",
			_positions_receptacles[emp], duree_descente)
		# (2) Il y ATTEND pendant que le retrait dépose l'ancien sur la
		#    chaîne (l'anim reprend et se termine ici).
		_tween_chore.tween_interval(pause_sur_emplacement)
		_tween_chore.tween_callback(_reprendre_retrait)
		# (3) SEULEMENT ALORS le nouveau s'enfonce dans la machine (caché
		#    par la ligne) — l'installation se fait à la fin de
		#    l'enfoncement.
		_tween_chore.tween_property(_receptacle, "position",
			_positions_receptacles[emp] + Vector2(0.0, SORTIE_RECEPTACLES),
			duree_descente)
		_tween_chore.finished.connect(_arrivee, CONNECT_ONE_SHOT)


func _arrivee() -> void:
	_tween_chore = null
	# La descente n'est lancée QUE par une jauge pleine (choix validé) :
	# elle mène toujours à l'installation.
	if _voyageur_actif and (_choregraphie == Choregraphie.DESCENTE \
			or _choregraphie == Choregraphie.RETRAIT):
		# (Le retrait : la remontée de l'ancien a déjà repris via
		# _reprendre_retrait, au callback du tween — rien à relancer ici.)
		_installer(_emplacement_sur_chaine)
	else:
		_receptacle.position = _position_sur_chaine
		_choregraphie = Choregraphie.AUCUNE


## Remplit la jauge du bouton tant qu'il est tenu, la vide sinon. Quand
## une jauge atteint le plein, le réceptacle descend vers l'emplacement
## (système de l'ancienne cabine, restauré : le maintien ajoute au sac).
## Vitesse normale TOUJOURS : le boost du rituel ne s'applique pas à la
## charge.
func _avancer_charge(delta: float) -> void:
	if not _voyageur_actif:
		return
	var pas := delta / maxf(_duree_charge, 0.001)
	for t in range(3):
		if _charge[t] >= 1.0:
			continue
		var avant := _charge[t]
		_charge[t] = clampf(_charge[t] + (pas if _appuye[t] else -pas),
			0.0, 1.0)
		_actualiser_bouton_lumiere(t)
		if avant < 1.0 and _charge[t] >= 1.0:
			_jauge_pleine(t)
			return


## Une jauge vient d'atteindre le plein : si le réceptacle est déjà
## au-dessus de l'emplacement, la descente démarre ; sinon on s'y rend
## d'abord (la descente partira à l'arrivée, cf. _transport_termine).
func _jauge_pleine(t: int) -> void:
	if _choregraphie == Choregraphie.DESCENTE \
			or _choregraphie == Choregraphie.RETRAIT:
		return
	if _emplacement_sur_chaine == t \
			and _choregraphie == Choregraphie.AUCUNE:
		if _receptacles[t].visible:
			_lancer_retrait(t)
		else:
			_lancer_descente(t)
		return
	_lancer_glissement(t)
	_confirmation_en_attente = true
	_emplacement_en_attente = t


## La frame 0 est VIDE : elle ne sert qu'à l'état éteint. Dès que la
## charge commence, on passe à la frame 1 (première vraie frame) et on
## progresse sur les frames 1..N ; l'opacité monte sur le début de la
## charge pour un allumage progressif, sans saut.
func _actualiser_bouton_lumiere(emplacement: int) -> void:
	var lumiere := _boutons_lumiere[emplacement]
	var charge := clampf(_charge[emplacement], 0.0, 1.0)
	if charge <= 0.0:
		lumiere.frame = 0
		lumiere.modulate.a = 1.0
		return
	lumiere.frame = 1 + clampi(floori(charge * float(_nb_frames_lumiere)),
		0, _nb_frames_lumiere - 1)
	lumiere.modulate.a = clampf(charge / FONDU_LUMIERE, 0.0, 1.0)


## Durée de remplissage d'une jauge : les frames visibles de la lumière
## à la vitesse de son animation (~1 s avec les SpriteFrames actuels).
func _duree_lumiere() -> float:
	var p: AnimatedSprite2D = _boutons_lumiere[0]
	var vitesse := p.sprite_frames.get_animation_speed(p.animation)
	if _nb_frames_lumiere <= 0 or vitesse <= 0.0:
		return 1.0
	return float(_nb_frames_lumiere) / vitesse


func _sortir_receptacles() -> Tween:
	# Compte d'abord : créer un tween sans aucun Tweener et l'abandonner
	# laisse un tween vide actif (Godot gémît « started with no Tweeners »
	# à chaque frame).
	var a_monter := 0
	for i in range(3):
		if not sorcier.spells.get(i, {}).is_empty():
			a_monter += 1
	if a_monter == 0:
		return null
	var t := create_tween()
	t.set_parallel(true)
	for i in range(3):
		var receptacle := _receptacles[i]
		var sort: Dictionary = sorcier.spells.get(i, {})
		if sort.is_empty():
			# Aucun sort installé ici : rien ne sort au-dessus.
			receptacle.visible = false
			continue
		receptacle.visible = true
		# Départ PLUS BAS (dans la machine), montée vers le haut comme
		# les tubes de l'ancienne cabine ; l'arrivée = la position
		# d'éditeur, celle que le voyageur rejoindra en descente.
		receptacle.position = _positions_receptacles[i] \
			+ Vector2(0.0, SORTIE_RECEPTACLES)
		receptacle.set_attaque(sort.get("attack_type", -1))
		receptacle.set_munitions(sorcier.energy_counts[i])
		receptacle.z_index = 0
		t.tween_property(receptacle, "position", _positions_receptacles[i],
			DUREE_SORTIE_RECEPTACLES).set_delay(float(i) * DECALAGE_RECEPTACLES)
	_tweens_receptacles = [t]
	return t


func _replier_receptacles() -> Tween:
	var t := create_tween()
	t.set_parallel(true)
	for i in range(3):
		if i == _emplacement_gare:
			# Le réceptacle garé suit sa remontée vers la chaîne : le
			# repli ne le touche pas.
			continue
		# Miroir de la montée : ils redescendent dans la machine avant
		# de se cacher.
		t.tween_property(_receptacles[i], "position",
			_positions_receptacles[i] + Vector2(0.0, SORTIE_RECEPTACLES),
			DUREE_SORTIE_RECEPTACLES)
	t.chain().tween_callback(func() -> void:
		for i in range(3):
			if i == _emplacement_gare:
				continue
			_receptacles[i].visible = false
			_receptacles[i].set_attaque(-1))
	_tweens_receptacles = [t]
	return t


func _afficher_icones_panneau() -> void:
	for i in range(3):
		if sorcier == null:
			_estomper(_icones_panneau[i], 0.0, true)
			continue
		var spell: Dictionary = sorcier.spells.get(i, {})
		_poser_icone(_icones_panneau[i], spell.get("attack_type", -1), true)


func _masquer_icones_panneau() -> void:
	for icone in _icones_panneau:
		_estomper(icone, 0.0, true)


## Pose l'icône d'un sort sur un sprite. `fade` : apparition en fondu si
## l'icône n'était pas déjà affichée. Un sort invalide (vide) la fait
## disparaître en fondu.
func _poser_icone(icone: AnimatedSprite2D, attack_type: int, fade: bool = false) -> void:
	var anim := SpellIcons.anim_name(attack_type)
	if anim == "" or not icone.sprite_frames.has_animation(anim):
		_estomper(icone, 0.0, true)
		return
	var deja := icone.visible and icone.animation == anim
	icone.animation = anim
	icone.frame = 0
	icone.visible = true
	if fade and not deja:
		_estomper(icone, 1.0, false)
	else:
		icone.modulate.a = 1.0


## Fondu d'une icône vers `cible`, puis masquage si `cacher`.
func _estomper(icone: AnimatedSprite2D, cible: float, cacher: bool) -> void:
	if not icone.visible and cible <= 0.0:
		return
	var precedent: Tween = _tweens_icones.get(icone)
	if precedent != null and precedent.is_valid():
		precedent.kill()
	icone.visible = true
	var t := create_tween()
	_tweens_icones[icone] = t
	t.tween_property(icone, "modulate:a", cible, FADE_ICONES)
	if cacher:
		t.tween_callback(func() -> void: icone.visible = false)


# --- Boost du rituel (maintien / mash d'un bouton) ---

## Cible du facteur d'accélération : BOOST_RITUEL tant qu'un bouton
## d'attaque est tenu ou qu'un mash est récent, sinon vitesse normale.
## Hors rituel (pas de sorcier enfermé), toujours vitesse normale. Le
## remplissage de la barre (OCCUPIED, porte fermée, avant confirmation)
## n'est JAMAIS accéléré : la charge avance toujours à vitesse normale.
func _cible_vitesse() -> float:
	if sorcier == null or not is_instance_valid(sorcier):
		return 1.0
	if etat == Etat.OCCUPIED and _cabine_fermee:
		return 1.0
	for t in range(3):
		if _appuye[t]:
			return BOOST_RITUEL
	return BOOST_RITUEL if _mash > 0.0 else 1.0


## Fait glisser le facteur courant vers sa cible (montée et descente
## progressives pour éviter les à-coups) et l'applique aux animations.
## Les réceptacles bougent : la ligne locale du shader suit chaque frame.
func _maj_ligne_encastrement() -> void:
	_appliquer_ligne_encastrement()


func _actualiser_vitesse(delta: float) -> void:
	_mash = maxf(_mash - delta, 0.0)
	_vitesse = move_toward(_vitesse, _cible_vitesse(), delta * VITESSE_BOOST)
	_appliquer_vitesse()


## Applique le facteur courant : sprites animés du rituel (porte, ombre,
## explosion, bras, réceptacles) et tweens de glissement en cours.
func _appliquer_vitesse() -> void:
	_box.speed_scale = _vitesse
	_porte.speed_scale = _vitesse
	_explosion.speed_scale = _vitesse
	for t in _tweens_receptacles:
		if t.is_valid():
			t.set_speed_scale(_vitesse)


## Retour à la vitesse normale (fin du rituel, sorcier ressorti) : les
## échelles resteraient sinon figées à leur dernière valeur.
func _reinitialiser_vitesse() -> void:
	_vitesse = 1.0
	_mash = 0.0
	_appliquer_vitesse()


# --- Charge des lumières ---

func _lire_entree() -> void:
	if not lit_entree or sorcier == null or not is_instance_valid(sorcier):
		return
	for t in range(3):
		appui_bouton(t, PlayerInput.button_pressed(sorcier.input_device, _action(t)))


func _on_explosion_finie() -> void:
	_explosion.visible = false
	if etat != Etat.OCCUPIED or objet == null or not is_instance_valid(objet):
		return
	objet.visible = false
	# Le réceptacle voyageur apparaît au parking : PLEIN (il n'a pas
	# encore été assigné), portant l'icône de l'attaque de l'objet.
	_type_choisi = objet.item_attack_type
	_receptacle.set_attaque(_type_choisi)
	_receptacle.set_munitions(4)
	_receptacle.visible = true
	_voyageur_actif = true
	# Puis il rejoint le marker 1 PUIS le marker 2 : le trajet fait un
	# ANGLE au marker 1 (vertical pour monter sur le rail, horizontal
	# pour rouler dessus jusqu'au point d'attente).
	_transport_initial = true
	_lancer_transport(_marker_parking.position, -1)
	# Un bouton DÉJÀ tenu à l'apparition lance le glissement tout de suite
	# (maintien continu : le joueur n'a pas à réappuyer).
	for i in range(3):
		if _appuye[i]:
			_lancer_glissement(i)
			break


func _sac_du_sorcier() -> Node2D:
	if sorcier == null or not is_instance_valid(sorcier):
		return null
	return sorcier.get_node_or_null("SacManager") as Node2D


## Masque le sac dès que la fermeture de la porte atteint l'avant-
## dernière frame (le sac n'a plus à être visible depuis l'extérieur).
## Contact : le réceptacle voyageur entre dans son emplacement. Il y
## laisse le nouveau sort (affiché plein, à la hauteur des autres) et
## disparaît dans la machine ; le rituel se replie avant la réouverture.
func _installer(emplacement: int) -> void:
	_arreter_choregraphie()
	_voyageur_actif = false
	_emplacement_choisi = emplacement
	_type_choisi = objet.item_attack_type
	_tier_choisi = _tier_projete(emplacement, _type_choisi)
	_receptacle.visible = false
	# (Remplacement : le voyageur vient de S'ENFONCER dans la machine,
	# caché par la ligne d'encastrément ; l'ancien est parti sur la
	# chaîne.)
	_charge = [0.0, 0.0, 0.0]
	_confirmation_en_attente = false
	_emplacement_en_attente = -1
	for lumiere in _boutons_lumiere:
		lumiere.frame = 0
		lumiere.modulate.a = 1.0
	var receptacle := _receptacles[emplacement]
	if emplacement == _emplacement_gare:
		# REMPLACEMENT : l'ancien réceptacle est en remontée vers la
		# chaîne (c'est LUI le garé, il reste dans le rectangle de
		# l'anim) — on ne touche ni son affichage (il garde le vieil
		# sort) ni sa position ; il sera réinitialisé à la sortie.
		pass
	else:
		# Le voyageur vient de rejoindre le réceptacle d'emplacement à
		# SA position actuelle : il prend le sort SUR PLACE, sans saut.
		# Le voyageur disparaît : la relève est continue.
		receptacle.visible = true
		receptacle.set_attaque(_type_choisi)
		receptacle.set_munitions(sorcier.energy_counts[emplacement])
	etat = Etat.RETRACTING
	_masquer_icones_panneau()
	# On attend le repli complet avant d'ouvrir la cabine (et libérer le
	# sorcier).
	_repli_en_cours = true
	# Les réceptacles restent à leur place un instant (le sort neuf est
	# visible au-dessus de la machine), puis replongent dans la machine.
	await get_tree().create_timer(delai_avant_repli).timeout
	await _replier_receptacles().finished
	_repli_en_cours = false
	etat = Etat.DONE
	if sorcier != null and is_instance_valid(sorcier):
		# Le changement RÉEL, juste avant la réouverture des portes.
		sorcier.set_attack(emplacement, _type_choisi, _tier_choisi)
		sorcier.cabin_lock = false
		sort_installe.emit(sorcier, emplacement, _type_choisi, _tier_choisi)
	_ouvrir_cabine()
	_afficher_sac()
	_desactiver_murs()


## Règle la ligne d'occlusion du shader d'encastrément sur tous les
## réceptacles de la cabine (voyageur + 3 emplacements) : le shader est
## en coordonnées monde, la ligne suit donc la position réelle de la
## cabine dans le magasin.
func _ligne_globale() -> float:
	return _ligne_machine.global_position.y


func _appliquer_ligne_encastrement() -> void:
	var ligne_globale := _ligne_globale()
	for receptacle in _receptacles:
		_appliquer_ligne(receptacle, ligne_globale)
	_appliquer_ligne(_receptacle, ligne_globale)


## La ligne est en coordonnées MONDE, calculées par le shader lui-même
## (MODEL_MATRIX) : on ne passe que la hauteur du repère LigneMachine.
## Recalculée chaque frame, ça suit la cabine si elle bouge.
func _appliquer_ligne(receptacle: Node2D, ligne_globale: float) -> void:
	for nom_enfant in ["Cadre", "Icone"]:
		var sprite := receptacle.get_node_or_null(nom_enfant)
		if sprite != null and sprite.material != null:
			sprite.material.set_shader_parameter("ligne_y", ligne_globale)


## Fin de rituel : le garé (une COPIE du réceptacle déposé à plat) reste
## posé sur la chaîne POUR DE BON — le cimetière des remplacements — et
## le nœud d'emplacement rentre dans la machine (caché) : la prochaine
## fermeture de porte le remontera avec le sort ACTUEL. Le voyageur est
## remis à sa place initiale en état de repos (visible, vide).
func _reinitialiser_emplacement_gare() -> void:
	_phase_retrait = 0
	var pile := get_stack()
	if pile != null:
		for i in range(mini(pile.size(), 6)):
			print("  pile[", i, "] ", pile[i].function, ":", pile[i].line)
	if _emplacement_gare >= 0:
		var gare: ReceptacleVisuel = RECEPTACLE_VISUEL_SCENE.instantiate()
		gare.position = _receptacles[_emplacement_gare].position
		gare.set_attaque(_receptacles[_emplacement_gare].type_attaque)
		gare.set_munitions(_receptacles[_emplacement_gare].munitions)
		gare.z_index = 9
		add_child(gare)
		_garés_permanents.append(gare)
		_receptacles[_emplacement_gare].position = \
			_positions_receptacles[_emplacement_gare]
		_receptacles[_emplacement_gare].visible = false
		_receptacles[_emplacement_gare].set_attaque(-1)
		_receptacles[_emplacement_gare].z_index = 0
		_emplacement_gare = -1
	_retrait.z_index = 6
	_receptacle.z_index = 7
	_receptacle.position = _position_initiale_voyageur
	_receptacle.visible = true
	_receptacle.set_attaque(-1)
	_receptacle.set_munitions(0)


func _maj_sac() -> void:
	var sac := _sac_du_sorcier()
	if sac != null and sac.visible and _porte.frame >= _frame_sac_cache:
		sac.visible = false


func _afficher_sac() -> void:
	var sac := _sac_du_sorcier()
	if sac != null:
		sac.visible = true


# --- Détection physique ---

func _on_body_entered(body: Node2D) -> void:
	if etat != Etat.ACTIVE:
		return
	if body is Sorcerer and body.is_in_group("player_group"):
		entrer(body as Sorcerer)


func _on_body_exited(body: Node2D) -> void:
	if etat == Etat.DONE and body == sorcier:
		etat = Etat.INERT
		_reinitialiser_vitesse()
		# Le sorcier est sorti : le réceptacle garé a terminé son service.
		_reinitialiser_emplacement_gare()
		# Le sorcier est sorti : la machine retrouve son z_index de base.
		_porte.z_index = _z_porte_base
		sorcier_sorti.emit(body as Sorcerer)


func _on_enfant(child: Node) -> void:
	if child is AttackObject and objet == null:
		objet = child
		objet.capturable = false


# --- Utilitaires ---

func _tier_projete(emplacement: int, attack_type: int) -> int:
	if sorcier == null:
		return 0
	var projected: Dictionary = sorcier.spells.duplicate(true)
	projected[emplacement] = {"attack_type": attack_type, "attack_tier": 0}
	return SpellRules.compute_tier(projected, attack_type)



func _action(emplacement: int) -> PlayerInput.Action:
	match emplacement:
		0: return PlayerInput.Action.ATK1
		1: return PlayerInput.Action.ATK2
		_: return PlayerInput.Action.ATK3
