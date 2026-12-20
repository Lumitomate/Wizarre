# HUD des joueurs — faits d'architecture que la navigation ne montre pas

Le glossaire métier est dans `CONTEXT.md` ; ici, ce sont les faits
concentrés pendant le chantier HUD munitions (2025) qui ni la structure
des fichiers ni les commentaires ne révèlent d'un coup d'œil.

## Qui crée les HUD, et dans quel ordre

`scenes/hud/hud_players_info.tscn` (script `hud_players_info.gd`) n'est
JAMAIS posé dans une scène : il est instancié **par le code** de 3 scènes
— `level.gd`, `homepage.gd`, `boss_controller.gd` (fonction
`add_player_hud` / `_ajouter_hud_joueur`).

Contrat d'appel : **`load_data` AVANT `add_child`** (donc avant `_ready`)
dans les 3 scènes. Tout code du HUD qui dépend de `_ready` doit donc
tolérer un usage antérieur : les caches de nœuds sont remplis
**paresseusement** (`_assurer_references`, cf. le crash « Out of
bounds » corrigé dans `test_hud_frames.tscn`, qui couvre les deux ordres).

Les positions des panneaux se règlent dans l'éditeur : conteneur
`PositionsHUD/HUD_J1..J4` dans chacune des 3 scènes, avec un gizmo
d'édition (rectangle noir taille réelle + texte, script
`hud_marqueur_editeur.gd`, visible uniquement à l'éditeur). Chaque HUD se
place sur le marqueur de son slot ; repli sur la formule historique
(8,25 + espacement 269) si le conteneur manque.

## Respawn et branchement des signaux

Un HUD suit UN sorcier via 3 signaux (`ammo_changed`,
`tentative_sans_munition`, `life_changed`) branchés par
`brancher_sorcier(player)` — la méthode resynchronise aussi l'affichage
sur l'état réel du sorcier.

Sur la homepage, une mort recrée un sorcier NEUF (cadavre →
`PlayerManager.spawn_player`, cf. `sorcerer_corpse.gd`) : le branchement
initial est mort avec l'ancien sorcier. Le cadavre **rebranche** le HUD
existant sur le nouveau sorcier au respawn. Toute future source de
re-création de sorcier (pause, autre respawn) devra faire de même — c'est
la variante « respawn » de la règle 4 (`CODING_STANDARDS.md`).

## Physique des munitions du HUD : les 4 conventions

Le compteur réel vit dans le sorcier ; le HUD affiche des munitions
physiques qui tombent dans les réceptacles, alignées sur le compteur à
chaque `ammo_changed` (`_reconcilier_munitions`, dans les deux sens :
fondu FIFO de la plus ancienne consommée, remplissage par chute).

1. **Couche de collision dédiée (bit 20 = 524288)** : parois dessinées
   (`Hud*/Parois*` dans le .tscn), fonds épais runtime
   (`FondPhysique*`, construits par `_construire_fond_tube`) et
   munitions (`hud_ammo_body.tscn`). Constante
   `LAYER_MUNITIONS_HUD` dans `hud_players_info.gd`.
2. **z-index** : panneau HUD = 700 ; monde physique des munitions = 800
   (`top_level` coupe l'héritage du z, d'où un z explicite — sans lui les
   munitions passent DERRIÈRE le panneau) ; fantôme du vol = panneau
   + 100.
3. **Monde physique séparé** (`PhysiqueHUD`, `top_level`) : un
   RigidBody2D ne suit pas les changements de transform de ses parents,
   or le HUD (Control + layout différé + zoom 1,4) recalcule ses
   transforms après `_ready`. Construction différée de 2 frames —
   `spawn_ammo_body` appelé avant est silencieusement ignoré (piège du
   `_check_hud_ammo_render` d'origine, corrigé).
4. **Taille contrainte** : dessin de munition = 16 px de diamètre, cavité
   du réceptacle = 26 px. Hitbox parfaite (rayon = rayon dessiné) +
   4 munitions en pile 2×2 imposent `visual_scale = 0.8125` /
   `collider_radius = 6.5` (`hud_ammo_body.gd`, commentaire détaillé) —
   une taille d'origine ferait déborder la pile, contrainte géométrique,
   pas un réglage.

## Effets liés

- Vol du ramassage : `fly_ammo_in` (fantôme z+100, 0,2 s) ;
- Tir à vide : signal `tentative_sans_munition` (sorcier) → flash rouge +
  tremblement de la gemme (`_on_tentative_sans_munition`, via `offset`
  du sprite : la physique ne bouge pas) ;
- Ramassage réceptacle plein : la munition du niveau se désintègre en
  particules de lumière montantes (`DesintegrationLumineuse.spawn`,
  patron `ImpactExplosion`).
