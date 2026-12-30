extends Node
## Test headless du magasin classique converti aux cabines : les 3
## fixtures sont des cabines (Cabin) tenant chacune un objet de type
## DISTINCT, et la règle « UN SEUL OBJET PAR VISITE » — dès qu'un
## sorcier entre dans une cabine, les deux autres sont scellées (objet
## retiré, entrée bloquée, scellée instantanément, sans porte animée (V3)).
## Lancé : godot --headless res://tests/test_shop_classique.tscn

var inst: Node
var step := 0
var failures := 0


func _check(ok: bool, label: String) -> void:
	if ok:
		print("OK: " + label)
	else:
		print("FAIL: " + label)
		failures += 1


func _ready() -> void:
	var scene: PackedScene = load("res://scenes/niveaux/magasin/magasin_classique/shop.tscn")
	inst = scene.instantiate()
	var holder := Node2D.new()
	add_child(holder)
	holder.add_child(inst)


func _scellee(cabine: Cabin) -> bool:
	# V3 : la machine n'a pas de porte animée — le scellement est un état
	# (verrouillée + murs), il s'applique instantanément.
	return cabine.verrouillee


func _physics_process(_delta: float) -> void:
	step += 1
	if step == 5:
		# 3 cabines, chacune avec son objet, tous les types DISTINCTS
		# (coordination de l'hôte : les spawners internes ne se voient pas).
		var cabines: Array = inst._cabines()
		var trois := true
		for cabine: Cabin in cabines:
			if not (cabine is Cabin):
				trois = false
		_check(trois, "3 fixtures = Cabin")
		var types := []
		for cabine: Cabin in cabines:
			var objet_trouve := false
			for c: Node in cabine.get_children():
				if c is AttackObject:
					objet_trouve = true
					types.append(c.item_attack_type)
			_check(objet_trouve, "cabine avec objet spawné")
		var distincts := true
		for i in types.size():
			for j in range(i + 1, types.size()):
				if types[i] == types[j]:
					distincts = false
		_check(distincts, "types distincts entre les 3 cabines : " + str(types))
		# Aucune cabine scellée avant la première entrée.
		var inertes := 0
		for cabine: Cabin in cabines:
			if cabine.est_inerte():
				inertes += 1
		_check(inertes == 0, "aucune cabine inerte avant la première entrée")
		# Règle « un seul objet par visite » : entrée dans la cabine 0
		# (signal émis par cabin.entrer ; simulation du branchement).
		print(">>> entrée du sorcier dans la cabine 0")
		cabines[0].sorcier_entre.emit(null)
	if step == 9:
		# V3 : le scellement est instantané (pas de porte animée) — il est
		# déjà appliqué 2 ticks après l'entrée, sans état transitoire.
		for nom: String in ["Cabine2", "Cabine3"]:
			var cabine: Cabin = inst.get_node(nom)
			assert(cabine.verrouillee,
				nom + " : scellée instantanément (V3 sans porte animée)")
		# Règle de sortie : rituel en cours → la sortie se referme.
		var sortie: Node = inst.get_node("ShopDoor")
		var zone_sortie: CollisionShape2D = sortie.get_node("CollisionShape2D")
		_check(zone_sortie.disabled and not sortie.is_playing(),
			"la sortie est FERMÉE pendant le rituel")
	if step == 7:
		# Les deux autres cabines sont scellées TÔT (dès l'entrée) :
		# inertes, entrée coupée, verrouillées, scellées d'emblée (V3),
		# objet CONSERVÉ (visible devant la porte fermée, non attrapable).
		for nom: String in ["Cabine2", "Cabine3"]:
			var cabine: Cabin = inst.get_node(nom)
			_check(cabine.est_inerte(), nom + " inerte (verrouillée)")
			_check(cabine.verrouillee, nom + " verrouillée")
			_check(cabine.objet != null and is_instance_valid(cabine.objet),
				nom + " : objet conservé (choix écarté visible)")
			_check(not cabine.objet.capturable, nom + " : objet non attrapable")
			_check(not cabine.get_node("ZoneEntree").monitoring,
				nom + " : détection d'entrée coupée")
		# La cabine occupée garde son objet (le rituel se poursuit).
		_check(not inst.get_node("Cabine").est_inerte(),
			"cabine 0 : objet conservé (rituel en cours)")
	if step == 25:
		# Les murs générés bloquent déjà l'entrée pendant la fermeture.
		for nom: String in ["Cabine2", "Cabine3"]:
			var cabine: Cabin = inst.get_node(nom)
			var mur: CollisionShape2D = cabine.get_node("Murs").get_child(0).get_child(0)
			_check(not mur.disabled, nom + " : murs actifs")
	if step == 70:
		# Les animations de fermeture ont atteint la porte fermée.
		for nom: String in ["Cabine2", "Cabine3"]:
			var cabine: Cabin = inst.get_node(nom)
			_check(_scellee(cabine), nom + " : scellée (V3, sans porte animée)")
		# Le sorcier a fini son rituel et ressorti : la sortie se rouvre.
		inst._cabines()[0].sorcier_sorti.emit(null)
		print(">>> sorcier ressorti")
	if step == 72:
		var sortie: Node = inst.get_node("ShopDoor")
		_check(sortie.is_playing(),
			"la sortie se ROUVRE dès que le sorcier ressort")
	if step == 72:
		if failures == 0:
			print("RESULT: PASS")
			get_tree().quit(0)
		else:
			print("RESULT: FAIL (%d)" % failures)
			get_tree().quit(1)
