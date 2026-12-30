# Checks — vérifier avant de rendre la main

## Lancer les tests headless

Chaque `tests/test_*.tscn` est un test autonome : il se ferme seul avec un
code de sortie (0 = tout passe, 1 = échec d'assertion). Lancer un test :

```sh
timeout 120 godot --headless res://tests/test_parcours.tscn
```

Lancer toute la suite :

```sh
for t in tests/test_*.tscn; do timeout 120 godot --headless "$t" > /dev/null 2>&1 \
  && echo "pass $t" || echo "ÉCHEC $t"; done
```

Le `timeout 120` n'est pas décoratif : un test qui ne démarre pas
(erreur de parse, crash avant le quit) ne se ferme JAMAIS seul — sans
timeout, la boucle bloque à l'infini (vu en vrai). Même timeout que
`parallel.sh` et la CI.

La CI (`.github/workflows/tests.yml`) lance `tests/parallel.sh` (4
workers, le même mode que le local) à chaque push sur main et à chaque
pull request. Les scènes `_check_*.tscn` et
`_preview_*.tscn` sont des outils manuels (inspection visuelle), pas des
tests automatisés — la CI ne les lance pas.

Tout nouveau test doit se terminer par `get_tree().quit(0/1)` et imprimer
`RESULT: PASS` / `RESULT: FAIL (n)` (le nombre d'échecs), comme
`tests/test_shop_router.gd`. Un test qui se contente d'imprimer des
valeurs « attendues » sans les vérifier ne détecte aucune régression.

Pendant l'itération : lancer seulement les tests ciblés touchés par le
changement. La suite complète se lance UNE fois en fin de session — en
parallèle via `tests/parallel.sh [workers]` (4 par défaut, ~4× plus
rapide que la boucle séquentielle), ou à la main avec la boucle ci-dessus.

## Nouveau script avec `class_name`

Un `class_name` n'est résolu que via le cache de classes global du
projet (`.godot/global_script_class_cache.cfg`), mis à jour UNIQUEMENT
par une passe d'import éditeur :

- La CI tourne `--headless --import` avant les tests : elle voit les
  nouveaux class_name.
- `tests/parallel.sh` fait la même passe en warm-up : lui aussi.
- MAIS `--check-only --script` et un test lancé à la main AVANT toute
  passe d'import échouent À TORT (« Identifier not found ») sur les
  références au nouveau class_name — le code peut être parfaitement
  correct. Idem pour les références aux AUTOLOADS (`PlayerManager`,
  `ShopRouter`, `Global`...) : `--check-only --script` les échoue à
  tort MÊME après une passe d'import — c'est un autoload, pas un
  class_name. Le seul check de compilation fiable est
  `godot --headless --quit` (cf. ci-dessous, « Vérifier qu'un script
  compile » — c'est le check du hook pre-commit).

Règle : référencer un script par `preload("res://...")` plutôt que par
son class_name quand c'est possible (le preload marche partout,
toujours, sans dépendre du cache) ; sinon lancer une passe d'import
(`godot --headless --import`) après avoir créé le fichier. Un test qui
ne démarre pas pour cette raison reste bloqué (pas de quit) — d'où les
timeouts, ci-dessus.

## Design de test

- Un test de coordination (anti-doublon, routage, répartition) vérifie
  l'OBJET réel observable, pas le réglage interne qui l'a produit :
  `spawner.chosen_object_type` toujours juste ≠ objets réellement
  présents sous les cabines toujours justes — le bug des signaux muets
  (cf. `CODING_STANDARDS.md` règle 4) a survécu à tous les tests parce
  qu'aucun ne regardait les objets. Exemples :
  `tests/test_shop_classique.gd` et `tests/test_shop_intro_2players.gd`
  assertent `item_attack_type` des objets réels.
- Pas d'assertion « en cours à l'instant T » sur une anim ou un timer à
  un step fixe : fragile en parallèle (l'anim avance en temps réel, les
  ticks de physique prennent du retard sous charge). Vérifier un
  invariant insensible à la charge : « pas encore fermé N ticks après »
  (l'anim dure plus longtemps), « fermé à un moment ≤ X ». Exemple :
  `tests/test_shop_classique.gd`.
- Le test reproduit l'ORDRE d'appel réel de la scène qu'il couvre : lire
  le script de la scène AVANT d'écrire le test. Exemple réel : les 3
  scènes qui créent le HUD appellent `load_data` AVANT `add_child`
  (donc avant `_ready`) — un test qui faisait l'inverse n'a pas vu le
  crash « Out of bounds » des caches paresseux vu en jeu uniquement
  (`test_hud_frames.tscn` couvre maintenant les deux ordres).

## Vérifications visuelles (fenêtré) — le headless ne voit pas le rendu

Les tests headless vérifient la LOGIQUE (nœuds, propriétés, matériaux)
mais ne rendent RIEN : un shader dont le fragment est faux (ex :
re-multiplication de `COLOR`, cf. `CODING_STANDARDS.md` règle 1) passe
toutes les vérifications headless et rend noir à l'écran. Toute création
ou retouche de shader / effet visuel exige donc sa vérification en rendu
réel :

1. une scène `_check_*_render.tscn` (cf. `tests/_check_shader_render.tscn`
   pour le patron minimal : sprite isolé, agrandi, sur fond sombre) qui
   capture `get_viewport().get_texture().get_image().save_png(...)` à des
   instants DONNÉS EN SECONDES (chronomètre `Time.get_ticks_msec` — les
   premières frames du rendu sont lentes, compter des frames fausse le
   timing) ;
2. lancer FENÊTRÉ (`godot res://tests/_check_X.tscn`, une fenêtre
   s'ouvre brièvement) et analyser le PNG produit (PIL/couleurs uniques)
   contre les valeurs attendues.

Exemples à copier : `_check_shader_render` (un sprite, un matériau),
`_check_kill_render` (un kill complet, timeline multi-instants).

## Vérifier qu'un script compile

```sh
godot --headless --quit
```

Après avoir créé un nouveau `class_name` (script global) : lancer
`godot --headless --import` une fois — le cache de classes du projet ne
le connaît pas encore et les tests échouent en « Parse Error:
Identifier ... not declared » sans rapport avec le code.

Charge le projet complet (autoloads inclus) et signale toute erreur de
compilation. Ne pas utiliser `godot --check-only -s <script>` : hors du
projet, les autoloads (`Global`, `GlobalInfo`, `PlayerManager`,
`ShopRouter`, `PauseManager`) sont inconnus et le script échoue à tort.

## Overrides de test : jamais câblés en dur

Un comportement modifié « le temps des tests » doit toujours passer par un
interrupteur explicite, jamais par une modification en dur du code de
routage — un override en dur oublié court-circuite silencieusement le
comportement réel des sessions suivantes (cela a déjà coûté une session
entière : l'ascenseur envoyait au boss au lieu des magasins d'intro).

Deux formes acceptées — **le choix dépend de qui actionne** :

- **Variable d'environnement `WIZARDE_TEST_*`** pour les modes actionnés
  par l'agent ou la CI (routage, contenus de test) : inactifs par défaut,
  activés au lancement, rien ne change dans le dépôt. Exemple :
  `WIZARDE_TEST_BOSS=1` envoie l'ascenseur directement à la salle du
  boss avec des attaques aléatoires (cf. `teleport_zone.gd` et
  `boss_controller.gd`). Le propriétaire ne s'en sert pas : il ne
  manipule pas de variables d'environnement.
- **`@export` désactivé par défaut** pour les modes actionnés par le
  PROPRIÉTAIRE (non-technique) : une case à cocher dans l'inspector,
  pas une variable d'environnement. Exemple :
  `shop_intro_base.mode_test_retrait` (boucle de remplacements) et
  `ShopRouter.forcer_magasin` / `magasin_force`.

À la fin d'une session qui a mis en place un mode test : vérifier que le
jeu se comporte normalement SANS variable d'environnement (lancer
`godot --headless res://tests/test_parcours.tscn`, qui teste les deux).

## Un jalon validé = un commit

Dès qu'un jalon passe la suite complète (`tests/parallel.sh`), le
committer — même en WIP (`wip: ...`). Le travail non commité est la
première cause de perte : la récupération coûte une session entière.
