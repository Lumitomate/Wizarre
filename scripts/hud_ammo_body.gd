class_name HudAmmoBody extends RigidBody2D

## Munition physique du HUD : lâchée juste au-dessus d'un réceptacle, elle
## tombe, rebondit sur les parois et se stabilise (éventuellement sur les
## autres munitions en cours de chute). Une fois posée elle RESTE dans le
## réceptacle (gelée sur place) : elle ne disparaît que quand le HUD la
## fait s'effacer — c'est-à-dire quand un sort consomme la munition
## correspondante (signal ammo_changed du sorcier).
##
## Réglages physiques (rebond, glisse, vitesse de chute, frein de l'air)
## se règlent dans l'inspecteur sur le RigidBody2D lui-même (PhysicsMaterial,
## gravity_scale, linear_damp) — pas dans ce script.

## Émis une seule fois, quand la munition est considérée installée dans le
## réceptacle : vitesse quasi nulle, ou garde-fou de délai dépassé.
signal stabilized(body: HudAmmoBody)

@export_group("Apparence")
## Taille physique de la munition (rayon du cercle de collision, en px du
## HUD). Ne change pas la taille de l'image : uniquement la place qu'elle
## prend dans le réceptacle.
@export var collider_radius: float = 6.5:
	set(value):
		collider_radius = value
		if is_node_ready():
			_apply_collider()

## Taille de la munition du réceptacle relative à la munition monde
## (dessin de 16 px de diamètre dans un canvas de 24 px). 0.8125 = rayon
## visible 6,5 px : hitbox PARFAITE (rayon de collision identique au rayon
## dessiné, zéro chevauchement entre munitions) ET les 4 munitions du
## réceptacle rentrent exactement en 2×2 dans la cavité dessinée de
## 26 px (4 × 6,5 = 26). À taille d'origine (1.0), la hitbox parfaite
## empilerait les munitions en colonne hors du réceptacle — contrainte
## géométrique, pas un réglage. Appliquée au sprite en _ready.
@export var visual_scale: float = 0.8125:
	set(value):
		visual_scale = value
		if is_node_ready():
			$Sprite2D.scale = Vector2.ONE * visual_scale

@export_group("Stabilisation")
## Vitesse (px/s) en dessous de laquelle la munition est considérée au repos.
@export var settle_speed: float = 8.0
## Temps minimum (s) avant de pouvoir être déclarée stable : évite qu'une
## munition tout juste lâchée (donc encore lente) soit déclarée stable aussitôt.
@export var settle_min_time: float = 0.2
## Garde-fou (s) : au-delà de ce délai, la munition est déclarée stable même
## si elle bouge encore un peu (micro-vibrations infinies).
@export var settle_max_time: float = 1.5

## Texture de la munition (transmise au Sprite2D). Passée au spawn par le
## HUD : c'est la texture de la munition réellement ramassée.
var texture: Texture2D:
	set(value):
		texture = value
		if is_node_ready():
			$Sprite2D.texture = value

var _age: float = 0.0
var _is_stabilized := false


func _ready() -> void:
	_apply_collider()
	$Sprite2D.scale = Vector2.ONE * visual_scale
	# Suivi des contacts : la stabilisation exige un contact réel (posée
	# sur le fond ou sur une autre munition), pas seulement une vitesse
	# faible — sinon un ralentissement bref au sommet d'un rebond
	# déclencherait la stabilisation en plein vol.
	contact_monitor = true
	max_contacts_reported = 4
	if texture != null:
		$Sprite2D.texture = texture


func _physics_process(delta: float) -> void:
	if _is_stabilized:
		return
	_age += delta
	var is_slow := linear_velocity.length() < settle_speed
	var en_contact := get_contact_count() > 0
	if (_age >= settle_min_time and is_slow and en_contact) or _age >= settle_max_time:
		_is_stabilized = true
		stabilized.emit(self)


## Gelée par le HUD une fois stabilisée : plus aucune simulation de script
## ni de suivi de contacts pour ce corps — il ne bouge plus, le moteur le
## garde en l'état, sans coût par frame.
func geler() -> void:
	freeze = true
	set_physics_process(false)
	contact_monitor = false


## Fondu de disparition (~0,15 s) puis suppression du nœud, après un
## délai (0 par défaut : immédiat). Appelé par le HUD quand la munition
## est consommée (sort lancé) ou quand le réceptacle est plein. La
## munition reste DYNAMIQUE pendant son fondu : posée, elle reste posée
## (rien ne la pousse) ; consommée en plein vol, elle continue sa chute
## naturellement pendant qu'elle s'efface — la figer la ferait flotter
## en l'air.
func delay_fade_out(delay: float = 0.0, duration: float = 0.15) -> void:
	_is_stabilized = true
	var tween := create_tween()
	tween.tween_interval(delay)
	tween.tween_property(self, "modulate:a", 0.0, duration)
	tween.tween_callback(queue_free)


## Variante immédiate (sans délai) : garde la compatibilité des appels simple
func fade_out(duration: float = 0.15) -> void:
	delay_fade_out(0.0, duration)


func _apply_collider() -> void:
	var shape := $CollisionShape2D.shape as CircleShape2D
	if shape != null:
		shape.radius = collider_radius
