@tool
class_name HudMarqueurEditeur
extends Node2D

## ═══════════════════════════════════════════════════════════════════════
##  MARQUEUR DE PLACEMENT DE HUD (gizmo d'édition)
## ═══════════════════════════════════════════════════════════════════════
##  Posé sur les nœuds PositionsHUD/HUD_J1..J4 (homepage, level,
##  boss_fight) : à l'ÉDITEUR, dessine un rectangle noir de la taille
##  EXACTE du panneau HUD d'un joueur (129×64 px local × échelle 1,4,
##  comme le HUD réel — cf. hud_players_info.tscn : Control plein-écran
##  avec offsets -1151/-656 sur un viewport 1280×720), avec le texte
##  « HUD J1..J4 » par-dessus. Aide à disposer les 4 panneaux sans lancer
##  le jeu.
##
##  EN JEU, le gizmo s'efface : le marqueur redevient un simple point de
##  repère (les scripts positionnent le HUD réel dessus, cf.
##  homepage.gd / level.gd / boss_controller.gd).
##
##  NB — ÉCHELLE : les racines des 3 scènes sont scalées 0,7, et le HUD
##  réel (top_level) NE l'hérite PAS — il s'affiche 181×90 px écran. Le
##  gizmo, lui, hérite du 0,7 à l'éditeur : il divise donc par l'échelle
##  héritée de ses ancêtres pour afficher le rect à la taille d'écran du
##  HUD réel, identique à l'éditeur et en jeu.

## Taille locale du panneau HUD (Control du .tscn, échelle 1,4 incluse
## dans le calcul d'affichage ci-dessous).
const TAILLE_HUD := Vector2(129, 64)
const ECHELLE_HUD := Vector2(1.4, 1.4)
## Le rect doit rester lisible sur tous les fonds : noir presque opaque.
const COULEUR_FOND := Color(0, 0, 0, 0.85)
const TAILLE_POLICE := 18
const Z_DESSIN := 900


func _ready() -> void:
	# GIZMO D'ÉDITEUR UNIQUEMENT : en jeu on ne dessine rien du tout.
	if Engine.is_editor_hint():
		construire_gizmo.call_deferred()


## Construit le visuel du gizmo (public pour être vérifiable par test :
## l'éditeur seul déclenche, via _ready). Différé car l'échelle héritée
## n'est fiable qu'une fois le nœud entré dans l'arbre.
func construire_gizmo() -> void:
	if has_node("Gizmo"):
		return  # déjà construit
	var gizmo := Node2D.new()
	gizmo.name = "Gizmo"
	gizmo.scale = _echelle_gizmo()
	gizmo.z_index = Z_DESSIN
	add_child(gizmo)

	var rect := ColorRect.new()
	rect.name = "Rect"
	rect.color = COULEUR_FOND
	rect.size = TAILLE_HUD
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gizmo.add_child(rect)

	var texte := Label.new()
	texte.name = "Texte"
	texte.text = _texte_marqueur()
	texte.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	texte.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Le Label couvre le rect, ancré plein rect (c'est un Control enfant
	# d'un Control : les anchors s'appliquent au ColorRect parent).
	texte.set_anchors_preset(Control.PRESET_FULL_RECT)
	texte.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texte.add_theme_font_size_override("font_size", TAILLE_POLICE)
	rect.add_child(texte)


## Échelle du gizmo : celle du HUD réel (1,4) DIVISÉE par l'échelle
## héritée des ancêtres (les racines des scènes sont scalées 0,7 — le
## HUD réel top_level ne l'hérite pas, le gizmo doit donc la neutraliser
## pour afficher la taille d'écran du HUD). Fallback sûr si un axe est
## quasi nul.
func _echelle_gizmo() -> Vector2:
	var heritee := get_global_transform().get_scale()
	var x := heritee.x if absf(heritee.x) > 0.001 else 1.0
	var y := heritee.y if absf(heritee.y) > 0.001 else 1.0
	return ECHELLE_HUD / Vector2(absf(x), absf(y))


## « HUD J1 » depuis le nom du nœud (HUD_J1 → J1), robuste aux renommages
## du reste du nom.
func _texte_marqueur() -> String:
	var nom := name.trim_prefix("HUD_")
	return "HUD " + nom
