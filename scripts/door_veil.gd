extends CanvasLayer

## DoorVeil — voile de transition de porte : un voile noir plein écran
## percé d'un trou circulaire qui se referme sur la porte, pour appuyer
## visuellement le fondu du sorcier qui la traverse (cf. exit_doors.gd).
##
## Chronologie (décisions validées avec le propriétaire) :
##   t=0     : le sorcier entre, son fondu personnel démarre (inchangé,
##             0,6 s côté DoorFade) — le voile, lui, reste invisible ;
##   t=0,3 s : le voile apparaît (rayon de départ = coins de l'écran,
##             donc rien ne « pop ») et le trou se referme en 0,5 s ;
##   t=0,8 s : trou refermé au rayon final — la porte reste visible dans
##             le trou (pas de noir total) → la porte émet shop_entered.
##
## Annulation : si le sorcier quitte la zone, le trou se rouvre en 0,2 s
## en même temps que le fondu du sorcier remonte (mêmes règles, mêmes
## cycles de vie). Une fois TERMINE, l'effet est irréversible : la scène
## change aussitôt.
##
## Le trou est centré sur la POSITION ÉCRAN de la porte, recalculée chaque
## frame (la caméra peut bouger pendant la fermeture). Le shader porte le
## dessin (assets/shaders/door_veil.gdshader) ; ce module ne pilote que
## les uniforms et la chronologie.

## Émis quand le trou a fini de se refermer (fin du scaling down).
signal voile_termine

const SHADER_VOILE := preload("res://assets/shaders/door_veil.gdshader")

## Attente sur place avant que le voile ne commence à se refermer.
const DELAI_AVANT_FERMETURE : float = 0.3
## Durée de la fermeture du trou (de 0,3 s à 0,8 s après l'entrée).
const DUREE_FERMETURE : float = 0.5
## Durée de la réouverture quand le fondu est annulé (même règle que le
## retour express du fondu du sorcier, DoorFade.EXIT_FADE_RETURN_DURATION).
const DUREE_REOUVERTURE : float = 0.2
## Rayon final du trou : assez grand pour laisser la porte visible au
## centre (porte ~67x107 px monde à l'échelle 2), avec de la marge.
const RAYON_FINAL : float = 120.0
## Flou du bord du trou, passé au shader tel quel.
const ADOUCISSEMENT : float = 24.0

enum Etat {
	INACTIF,    # voile caché, rien en cours
	ATTENTE,    # sorcier dans la zone, délai de 0,3 s avant fermeture
	FERMETURE,  # trou en train de se refermer
	REOUVERTURE, # annulation : le trou se rouvre en douceur
	TERMINE,    # trou refermé, shop_entered émis par la porte
}

var _porte: Node2D = null
var _rect: ColorRect
var _material: ShaderMaterial
var _tween: Tween = null
var _etat: Etat = Etat.INACTIF


func _ready() -> void:
	# Au-dessus de tout (le HUD des joueurs vit dans le monde, pas sur une
	# CanvasLayer concurrente) ; le voile est pur visuel : pas de souris.
	layer = 100
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.visible = false
	_material = ShaderMaterial.new()
	_material.shader = SHADER_VOILE
	_rect.material = _material
	add_child(_rect)


func _process(_delta: float) -> void:
	if _etat == Etat.INACTIF:
		return
	# Centre et taille recalculés chaque frame : la caméra peut bouger
	# pendant la fermeture (les autres joueurs restent actifs).
	_mettre_a_jour_uniformes()


## Démarre le cycle complet (attente 0,3 s puis fermeture 0,5 s).
## `porte` sert de centre visuel au trou. Relancer sur un cycle en cours
## (nouvelle entrée après annulation) repart proprement de zéro.
func demarrer(porte: Node2D) -> void:
	_tuer_tween()
	_porte = porte
	_mettre_a_jour_uniformes()
	_definir_rayon(_rayon_depart())
	_etat = Etat.ATTENTE
	_rect.visible = true
	_tween = create_tween()
	_tween.tween_interval(DELAI_AVANT_FERMETURE)
	_tween.tween_callback(_commencer_fermeture)


## Annule le cycle en cours (sorcier sorti de la zone, fermeture de la
## porte) : le trou se rouvre en douceur. Sans effet si rien n'est en
## cours ou si le voile est déjà terminé (irréversible).
func annuler() -> void:
	match _etat:
		Etat.INACTIF, Etat.REOUVERTURE, Etat.TERMINE:
			return
		_:
			pass
	_tuer_tween()
	_etat = Etat.REOUVERTURE
	_tween = create_tween()
	_tween.tween_method(_definir_rayon, _rayon_actuel(), _rayon_depart(), DUREE_REOUVERTURE)
	_tween.tween_callback(_cacher)


## Vrai une fois le trou refermé (la porte peut émettre shop_entered).
func est_termine() -> bool:
	return _etat == Etat.TERMINE


func _commencer_fermeture() -> void:
	if _etat != Etat.ATTENTE:
		return
	_etat = Etat.FERMETURE
	_tween = create_tween()
	_tween.tween_method(_definir_rayon, _rayon_depart(), RAYON_FINAL, DUREE_FERMETURE)
	_tween.tween_callback(_terminer)


func _terminer() -> void:
	_etat = Etat.TERMINE
	_tween = null
	voile_termine.emit()


func _cacher() -> void:
	_tuer_tween()
	_porte = null
	_rect.visible = false
	_etat = Etat.INACTIF


func _tuer_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null


func _definir_rayon(valeur: float) -> void:
	_material.set_shader_parameter("rayon_px", valeur)


func _rayon_actuel() -> float:
	return _material.get_shader_parameter("rayon_px")


## Centre et taille de l'écran, en pixels viewport, passés au shader.
func _mettre_a_jour_uniformes() -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	var taille: Vector2 = viewport.get_visible_rect().size
	_material.set_shader_parameter("taille_ecran_px", taille)
	if _porte != null and is_instance_valid(_porte):
		var centre: Vector2 = viewport.get_canvas_transform() * _porte.global_position
		_material.set_shader_parameter("centre_px", centre)


## Rayon de départ : la plus grande distance du centre du trou aux coins
## de l'écran — le voile démarre donc invisible (aucun « pop » du noir à
## t=0,3 s, il n'émerge que des bords au fur et à mesure de la fermeture).
func _rayon_depart() -> float:
	var taille: Vector2 = _rect.size
	var centre := _centre_ecran()
	var coins := [
		Vector2.ZERO, Vector2(taille.x, 0.0),
		Vector2(0.0, taille.y), taille,
	]
	var plus_grand : float = 0.0
	for coin in coins:
		plus_grand = maxf(plus_grand, centre.distance_to(coin))
	return plus_grand


func _centre_ecran() -> Vector2:
	if _porte != null and is_instance_valid(_porte):
		var viewport := get_viewport()
		if viewport != null:
			return viewport.get_canvas_transform() * _porte.global_position
	return _rect.size * 0.5
