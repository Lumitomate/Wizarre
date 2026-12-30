#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────
# Suite headless en PARALLÈLE — même contrat que la boucle séquentielle de
# docs/agents/checks.md (chaque test se ferme seul, 0 = passe, 1 = échec).
#
# Usage : tests/parallel.sh [workers]     (4 par défaut)
#
# Un godot --headless --import warm-up précède le lancement : il charge le
# projet complet et évite que les workers se marchent dessus en (ré)écrivant
# les caches de .godot au même moment. --import (et non --quit, comme la CI)
# met AUSSI à jour le cache des class_name — sans lui, un test lançé à la
# main juste après la création d'un fichier échoue à tort « Identifier not
# found » (cf. docs/agents/checks.md). La suite ne tourne QU'UNE FOIS : le
# résultat est mis en mémoire tampon, affiché trié, puis compté.
# ─────────────────────────────────────────────────────────────────────────
set -u
cd "$(dirname "$0")/.."

WORKERS="${1:-4}"

"${GODOT:-godot}" --headless --import > /dev/null 2>&1

resultats=$(mktemp)
trap 'rm -f "$resultats"' EXIT

printf '%s\n' tests/test_*.tscn | xargs -P "$WORKERS" -I{} sh -c '
	timeout 120 "${GODOT:-godot}" --headless "{}" > /dev/null 2>&1 \
		&& echo "pass  {}" || echo "ÉCHEC {}"
' | sort > "$resultats"

# Re-essai unique des échecs : certains tests physiques/timing sont
# sensibles à la charge des workers parallèles (constaté :
# test_hud_ammo_spawn) et passent en solo. Un vrai échec reste en
# échec au re-essai ; un flocon passe. Le re-essai est séquentiel
# (sans charge) et mentionné dans la sortie.
echecs=$(grep "^ÉCHEC" "$resultats" | sed 's/^ÉCHEC //' || true)
for test_en_echec in $echecs; do
	echo "re-essai (charge) : $test_en_echec"
	if timeout 120 "${GODOT:-godot}" --headless "$test_en_echec" > /dev/null 2>&1; then
		sed -i "s|^ÉCHEC $test_en_echec$|pass  $test_en_echec (flocon charge, re-essai)|" "$resultats"
	fi
done

cat "$resultats"

echecs=$(grep -c "^ÉCHEC" "$resultats" || true)
passes=$(grep -c "^pass  " "$resultats" || true)
if [ "$echecs" -gt 0 ]; then
	echo "RESULT: FAIL ($echecs échec(s), $passes passés)"
	exit 1
fi
echo "RESULT: PASS ($passes tests)"
exit 0
