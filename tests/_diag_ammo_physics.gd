extends SceneTree

## Diagnostic jetable (headless) : une munition tombe-t-elle correctement
## dans la boîte en U (polygone du propriétaire) ? Compare : polygone en
## segments, polygone en solides, et 3 segments manuels (gauche / fond /
## droite, haut ouvert) déduits du rectangle englobant.

const POLY := [
	-4, -13, -4, 13, 19, 13, 19, -13, 22, -16, 22, 16, -17, 16, -17, -16, -10, -16,
]


func _construire_boite(parent: Node2D, mode: int) -> StaticBody2D:
	var parois := StaticBody2D.new()
	parois.collision_layer = 524288
	parois.collision_mask = 524288
	if mode == -1:
		# Trois segments manuels : gauche, fond, droite (haut ouvert),
		# déduits du rectangle englobant le polygone du propriétaire
		var xmin := -17.0
		var xmax := 22.0
		var ymin := -16.0
		var ymax := 16.0
		var coins := [
			Vector2(xmin, ymin), Vector2(xmin, ymax),
			Vector2(xmin, ymax), Vector2(xmax, ymax),
			Vector2(xmax, ymax), Vector2(xmax, ymin),
		]
		for i in range(0, coins.size(), 2):
			var shape := CollisionShape2D.new()
			var seg := SegmentShape2D.new()
			seg.a = coins[i]
			seg.b = coins[i + 1]
			shape.shape = seg
			parois.add_child(shape)
		parent.add_child(parois)
		return parois
	var poly := CollisionPolygon2D.new()
	poly.polygon = PackedVector2Array(POLY)
	poly.build_mode = mode
	parois.add_child(poly)
	parent.add_child(parois)
	return parois


func _construire_munition(parent: Node2D) -> RigidBody2D:
	var body := RigidBody2D.new()
	body.collision_layer = 524288
	body.collision_mask = 524288
	var shape := CollisionShape2D.new()
	var cercle := CircleShape2D.new()
	cercle.radius = 5.0
	shape.shape = cercle
	body.add_child(shape)
	parent.add_child(body)
	return body


func _essai(label: String, mode: int, x_depart: float, echelle: float) -> void:
	var monde := Node2D.new()
	monde.scale = Vector2(echelle, echelle)
	root.add_child(monde)

	var parois := _construire_boite(monde, mode)
	parois.position = Vector2(0, 0)
	var body := _construire_munition(monde)
	body.global_position = Vector2(x_depart, -15)
	body.contact_monitor = true
	body.max_contacts_reported = 8

	print("diag [", label, "]")
	await create_timer(1.0).timeout
	var collisions := body.get_colliding_bodies()
	var detail := ""
	for c in collisions:
		detail += " %s@%s" % [str(c.get_class()), str(c.global_position)]
	print("  après 1 s : y = %.2f | contacts(%d):%s" % [
		body.global_position.y, collisions.size(), detail])
	body.queue_free()
	parois.queue_free()
	monde.queue_free()
	await create_timer(0.1).timeout


func _init() -> void:
	var manuels := -1
	await _essai("3 segments manuels, x=6, scale 1.0", manuels, 6.0, 1.0)
	await _essai("3 segments manuels, x=6, scale 1.4", manuels, 6.0, 1.4)
	quit(0)
