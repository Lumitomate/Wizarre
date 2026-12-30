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
