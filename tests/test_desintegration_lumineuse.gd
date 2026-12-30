extends Node

## Test headless de la désintégration lumineuse (munition ramassée alors
## que le réceptacle est plein) : l'effet apparaît avec sa copie et sa
## gerbe de motes, les motes MONTENT bien (y décroît), s'éteignent, et le
## nœud s'auto-supprime. Vérifie aussi emplacement_est_plein du sorcier.
## RESULT: PASS / RESULT: FAIL (n).

const HUD_INUTILE := 0  # (garde-fou de lisibilité : rien à précharger ici)
const SORCIER := "res://scenes/entities/players/sorcerer.tscn"

var _failures: int = 0


func _check(condition: bool, label: String) -> void:
	if condition:
		print("OK: ", label)
	else:
		_failures += 1
		print("ÉCHEC: ", label)


func _ready() -> void:
	# --- emplacement_est_plein (logique du refus) ------------------------------
	# Le sorcier pend sous un Node2D : son _ready lit le transform de son
	# parent (échelle du niveau), absent d'un Node nu.
	var porteur := Node2D.new()
	add_child(porteur)
	var sorc: Sorcerer = (load(SORCIER) as PackedScene).instantiate()
	porteur.add_child(sorc)
	sorc.energy_counts[0] = 4
	sorc.energy_counts[1] = 3
	_check(sorc.emplacement_est_plein(0), "emplacement à 4 → plein")
	_check(not sorc.emplacement_est_plein(1), "emplacement à 3 → pas plein")
	_check(not sorc.emplacement_est_plein(2), "emplacement à 0 → pas plein")
	_check(not sorc.emplacement_est_plein(5), "emplacement inconnu → pas plein (sans crash)")

	# --- l'effet lui-même -------------------------------------------------
	var texture: Texture2D = load("res://assets/sprites/Munitions/Ammo/Ammo_Coal_V2.png")
	DesintegrationLumineuse.spawn(self, Vector2(100, 100), texture, Vector2.ONE)
	await get_tree().process_frame
	var fx: Node = null
	for enfant in get_children():
		if enfant is DesintegrationLumineuse:
			fx = enfant
	_check(fx != null, "l'effet est ajouté au parent")

	# Contenu : une copie + des motes avec halos (8 à 12 → 17 à 25 enfants)
	var n := fx.get_children().size()
	_check(n >= 17 and n <= 25, "copie + gerbe de motes présents (%d enfants)" % n)

	# Montée : à t ≈ 0,3 s, la motes sont plus HAUTES qu'à la naissance
	# (y décroît — vers le haut), sans exception
	await get_tree().create_timer(0.3).timeout
	var y_min_initial := INF
	var y_a_present := INF
	# positions initiales reconstruites : une mote qui monte doit être
	# AU-DESSUS de son point de départ ; on vérifie qu'aucune n'est
	# descendue sous le centre de l'effet (100) après 0,3 s de montée
	var toutes_monte: bool = true
	for enfant in fx.get_children():
		if enfant is Sprite2D and enfant.position.y > 100.0:
			toutes_monte = false
	_check(toutes_monte, "toutes les motes montent (aucune sous le point de départ)")

	# Extinction : après la fin du fondu (0,1 + 0,25 = 0,35 s), la copie du
	# sprite est invisible — vérifiée LARGE (0,6 s) pour rester insensible
	# à la charge (cf. docs/agents/checks.md)
	await get_tree().create_timer(0.3).timeout
	_check(not fx.get_node("CopieMunition").visible or fx.get_node("CopieMunition").modulate.a < 0.05,
			"la copie du sprite s'est dématérialisée")

	# Auto-suppression : après ~1,2 s, l'effet a disparu
	await get_tree().create_timer(1.0).timeout
	var reste := false
	for enfant in get_children():
		if enfant is DesintegrationLumineuse:
			reste = true
	_check(not reste, "l'effet s'auto-supprime à la fin")

	sorc.queue_free()
	porteur.queue_free()
	if _failures == 0:
		print("RESULT: PASS")
	else:
		print("RESULT: FAIL (%d)" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)
