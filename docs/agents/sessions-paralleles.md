# Sessions parallèles — règles de cohabitation

Plusieurs sessions d'agent peuvent travailler **en même temps** sur ce
dépôt (constaté : une session sur la refonte de la cabine, une autre sur
les attaques). Chaque session ne voit pas le travail de l'autre tant
qu'il n'est pas commité — d'où les règles.

## Règles (née de trois incidents réels)

1. **Ne jamais `git add -A` / `git add .`** : cela aspire le travail
   non commité des autres sessions (un commit a embarqué les fichiers
   d'une autre session ; il a fallu les retirer du dépôt ensuite).
   Ajouter **fichier par fichier**, uniquement ce que soi-même a modifié.

2. **Conflit non résolu (merge/stash abandonné)** : si `git status`
   montre des chemins `UU`/`AA`/`UD` ou des marqueurs `<<<<<<<` dans les
   fichiers, **ne rien résoudre à l'aveugle** : chaque côté du conflit
   appartient potentiellement à une autre session. Prévenir le
   propriétaire, identifier à qui appartient quoi, puis résoudre.

3. **Ne jamais restaurer des fichiers vers HEAD sans vérifier** : si le
   disque porte la seule copie du travail d'une autre session (un stash
   peut disparaître), un `checkout`/`restore` l'efface. Vérifier d'abord
   `git stash list` et demander au propriétaire.

4. **Avant de lancer la suite de tests** : vérifier `git status` — des
   scripts modifiés par une autre session peuvent faire échouer des
   tests hors de son domaine (constaté : `test_onde_emplacement`,
   `test_hud_ammo_spawn`).

## Symptômes d'un état pollué par une autre session

- Erreurs de parse au lancement du projet (marqueurs `<<<<<<<` dans des
  scripts) ;
- Des tests hors de son domaine échouent soudain ;
- `git status` plein de fichiers non suivis inconnus ;
- `project.godot` corrompu (« Expected value, got '=' »).

Dans tous les cas : **arrêter, diagnostiquer qui possède quoi, prévenir
le propriétaire** — ne pas « nettoyer » au nom des autres.
