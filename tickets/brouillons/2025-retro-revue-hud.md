# Brouillons de tickets — rétro + revue des 6 derniers commits (session HUD)

**Statut : brouillons, à ne PAS pousser tels quels** (dossier à retirer du
dépôt après création des issues).

## Comment lancer (demain)

1. Prérequis : `gh auth login` (authentification du compte Lumitomate
   expirée — HTTP 401 constaté en session).
2. Pour chaque ticket ci-dessous : copier le titre et le corps, puis
   `gh issue create --title "..." --body-file <fichier temporaire> --label "..."`.
   (Demander à l'agent pi de la session : il extrait et crée les 3.)
3. Après création : supprimer ce dossier — `tickets/` ne doit contenir que
   les tickets actifs.

---

## Ticket 1

**Titre :** Anti-évasion HUD : une munition peut rester hors du réceptacle malgré la garantie « pose forcée au fond »

**Libellé :** `needs-triage`

**Corps :**

Le HUD garantit (docs/agents/hud.md point 5, `hud_players_info.gd::_on_ammo_body_stabilized`) qu'au-delà de 4 refus une munition est posée DE FORCE au fond de sa cavité — « aucune munition ne reste jamais hors du réceptacle ». Or `tests/test_hud_ammo_spawn.tscn` reproduit régulièrement (~1 run sur 2-3, seed fixe) une munition qui reste HORS de la cavité pendant plus de 15 s : les sections ANTI-ÉVASION (secousse) et (échappées forcées) échouent ensemble.

Observations :
- la section secousse applique 6 impulsions aléatoires puis attend 18 s au total : l'échec n'est pas un délai de stabilisation trop court, la munition ne revient JAMAIS d'elle-même ;
- piste principale : `hud_ammo_body.gd::_physics_process` émet `stabilized` au-delà de `settle_max_time` (1,5 s) MÊME en plein vol — le circuit de refus devrait rattraper ce cas, mais un chemin y échappe apparemment (double stabilisation ? gel hors circuit ?) ;
- hypothèse secondaire : `_poser_au_fond` avec cavité indétectable (`body.geler()` sur place, « comportement historique »).

Décision à prendre (propriétaire) :
- soit le HUD doit tenir la garantie → corriger le chemin qui échappe, le test devient déterministe ;
- soit le gel de secours hors cavité est accepté comme dernier recours → le documenter dans docs/agents/hud.md et assouplir le contrat du test (accepter l'état « gelée de secours »).

Fichiers : `scripts/hud_ammo_body.gd`, `scripts/hud_players_info.gd`, `tests/test_hud_ammo_spawn.gd`, `docs/agents/hud.md` (point 5).

---

## Ticket 2

**Titre :** Gemmes du HUD : vérifier visuellement l'ordre des frames (vide/plein)

**Libellé :** `needs-info`

**Corps :**

Le plan `tickets/plan-hud-munitions-recipients.md` (risque 5) demande une vérification VISUELLE avant toute inversion de l'ordre des frames des gemmes. Le code est passé à « frame 0 = réceptacle VIDE, frame 4 = 4 munitions » (`hud_players_info.gd::refresh_status`), mais aucune trace de la vérification demandée. Si l'ordre d'origine était l'inverse, le HUD affiche plein quand c'est vide et réciproquement.

Vérification demandée (propriétaire, 2 min en jeu) : mettre un tube à 0 munition puis à 4 et confirmer que la gemme affiche vide puis pleine.

Si l'ordre est inversé : corriger `refresh_status` (index des frames) et `tests/test_hud_frames.gd` qui encode le même ordre.

---

## Ticket 3

**Titre :** Réconcilier le plan HUD munitions avec l'implémentation (divergences, file d'attente 0,5 s, modes de test)

**Libellé :** `ready-for-agent` (après triage : décisions propriétaire internes marquées)

**Corps :**

La revue du diff `bd6368c...a2e4520` (plan `tickets/plan-hud-munitions-recipients.md`) relève des écarts non documentés :

1. **File d'attente 0,5 s (Étape 6)** — plan : la 2ᵉ munition ramassée à moins de 0,5 s attend 0,5 s après le départ de la 1ʳᵉ. Implémentation : compteur `_en_vol` sans aucun délai. DÉCISION PROPRIÉTAIRE : implémenter la file, ou valider la divergence dans l'en-tête du plan.
2. **Modes de test (§8)** — `WIZARDE_TEST_AMMO_FULL`, `WIZARDE_TEST_HUD_POP`, `WIZARDE_TEST_HUD_QUEUE` demandés mais absents. À créer, ou retirer du plan avec justification.
3. **Divergences réelles à consigner dans l'en-tête du plan** (absentes de la liste validée) : gerbe d'étincelles `HudAmmoBrule` à la consommation (le plan demandait un simple « pop »), mécanisme anti-évasion (4 refus → pose forcée, cf. ticket jumeau), `brancher_sorcier` (rebranchement des signaux au respawn), test Étape 2 (1 munition par réceptacle au lieu de 4 dans un seul), réglages inspecteur de `hud_ammo_body` non exposés en `@export`.
4. **Nom `tube_est_plein`** vs `can_add_energy` demandé par le plan (convention « scripts et variables en anglais ») : renommer ou valider l'écart.
5. **Icônes de sorts sur les marqueurs du HUD (a2e4520)** : hors périmètre du plan — demandée directement par le propriétaire en session ; à consigner comme divergence validée.
