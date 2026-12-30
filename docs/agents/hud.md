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
   (`FondPhysique*`, construits par `_construire_fond_emplacement`) et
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
5. **Pose validée (anti-rebord)** : à la stabilisation, le HUD VÉRIFIE
   que la munition est posée DANS la cavité (`_dans_zone_receptacle`,
   test en coordonnées du polygone VIVANT des parois — son
   `global_transform` intègre le zoom 1,4 recalculé après `_ready`, donc
   immunisé contre le décalage layout/monde physique ; le rayon effectif
   y vaut `RAYON_MUNITION_HUD / échelle`). Sinon — posée à plat sur le
   rebord du réceptacle (bug historique « munition bloquée en haut du
   réservoir » : la lèvre plate au-dessus de l'ouverture offre une pose
   parfaitement stable), gelée en l'air par le garde-fou de délai, ou
   échappée du panneau — la pose est REFUSÉE : munition renvoyée au
   point de lâcher (téléport différé, APRÈS `relancer()` qui la
   réveille : un corps endormi ignore les téléports) et retente sa
   chute. Garde-fou anti-boucle : 6 refus → gel de secours. Les corps
   relâchés par `_reconcilier_munitions` passent aussi par `relancer()`
   (pas un simple `freeze = false`) pour repasser par cette validation
   et se regeler une fois reposés.
6. **Pose confirmée** : dans `hud_ammo_body.gd`, la stabilisation exige
   lenteur + contact SOUTENUS pendant `settle_confirm_time` (0,12 s) —
   une lenteur brève au sommet d'un rebond, ou posée sur une voisine
   encore en train de tomber, ne doit pas geler la munition en l'air
   (même famille de bug que le point 5).

## Effets liés

- Vol du ramassage : `fly_ammo_in` (fantôme z+100, 0,2 s) ;
- **Consommation instantanée d'un tir** : la gerbe d'étincelles
  (`HudAmmoBrule`) puis relancer de TOUTES les munitions restantes du
  emplacement (`_on_munition_consommee`) — celles posées sur la munition
  retirée perdaient leur support et restaient gelées en l'air («
  munitions qui ne touchent plus le fond »). La réconciliation différée
  d'`ammo_changed` ne le fait pas : le corps retiré n'y est déjà plus
  compté, elle ne voit aucun excédent ;
- Tir à vide : signal `tentative_sans_munition` (sorcier) → flash rouge +
  tremblement de la gemme (`_on_tentative_sans_munition`, via `offset`
  du sprite : la physique ne bouge pas) ;
- Ramassage réceptacle plein : la munition du niveau se désintègre en
  particules de lumière montantes (`DesintegrationLumineuse.spawn`,
  patron `ImpactExplosion`).
- **Consommation par un tir qui part** : signal `munition_consommee
  (emplacement_index, attack_type)` (sorcier, émis APRÈS `ammo_changed`) → la
  plus ancienne munition de l'emplacement disparaît INSTANTANÉMENT dans une gerbe
  d'étincelles à la couleur de l'élément (`HudAmmoBrule.spawn` dans
  `hud_players_info.gd::_on_munition_consommee`, rampe via
  `ImpactExplosion.rampe_pour_type`). Le fondu de `_reconcilier_munitions`
  reste réservé aux réalignements cosmétiques du compteur : retirer la
  méta `emplacement` AVANT la réconciliation différée est ce qui empêche le
  double retrait.
- `HudAmmoBrule` (scripts/hud_ammo_brule.gd) : pur visuel, zéro
  physique, auto-supprimé après 0,45 s. Couleur = nuance VIVE centrale
  de la rampe, saturation renforcée ×1,6 (`_saturer`) — sans quoi
  lumière (jaune) et glace (bleu) se ressemblent en additif. Opacité en
  palier : alpha 1 pendant 60 % de la vie puis fondu rapide. Mouvement :
  giclée radiale freinée puis poussée vers le haut (FLOTTAISON). Y
  référencer le script via PRELOAD — règle générale pour tout nouveau
  script, cf. `docs/agents/checks.md` (Nouveau script avec
  `class_name`).
