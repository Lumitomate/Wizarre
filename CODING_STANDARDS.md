# CODING_STANDARDS.md — règles de revue du code Wizarre

Ce fichier est lu par l'agent de **revue** (pas pendant l'implémentation) :
chaque règle ici est née d'un bug réel constaté dans ce dépôt, pas d'une
préférence stylistique. Les vérifications headless sont dans
`docs/agents/checks.md` ; les conventions de rendu et d'échelles dans
`docs/agents/impacts-et-echelles.md`.

## 1. Shader canvas_item : REMPLACER `COLOR`, ne jamais le re-multiplier

En Godot 4, la variable `COLOR` **en entrée** du `fragment()` contient déjà
`texture(TEXTURE, UV) × modulate`. Un shader qui recolorise un sprite doit
**remplacer** `COLOR` en fin de fragment (patron de
`assets/shaders/wizard_color.gdshader`), pas écrire
`vec4(col, a) * COLOR` : re-multiplier applique la texture une deuxième
fois sur elle-même (remappage × source → rendu noir/désaturé, invisible
aux tests headless — cf. le bug `impact_palette.gdshader`).

**Check mécanique** (faille de régression du bug réel) — la CI refuse tout
`.gdshader` contenant `* COLOR` :

```sh
grep -n '\* COLOR' assets/shaders/*.gdshader && exit 1 || exit 0
```

Lecture de `COLOR.a` (comme `wizard_color.gdshader`) reste légitime : seul
le motif `* COLOR` est interdit.

## 2. Callback physique : toucher à la physique passe par le différé

Un callback physique (`body_entered`, `body_exited`, `_on_*_entered` branché
sur un Area2D…) s'exécute **pendant le flush des requêtes** : le moteur y
interdit d'ajouter un corps (`RigidBody2D`, `CharacterBody2D`, `Area2D`) ou
de changer son état de collision (« Can't change this state while flushing
queries »). Les nœuds sans physique (Node2D, Sprite2D, Label) peuvent y être
ajoutés directement.

**Règle de revue** : dans un callback physique, tout ajout de corps physique
ou changement de `monitoring`/`disabled` doit passer par
`add_child.call_deferred` / `set_deferred`. Le projet a deux exemples
canoniques : `EnemyDeathBurst` (add_child différé) et
`spawner_ammo.spawn_now` (spawn entièrement différé, testé par
`tests/test_spawn_ammo_flush.tscn`).

## 3. Instance possiblement libérée : Variant + `is_instance_valid` AVANT l'assignation typée

Assigner une instance **déjà libérée** à une variable *typée*
(`var t: TentaculeBoss = dict.get(marker)`) plante **avant** tout garde-fou
et interrompt la fonction — le `is_instance_valid` prévu après ne s'exécute
jamais (bug réel : `boss_half.tentacules_de_mort`, testé par
`tests/test_boss_tentacules_mort.tscn`).

**Règle de revue** : dès qu'une valeur peut être une référence morte
(résultat de `.get()` sur un dictionnaire de suivi, propriété gardée après
un `queue_free` elsewhere), la lire dans un **Variant**, vérifier
`is_instance_valid`, puis appeler ou caster. Nettoyer les entrées mortes du
dictionnaire quand on les détecte.

## 4. Signaux : le signal voit l'endroit où le nœud est ajouté

`child_entered_tree` / `child_exited_tree` ne s'émettent que pour les
**enfants directs** de l'émetteur. Si un nœud est ajouté ailleurs
(`get_parent().add_child`, add_child sur un autre nœud), brancher le
signal sur un intermédiaire (un spawner, un conteneur) donne un signal
MUET : aucune erreur, jamais déclenché. Vérifier en revue que
l'émetteur est exactement le parent où l'ajout se fait. Exemples
canoniques : `shop.gd::_coordonner_types_objets` (écoutait le spawner,
les objets vivant dans la cabine), cf. commit `12c0dd0` et
`tests/test_shop_classique.gd` (assert sur les objets réels).

Complément : l'arité d'un `connect()` n'est vérifiée qu'à l'ÉMISSION —
un callable qui accepte moins d'arguments que le signal n'en émet
compile puis plante à chaque émission. Donner des paramètres par
défaut au callable (cf. `_essayer_ouvrir_sortie` des scripts race).

Variante « respawn » : un branchement ne survit PAS à la recréation du
nœud émetteur — un nœud recréé doit être REBRANCHÉ. Exemple réel : à la
mort d'un joueur sur la homepage, le cadavre recrée un sorcier neuf dont
les signaux ne allaient nulle part (HUD figé aux dernières valeurs de
l'ancien sorcier) — le rebranchage se fait via `brancher_sorcier`
(`sorcerer_corpse.gd`), et tout futur respawn devra faire de même
(cf. `docs/agents/hud.md`).

## 5. Test headless : état STABLE asserté par attente bornée, jamais à un timer fixe

Un test qui asserte un état de stabilisation (corps posé, gelé, revenu
dans une cavité) à un instant fixe (`await create_timer(N)` puis check)
est instable : la durée de stabilisation varie avec la charge, et le
test passe/échoue au gré des runs — voire force dix lancements d'A/B
pour démêler « instabilité » et « régression ». La règle du dépôt (cf.
`docs/agents/checks.md`, section Design de test) : le test poll l'état
via une attente BORNÉE sur l'invariant (« ça finit par se poser dans
les 15 s »), pas « posé à t=3,0 s ». **Règle de revue** : tout nouveau
`create_timer` suivi d'une assertion d'état stable est un signe
d'alerte — demander l'attente bornée. Patron canonique :
`_attendre_pose` de `tests/test_hud_ammo_spawn.gd` ; exemple concret de
correction : sa section ANTI-ÉVASION (secousse), convertie d'un check
à t fixe vers `_attendre_pose(hud, tube, 15.0)`.

## N. Chorégraphies d'animation : segmenter l'anim, piloter par `animation_finished`

Née de trois bugs réels de la chorégraphie de retrait de la cabine
(`cabin.gd`) : `stop()` **remet la frame à 0** (et émet
`frame_changed`), `play()` après la fin **repart du début**, `pause()`
ne fige pas de façon déterministe avec un `speed_scale` modifié, et un
loop empêche `animation_finished` — un simple `stop()` en fin
d'chorégraphie ramenait le réceptacle à sa place d'éditeur, et un
`play()` de reprise relançait la mauvaise anim (le garé disparaissait).

**Règle de revue** : quand une chorégraphie doit figer une animation à
une frame puis la reprendre, **découper l'animation en segments** dans
le SpriteFrames (ex. `remontee_1` = frames 1-8, `remontee_2` = frames
9-24, `loop: 0` pour tous) et enchaîner sur `animation_finished` —
chaque segment se termine naturellement, sans `stop()` ni
repositionnement de frame ni garde anti-récursion. Le juggling
`stop()`/`pause()`/`frame = N` n'est acceptable que si aucun
`frame_changed`/`animation_finished` n'en dépend.
