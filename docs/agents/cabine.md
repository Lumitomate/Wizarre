# Cabine — structure des nœuds

Pointeur rapide pour toute retouche des magasins : la scène de la cabine
est `scenes/niveaux/magasin/bubble_cabine.tscn`, son script est
`scripts/cabin.gd` (le glossaire `CONTEXT.md`, entrée **Cabin**, fait
autorité sur le nommage ; ce document fait autorité sur la structure).

## Nommage scène ↔ script (piège récurrent)

- Le nœud **instancié** dans les scènes de shop s'appelle **`Bubble2`**.
- La **racine interne** de `bubble_cabine.tscn` s'appelle **`BubbleCabine`**.
- Un script de shop qui cherche `$BubbleCabine` depuis sa racine obtient
  `null` (bug réel : porte de sortie ouverte sans attendre la libération
  du caisson) → chercher **`Bubble2`**.

## Nœuds clés de `bubble_cabine.tscn`

| Nœud | Type | Rôle |
| --- | --- | --- |
| `BubbleCabine` (racine) | `Node2D` | Racine, script `cabin.gd` |
| `Reperes/CollisionShape2D_Interieur` | `CollisionShape2D` | Repère : définit l'intérieur. L'entrée et les murs physiques sont GÉNÉRÉS à partir de ce rectangle — déplacer la cabine entière sans repositionner une foule de nœuds |
| `ZoneEntree` | `Area2D` | Détection de l'entrée d'un sorcier |
| `Murs` | `Node2D` | Conteneur des murs physiques générés |
| `Receptacle Fossil` / `Receptacle energy` / `Receptacle tainted` | instances | Les 3 réceptacles des emplacements d'attaque à l'entrée |
| `AnimatedSprite2D_box` | `AnimatedSprite2D` | Machine V3 (12 frames quasi identiques : 1 px de veille, boucle) |
| `AnimatedSprite2D_porte` | `AnimatedSprite2D` | Porte V2 (12 frames, refermée pendant le rituel — pas encore de porte V3 dessinée) |
| `AnimatedSprite2D_chaine` | `AnimatedSprite2D` | Chaîne/tapis (4 frames, boucle lente) qui livrera les réceptacles |
| `AnimatedSprite2D_retrait` | `AnimatedSprite2D` | Anim de retrait (24 frames, masquée, ticket #5) |
| `AnimatedSprite2D_explosion` | `AnimatedSprite2D` | Explosion du rituel |
| `Receptacle` | instance de `receptacle_visuel.tscn` | Réceptacle V3 (cadre + icône centrale + 4 pixels d'angle = munitions) où repose le power-up |
| `BoutonsLumiere/BoutonLumiere_fossil|energy|tainted` | `AnimatedSprite2D` | Boutons de choix de l'emplacement (chacun avec un enfant `Icone`) |
| `SpawnerObjet` | instance | Spawn de l'objet de la visite |

Les constantes de comportement (durées d'animation des réceptacles, épaisseur
des murs, seuil de détection, etc.) sont documentées en tête de
`scripts/cabin.gd`.

## Repères invisibles : NE PAS DÉPLACER

Ces nœuds ne dessinent rien (ou presque) mais pilotent la logique — les
repositionner dans l'éditeur casse le comportement sans rien montrer :

- **`ZoneEntree`** : la zone qui déclenche la fermeture de porte. Elle
  doit rester à l'origine (0, 0) — déplacée une fois par accident, toute
  la détection d'entrée s'est décalée (le réceptacle devait être visi-
  ble à sa place, pas cette zone) ;
- **`Reperes/CollisionShape2D_Interieur`** : le rectangle qui définit
  l'intérieur (l'entrée et les murs en sont générés) ;
- **`Murs`** : les murs physiques générés ;
- **`LigneMachine`** (Marker2D) : la ligne d'encastrément — tout ce que
  les réceptacles dessinent SOUS ce repère est caché par le shader
  `receptacle_encastre.gdshader` (ils s'enfoncent dans la machine).
  Déplacer ce repère règle la profondeur d'enfoncement.

## Ordre de dessin (du plus bas au plus haut)

Repos : réceptacles d'emplacement (racine z 0, l'anim de retrait calée
par l'artiste sur le tainted) < box/machine < panneau de boutons (z 3)
< icônes d'attaque du panneau (z absolu 3) < porte (z 5 en rituel) <
chaîne (z 6) < voyageur (z 7 : cadre 8, icône 9).

Pendant la chorégraphie de **retrait** (remplacement sur emplacement
occupé), l'ordre devient : cabine < chaîne < réceptacle NOUVEAU (racine
7 : cadre 8, icône 9) < réceptacle ANCIEN (racine 9 : cadre 10, icône
11) < anim de retrait (z 12, provisoire — restaurée à 6).

## Chorégraphie de retrait (ticket #19, ordre validé au grill)

À la jauge pleine sur un emplacement occupé :

1. **Phase 1** — l'anim `retrait` joue EN SENS INVERSE (24 → 1) : le
   rectangle descend de la chaîne et se pose sur l'ancien réceptacle.
   Le voyageur RESTE au survol ;
2. **Phase 2a** — `remontee_1` (frames 1-8) : l'ancien réceptacle
   RÉEL suit le dessin et monte ; à la frame 8 il est DÉJÀ au niveau
   de la chaîne, figé au centre du carré dessiné ;
3. Pendant la fige : le NOUVEAU réceptacle descend du survol à sa
   place montée, **pause de `pause_sur_emplacement`** (5 s), puis
   **s'enfonce dans la machine** (sous `LigneMachine` : caché par le
   shader) ;
4. À la fin de l'attente, la remontée reprend (`remontee_2`, frames
   9-24) : l'ancien est déposé À PLAT SUR LA CHAÎNE — une **copie**
   reste posée là pour de bon (`_garés_permanents`, le cimetière des
   remplacements), le nœud d'emplacement rentre dans la machine ;
5. L'installation (set_attack réel + signal) se fait À LA FIN de
   l'enfoncement du nouveau — avant l'ouverture de la porte.

## Calage artistique de l'anim de retrait

L'anim (`AnimatedSprite2D_retrait`) est calée dans l'éditeur pour
l'emplacement **tainted** ; pour fossil et energy elle se décale
HORIZONTALEMENT seulement (le Y reste le calage). Le suivi du réceptacle
réel est relatif à la frame 1 : indépendant du calage.

## Mode test du retrait

Case **`mode_test_retrait`** dans l'inspector du magasin intro (jamais
câblée en dur) : chaque arrivée remet UN sort aléatoire dans UN
emplacement aléatoire, et les cabines se ré-arment à chaque sortie
(pour enchaîner les remplacements). Inactif par défaut — cf.
`docs/agents/checks.md` pour la règle des modes test.
