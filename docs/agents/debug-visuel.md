# Débogage visuel — voir ce que le joueur voit

Les tests headless ne voient pas le rendu. Quand le problème est visuel
(une anim décalée, un sprite caché, un z_index faux), deux voies.

## 1. Analyser un enregistrement du propriétaire

Le plus efficace : demander au propriétaire d'enregistrer son écran
(quelques secondes autour du problème), puis extraire les frames :

```sh
# Vue d'ensemble, 2 images/seconde
ffmpeg -i video.webm -vf fps=2 /tmp/vid/f_%03d.png

# Zoom sur la zone du problème, 8 images/s, pixels nets (neighbor)
ffmpeg -ss 9.6 -t 3.5 -i video.webm \
  -vf "fps=8,crop=LARGEUR:HAUTEUR:X:Y,scale=840:-1:flags=neighbor" \
  /tmp/vid/r_%02d.png
```

Lire les frames avec l'outil de lecture d'images, une par une :
comparer les frames successives révèle ce qui bouge, dans quel sens, et
ce qui disparaît.

## 2. Capturer le jeu soi-même (poste avec affichage)

Lancer le jeu avec rendu réel sur `$DISPLAY` et photographier le
viewport à des moments choisis :

```gdscript
# Script temporaire (root Node2D) : instancier la scène cible,
# piloter l'état, puis :
get_viewport().get_texture().get_image().save_png("/tmp/cap.png")
```

`godot --resolution 960x540 --windowed res://tests/_tmp_capture.tscn`

Pièges connus :
- les cinématiques d'arrivée **repositionnent le joueur** : attendre
  `shop._portes_entree_actives == 0` avant de le téléporter ;
- les joueurs ne se spawnent pas sans entrée réelle : passer par
  `PlayerManager._add_controller` + `spawn_player` ;
- le headless ne rend rien : la capture exige une fenêtre réelle.

## 3. Traces d'état (quand l'image ne suffit pas)

Pour une chorégraphie qui se joue trop vite à l'œil : imprimer l'état
dans `_physics_process` à intervalle (`Engine.get_physics_frames() % N
== 0`) — phase, frame d'anim, positions — et les suivre dans la sortie.
Terminer par retirer les traces.
