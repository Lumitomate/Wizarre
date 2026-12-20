# Plan d'implémentation — Refonte du HUD des munitions de Wizarre

**Chemin du livrable : `tickets/plan-hud-munitions-recipients.md`**
*Statut : implémenté (au-delà du plan initial). Divergences retenues avec le propriétaire pendant l'implémentation :
- les munitions REPOSENT dans le réceptacle et y restent (elles ne s'effacent pas à la pose) ; la consommation (sort lancé) fait disparaître la plus ancienne apparue (FIFO) et la pile retombe ;
- un ramassage à réceptacle PLEIN ne laisse pas la munition au sol : elle se désintègre en particules de lumière montantes (`DesintegrationLumineuse`), choix du propriétaire ;
- plafond physique garanti : jamais plus de 4 corps par réceptacle (garden vol / arrivée / rapprochement) ;
- retour visuel « sans munition » (flash rouge + tremblement de la gemme) au refus de tir ;
- positions des HUD éditables via `PositionsHUD/HUD_J1..J4` + gizmo d'éditeur (homepage, level, boss_fight), cf. `docs/agents/hud.md`.
Tests : `test_hud_ammo_spawn`, `test_hud_frames`, `test_hud_refus_munition`, `test_desintegration_lumineuse`, `test_hud_apres_respawn_home`, `test_positions_hud` ; vérif visuelle `_check_hud_ammo_render`.*

---

## 1. Objectif, expliqué simplement

Aujourd'hui, quand un joueur ramasse une munition, une image « fantôme » vole vers le HUD et **la gemme du réceptacle change juste d'image** pour montrer qu'elle est pleine à moitié. On veut remplacer ça par une vraie petite scène physique, comme les pièces qui tombent dans un panier dans *Kingdom Two Crowns* :

- la munition ramassée **vole** jusqu'au réceptacle de son type (Fossil / Pure / Tainted) ;
- elle **tombe dedans**, rebondit et **s'entasse** sur les munitions déjà présentes ;
- quand on **tire**, une munition « explose » sur place (petit *pop*) et celles du dessus **retombent** naturellement ;
- quand le réceptacle est **plein (4/4)**, on ne peut plus ramasser : la munition reste au sol.

Chaque joueur a son propre panneau HUD (4 exemplaires), donc chaque joueur a ses propres munitions qui tombent dans ses propres réceptacles.

---

## 2. Ce qui existe aujourd'hui (état des lieux)

| Fichier | Rôle actuel |
|---|---|
| `scripts/hud_players_info.gd` | Le HUD d'un joueur. `ammo_counts` garde les compteurs. `refresh_status()` change l'image de la gemme selon le compteur (5 frames : plein → vide). `fly_ammo_in()` fait voler un fantôme vers la gemme (tween 0,2 s) puis la fait « pulser ». `_on_ammo_changed()` reçoit le signal du sorcier. |
| `scenes/hud/hud_players_info.tscn` | Le panneau HUD. Contient `HudVie` (barre de vie, au-dessus) et les 3 gemmes `HudFosil` / `HudPure` / `HudTainted` (toutes à la position 62, 49, décalées par leur `CollisionPolygon2D` à -43 / -2 / +38 px). Ces polygones ont été **dessinés par le propriétaire** : ce sont les futures parois des réceptacles. |
| `scripts/ammo.gd` | La munition au sol. Quand un joueur la touche : `sorcerer.add_energy(ammo_type, 1)` puis la munition disparaît et un fantôme vole vers le HUD. **Aucune vérification : même un tube plein accepte le ramassage (et jette la munition).** |
| `scripts/sorcerer.gd` | La source de vérité. `energy_counts` (3 tubes), `MAX_ENERGY = 4`. `add_energy()` ajoute et émet `ammo_changed`. `consume_energy()` retire et émet `ammo_changed` (retourne `false` si le tube est vide). `fire_attack()` appelle `consume_energy` et **abandonne le tir proprement si le tube est vide**. |

Point d'attention repéré dans le code actuel : le ramassage s'exécute dans un **callback physique** (`_on_pickup_area_body_entered`). Toute modification d'état physique à cet endroit doit passer par `call_deferred` / `set_deferred` (règle 2 de `CODING_STANDARDS.md`).

---

## 3. Les 8 points de conception validés (rappel, non négociables)

1. **Vol** : la munition ramassée envoie un fantôme qui vole (tween existant `fly_ammo_in`) jusqu'à **~15 px au-dessus** du réceptacle du type correspondant — jamais plus haut, la barre de vie `HudVie` est au-dessus.
2. **Chute physique (animation d'entrée)** : le fantôme devient un **RigidBody2D** qui tombe dans le réceptacle, rebondit et se stabilise (elle peut se poser sur les autres pendant la chute). Parois = les `CollisionPolygon2D` dessinées par le propriétaire. Réglages physiques exposés dans l'inspecteur. Une fois stabilisée, la **frame du réceptacle s'incrémente** et la munition physique **disparaît en fondu** (~0,15 s) : les munitions physiques apparaissent et disparaissent, elles ne restent pas en pile.
3. **Frames = niveau au repos** : les 5 frames `HUD_Ammo_V3` (toutes avec le réceptacle dessiné, confirmé par le propriétaire) restent toutes utilisées ; la frame affichée reflète toujours le nombre de munitions (mécanisme actuel conservé).
4. **Plein (4/4)** : ramassage **refusé**, la munition reste au sol ; le ramassage ne doit pas spammer.
5. **Consommation (tir)** : **pop sur place** (~0,15 s, aucun déplacement) ; les munitions du dessus retombent par la physique, sans code de rééquilibrage. Le signal `ammo_changed` existant suffit.
6. **File par type** : si 2 munitions du même type sont ramassées à moins de **0,5 s** d'intervalle, la 2ᵉ attend 0,5 s après le lancement de la précédente avant de démarrer son vol (délai fixe, pas de capteur).
7. **Entrée dans le réceptacle** : chute quasi verticale, petit décalage horizontal aléatoire de **±2–3 px**.
8. **Validation** : modes `WIZARDE_TEST_*` (jamais câblés en dur), compilation `godot --headless --quit`, tests via `tests/test_parcours.tscn`.

---

## 4. Les étapes, une par une

> Chaque étape se teste **indépendamment** des suivantes. Ne passer à la suivante que quand la précédente est validée et commitée (règle « un jalon validé = un commit » de `docs/agents/checks.md`).

### Étape 1 — Préparer le terrain dans le HUD (réceptacles vides)

**Fichiers :** `scenes/hud/hud_players_info.tscn`, `scripts/hud_players_info.gd`

- Conserver les 3 `AnimatedSprite2D` (`HudFosil`, `HudPure`, `HudTainted`) et le changement de frame selon le compteur (mécanique actuelle conservée ; vérifier visuellement que la frame affichée correspond au bon nombre de munitions). Ajouter pour chacun des 3 types :
  - un conteneur `Node2D` (ex. `AmmoFosil`, `AmmoPure`, `AmmoTainted`) qui accueillera les munitions physiques de l'animation d'entrée ;
  - un **StaticBody2D** dont les formes de collision reprennent les polygones dessinés par le propriétaire (actuellement enfants des gemmes) : ce sont les parois du réceptacle.
- Les 3 réceptacles partagent la même position de base (62, 49) et se différencient par le décalage de leur polygone (-43 / -2 / +38 px) : conserver ces décalages pour que chaque réceptacle garde son emplacement.
- **Étape de réglage dans l'éditeur** (pas de code) : attribuer à tout ce qui est physique du HUD (parois + futures munitions) un **numéro de couche de collision dédié** (ex. couche 20), activé en collision entre eux mais avec **aucune** interaction avec les couches du niveau. Sans ça, les munitions du HUD entreraient en collision avec le sol du niveau ou les ennemis.
- Le HUD étant un `Control` scalé ×1.4, la physique hérite de ce facteur. Décision technique à figurer à l'implémentation : soit on accepte l'échelle uniforme (Godot 4 la tolère, à valider visuellement), soit on isole la physique dans un conteneur `top_level` non scalé dont seuls les visuels sont scalés. **Le choix se fait à l'étape 2, pas ici.**

**Test de l'étape :** `godot --headless --quit` (compilation) + lancement fenêtré d'un niveau : les 3 réceptacles vides s'affichent, la barre de vie est intacte, aucune erreur en console.

---

### Étape 2 — Créer la munition physique du HUD (une seule, qui tombe)

**Nouveau fichier :** `scripts/hud_ammo_body.gd` (+ la scène est créée dans l'éditeur, en `RigidBody2D` avec `Sprite2D` + `CollisionShape2D` circulaire)

- Un `RigidBody2D` tout simple : un sprite (la texture de la munition ramassée) et un petit cercle de collision.
- Ses réglages physiques sont **exposés dans l'inspecteur** (voir § 6) pour que le propriétaire puisse ajuster rebond, friction, taille etc. sans toucher au code.
- Le HUD expose une nouvelle méthode publique :

```gdscript
func spawn_ammo_body(tube_index: int, texture: Texture2D) -> void
```

qui instancie la munition physique **au-dessus du réceptacle du tube** (hauteur réglable, défaut ~15 px), avec le petit décalage horizontal aléatoire (±2–3 px), et la fait tomber.

**Test de l'étape :** mode test `WIZARDE_TEST_HUD_AMMO_SPAWN=1` (variable d'environnement, jamais câblée en dur — cf. `docs/agents/checks.md`) qui, au démarrage d'un niveau, fait apparaître 1 puis 4 munitions dans un réceptacle. Lancement **fenêtré** : vérifier qu'elles tombent, rebondissent et s'entassent sans traverser les parois, sans toucher `HudVie`. C'est à cette étape qu'on tranche la question de l'échelle ×1.4 (voir Étape 1).

---

### Étape 3 — Ramassage : le vol, puis la chute

**Fichiers :** `scripts/hud_players_info.gd`, `scripts/ammo.gd`

- Réutiliser le tween existant `fly_ammo_in` (0,2 s, ease-out) : le fantôme part de la position de la munition dans le monde et vole vers le point d'entrée du réceptacle (à ~15 px au-dessus). Les textures passées en paramètre restent celles de la munition réellement ramassée (déjà le cas).
- **Fin du vol :** au lieu de faire pulser la gemme comme aujourd'hui, le fantôme est **remplacé par une munition physique** (Étape 2) à la même position, qui tombe dans le réceptacle, rebondit et se stabilise (elle peut se poser sur les autres pendant la chute).
- Quand elle est stabilisée (contact au fond ou court délai), la **frame du réceptacle s'incrémente** puis la munition physique **disparaît en fondu** (~0,15 s) : l'état au repos est porté par la frame.
- Dans `ammo.gd`, rien ne change encore : le ramassage reste accepté à ce stade, le compteur est toujours incrémenté immédiatement (le vol reste décoratif, comme aujourd'hui).
- Supprimer le code devenu inutile : le pulse de la gemme (`_on_ammo_arrived`, `_gem_base_scales`, `_gem_pulses`). Le changement de frame dans `refresh_status()` est **conservé** : c'est lui qui affiche le niveau au repos.

**Test de l'étape :** lancer un niveau en fenêtré, ramasser des munitions : chaque ramassage fait voler le fantôme puis tomber la munition dans le bon réceptacle. Les compteurs suivent (vérifier que `ammo_counts` du HUD reste cohérent). Lancer aussi `godot --headless res://tests/test_parcours.tscn` pour vérifier qu'aucune régression n'a été introduite.

---

### Étape 4 — Plein (4/4) : refuser le ramassage

**Fichiers :** `scripts/sorcerer.gd`, `scripts/ammo.gd`

- Dans `sorcerer.gd`, ajouter une méthode :

```gdscript
func can_add_energy(tube_index: int) -> bool:
	return energy_counts[tube_index] < MAX_ENERGY
```

- Dans `ammo.gd` (`_on_pickup_area_body_entered`) : avant tout, vérifier `sorcerer.can_add_energy(...)`. Si le tube est plein : **ne rien faire** — la munition reste au sol, ramassable plus tard. Points de vigilance :
  - Ne pas laisser `_collected = true` posé avant la vérification : sinon la munition devient définitivement introuvable. Réserver le verrou aux ramassages **réussis**.
  - Le signal `body_entered` ne se déclenche qu'à l'entrée dans la zone (pas en continu), ce qui limite déjà le spam ; si un cas de re-déclenchement en rafale apparaît (ex. munition repoussée puis retouchée), ajouter un petit temps de repos (0,2 s) avant un nouveau test de ramassage.
  - Ne pas modifier `add_energy` elle-même (elle sert aussi au remboursement de la visée lumineuse `_cancel_light_target`, où le refus n'a pas de sens). Si le propriétaire préfère que `add_energy` retourne un booléen, c'est acceptable — mais alors **tous les appelants** doivent être passés en revue.
- Feedback visuel optionnel sur le refus (secousse du HUD, son) : à décider avec le propriétaire, hors périmètre de cette étape.

**Test de l'étape :** mode test `WIZARDE_TEST_AMMO_FULL=1` qui remplit les 3 tubes au démarrage. Vérifier en headless que toucher une munition ne la fait pas disparaître et n'émet pas `ammo_changed`. Vérifier en fenêtré qu'elle reste ramassable après une consommation.

---

### Étape 5 — Tir : le « pop » sur place

**Fichiers :** `scripts/hud_players_info.gd`

- Le signal `ammo_changed(tube_index, new_count)` émis par `consume_energy` est déjà reçu par le HUD (`_on_ammo_changed`). Le HUD compare `new_count` à son compteur local :
  - si le compte **monte** → vol + chute (Étape 3) ;
  - si le compte **descend** → « pop » d'un **fantôme de munition sur le réceptacle** : la sprite grossit + fade out sur ~0,15 s, **aucun déplacement**, pendant que la **frame décrémente** immédiatement. Pas de pile persistante de sprites : rien d'autre à déplacer.
- `ammo.gd` et `sorcerer.gd` ne changent pas à cette étape.

**Test de l'étape :** mode test `WIZARDE_TEST_HUD_POP=1` qui remplit un tube puis déclenche des consommations espacées. Vérification en fenêtré : un fantôme « pop » sur le réceptacle et la frame décrémente. Vérifier en headless que les compteurs restent cohérents après plusieurs tirs (y compris à 0 munition).

---

### Étape 6 — File d'attente par type (ramassages simultanés)

**Fichiers :** `scripts/hud_players_info.gd`

- Le HUD garde un **horodatage du dernier lancement par tube**. Si une munition du même type a été lancée il y a moins de **0,5 s**, la nouvelle attend que ces 0,5 s soient écoulées (comptées depuis le lancement de la précédente) avant de démarrer son vol.
- Pas de capteur ni de file complexe : un simple délai fixe par tube, validé avec le propriétaire.
- Cas limite : un refus de ramassage (Étape 4) ne crée pas d'entrée dans la file ; seul un ramassage accepté lance le minuteur.

**Test de l'étape :** mode test `WIZARDE_TEST_HUD_QUEUE=1` qui ramasse 2 munitions du même type à quelques frames d'intervalle. Vérifier en fenêtré que la 2ᵉ attend bien ~0,5 s et ne croise jamais la 1ʳᵉ au-dessus du réceptacle.

---

### Étape 7 — Nettoyage, tests et validation finale

**Fichiers :** `scripts/hud_players_info.gd`, `scripts/ammo.gd`, `scripts/sorcerer.gd`, `tests/`

- Vérifier qu'aucune variable d'environnement de test n'est nécessaire au fonctionnement normal du jeu (`docs/agents/checks.md` : un mode test oublié câblé en dur a déjà coûté une session entière).
- Supprimer tout code mort : `_gem_base_scales`, `_gem_pulses`, le pulse. Les 5 frames des SpriteFrames sont **conservées** (le niveau au repos les utilise toutes).
- Lancer la suite complète en parallèle :
  ```sh
  tests/parallel.sh
  ```
  (ou, à la main : `for t in tests/test_*.tscn; do godot --headless "$t" > /dev/null 2>&1 && echo "pass $t" || echo "ÉCHEC $t"; done`)
- Vérification visuelle fenêtrée obligatoire pour tout ce qui est rendu (vol, chute, pop) : `docs/agents/checks.md` rappelle que le headless **ne voit pas le rendu**. Pour un contrôle fin, une scène `_check_hud_ammo_render.tscn` (patron de `tests/_check_shader_render.tscn`) peut capturer des PNG à des instants donnés.
- **Commit du jalon** dès que la suite passe.

---

## 5. Risques et points de vigilance

| # | Risque | Mitigation |
|---|--------|------------|
| 1 | **Physique sous un `Control` scalé ×1.4** : les corps RigidBody2D héritent de l'échelle du HUD ; les collisions à échelle non uniforme sont fragiles dans Godot. | Décision à trancher à l'Étape 2 : soit échelle uniforme tolérée (à valider visuellement), soit conteneur physique `top_level` non scalé et seuls les visuels scalés. Ne pas improviser : documenter le choix retenu dans le code. |
| 2 | **Collisions HUD ↔ monde** : sans couche dédiée, les munitions du HUD entrent en collision avec le sol du niveau, les ennemis ou les autres joueurs. | Couche de collision dédiée (ex. 20) activée dès l'Étape 1, avec masque restreint aux éléments du HUD. |
| 3 | **Callback physique et modification d'état** (`_on_pickup_area_body_entered`) : ajouter/supprimer un corps ou changer son état de collision pendant le flush des requêtes plante. | Tout ce qui touche à la physique dans ce callback passe par `call_deferred` / `set_deferred` (règle 2 de `CODING_STANDARDS.md`). |
| 4 | **`_collected` posé avant le refus** : la munition deviendrait définitivement non ramassable si le tube est plein. | Verrou posé uniquement après un ramassage réussi ; sinon, réarmé. Testé à l'Étape 4. |
| 5 | **Ordre des frames `HUD_Ammo_V3`** : les 5 images montrent toutes le réceptacle (confirmé par le propriétaire) ; il faut vérifier visuellement que la frame affichée correspond au bon nombre de munitions (le code actuel inverse plein et vide : frame 0 = plein, frame 4 = vide). | Vérification fenêtrée des 5 frames côte à côte à l'Étape 1. |
| 6 | **File et plein** : avec le délai fixe de 0,5 s, deux munitions du même type ne se croisent jamais au-dessus du réceptacle ; le plein est jugé sur le compteur réel (`can_add_energy`), pas sur les animations. | Testé à l'Étape 6. |
| 7 | **Régression sur le remboursement lumineux** : `_cancel_light_target` appelle `add_energy` pour rendre une munition ; si `add_energy` est modifiée pour refuser les tubes pleins, ce remboursement pourrait échouer silencieusement. | Ne pas toucher à `add_energy` dans cette refonte ; ajouter `can_add_energy` à côté. Si le propriétaire tient à un `add_energy` booléen, auditer **tous** les appelants. |
| 8 | **Le HUD est instancié 4 fois** : chaque instance doit gérer ses propres munitions physiques et son propre état, sans fuite d'un panneau à l'autre. | Tout l'état (files, compteurs, réceptacles) vit dans l'instance ; aucune variable `static` pour ce sujet. Testé implicitement par les modes `WIZARDE_TEST_*` en multi-joueurs. |
| 9 | **Fin de niveau / mort du joueur** : les munitions physiques du HUD survivraient à un changement de scène ou resteraient figées. | Les munitions sont enfants du HUD : la libération du HUD les emporte. Vérifier au test de fin de niveau qu'aucune erreur « instance libérée » n'apparaît (règle 3 de `CODING_STANDARDS.md` si on garde des références). |
| 10 | **Spam de ramassage au contact prolongé** | Petit temps de repos ou détection de « sortie puis re-entrée » de la zone de ramassage avant un nouveau test. |

---

## 6. Réglages exposés au propriétaire (inspecteur)

Tous regroupés dans `@export_group` clairs sur `scripts/hud_ammo_body.gd` (et éventuellement `hud_players_info.gd` pour ce qui est propre au HUD). Le propriétaire peut tout ajuster **depuis l'éditeur Godot**, sans toucher au code :

| Réglage | Rôle simple | Valeur de départ proposée |
|---|---|---|
| `restitution` | à quel point la munition rebondit en touchant les parois ou une autre munition | 0.3 |
| `friction` | à quel point la munition glisse ou s'accroche | 0.8 |
| `gravity_scale` | vitesse de chute (1 = normale, 2 = deux fois plus vite) | 1.0 |
| `linear_damp` | « frein de l'air » : évite que les munitions vibrent indéfiniment | 1.0 |
| `collider_radius` | taille de la munition pour la physique (pas l'image) | ajusté pour tenir 4 munitions dans le réceptacle |
| `drop_height` | hauteur au-dessus du réceptacle où la munition est lâchée | 15.0 |
| `drop_jitter` | décalage horizontal aléatoire au moment du lâcher | 2.5 |
| `fly_duration` | durée du vol de la munition ramassée vers le réceptacle | 0.2 |
| `pop_duration` | durée du « pop » (grossit puis disparaît) | 0.15 |
| `pop_scale` | facteur de grossissement pendant le pop | 1.5 |
| `queue_delay` | attente entre deux chutes du même type (s) | 0.5 |
| `max_energy` | nombre de munitions maximum par réceptacle (lecture seule, figé à 4 dans `sorcerer.gd`) | 4 |

> Convention de nommage à respecter (cf. `CONTEXT.md`, `CODING_STANDARDS.md`) : les scripts et variables en anglais comme le code existant ; les commentaires et la documentation en français, comme le reste du dépôt. Les termes du jeu suivent le glossaire (`CONTEXT.md`) : **Attack Tube** (pas « slot »), **Attack Family** (Fossil / Pure / Tainted), **Ammunition** (pas « ammo » / « bullet »).

---

## 7. Commandes de validation (référence `docs/agents/checks.md`)

```sh
# Compilation du projet (attrape les erreurs de script)
godot --headless --quit

# Test de parcours (régression globale)
godot --headless res://tests/test_parcours.tscn

# Suite complète en parallèle (4 workers)
tests/parallel.sh

# Lancement fenêtré pour vérifier le rendu (vol / chute / pop)
godot res://scenes/levels/level.tscn  # ou la scène de test dédiée
```

Un mode de test doit toujours être activable par variable d'environnement `WIZARDE_TEST_*` ou `@export` désactivé par défaut, **jamais** câblé en dur dans le code de production.

---

## 8. Récapitulatif des fichiers

| Fichier | Action | Contenu |
|---|---|---|
| `scenes/hud/hud_players_info.tscn` | modifié (Éditeur) | Gemmes → réceptacles : fond (frame vide), conteneur, parois `StaticBody2D` depuis les polygones du propriétaire, couche de collision dédiée |
| `scripts/hud_players_info.gd` | modifié | Vol → chute (au lieu du pulse), minuteur 0,5 s par tube, détection « pop » sur `ammo_changed`, frames conservées comme affichage du niveau |
| `scripts/hud_ammo_body.gd` (+ sa scène) | **nouveau** | La munition physique du HUD (RigidBody2D + sprite + cercle de collision), réglages inspecteur |
| `scripts/sorcerer.gd` | modifié | Ajout de `can_add_energy(tube_index) -> bool` ; `add_energy` et `consume_energy` inchangés |
| `scripts/ammo.gd` | modifié | Refus du ramassage si `can_add_energy` est faux ; la munition reste au sol et ramassable plus tard |
| `scripts/level.gd` | **inchangé** | Le branchement HUD ↔ joueur reste identique |
| `tests/` | nouveau/étendu | Modes `WIZARDE_TEST_HUD_AMMO_SPAWN` / `_AMMO_FULL` / `_HUD_POP` / `_HUD_QUEUE` ; scène `_check_hud_ammo_render.tscn` pour la vérification visuelle |

---

*Fin du plan. Aucune implémentation de gameplay dans ce ticket : ce document est le livrable demandé.*