shader_type canvas_item;

// Ligne d'occlusion de la machine : tout ce que le réceptacle dessine
// SOUS cette hauteur (dans SON espace local) est effacé — il s'enfonce
// visuellement dans la machine quand il descend et en émerge quand il
// monte. La cabine recalcule la ligne chaque frame en espace local
// (ligne_globale - origine du réceptacle) : aucune ambiguïté d'espace.
// Défaut hors cabine : jamais coupé (99999 = rien sous la ligne).
uniform float ligne_locale = 99999.0;

void fragment() {
	if (VERTEX.y > ligne_locale) {
		discard;
	}
}
